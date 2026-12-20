import XCTest
import AppKit
import Carbon.HIToolbox
import SwiftUI
@testable import MenuOCRLib

final class MockOCRProvider: OCRProvider {
    let providerName = "MockOCR"
    var results: [Result<OCRResult, Error>]
    var calls: [(width: Int, language: RecognitionLanguage)] = []

    init(results: [Result<OCRResult, Error>]) {
        self.results = results
    }

    convenience init(texts: [String]) {
        self.init(results: texts.map { .success(OCRResult(text: $0, providerName: "MockOCR")) })
    }

    func recognize(image: CGImage, language: RecognitionLanguage) async throws -> OCRResult {
        calls.append((image.width, language))
        guard !results.isEmpty else { throw OCRError.noTextFound }
        return try results.removeFirst().get()
    }
}

final class MockTranslator: TranslationProvider {
    let providerName = "MockTranslator"
    var output: String
    private let lock = NSLock()
    private var _targets: [String] = []

    var targets: [String] {
        lock.lock(); defer { lock.unlock() }
        return _targets
    }

    init(output: String) {
        self.output = output
    }

    func translate(_ text: String, to language: AppLanguage) async throws -> String {
        lock.lock()
        _targets.append(language.id)
        lock.unlock()
        return output
    }
}

final class FakeScreenshotCapturer: ScreenshotCapturing {
    private let lock = NSLock()
    private var _rects: [CGRect] = []
    var image: CGImage
    var error: Error?

    init(image: CGImage) {
        self.image = image
    }

    var rects: [CGRect] {
        lock.lock(); defer { lock.unlock() }
        return _rects
    }

    func capture(rectInTopLeftScreenCoordinates rect: CGRect) async throws -> CGImage {
        lock.lock()
        _rects.append(rect)
        lock.unlock()
        if let error = error { throw error }
        return image
    }
}

@MainActor
final class AppControllerTests: XCTestCase {
    var defaults: UserDefaults!
    var settings: SettingsStore!
    var controller: AppController!
    var alerts: [(String, String)] = []
    let image: CGImage = ImageLoader.makeTextImage(lines: [("x", 20)], width: 200, height: 100)!

    override func setUp() async throws {
        _ = NSApplication.shared
        let suite = "MenuOCRTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        settings = SettingsStore(defaults: defaults)
        settings.autoHide = false
        settings.alwaysOnTop = false
        alerts = []
        controller = AppController(settings: settings)
        controller.suppressAlerts = true
        controller.alertHandler = { [weak self] title, message in
            self?.alerts.append((title, message))
        }
        controller.start(installStatusItem: false, installHotKeys: false)
    }

    override func tearDown() async throws {
        controller.hidePanel()
        if let suite = defaults.volatileDomainNames.first(where: { $0.hasPrefix("MenuOCRTests-") }) {
            defaults.removePersistentDomain(forName: suite)
        }
        controller = nil
        settings = nil
        defaults = nil
    }

    private func waitUntil(timeout: TimeInterval = 2.0, _ condition: @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("Timed out waiting for condition")
    }

