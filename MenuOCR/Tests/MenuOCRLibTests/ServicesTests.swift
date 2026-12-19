import XCTest
import AppKit
import Carbon.HIToolbox
import CoreGraphics
@testable import MenuOCRLib

final class MockHTTPClient: HTTPClient {
    struct Response {
        var status: Int
        var data: Data
    }
    var responses: [Response] = []
    var requests: [URLRequest] = []

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !responses.isEmpty else {
            throw OCRError.network("MockHTTPClient: no queued response")
        }
        let next = responses.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: next.status, httpVersion: "HTTP/1.1", headerFields: nil)!
        return (next.data, response)
    }
}

final class ServicesTests: XCTestCase {
    func testGoogleOCRParseAndRequest() async throws {
        let fixture = """
        {"responses":[{"fullTextAnnotation":{"text":"Hello\\nWorld"}}]}
        """.data(using: .utf8)!
        let http = MockHTTPClient()
        http.responses = [.init(status: 200, data: fixture)]
        let provider = GoogleCloudOCRProvider(apiKey: "TESTKEY", http: http)
        let image = try XCTUnwrap(ImageLoader.makeTextImage(lines: [("x", 20)], width: 64, height: 64))
        let result = try await provider.recognize(image: image, language: .english)
        XCTAssertEqual(result.text, "Hello\nWorld")
        let request = try XCTUnwrap(http.requests.first)
        XCTAssertTrue(request.url?.absoluteString.contains("key=TESTKEY") == true)
        XCTAssertEqual(request.httpMethod, "POST")
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let requests = try XCTUnwrap(json["requests"] as? [[String: Any]])
        let imageContext = try XCTUnwrap(requests.first?["imageContext"] as? [String: Any])
        XCTAssertEqual(imageContext["languageHints"] as? [String], ["en-US"])
        let features = try XCTUnwrap(requests.first?["features"] as? [[String: Any]])
        XCTAssertEqual(features.first?["type"] as? String, "TEXT_DETECTION")
    }

