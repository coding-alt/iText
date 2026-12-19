import Foundation
import CryptoKit

public protocol TranslationProvider {
    var providerName: String { get }
    func translate(_ text: String, to language: AppLanguage) async throws -> String
}

public final class GoogleFreeTranslator: TranslationProvider {
    public let providerName = "Google 翻译"
    private let http: HTTPClient

    public init(http: HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    public func translate(_ text: String, to language: AppLanguage) async throws -> String {
        // The public gtx endpoint is sometimes rate-limited (HTTP 429); the
        // Chrome-extension endpoint returns the same JSON shape and is a useful
        // fallback. Both use the same Google Translate backend.
        let endpoints = [
            "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=\(language.googleCode)&dt=t",
            "https://clients5.google.com/translate_a/single?client=dict-chrome-ex&sl=auto&tl=\(language.googleCode)&dt=t",
        ]
        var lastError: Error = OCRError.server("Google 翻译请求失败")
        for endpoint in endpoints {
            guard let url = URL(string: endpoint) else { continue }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 25
            request.httpBody = "q=\(Self.formEncode(text))".data(using: .utf8)
            do {
                let (data, response) = try await http.send(request)
                guard (200..<300).contains(response.statusCode) else {
                    lastError = OCRError.server("Google 翻译 HTTP \(response.statusCode)")
                    continue
                }
                return try Self.parse(data)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    public static func parse(_ data: Data) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            throw OCRError.server("无法解析 Google 翻译响应")
        }
        var result = ""
        for case let segment as [Any] in segments {
            if let piece = segment.first as? String {
                result += piece
            }
        }
        guard !result.isEmpty else { throw OCRError.server("Google 翻译返回空结果") }
        return result
    }

    static func formEncode(_ string: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return string.addingPercentEncoding(withAllowedCharacters: allowed) ?? string
    }
}

public final class BaiduTranslator: TranslationProvider {
    public let providerName = "百度翻译"
    private let appID: String
    private let key: String
    private let http: HTTPClient
    private let saltProvider: () -> String

    public init(appID: String, key: String, http: HTTPClient = URLSessionHTTPClient(), saltProvider: @escaping () -> String = { String(Int.random(in: 100000...999999)) }) {
        self.appID = appID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.http = http
        self.saltProvider = saltProvider
    }

    public func translate(_ text: String, to language: AppLanguage) async throws -> String {
        guard !appID.isEmpty, !key.isEmpty else {
            throw OCRError.missingConfiguration("百度翻译 AppID / 密钥")
        }
        let salt = saltProvider()
        let sign = Self.md5Hex(appID + text + salt + key)
        guard let url = URL(string: "https://fanyi-api.baidu.com/api/trans/vip/translate") else {
            throw OCRError.missingConfiguration("百度翻译 URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 25
        let body = [
            "q=\(Self.formEncode(text))",
            "from=auto",
            "to=\(language.baiduCode)",
            "appid=\(Self.formEncode(appID))",
            "salt=\(Self.formEncode(salt))",
            "sign=\(sign)",
        ].joined(separator: "&")
        request.httpBody = body.data(using: .utf8)
        let (data, response) = try await http.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw OCRError.server("百度翻译 HTTP \(response.statusCode)")
        }
        return try Self.parse(data)
    }

    public static func md5Hex(_ string: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func parse(_ data: Data) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OCRError.server("无法解析百度翻译响应")
        }
        if let code = root["error_code"] {
            let codeText = "\(code)"
            if codeText != "0", codeText != "52000" {
                let message = (root["error_msg"] as? String) ?? codeText
                throw OCRError.server(message)
            }
        }
        guard let results = root["trans_result"] as? [[String: Any]] else {
            throw OCRError.server("百度翻译未返回结果")
        }
        let text = results.compactMap { $0["dst"] as? String }.joined(separator: "\n")
        guard !text.isEmpty else { throw OCRError.server("百度翻译返回空结果") }
        return text
    }

    static func formEncode(_ string: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return string.addingPercentEncoding(withAllowedCharacters: allowed) ?? string
    }
}

public final class OpenAITranslator: TranslationProvider {
    public let providerName = "OpenAI"
    private let baseURL: String
    private let apiKey: String
    private let model: String
    private let http: HTTPClient

    public init(baseURL: String, apiKey: String, model: String, http: HTTPClient = URLSessionHTTPClient()) {
        self.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.http = http
    }

    public func translate(_ text: String, to language: AppLanguage) async throws -> String {
        guard !apiKey.isEmpty else { throw OCRError.missingConfiguration("OpenAI API Key") }
        guard !baseURL.isEmpty, let url = URL(string: baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/chat/completions") else {
            throw OCRError.missingConfiguration("OpenAI Base URL")
        }
        let body: [String: Any] = [
            "model": model.isEmpty ? "gpt-4o-mini" : model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": "You are a translation engine. Translate the user's text into \(language.name). Preserve paragraphs and line breaks. Output only the translation."],
                ["role": "user", "content": text],
            ],
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 60
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await http.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw OCRError.server("OpenAI HTTP \(response.statusCode): \(Self.errorMessage(data))")
        }
        return try Self.parse(data)
    }

    public static func parse(_ data: Data) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw OCRError.server("无法解析 OpenAI 响应")
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw OCRError.server("OpenAI 返回空结果") }
        return trimmed
    }

    private static func errorMessage(_ data: Data) -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = root["error"] as? [String: Any],
              let message = error["message"] as? String else { return "请求失败" }
        return message
    }
}

@MainActor
public enum TranslationProviderFactory {
    public static func make(settings: SettingsStore, http: HTTPClient = URLSessionHTTPClient()) -> TranslationProvider {
        switch settings.translationEngine {
        case .googleFree:
            return GoogleFreeTranslator(http: http)
        case .baidu:
            return BaiduTranslator(appID: settings.translateBaiduAppID, key: settings.translateBaiduKey, http: http)
        case .openAI:
            return OpenAITranslator(baseURL: settings.openAIBaseURL, apiKey: settings.openAIAPIKey, model: settings.openAIModel, http: http)
        }
    }
}

public enum TranslationService {
    public static let maxChunkLength = 3500

    public static func translate(_ text: String, to language: AppLanguage, provider: TranslationProvider, maxChunkLength: Int = TranslationService.maxChunkLength) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let paragraphs = trimmed.components(separatedBy: "\n\n")
        var translatedParagraphs: [String] = []
        for paragraph in paragraphs {
            let chunks = splitChunk(paragraph, limit: maxChunkLength)
            var translatedChunks: [String] = []
            for chunk in chunks {
                let result = try await provider.translate(chunk, to: language)
                translatedChunks.append(result.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            translatedParagraphs.append(translatedChunks.joined(separator: "\n"))
        }
        return translatedParagraphs.joined(separator: "\n\n")
    }

    public static func splitChunk(_ text: String, limit: Int) -> [String] {
        guard text.count > limit else { return [text] }
        var chunks: [String] = []
        var current = ""
        let lines = text.components(separatedBy: "\n")
        for line in lines {
            if line.count > limit {
                if !current.isEmpty { chunks.append(current); current = "" }
                var buffer = ""
                for character in line {
                    buffer.append(character)
                    if buffer.count >= limit {
                        chunks.append(buffer)
                        buffer = ""
                    }
                }
                if !buffer.isEmpty { current = buffer }
                continue
            }
            let candidate = current.isEmpty ? line : current + "\n" + line
            if candidate.count > limit {
                if !current.isEmpty { chunks.append(current) }
                current = line
            } else {
                current = candidate
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }
}
