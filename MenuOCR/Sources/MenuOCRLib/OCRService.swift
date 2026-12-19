import Foundation
import CoreGraphics
import CryptoKit
import Vision

public protocol HTTPClient {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public final class URLSessionHTTPClient: HTTPClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OCRError.network("无效的服务器响应")
        }
        return (data, http)
    }
}

public protocol OCRProvider {
    var providerName: String { get }
    func recognize(image: CGImage, language: RecognitionLanguage) async throws -> OCRResult
}

public final class VisionOCRProvider: OCRProvider {
    public let providerName = "系统 Vision"
    public let optimize: Bool

    public init(optimize: Bool = true) {
        self.optimize = optimize
    }

    public func recognize(image: CGImage, language: RecognitionLanguage) async throws -> OCRResult {
        let lines: [OCRLine] = try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                let lines: [OCRLine] = observations.compactMap { observation in
                    guard let candidate = observation.topCandidates(1).first else { return nil }
                    let box = observation.boundingBox
                    return OCRLine(
                        text: candidate.string,
                        x: box.minX,
                        y: 1 - box.maxY,
                        width: box.width,
                        height: box.height,
                        confidence: candidate.confidence
                    )
                }
                if lines.isEmpty {
                    continuation.resume(throwing: OCRError.noTextFound)
                } else {
                    continuation.resume(returning: lines)
                }
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = language != .english // correction helps CJK, can over-correct code
            request.automaticallyDetectsLanguage = language == .auto
            if let supported = try? request.supportedRecognitionLanguages(), !supported.isEmpty {
                let filtered = language.visionCodes.filter { supported.contains($0) }
                request.recognitionLanguages = filtered.isEmpty ? [supported[0]] : filtered
            } else {
                request.recognitionLanguages = language.visionCodes
            }
            request.minimumTextHeight = 0.004
            request.revision = VNRecognizeTextRequestRevision3

            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let handler = VNImageRequestHandler(cgImage: image, options: [:])
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        let text = TextPostProcessor.layout(lines: lines, optimize: optimize)
        guard !text.isEmpty else { throw OCRError.noTextFound }
        return OCRResult(text: text, providerName: providerName)
    }
}

public final class GoogleCloudOCRProvider: OCRProvider {
    public let providerName = "Google Cloud Vision"
    private let apiKey: String
    private let http: HTTPClient
    private let optimize: Bool

    public init(apiKey: String, http: HTTPClient = URLSessionHTTPClient(), optimize: Bool = true) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.http = http
        self.optimize = optimize
    }

    public func recognize(image: CGImage, language: RecognitionLanguage) async throws -> OCRResult {
        guard !apiKey.isEmpty else { throw OCRError.missingConfiguration("Google Cloud Vision API Key") }
        guard let png = ImageLoader.pngData(from: image) else { throw OCRError.invalidImage }

        var imageContext: [String: Any] = [:]
        if language != .auto {
            imageContext["languageHints"] = language.visionCodes
        }
        let body: [String: Any] = [
            "requests": [[
                "image": ["content": png.base64EncodedString()],
                "features": [["type": "TEXT_DETECTION"]],
                "imageContext": imageContext,
            ]]
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        guard let url = URL(string: "https://vision.googleapis.com/v1/images:annotate?key=\(apiKey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? apiKey)") else {
            throw OCRError.missingConfiguration("Google Cloud Vision URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data

        let (responseData, response) = try await http.send(request)
        guard (200..<300).contains(response.statusCode) else {
            let message = (try? Self.parseErrorMessage(responseData)) ?? "HTTP \(response.statusCode)"
            throw OCRError.server(message)
        }
        let raw = try Self.parseText(from: responseData)
        let text = optimize ? TextPostProcessor.normalize(raw) : raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw OCRError.noTextFound }
        return OCRResult(text: text, providerName: providerName)
    }

    public static func parseText(from data: Data) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let responses = root["responses"] as? [[String: Any]],
              let first = responses.first else {
            throw OCRError.server("无法解析 Google Vision 响应")
        }
        if let error = first["error"] as? [String: Any], let message = error["message"] as? String {
            throw OCRError.server(message)
        }
        if let full = first["fullTextAnnotation"] as? [String: Any], let text = full["text"] as? String, !text.isEmpty {
            return text
        }
        if let annotations = first["textAnnotations"] as? [[String: Any]],
           let text = annotations.first?["description"] as? String, !text.isEmpty {
            return text
        }
        return ""
    }

    private static func parseErrorMessage(_ data: Data) throws -> String? {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let error = root["error"] as? [String: Any], let message = error["message"] as? String {
            return message
        }
        return nil
    }
}