    func testPerformOCRCopiesTextShowsPanelAndCountsUsage() async {
        controller.ocrProviderOverride = MockOCRProvider(texts: ["识别结果第一行\n\n第二行"])
        let before = settings.monthlyCount
        await controller.performOCR(image: image, append: false)
        XCTAssertEqual(controller.originalText, "识别结果第一行\n\n第二行")
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "识别结果第一行\n\n第二行")
        XCTAssertTrue(controller.isPanelVisible)
        XCTAssertNotNil(controller.image)
        XCTAssertEqual(controller.statusMessage, "已复制")
        XCTAssertEqual(settings.monthlyCount, before + 1)
        XCTAssertFalse(controller.isProcessing)
    }

    func testContinuousRecognitionAppendsNewResults() async {
        controller.toggleContinuous()
        XCTAssertTrue(controller.isContinuous)
        XCTAssertTrue(settings.continuous)
        controller.ocrProviderOverride = MockOCRProvider(texts: ["第一段", "第二段"])
        await controller.performOCR(image: image, append: false)
        await controller.performOCR(image: image, append: controller.isContinuous && !controller.originalText.isEmpty)
        XCTAssertEqual(controller.originalText, "第一段\n\n第二段")
        XCTAssertEqual(controller.isContinuous, true)
    }

    func testProcessImageUsesContinuousFlag() async {
        controller.toggleContinuous()
        controller.originalText = "已有文本"
        controller.ocrProviderOverride = MockOCRProvider(texts: ["追加文本"])
        controller.processImage(image)
        await waitUntil { self.controller.originalText == "已有文本\n\n追加文本" }
    }

    func testNonContinuousRecognitionReplacesPreviousText() async {
        controller.ocrProviderOverride = MockOCRProvider(texts: ["旧文本", "新文本"])
        await controller.performOCR(image: image, append: false)
        await controller.performOCR(image: image, append: controller.isContinuous && !controller.originalText.isEmpty)
        XCTAssertEqual(controller.originalText, "新文本")
    }

    func testTranslationToggleAndLanguageChange() async {
        let translator = MockTranslator(output: "译文")
        controller.translationProviderOverride = translator
        controller.ocrProviderOverride = MockOCRProvider(texts: ["Hello world"])
        await controller.performOCR(image: image, append: false)
        controller.toggleTranslation()
        XCTAssertTrue(controller.showTranslation)
        await waitUntil { self.controller.translatedText == "译文" && !self.controller.isTranslating }
        XCTAssertEqual(translator.targets, ["zh-CN"])

        controller.setTargetLanguage(AppLanguage.language(for: "en"))
        await waitUntil { translator.targets == ["zh-CN", "en"] }
        XCTAssertEqual(settings.targetLanguageID, "en")

        controller.toggleTranslation()
        XCTAssertFalse(controller.showTranslation)
    }

    func testTranslationFailureReportsErrorAndResetsFlag() async {
        final class FailingTranslator: TranslationProvider {
            let providerName = "Fail"
            func translate(_ text: String, to language: AppLanguage) async throws -> String {
                throw OCRError.server("translation boom")
            }
        }
        controller.translationProviderOverride = FailingTranslator()
        controller.originalText = "hello"
        controller.translateCurrentText()
        await waitUntil { !self.controller.isTranslating }
        XCTAssertTrue(controller.errorMessage?.contains("translation boom") == true)
        XCTAssertEqual(alerts.last?.1.contains("translation boom"), true)
    }

    func testErrorFromOCRIsReportedAndKeepsOldText() async {
        controller.originalText = "保留"
        controller.ocrProviderOverride = MockOCRProvider(results: [.failure(OCRError.noTextFound)])
        await controller.performOCR(image: image, append: false)
        XCTAssertEqual(controller.originalText, "保留")
        XCTAssertTrue(controller.errorMessage?.contains("未在图片中识别到文字") == true)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertFalse(controller.isProcessing)
    }

    func testShowImageToggleResizesPanel() {
        controller.showPanel()
        XCTAssertEqual(controller.resultPanelController.panel.frame.size, CGSize(width: 508, height: 537))
        controller.toggleShowImage()
        XCTAssertFalse(settings.showImage)
        XCTAssertEqual(controller.resultPanelController.panel.frame.size, CGSize(width: 380, height: 360))
        controller.showTranslation = true
        controller.resultPanelController.updatePanelSize()
        XCTAssertEqual(controller.resultPanelController.panel.frame.size, CGSize(width: 380, height: 420))
    }

    func testAutoHideHidesPanelAfterDelay() async throws {
        settings.autoHide = true
        controller.autoHideDelay = 0.15
        controller.showPanel()
        XCTAssertTrue(controller.isPanelVisible)
        try await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertFalse(controller.isPanelVisible)
    }

    func testAutoHidePausesWhileHovering() async throws {
        settings.autoHide = true
        controller.autoHideDelay = 0.15
        controller.showPanel()
        controller.setHovering(true)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(controller.isPanelVisible)
        controller.setHovering(false)
        try await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertFalse(controller.isPanelVisible)
    }

    func testAlwaysOnTopDisablesAutoHideAndSetsPanelLevel() async throws {
        settings.autoHide = true
        controller.autoHideDelay = 0.15
        controller.showPanel()
        controller.toggleAlwaysOnTopAction()
        XCTAssertTrue(settings.alwaysOnTop)
        XCTAssertEqual(controller.resultPanelController.panel.level, .floating)
        try await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertTrue(controller.isPanelVisible)
        controller.toggleAlwaysOnTopAction()
        XCTAssertEqual(controller.resultPanelController.panel.level, .normal)
    }

    func testHandleFilesLoadsImageAndRecognizes() async throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("menuocr-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let url = temp.appendingPathComponent("sample.png")
        let png = try XCTUnwrap(ImageLoader.pngData(from: image))
        try png.write(to: url)
        let mock = MockOCRProvider(texts: ["来自文件"])
        controller.ocrProviderOverride = mock
        controller.handleFiles([url])
        await waitUntil { self.controller.originalText == "来自文件" }
        XCTAssertEqual(mock.calls.count, 1)
        XCTAssertEqual(mock.calls.first?.width, 200)
    }

    func testHandleFilesRejectsUnsupportedFile() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("note.txt")
        controller.handleFiles([url])
        XCTAssertEqual(alerts.count, 1)
        XCTAssertTrue(alerts[0].1.contains("无法读取该图片或 PDF"))
    }

    func testCaptureSelectionUsesInjectedCapturerAndConvertsRect() async {
        let fake = FakeScreenshotCapturer(image: image)
        controller.screenCapture = fake
        controller.capturePermissionProvider = { true }
        controller.ocrProviderOverride = MockOCRProvider(texts: ["截图文字"])
        controller.autoHideDelay = 10
        settings.screenCapturingSound = true
        var sounds = 0
        controller.captureSoundPlayer = { sounds += 1 }
        controller.beginCapture()
        let selection = CGRect(x: 100, y: 200, width: 300, height: 120)
        controller.captureCoordinator.completeSelection(appKitGlobalRect: selection)
        await waitUntil { self.controller.originalText == "截图文字" }
        XCTAssertEqual(fake.rects.count, 1)
        XCTAssertEqual(sounds, 1)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        XCTAssertEqual(fake.rects[0], CGRect(x: 100, y: primaryHeight - 320, width: 300, height: 120))
    }

    func testCaptureWithoutPermissionRequestsSystemPromptThenShowsGuidance() {
        var requests = 0
        controller.capturePermissionProvider = { false }
        controller.capturePermissionRequester = {
            requests += 1
            return false
        }
        // First attempt lets the system prompt register iText without stacking
        // a second alert on top of the macOS authorization dialog.
        controller.beginCapture()
        XCTAssertEqual(requests, 1)
        XCTAssertTrue(alerts.isEmpty)
        XCTAssertTrue(settings.hasPromptedScreenRecording)

        // Later attempts explain how to enable iText, including manual add.
        controller.beginCapture()
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertTrue(alerts[0].1.contains("屏幕录制"))
        XCTAssertTrue(alerts[0].1.contains("屏幕与系统音频录制"))
        XCTAssertTrue(alerts[0].1.contains("“+”"))
        XCTAssertEqual(controller.errorMessage?.contains("屏幕录制"), true)
    }

    func testCaptureFailureIsReported() async {
        let fake = FakeScreenshotCapturer(image: image)
        fake.error = OCRError.screenRecordingPermission
        controller.screenCapture = fake
        controller.capturePermissionProvider = { true }
        controller.beginCapture()
        controller.captureCoordinator.completeSelection(appKitGlobalRect: CGRect(x: 0, y: 0, width: 50, height: 50))
        await waitUntil { self.alerts.contains(where: { $0.1.contains("屏幕录制") }) }
    }

    func testMenuStructureReflectsSettings() {
        controller.showTranslation = true
        let menu = controller.buildMenu()
        XCTAssertFalse(menu.items.contains(where: { $0.title == "更多" }))
        XCTAssertEqual(menu.items.map(\.title), [
            "截图识字", "选择图片文件…", "", "偏好设置…", "使用教程…", "", "退出 iText",
        ])
        XCTAssertEqual(menu.items[0].keyEquivalent, "c")
        XCTAssertEqual(menu.items[0].keyEquivalentModifierMask, [])
        XCTAssertEqual(menu.items[1].keyEquivalent, "s")
        XCTAssertTrue(menu.items[2].isSeparatorItem)
        XCTAssertEqual(menu.items[3].keyEquivalent, ",")
        XCTAssertEqual(menu.items[3].keyEquivalentModifierMask, .command)
        XCTAssertEqual(menu.items[6].keyEquivalent, "q")
        XCTAssertEqual(menu.items[6].keyEquivalentModifierMask, .command)
        XCTAssertFalse(menu.items.contains(where: { $0.title == "识别结果" }))
        XCTAssertFalse(menu.items.contains(where: { $0.title == "连续识别" }))
        XCTAssertFalse(menu.items.contains(where: { $0.title == "自动翻译" }))
        XCTAssertFalse(menu.items.contains(where: { $0.title == "反馈…" }))
        XCTAssertFalse(menu.items.contains(where: { $0.title == "关于" }))
        XCTAssertFalse(menu.items.contains(where: { $0.title == "识别引擎" }))
        XCTAssertFalse(menu.items.contains(where: { $0.title == "翻译引擎" }))

        controller.originalText = "结果"
        let menuWithResult = controller.buildMenu()
        XCTAssertEqual(menuWithResult.items[3].title, "识别结果")
        XCTAssertEqual(menuWithResult.items[3].keyEquivalent, "r")
        XCTAssertEqual(menuWithResult.items[3].keyEquivalentModifierMask, [])
        XCTAssertFalse(menuWithResult.items[3].isHidden)
        XCTAssertTrue(menuWithResult.items[4].isSeparatorItem)
        XCTAssertEqual(menuWithResult.items[5].title, "偏好设置…")
        XCTAssertTrue(menuWithResult.items.contains(where: { $0.title == "偏好设置…" && !$0.isHidden }))
        XCTAssertTrue(menuWithResult.items.contains(where: { $0.title == "使用教程…" && !$0.isHidden }))
        XCTAssertTrue(menuWithResult.items.contains(where: { $0.title == "退出 iText" && !$0.isHidden }))
        XCTAssertEqual(menuWithResult.items.last?.isSeparatorItem, false)
    }

    func testContextMenuMirrorsITextServices() {
        let menu = controller.buildContextMenu()
        XCTAssertEqual(menu.items[0].title, "OCR 服务")
        XCTAssertFalse(menu.items[0].isEnabled)
        XCTAssertEqual(menu.items[1].title, "Google OCR")
        XCTAssertEqual(menu.items[1].keyEquivalent, "g")
        XCTAssertEqual(menu.items[2].title, "识别语言")
        XCTAssertEqual(menu.items[2].submenu?.items.count, RecognitionLanguage.allCases.count)
        XCTAssertEqual(menu.items[2].submenu?.items.first(where: { $0.state == .on })?.title, "自动识别")
        XCTAssertEqual(menu.items[3].title, "腾讯 OCR")
        XCTAssertTrue(menu.items[3].isHidden, "Tencent stays hidden until credentials are configured")
        settings.ocrTencentAppID = "id"
        settings.ocrTencentAppKey = "key"
        XCTAssertFalse(controller.buildContextMenu().items[3].isHidden)
        XCTAssertEqual(menu.items[4].title, "百度 OCR")
        XCTAssertEqual(menu.items[4].keyEquivalent, "b")
        XCTAssertTrue(menu.items[5].isSeparatorItem)
        XCTAssertEqual(menu.items[6].title, "系统 Vision（离线）")
        XCTAssertEqual(menu.items[6].state, .on)
        XCTAssertTrue(menu.items[7].isSeparatorItem)
        XCTAssertEqual(menu.items[8].title, "翻译服务")
        XCTAssertFalse(menu.items[8].isEnabled)
        XCTAssertEqual(Array(menu.items[9...]).map(\.title), TranslationEngine.allCases.map(\.displayName))
        XCTAssertFalse(menu.items.contains(where: { $0.title == "隐藏翻译" }))
    }

    func testMenuActionsMutateSettings() {
        controller.toggleTranslationAction()
        XCTAssertTrue(controller.showTranslation)
        controller.toggleTranslationAction()
        XCTAssertFalse(controller.showTranslation)

        controller.toggleContinuousAction()
        XCTAssertTrue(settings.continuous)
        controller.toggleContinuousAction()
        XCTAssertFalse(settings.continuous)

        let item = NSMenuItem()
        item.representedObject = OCREngine.googleCloud.rawValue
        controller.selectEngineAction(item)
        XCTAssertEqual(settings.ocrEngine, .googleCloud)

        let translateItem = NSMenuItem()
        translateItem.representedObject = TranslationEngine.openAI.rawValue
        controller.selectTranslationEngineAction(translateItem)
        XCTAssertEqual(settings.translationEngine, .openAI)

        let languageItem = NSMenuItem()
        languageItem.representedObject = "ja"
        controller.selectTargetLanguageAction(languageItem)
        XCTAssertEqual(settings.targetLanguageID, "ja")
    }

    func testCopyAndClearResult() {
        controller.originalText = "复制我"
        controller.copyAllText()
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "复制我")
        XCTAssertEqual(controller.statusMessage, "已复制")
        controller.showTranslation = true
        controller.clearResult()
        XCTAssertEqual(controller.originalText, "")
        XCTAssertEqual(controller.translatedText, "")
        XCTAssertNil(controller.image)
        XCTAssertFalse(controller.showTranslation)
    }

    func testPreferencesTabsMatchITextOrder() {
        XCTAssertEqual(PreferencesTab.allCases.map(\.title), ["快捷键", "账户", "通用"])
    }

    func testPreferencesWindowConstructs() {
        controller.showPreferences()
        XCTAssertNotNil(controller.preferencesWindowControllerForTesting?.window)
        XCTAssertEqual(controller.preferencesWindowControllerForTesting?.window?.title, "iText 偏好设置")
        if let window = controller.preferencesWindowControllerForTesting?.window,
           let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first {
            let intersection = window.frame.intersection(screen.visibleFrame)
            XCTAssertGreaterThan(intersection.width, 120)
            XCTAssertGreaterThan(intersection.height, 120)
        }
        controller.preferencesWindowControllerForTesting?.close()
    }

    func testPreferencesViewRendersToBitmap() {
        let view = PreferencesView(settings: settings)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: 620, height: 600)
        hosting.layoutSubtreeIfNeeded()
        let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)
        XCTAssertNotNil(rep)
        if let rep = rep {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            let data = rep.representation(using: .png, properties: [:])
            XCTAssertNotNil(data)
            XCTAssertGreaterThan(data?.count ?? 0, 10_000)
        }
    }

    func testRenderSnapshotsWhenRequested() throws {
        guard let dir = ProcessInfo.processInfo.environment["MENUOCR_SNAPSHOT_DIR"], !dir.isEmpty else {
            throw XCTSkip("Set MENUOCR_SNAPSHOT_DIR to render UI snapshots")
        }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        controller.originalText = "自强不息，厚德载物。\n\nHello World 2026"
        controller.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        controller.statusMessage = "已复制"

        func render<V: View>(_ view: V, size: CGSize, name: String) throws {
            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = hosting
            window.setFrameOrigin(NSPoint(x: 100, y: 100))
            window.orderFrontRegardless()
            hosting.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]) {
                    try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
                }
            }
            window.orderOut(nil)
        }

        controller.showTranslation = false
        settings.showImage = true
        try render(ResultPanelView(controller: controller), size: CGSize(width: 508, height: 537), name: "result_single.png")

        controller.showTranslation = true
        controller.translatedText = "Self-discipline is not a given;\n\nGreat virtue carries all things."
        try render(ResultPanelView(controller: controller), size: CGSize(width: 508, height: 537), name: "result_translated.png")

        controller.showTranslation = false
        settings.showImage = false
        try render(ResultPanelView(controller: controller), size: CGSize(width: 380, height: 360), name: "result_text_only.png")

        try render(PreferencesView(settings: settings, initialTab: .shortcut), size: CGSize(width: 620, height: 600), name: "preferences.png")
        try render(PreferencesView(settings: settings, initialTab: .shortcut), size: CGSize(width: 620, height: 600), name: "preferences_shortcut.png")
        try render(PreferencesView(settings: settings, initialTab: .account), size: CGSize(width: 620, height: 600), name: "preferences_account.png")
        try render(PreferencesView(settings: settings, initialTab: .general), size: CGSize(width: 620, height: 600), name: "preferences_general.png")
    }

    func testPanelFallsBackToTopRightWhenAnchorIsUnavailable() {
        controller.showPanel()
        let frame = controller.resultPanelController.panel.frame
        let visible = (NSScreen.main ?? NSScreen.screens.first!).visibleFrame
        XCTAssertEqual(frame.maxX, visible.maxX - 12, accuracy: 1.5)
        XCTAssertEqual(frame.maxY, visible.maxY - 12, accuracy: 1.5)
    }
}