    func testGoogleOCRTextAnnotationFallbackAndError() throws {
        let fallback = """
        {"responses":[{"textAnnotations":[{"description":"Fallback text"}]}]}
        """.data(using: .utf8)!
        XCTAssertEqual(try GoogleCloudOCRProvider.parseText(from: fallback), "Fallback text")
        let error = """
        {"responses":[{"error":{"message":"API key invalid"}}]}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try GoogleCloudOCRProvider.parseText(from: error)) { error in
            XCTAssertTrue((error as? LocalizedError)?.errorDescription?.contains("API key invalid") == true)
        }
    }

    func testGoogleOCRMissingKeyThrowsConfigurationError() async throws {
        let provider = GoogleCloudOCRProvider(apiKey: "  ", http: MockHTTPClient())
        let image = try XCTUnwrap(ImageLoader.makeTextImage(lines: [("x", 20)], width: 64, height: 64))
        do {
            _ = try await provider.recognize(image: image, language: .auto)
            XCTFail("Expected missing configuration error")
        } catch OCRError.missingConfiguration(let field) {
            XCTAssertTrue(field.contains("API Key"))
        }
    }

    func testBaiduOCROAuthAndRecognitionFlow() async throws {
        let tokenData = """
        {"access_token":"tok123","expires_in":2592000}
        """.data(using: .utf8)!
        let ocrData = """
        {"words_result":[{"words":"第一行"},{"words":"第二行"}],"words_result_num":2}
        """.data(using: .utf8)!
        let http = MockHTTPClient()
        http.responses = [.init(status: 200, data: tokenData), .init(status: 200, data: ocrData)]
        let provider = BaiduOCRProvider(apiKey: "AK", secretKey: "SK", http: http)
        let image = try XCTUnwrap(ImageLoader.makeTextImage(lines: [("x", 20)], width: 64, height: 64))
        let result = try await provider.recognize(image: image, language: .simplifiedChinese)
        XCTAssertEqual(result.text, "第一行\n第二行")
        XCTAssertEqual(http.requests.count, 2)
        XCTAssertTrue(http.requests[0].url?.absoluteString.contains("client_id=AK") == true)
        XCTAssertTrue(http.requests[1].url?.absoluteString.contains("access_token=tok123") == true)
        XCTAssertTrue(String(data: http.requests[1].httpBody ?? Data(), encoding: .utf8)?.contains("image=") == true)
    }

    func testBaiduOCRErrorParsing() {
        let data = """
        {"error_code":110,"error_msg":"Access token invalid"}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try BaiduOCRProvider.parseText(from: data)) { error in
            XCTAssertEqual((error as? LocalizedError)?.errorDescription, "服务返回错误：Access token invalid")
        }
    }

    func testTencentOCRSignatureAndRequestFlow() async throws {
        let fixture = """
        {"ret":0,"msg":"ok","data":{"item_list":[
          {"itemstring":"Hello","itemcoord":{"x":0,"y":0,"width":40,"height":20}},
          {"itemstring":"World","itemcoord":{"x":0,"y":30,"width":40,"height":20}}
        ]}}
        """.data(using: .utf8)!
        let http = MockHTTPClient()
        http.responses = [.init(status: 200, data: fixture)]
        let fixedDate = Date(timeIntervalSince1970: 1_490_000_000)
        let provider = TencentOCRProvider(
            appID: "10000",
            appKey: "testkey",
            http: http,
            optimize: false,
            now: { fixedDate },
            nonce: { "abc123" }
        )
        let image = try XCTUnwrap(ImageLoader.makeTextImage(lines: [("x", 20)], width: 64, height: 64))
        let result = try await provider.recognize(image: image, language: .auto)
        XCTAssertEqual(result.text, "Hello\nWorld")
        XCTAssertEqual(TencentOCRProvider.signature(
            params: ["app_id": "10000", "nonce_str": "abc123", "time_stamp": "1490000000"],
            appKey: "testkey"
        ), "C3ABC85C586406B02AD288606E3AFBE1")

        let request = try XCTUnwrap(http.requests.first)
        XCTAssertEqual(request.url?.absoluteString, "https://api.ai.qq.com/fcgi-bin/ocr/ocr_generalocr")
        XCTAssertEqual(request.httpMethod, "POST")
        let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains("app_id=10000"))
        XCTAssertTrue(body.contains("nonce_str=abc123"))
        XCTAssertTrue(body.contains("time_stamp=1490000000"))
        let components = try XCTUnwrap(URLComponents(string: "https://example.com/?\(body)"))
        let sent = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        let expectedSign = TencentOCRProvider.signature(
            params: [
                "app_id": "10000",
                "time_stamp": "1490000000",
                "nonce_str": "abc123",
                "image": try XCTUnwrap(sent["image"]),
            ],
            appKey: "testkey"
        )
        XCTAssertEqual(sent["sign"], expectedSign)
        XCTAssertTrue(body.contains("image="))
        XCTAssertFalse(body.contains("app_key="))
    }

    func testTencentOCRLayoutAndErrorParsing() throws {
        let fixture = """
        {"ret":0,"msg":"ok","data":{"item_list":[
          {"itemstring":"第一行","itemcoord":{"x":0,"y":0,"width":100,"height":20}},
          {"itemstring":"第二行","itemcoord":{"x":0,"y":30,"width":100,"height":20}}
        ]}}
        """.data(using: .utf8)!
        let lines = try TencentOCRProvider.parseItems(from: fixture, imageWidth: 200, imageHeight: 100)
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].text, "第一行")
        XCTAssertEqual(lines[1].y, 0.3, accuracy: 0.0001)
        XCTAssertEqual(lines[0].width, 0.5, accuracy: 0.0001)

        let error = """
        {"ret":10004,"msg":"invalid app_id"}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try TencentOCRProvider.parseItems(from: error, imageWidth: 10, imageHeight: 10)) { error in
            XCTAssertEqual((error as? LocalizedError)?.errorDescription, "服务返回错误：invalid app_id")
        }
    }

    func testTencentOCRMissingCredentialsThrowsConfigurationError() async throws {
        let provider = TencentOCRProvider(appID: "", appKey: "", http: MockHTTPClient())
        let image = try XCTUnwrap(ImageLoader.makeTextImage(lines: [("x", 20)], width: 64, height: 64))
        do {
            _ = try await provider.recognize(image: image, language: .auto)
            XCTFail("Expected missing configuration error")
        } catch OCRError.missingConfiguration(let field) {
            XCTAssertTrue(field.contains("AppID"))
        }
    }

    func testGoogleTranslateParseAndProvider() async throws {
        let fixture = """
        [[["今天的天气如何？","How is the weather today?",null,null,10],["","",null,null,10]],null,"en"]
        """.data(using: .utf8)!
        XCTAssertEqual(try GoogleFreeTranslator.parse(fixture), "今天的天气如何？")
        let http = MockHTTPClient()
        http.responses = [.init(status: 200, data: fixture)]
        let translator = GoogleFreeTranslator(http: http)
        let output = try await translator.translate("How is the weather today?", to: AppLanguage.language(for: "zh-CN"))
        XCTAssertEqual(output, "今天的天气如何？")
        let body = String(data: http.requests[0].httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains("q=How%20is%20the%20weather%20today%3F"))
        XCTAssertTrue(http.requests[0].url?.absoluteString.contains("tl=zh-CN") == true)
    }

    func testGoogleTranslateFallsBackWhenGtxIsRateLimited() async throws {
        let fixture = """
        [[["今天的天气如何？","How is the weather today?",null,null,10]],null,"en"]
        """.data(using: .utf8)!
        let http = MockHTTPClient()
        http.responses = [
            .init(status: 429, data: Data()),
            .init(status: 200, data: fixture),
        ]
        let output = try await GoogleFreeTranslator(http: http)
            .translate("How is the weather today?", to: AppLanguage.language(for: "zh-CN"))
        XCTAssertEqual(output, "今天的天气如何？")
        XCTAssertEqual(http.requests.count, 2)
        XCTAssertTrue(http.requests[0].url?.absoluteString.contains("translate.googleapis.com") == true)
        XCTAssertTrue(http.requests[1].url?.absoluteString.contains("clients5.google.com") == true)
    }

    func testBaiduTranslatorSignsRequestAndParsesResult() async throws {
        let fixture = """
        {"from":"en","to":"zh","trans_result":[{"src":"Hello","dst":"你好"}]}
        """.data(using: .utf8)!
        let http = MockHTTPClient()
        http.responses = [.init(status: 200, data: fixture)]
        let translator = BaiduTranslator(appID: "appid", key: "key", http: http, saltProvider: { "123456" })
        let output = try await translator.translate("Hello", to: AppLanguage.language(for: "zh-CN"))
        XCTAssertEqual(output, "你好")
        let body = String(data: http.requests[0].httpBody ?? Data(), encoding: .utf8) ?? ""
        let expectedSign = BaiduTranslator.md5Hex("appid" + "Hello" + "123456" + "key")
        XCTAssertTrue(body.contains("sign=\(expectedSign)"))
        XCTAssertTrue(body.contains("to=zh"))
        XCTAssertTrue(body.contains("appid=appid"))
    }

    func testBaiduTranslatorErrorParsing() {
        let data = """
        {"error_code":"54003","error_msg":"Invalid Access Limit"}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try BaiduTranslator.parse(data)) { error in
            XCTAssertEqual((error as? LocalizedError)?.errorDescription, "服务返回错误：Invalid Access Limit")
        }
    }

    func testOpenAITranslatorRequestAndParse() async throws {
        let fixture = """
        {"choices":[{"message":{"role":"assistant","content":" 你好，世界！ "}}]}
        """.data(using: .utf8)!
        let http = MockHTTPClient()
        http.responses = [.init(status: 200, data: fixture)]
        let translator = OpenAITranslator(baseURL: "https://api.example.com/v1/", apiKey: "sk-test", model: "gpt-test", http: http)
        let output = try await translator.translate("Hello, world!", to: AppLanguage.language(for: "zh-CN"))
        XCTAssertEqual(output, "你好，世界！")
        let request = try XCTUnwrap(http.requests.first)
        XCTAssertEqual(request.url?.absoluteString, "https://api.example.com/v1/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test")
        let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
        XCTAssertEqual(body?["model"] as? String, "gpt-test")
    }

    func testTranslationServiceChunksParagraphsAndJoins() async throws {
        final class RecordingTranslator: TranslationProvider {
            let providerName = "Recording"
            var inputs: [String] = []
            func translate(_ text: String, to language: AppLanguage) async throws -> String {
                inputs.append(text)
                return "[\(language.id)]" + text.uppercased()
            }
        }
        let translator = RecordingTranslator()
        let longLine = String(repeating: "a", count: 40)
        let text = "first\n" + longLine + "\n\nsecond"
        let limit = 30
        let output = try await TranslationService.translate(text, to: AppLanguage.language(for: "en"), provider: translator, maxChunkLength: limit)
        let firstChunks = TranslationService.splitChunk("first\n" + longLine, limit: limit)
        let expectedFirst = firstChunks.map { "[en]" + $0.uppercased() }.joined(separator: "\n")
        XCTAssertEqual(output, expectedFirst + "\n\n[en]SECOND")
        XCTAssertGreaterThan(translator.inputs.count, 2)
        XCTAssertTrue(translator.inputs.allSatisfy { $0.count <= limit })
    }

    @MainActor
    func testSettingsPersistenceRoundTrip() {
        let defaults = UserDefaults(suiteName: "MenuOCRTests-\(UUID().uuidString)")!
        let store = SettingsStore(defaults: defaults)
        store.ocrEngine = .baidu
        store.translationEngine = .openAI
        store.targetLanguage = AppLanguage.language(for: "ja")
        store.showImage = false
        store.autoHide = false
        store.alwaysOnTop = true
        store.continuous = true
        store.captureShortcut = KeyShortcut(keyCode: 2, modifiers: UInt32(cmdKey | optionKey))
        store.ocrGoogleAPIKey = "g-key"
        store.ocrTencentAppID = "tencent-id"
        store.ocrTencentAppKey = "tencent-key"
        store.openAIAPIKey = "sk-key"
        store.autoLaunch = true
        store.screenCapturingSound = false

        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.ocrEngine, .baidu)
        XCTAssertEqual(reloaded.translationEngine, .openAI)
        XCTAssertEqual(reloaded.targetLanguageID, "ja")
        XCTAssertFalse(reloaded.showImage)
        XCTAssertFalse(reloaded.autoHide)
        XCTAssertTrue(reloaded.alwaysOnTop)
        XCTAssertTrue(reloaded.continuous)
        XCTAssertEqual(reloaded.captureShortcut.displayString, "⌥⌘D")
        XCTAssertEqual(reloaded.ocrGoogleAPIKey, "g-key")
        XCTAssertEqual(reloaded.ocrTencentAppID, "tencent-id")
        XCTAssertEqual(reloaded.ocrTencentAppKey, "tencent-key")
        XCTAssertEqual(reloaded.openAIAPIKey, "sk-key")
        XCTAssertTrue(reloaded.autoLaunch)
        XCTAssertFalse(reloaded.screenCapturingSound)
        defaults.removePersistentDomain(forName: defaults.description)
    }

    @MainActor
    func testMonthlyRecognitionCounterRollsOver() {
        let defaults = UserDefaults(suiteName: "MenuOCRTests-\(UUID().uuidString)")!
        let store = SettingsStore(defaults: defaults)
        var components = DateComponents()
        components.year = 2026; components.month = 12; components.day = 15
        let dec15 = Calendar(identifier: .gregorian).date(from: components)!
        components.month = 1; components.year = 2027
        let jan15 = Calendar(identifier: .gregorian).date(from: components)!
        XCTAssertEqual(store.registerRecognition(now: dec15), 1)
        XCTAssertEqual(store.registerRecognition(now: dec15), 2)
        XCTAssertEqual(store.registerRecognition(now: jan15), 1)
        store.resetMonthlyCount()
        XCTAssertEqual(store.monthlyCount, 0)
    }

    func testKeyShortcutDefaultsAndDisplay() {
        XCTAssertEqual(KeyShortcut.captureDefault.displayString, "⇧⌘1")
        XCTAssertEqual(KeyShortcut.resultDefault.displayString, "⇧⌘R")
        XCTAssertEqual(KeyShortcut.fileDefault.displayString, "⇧⌘S")
        XCTAssertEqual(KeyShortcut.captureDefault.menuKeyEquivalent, "1")
        XCTAssertEqual(KeyShortcut.resultDefault.nsModifiers, [.command, .shift])
    }

    func testAppLanguagesHaveUniqueIDsAndExpectedCoverage() {
        let ids = AppLanguage.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "Language IDs must be unique")
        XCTAssertGreaterThanOrEqual(AppLanguage.all.count, 90)
        XCTAssertTrue(ids.contains("zh-CN"))
        XCTAssertTrue(ids.contains("en"))
        XCTAssertEqual(AppLanguage.all.count, Set(AppLanguage.all.map(\.name)).count + 1) // only Hebrew alias repeats the name
    }

    func testExtractAndFilterSupportedFileURLs() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("menuocr-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let png = temp.appendingPathComponent("a.png")
        let pdf = temp.appendingPathComponent("b.pdf")
        let txt = temp.appendingPathComponent("c.txt")
        FileManager.default.createFile(atPath: png.path, contents: Data())
        FileManager.default.createFile(atPath: pdf.path, contents: Data())
        FileManager.default.createFile(atPath: txt.path, contents: Data())

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("menuocr-test-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([png as NSURL, pdf as NSURL, txt as NSURL])
        let urls = StatusItemView.extractFileURLs(from: pasteboard)
        XCTAssertEqual(Set(urls.map(\.lastPathComponent)), Set(["a.png", "b.pdf"]))
    }

    func testImageLoaderRoundTripAndPDFRendering() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("menuocr-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let cg = try XCTUnwrap(ImageLoader.makeTextImage(lines: [("Hello", 40)], width: 300, height: 120))
        let png = try XCTUnwrap(ImageLoader.pngData(from: cg))
        let pngURL = temp.appendingPathComponent("test.png")
        try png.write(to: pngURL)
        let loaded = try ImageLoader.loadImages(from: pngURL)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].width, 300)

        let pdfURL = temp.appendingPathComponent("test.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 400, height: 300)
        let consumer = try XCTUnwrap(CGDataConsumer(url: pdfURL as CFURL))
        let pdf = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &mediaBox, nil))
        pdf.beginPDFPage(nil)
        pdf.setFillColor(CGColor(gray: 0, alpha: 1))
        pdf.fill(CGRect(x: 50, y: 100, width: 200, height: 50))
        pdf.endPDFPage()
        pdf.closePDF()
        let pages = try ImageLoader.loadImages(from: pdfURL)
        XCTAssertEqual(pages.count, 1)
        XCTAssertGreaterThan(pages[0].width, 0)

        let txtURL = temp.appendingPathComponent("unsupported.txt")
        try "hi".write(to: txtURL, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try ImageLoader.loadImages(from: txtURL))
    }

    func testCaptureGeometryConversion() {
        let rect = CGRect(x: 100, y: 200, width: 300, height: 120)
        let converted = CaptureGeometry.topLeftRect(fromAppKit: rect, primaryScreenHeight: 1000)
        XCTAssertEqual(converted, CGRect(x: 100, y: 680, width: 300, height: 120))
    }

    @MainActor
    func testCaptureOverlaySelectionGeometryAndCallbacks() {
        let coordinator = CaptureOverlayCoordinator(permissionProvider: { true })
        var received: CGRect?
        coordinator.beginSelection { result in
            if case .success(let rect) = result { received = rect }
        }
        coordinator.completeSelection(appKitGlobalRect: CGRect(x: 10, y: 20, width: 30, height: 40))
        XCTAssertEqual(received, CGRect(x: 10, y: 20, width: 30, height: 40))
    }
}