public final class BaiduOCRProvider: OCRProvider {
    public let providerName = "百度 OCR"
    private let apiKey: String
    private let secretKey: String
    private let http: HTTPClient
    private let optimize: Bool
    private var token: String?
    private var tokenExpiry: Date?

    public init(apiKey: String, secretKey: String, http: HTTPClient = URLSessionHTTPClient(), optimize: Bool = true) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.secretKey = secretKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.http = http
        self.optimize = optimize
    }

    public func recognize(image: CGImage, language: RecognitionLanguage) async throws -> OCRResult {
        guard !apiKey.isEmpty, !secretKey.isEmpty else {
            throw OCRError.missingConfiguration("百度 OCR API Key / Secret Key")
        }
        let accessToken = try await accessToken()
        let bytes = ImageLoader.jpegData(from: image) ?? ImageLoader.pngData(from: image)
        guard let imageData = bytes else { throw OCRError.invalidImage }

        var components = URLComponents(string: "https://aip.baidubce.com/rest/2.0/ocr/v1/accurate_basic")
        components?.queryItems = [
            URLQueryItem(name: "access_token", value: accessToken),
            URLQueryItem(name: "detect_direction", value: "true"),
            URLQueryItem(name: "paragraph", value: "true"),
        ]
        guard let url = components?.url else { throw OCRError.missingConfiguration("百度 OCR URL") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        let encoded = imageData.base64EncodedString().addingPercentEncoding(withAllowedCharacters: allowed) ?? imageData.base64EncodedString()
        request.httpBody = "image=\(encoded)&detect_direction=true&paragraph=true".data(using: .utf8)

        let (responseData, response) = try await http.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw OCRError.server("HTTP \(response.statusCode)")
        }
        let raw = try Self.parseText(from: responseData)
        let text = optimize ? TextPostProcessor.normalize(raw) : raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw OCRError.noTextFound }
        return OCRResult(text: text, providerName: providerName)
    }

    private func accessToken() async throws -> String {
        if let token = token, let expiry = tokenExpiry, expiry > Date().addingTimeInterval(60) {
            return token
        }
        var components = URLComponents(string: "https://aip.baidubce.com/oauth/2.0/token")
        components?.queryItems = [
            URLQueryItem(name: "grant_type", value: "client_credentials"),
            URLQueryItem(name: "client_id", value: apiKey),
            URLQueryItem(name: "client_secret", value: secretKey),
        ]
        guard let url = components?.url else { throw OCRError.missingConfiguration("百度 OAuth URL") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let (data, response) = try await http.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw OCRError.server("百度 OAuth HTTP \(response.statusCode)")
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OCRError.server("无法解析百度 OAuth 响应")
        }
        if let message = root["error_description"] as? String {
            throw OCRError.server(message)
        }
        guard let newToken = root["access_token"] as? String, !newToken.isEmpty else {
            throw OCRError.server("百度 OAuth 未返回 access_token")
        }
        let expiresIn = (root["expires_in"] as? Double) ?? 2592000
        token = newToken
        tokenExpiry = Date().addingTimeInterval(expiresIn)
        return newToken
    }

    public static func parseText(from data: Data) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OCRError.server("无法解析百度 OCR 响应")
        }
        if let code = root["error_code"] as? Int {
            let message = (root["error_msg"] as? String) ?? "错误码 \(code)"
            throw OCRError.server(message)
        }
        guard let words = root["words_result"] as? [[String: Any]] else { return "" }
        return words.compactMap { $0["words"] as? String }.joined(separator: "\n")
    }
}

public final class TencentOCRProvider: OCRProvider {
    public let providerName = "腾讯 OCR"
    private let appID: String
    private let appKey: String
    private let http: HTTPClient
    private let optimize: Bool
    private let now: () -> Date
    private let nonce: () -> String

    public init(
        appID: String,
        appKey: String,
        http: HTTPClient = URLSessionHTTPClient(),
        optimize: Bool = true,
        now: @escaping () -> Date = Date.init,
        nonce: @escaping () -> String = {
            UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        }
    ) {
        self.appID = appID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.appKey = appKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.http = http
        self.optimize = optimize
        self.now = now
        self.nonce = nonce
    }

    public func recognize(image: CGImage, language: RecognitionLanguage) async throws -> OCRResult {
        guard !appID.isEmpty, !appKey.isEmpty else {
            throw OCRError.missingConfiguration("腾讯 OCR AppID / AppKey")
        }
        guard let imageData = ImageLoader.jpegData(from: image) ?? ImageLoader.pngData(from: image) else {
            throw OCRError.invalidImage
        }
        let params: [String: String] = [
            "app_id": appID,
            "time_stamp": String(Int(now().timeIntervalSince1970)),
            "nonce_str": nonce(),
            "image": imageData.base64EncodedString(),
        ]
        var signed = params
        signed["sign"] = Self.signature(params: params, appKey: appKey)
        guard let url = URL(string: "https://api.ai.qq.com/fcgi-bin/ocr/ocr_generalocr") else {
            throw OCRError.missingConfiguration("腾讯 OCR URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formEncoded(signed).data(using: .utf8)

        let (responseData, response) = try await http.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw OCRError.server("HTTP \(response.statusCode)")
        }
        let items = try Self.parseItems(from: responseData, imageWidth: image.width, imageHeight: image.height)
        guard !items.isEmpty else { throw OCRError.noTextFound }
        let text: String
        if optimize {
            text = TextPostProcessor.layout(lines: items, optimize: true)
        } else {
            text = items.map(\.text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !text.isEmpty else { throw OCRError.noTextFound }
        return OCRResult(text: text, providerName: providerName)
    }

    /// Tencent AI legacy signature: sort parameters by key, join as `k=v&...`,
    /// append `&app_key=<key>`, MD5 and uppercase.
    public static func signature(params: [String: String], appKey: String) -> String {
        let body = params.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "&")
        let digest = Insecure.MD5.hash(data: Data((body + "&app_key=" + appKey).utf8))
        return digest.map { String(format: "%02X", $0) }.joined()
    }

    public static func parseItems(from data: Data, imageWidth: Int, imageHeight: Int) throws -> [OCRLine] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OCRError.server("无法解析腾讯 OCR 响应")
        }
        let ret = (root["ret"] as? Int) ?? Int((root["ret"] as? String) ?? "0") ?? 0
        if ret != 0 {
            let message = (root["msg"] as? String) ?? "错误码 \(ret)"
            throw OCRError.server(message)
        }
        guard let payload = root["data"] as? [String: Any],
              let list = payload["item_list"] as? [[String: Any]] else {
            return []
        }
        let width = max(1, imageWidth)
        let height = max(1, imageHeight)
        var lines: [OCRLine] = []
        for item in list {
            guard let raw = item["itemstring"] as? String, !raw.isEmpty else { continue }
            let box = item["itemcoord"] as? [String: Any] ?? [:]
            let x = (box["x"] as? Double) ?? Double((box["x"] as? Int) ?? 0)
            let y = (box["y"] as? Double) ?? Double((box["y"] as? Int) ?? 0)
            let w = (box["width"] as? Double) ?? Double((box["width"] as? Int) ?? 0)
            let h = (box["height"] as? Double) ?? Double((box["height"] as? Int) ?? 0)
            let parts = raw.components(separatedBy: "\n").filter { !$0.isEmpty }
            let partHeight = h / Double(max(1, parts.count))
            for (index, part) in parts.enumerated() {
                lines.append(OCRLine(
                    text: part,
                    x: x / Double(width),
                    y: (y + Double(index) * partHeight) / Double(height),
                    width: w / Double(width),
                    height: partHeight / Double(height)
                ))
            }
        }
        return lines
    }

    public static func formEncoded(_ params: [String: String]) -> String {
        params.sorted { $0.key < $1.key }
            .map { "\(percentEncode($0.key))=\(percentEncode($0.value))" }
            .joined(separator: "&")
    }

    private static func percentEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

@MainActor
public enum OCRProviderFactory {
    public static func make(settings: SettingsStore, http: HTTPClient = URLSessionHTTPClient()) -> OCRProvider {
        switch settings.ocrEngine {
        case .vision:
            return VisionOCRProvider(optimize: settings.optimizationEnabled)
        case .googleCloud:
            return GoogleCloudOCRProvider(apiKey: settings.ocrGoogleAPIKey, http: http, optimize: settings.optimizationEnabled)
        case .tencent:
            return TencentOCRProvider(appID: settings.ocrTencentAppID, appKey: settings.ocrTencentAppKey, http: http, optimize: settings.optimizationEnabled)
        case .baidu:
            return BaiduOCRProvider(apiKey: settings.ocrBaiduAPIKey, secretKey: settings.ocrBaiduSecretKey, http: http, optimize: settings.optimizationEnabled)
        }
    }
}
