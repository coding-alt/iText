import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@MainActor
public final class AppController: NSObject, ObservableObject {
    public let settings: SettingsStore
    public let imageLoader: (URL) throws -> [CGImage]
    public let imageLoaderError: (Error) -> String
    public var screenCapture: ScreenshotCapturing
    public var capturePermissionProvider: () -> Bool
    public var capturePermissionRequester: () -> Bool
    public var alertHandler: ((String, String) -> Void)?
    public var suppressAlerts = false
    public var captureSoundPlayer: () -> Void = {
        NSSound(contentsOfFile: "/System/Library/Sounds/Grab.aiff", byReference: true)?.play()
    }
    public var autoHideDelay: TimeInterval = 3.0
    public var ocrProviderOverride: OCRProvider?
    public var translationProviderOverride: TranslationProvider?

    @Published public var originalText: String = ""
    @Published public var translatedText: String = ""
    @Published public var image: NSImage?
    @Published public var showTranslation: Bool = false
    @Published public var isTranslating: Bool = false
    @Published public var isProcessing: Bool = false { didSet { statusView?.isProcessing = isProcessing } }
    @Published public var isContinuous: Bool
    @Published public var statusMessage: String?
    @Published public var errorMessage: String?

    private var statusItem: NSStatusItem?
    public private(set) var statusView: StatusItemView?
    private let overlayCoordinator = CaptureOverlayCoordinator()
    private var ocrTask: Task<Void, Never>?
    private var translationTask: Task<Void, Never>?
    private var autoHideWorkItem: DispatchWorkItem?
    private var statusMessageWorkItem: DispatchWorkItem?
    private var isHoveringPanel = false
    private var started = false
    private var settingsObserver: NSObjectProtocol?
    private var preferencesWindowController: PreferencesWindowController?
    private var resultPanelControllerStorage: ResultPanelController?

    public var resultPanelController: ResultPanelController {
        if let existing = resultPanelControllerStorage { return existing }
        let controller = ResultPanelController(controller: self)
        resultPanelControllerStorage = controller
        return controller
    }

    public var captureCoordinator: CaptureOverlayCoordinator { overlayCoordinator }
    public var isPanelVisible: Bool { resultPanelController.panel.isVisible }
    public var preferencesWindowControllerForTesting: PreferencesWindowController? { preferencesWindowController }

    public init(
        settings: SettingsStore = .shared,
        imageLoader: @escaping (URL) throws -> [CGImage] = ImageLoader.loadImages,
        screenCapture: ScreenshotCapturing = SystemScreenCapture(),
        capturePermissionProvider: @escaping () -> Bool = { SystemScreenCapture.hasPermission() },
        capturePermissionRequester: @escaping () -> Bool = { SystemScreenCapture.requestPermission() }
    ) {
        self.settings = settings
        self.imageLoader = imageLoader
        self.screenCapture = screenCapture
        self.capturePermissionProvider = capturePermissionProvider
        self.capturePermissionRequester = capturePermissionRequester
        self.imageLoaderError = { error in (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
        self.isContinuous = settings.continuous
        super.init()
    }

    public func start(installStatusItem: Bool = true, installHotKeys: Bool = true) {
        guard !started else { return }
        started = true
        if installStatusItem {
            let item = NSStatusBar.system.statusItem(withLength: 34)
            let view = StatusItemView(frame: NSRect(x: 0, y: 0, width: 34, height: 24))
            view.onClick = { [weak self] event in
                self?.showStatusMenu(with: event)
            }
            view.onDrop = { [weak self] urls in
                self?.handleFiles(urls)
            }
            item.view = view
            statusItem = item
            statusView = view
            view.isProcessing = isProcessing
        }
        resultPanelController.applyLevel()
        resultPanelController.updatePanelSize()
        if installHotKeys {
            registerHotKeys()
        }
        settingsObserver = NotificationCenter.default.addObserver(
            forName: SettingsStore.didChange,
            object: settings,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.settingsDidChange()
            }
        }
    }

    deinit {
        if let observer = settingsObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func settingsDidChange() {
        if isContinuous != settings.continuous {
            isContinuous = settings.continuous
        }
        guard started else { return }
        resultPanelController.applyLevel()
        resultPanelController.updatePanelSize()
        if !settings.alwaysOnTop {
            scheduleAutoHide()
        } else {
            cancelAutoHide()
        }
        registerHotKeys()
    }

    // MARK: - Menu bar

    private func showStatusMenu(with event: NSEvent) {
        guard let view = statusView else { return }
        let isContextClick = event.type == .rightMouseDown || event.modifierFlags.contains(.control)
        let menu = isContextClick ? buildContextMenu() : buildMenu()
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    public func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        // The app uses plain C / S / R as its status-menu shortcuts.
        let capture = NSMenuItem(title: "截图识字", action: #selector(captureScreenAction), keyEquivalent: "c")
        capture.keyEquivalentModifierMask = []
        capture.target = self
        capture.image = menuIcon("viewfinder")
        menu.addItem(capture)

        let selectFile = NSMenuItem(title: "选择图片文件…", action: #selector(selectImageFileAction), keyEquivalent: "s")
        selectFile.keyEquivalentModifierMask = []
        selectFile.target = self
        selectFile.image = menuIcon("photo.on.rectangle")
        menu.addItem(selectFile)

        // iText only exposes the result item once there is a result to show.
        if !originalText.isEmpty {
            menu.addItem(.separator())

            let result = NSMenuItem(title: "识别结果", action: #selector(showResultAction), keyEquivalent: "r")
            result.keyEquivalentModifierMask = []
            result.target = self
            result.image = menuIcon("doc.text.viewfinder")
            menu.addItem(result)
        }

        menu.addItem(.separator())

        let preferences = NSMenuItem(title: "偏好设置…", action: #selector(openPreferencesAction), keyEquivalent: ",")
        preferences.keyEquivalentModifierMask = .command
        preferences.target = self
        preferences.image = menuIcon("gearshape")
        menu.addItem(preferences)

        let tutorial = NSMenuItem(title: "使用教程…", action: #selector(openTutorialAction), keyEquivalent: "")
        tutorial.target = self
        tutorial.image = menuIcon("book")
        menu.addItem(tutorial)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 iText", action: #selector(quitAction), keyEquivalent: "q")
        quit.keyEquivalentModifierMask = .command
        quit.target = self
        quit.image = menuIcon("power")
        menu.addItem(quit)
        return menu
    }

    /// Right-click menu. iText uses disabled section headers and flat items:
    /// `OCR Service` → Google / Language / Tencent / Baidu, then
    /// `Translation Service` → Google / Baidu.
    public func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let ocrHeader = NSMenuItem(title: "OCR 服务", action: nil, keyEquivalent: "")
        ocrHeader.isEnabled = false
        menu.addItem(ocrHeader)

        menu.addItem(engineItem(.googleCloud, key: "g"))
        let languageMenu = NSMenu()
        languageMenu.autoenablesItems = false
        for language in RecognitionLanguage.allCases {
            let item = NSMenuItem(title: language.displayName, action: #selector(selectRecognitionLanguageAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = language.rawValue
            item.state = settings.recognitionLanguage == language ? .on : .off
            languageMenu.addItem(item)
        }
        let languageItem = NSMenuItem(title: "识别语言", action: nil, keyEquivalent: "")
        languageItem.submenu = languageMenu
        menu.addItem(languageItem)

        let tencent = engineItem(.tencent, key: "t")
        tencent.isHidden = settings.ocrTencentAppID.isEmpty || settings.ocrTencentAppKey.isEmpty
        menu.addItem(tencent)
        menu.addItem(engineItem(.baidu, key: "b"))
        menu.addItem(.separator())
        menu.addItem(engineItem(.vision, key: ""))

        menu.addItem(.separator())

        let translationHeader = NSMenuItem(title: "翻译服务", action: nil, keyEquivalent: "")
        translationHeader.isEnabled = false
        menu.addItem(translationHeader)
        for engine in TranslationEngine.allCases {
            let item = NSMenuItem(title: engine.displayName, action: #selector(selectTranslationEngineAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = engine.rawValue
            item.state = settings.translationEngine == engine ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    private func engineItem(_ engine: OCREngine, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: engine.displayName, action: #selector(selectEngineAction(_:)), keyEquivalent: key)
        item.keyEquivalentModifierMask = []
        item.target = self
        item.representedObject = engine.rawValue
        item.state = settings.ocrEngine == engine ? .on : .off
        return item
    }

    private func menuIcon(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        image?.isTemplate = true
        return image
    }

    // MARK: - Menu actions

    @objc public func captureScreenAction() {
        beginCapture()
    }

    @objc public func selectImageFileAction() {
        selectImageFile()
    }

    @objc public func showResultAction() {
        showResult()
    }

    @objc public func toggleContinuousAction() {
        toggleContinuous()
    }

    @objc public func toggleTranslationAction() {
        toggleTranslation()
    }

    @objc public func selectEngineAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let engine = OCREngine(rawValue: raw) else { return }
        settings.ocrEngine = engine
    }

    @objc public func selectRecognitionLanguageAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let language = RecognitionLanguage(rawValue: raw) else { return }
        settings.recognitionLanguage = language
    }

    @objc public func selectTranslationEngineAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let engine = TranslationEngine(rawValue: raw) else { return }
        settings.translationEngine = engine
        if showTranslation, !originalText.isEmpty {
            translatedText = ""
            translateCurrentText()
        }
    }

    @objc public func selectTargetLanguageAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        setTargetLanguage(AppLanguage.language(for: id))
    }

    @objc public func toggleShowImageAction() {
        toggleShowImage()
    }

    @objc public func toggleAutoHideAction() {
        settings.autoHide.toggle()
        scheduleAutoHide()
    }

    @objc public func toggleAlwaysOnTopAction() {
        settings.alwaysOnTop.toggle()
        resultPanelController.applyLevel()
        scheduleAutoHide()
    }

    @objc public func toggleOptimizationAction() {
        settings.optimizationEnabled.toggle()
    }

    @objc public func openPreferencesAction() {
        showPreferences()
    }

    @objc public func openTutorialAction() {
        openURL("https://toolinbox.net/iText/")
    }

    private func openURL(_ value: String) {
        guard let url = URL(string: value) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc public func quitAction() {
        NSApp.terminate(nil)
    }

    // MARK: - Hotkeys

    private func registerHotKeys() {
        let manager = HotKeyManager.shared
        manager.register(id: 1, shortcut: settings.captureShortcut) { [weak self] in
            Task { @MainActor in self?.beginCapture() }
        }
        manager.register(id: 2, shortcut: settings.resultShortcut) { [weak self] in
            Task { @MainActor in self?.showResult() }
        }
        manager.register(id: 3, shortcut: settings.fileShortcut) { [weak self] in
            Task { @MainActor in self?.selectImageFile() }
        }
    }

    // MARK: - Capture & files

    public func beginCapture() {
        if !capturePermissionProvider() {
            if !settings.hasPromptedScreenRecording {
                // First request: let the system authorization dialog appear and
                // register iText in Screen Recording settings without stacking
                // our own alert on top of it.
                settings.hasPromptedScreenRecording = true
                _ = capturePermissionRequester()
                if !capturePermissionProvider() {
                    return
                }
            } else {
                handleError(OCRError.screenRecordingPermission)
                return
            }
        }
        overlayCoordinator.beginSelection { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let appKitRect):
                self.handleCapturedRect(appKitRect)
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    self.handleError(error)
                }
            }
        }
    }

    public func handleCapturedRect(_ appKitRect: CGRect) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 0
        let topLeft = CaptureGeometry.topLeftRect(fromAppKit: appKitRect, primaryScreenHeight: primaryHeight)
        let capturer = screenCapture
        Task { [weak self] in
            // Let the selection overlay disappear before taking the screenshot.
            try? await Task.sleep(nanoseconds: 80_000_000)
            do {
                let cg = try await capturer.capture(rectInTopLeftScreenCoordinates: topLeft)
                guard let self = self, !Task.isCancelled else { return }
                if self.settings.screenCapturingSound {
                    self.captureSoundPlayer()
                }
                self.processImage(cg)
            } catch {
                self?.handleError(error)
            }
        }
    }

    public func selectImageFile() {
        let panel = NSOpenPanel()
        panel.title = "选择要识别的图片或 PDF"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = ImageLoader.supportedContentTypes
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            Task { @MainActor [weak self] in
                self?.handleFiles(panel.urls)
            }
        }
    }

    public func handleFiles(_ urls: [URL]) {
        let supported = StatusItemView.filterSupportedURLs(urls)
        guard !supported.isEmpty else {
            handleError(OCRError.invalidImage)
            return
        }
        ocrTask?.cancel()
        let loader = imageLoader
        let errorMapper = imageLoaderError
        ocrTask = Task { [weak self] in
            var alreadyProducedInBatch = false
            for url in supported {
                if Task.isCancelled { return }
                let images: [CGImage]
                do {
                    images = try loader(url)
                } catch {
                    await MainActor.run { self?.handleError(OCRError.server(errorMapper(error))) }
                    return
                }
                for cg in images {
                    if Task.isCancelled { return }
                    guard let self = self else { return }
                    let append = alreadyProducedInBatch || (self.isContinuous && !self.originalText.isEmpty)
                    await self.performOCR(image: cg, append: append)
                    alreadyProducedInBatch = true
                }
            }
        }
    }

    public func processImage(_ cgImage: CGImage) {
        let append = isContinuous && !originalText.isEmpty
        ocrTask?.cancel()
        ocrTask = Task { [weak self] in
            await self?.performOCR(image: cgImage, append: append)
        }
    }

    public func performOCR(image cgImage: CGImage, append: Bool) async {
        isProcessing = true
        defer { isProcessing = false }
        let provider = ocrProviderOverride ?? OCRProviderFactory.make(settings: settings)
        do {
            let result = try await provider.recognize(image: cgImage, language: settings.recognitionLanguage)
            if Task.isCancelled { return }
            if append && !originalText.isEmpty {
                originalText = originalText + "\n\n" + result.text
            } else {
                originalText = result.text
            }
            self.image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            translatedText = ""
            settings.registerRecognition()
            copyTextToPasteboard(originalText)
            if showTranslation {
                translateCurrentText()
            }
            showPanel()
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            handleError(error)
        }
    }

    // MARK: - Result panel state

    public func showResult() {
        showPanel()
    }

    public func showPanel() {
        resultPanelController.updatePanelSize()
        let anchor = statusView?.window?.convertToScreen(statusView!.bounds)
        resultPanelController.show(anchorRect: anchor)
        scheduleAutoHide()
    }

    public func hidePanel() {
        cancelAutoHide()
        isHoveringPanel = false
        resultPanelController.hide()
    }

    public func setHovering(_ hovering: Bool) {
        isHoveringPanel = hovering
        if hovering {
            cancelAutoHide()
        } else if isPanelVisible {
            scheduleAutoHide()
        }
    }

    public func scheduleAutoHide() {
        cancelAutoHide()
        guard settings.autoHide, !settings.alwaysOnTop, isPanelVisible, !isHoveringPanel else { return }
        let delay = autoHideDelay
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if self.isPanelVisible && self.settings.autoHide && !self.settings.alwaysOnTop && !self.isHoveringPanel {
                self.hidePanel()
            }
        }
        autoHideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    public func cancelAutoHide() {
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
    }

    public func toggleContinuous() {
        isContinuous.toggle()
        settings.continuous = isContinuous
    }

    public func toggleShowImage() {
        settings.showImage.toggle()
        resultPanelController.updatePanelSize()
        scheduleAutoHide()
    }

    public func toggleTranslation() {
        if showTranslation {
            showTranslation = false
            panelControllerDidChangeLayout()
            return
        }
        showTranslation = true
        panelControllerDidChangeLayout()
        if !originalText.isEmpty {
            translateCurrentText()
        }
    }

    private func panelControllerDidChangeLayout() {
        resultPanelController.updatePanelSize()
        scheduleAutoHide()
    }

    public func setTargetLanguage(_ language: AppLanguage) {
        settings.targetLanguage = language
        if showTranslation && !originalText.isEmpty {
            translatedText = ""
            translateCurrentText()
        }
    }

    public func translateCurrentText() {
        let text = originalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        translationTask?.cancel()
        isTranslating = true
        let target = settings.targetLanguage
        let provider = translationProviderOverride ?? TranslationProviderFactory.make(settings: settings)
        translationTask = Task { [weak self] in
            do {
                let output = try await TranslationService.translate(text, to: target, provider: provider)
                if Task.isCancelled { return }
                self?.translatedText = output
                self?.isTranslating = false
                self?.scheduleAutoHide()
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                self?.isTranslating = false
                self?.handleError(error)
            }
        }
    }

    public func copyAllText() {
        guard !originalText.isEmpty else { return }
        copyTextToPasteboard(originalText)
    }

    @objc public func copyAllTextAction() {
        copyAllText()
    }

    @objc public func clearResultAction() {
        clearResult()
    }

    private func copyTextToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        statusMessage = "已复制"
        statusMessageWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.statusMessage = nil
        }
        statusMessageWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: item)
    }

    // MARK: - Preferences / alerts

    public func showPreferences() {
        if preferencesWindowController == nil {
            preferencesWindowController = PreferencesWindowController(settings: settings)
        }
        preferencesWindowController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func handleError(_ error: Error) {
        let message: String
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            message = description
        } else {
            message = error.localizedDescription
        }
        errorMessage = message
        let title = "无法完成操作"
        if let alertHandler = alertHandler {
            alertHandler(title, message)
            return
        }
        guard !suppressAlerts else { return }
        if message.contains("屏幕录制") || message.contains("屏幕与系统音频录制") {
            showScreenRecordingPermissionAlert(message: message)
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func showScreenRecordingPermissionAlert(message: String) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "需要“屏幕录制”权限"
        alert.informativeText = message
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "在 Finder 中显示 iText")
        alert.addButton(withTitle: "稍后")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        case .alertSecondButtonReturn:
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        default:
            break
        }
    }
}

// MARK: - Status item view with drag & drop

public final class StatusItemView: NSView {
    public var onClick: ((NSEvent) -> Void)?
    public var onDrop: (([URL]) -> Void)?
    public var isProcessing = false { didSet { needsDisplay = true } }
    private var isHighlighted = false
    private var isDropTarget = false

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
        toolTip = "iText — 点击打开菜单，拖入图片即可识字"
        setAccessibilityRole(.button)
        setAccessibilityLabel("iText")
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var isFlipped: Bool { false }

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if isHighlighted || isDropTarget {
            NSColor.selectedContentBackgroundColor.withAlphaComponent(isDropTarget ? 0.35 : 0.28).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 5, yRadius: 5).fill()
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let color = NSColor.labelColor
        let tAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 17, weight: .semibold),
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        let t = "T" as NSString
        let tSize = t.size(withAttributes: tAttributes)
        t.draw(at: NSPoint(x: (bounds.width - tSize.width) / 2 - 3, y: (bounds.height - tSize.height) / 2), withAttributes: tAttributes)

        let chevronAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 8, weight: .bold),
            .foregroundColor: color.withAlphaComponent(0.75),
        ]
        let chevron = "▾" as NSString
        let cSize = chevron.size(withAttributes: chevronAttributes)
        chevron.draw(at: NSPoint(x: bounds.width - cSize.width - 3, y: 3), withAttributes: chevronAttributes)

        if isProcessing {
            let dot = NSRect(x: bounds.maxX - 8, y: bounds.maxY - 8, width: 5, height: 5)
            NSColor.controlAccentColor.setFill()
            NSBezierPath(ovalIn: dot).fill()
        }
    }

    public override func mouseDown(with event: NSEvent) {
        // Open the menu on mouse-down, matching standard menu-bar item behavior.
        isHighlighted = true
        needsDisplay = true
        onClick?(event)
        isHighlighted = false
        needsDisplay = true
    }

    public override func mouseUp(with event: NSEvent) {
        // Menu tracking is handled synchronously in mouseDown.
    }

    public override func rightMouseDown(with event: NSEvent) {
        isHighlighted = true
        needsDisplay = true
        onClick?(event)
        isHighlighted = false
        needsDisplay = true
    }

    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let urls = Self.extractFileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return [] }
        isDropTarget = true
        needsDisplay = true
        return .copy
    }

    public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.extractFileURLs(from: sender.draggingPasteboard).isEmpty ? [] : .copy
    }

    public override func draggingExited(_ sender: NSDraggingInfo?) {
        isDropTarget = false
        needsDisplay = true
    }

    public override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !Self.extractFileURLs(from: sender.draggingPasteboard).isEmpty
    }

    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDropTarget = false
        needsDisplay = true
        let urls = Self.extractFileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }

    public override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        isDropTarget = false
        needsDisplay = true
    }

    public static func extractFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        return filterSupportedURLs(objects)
    }

    public static func filterSupportedURLs(_ urls: [URL]) -> [URL] {
        urls.filter { url in
            guard url.isFileURL else { return false }
            let ext = url.pathExtension.lowercased()
            if ext == "pdf" { return true }
            if let type = UTType(filenameExtension: ext), type.conforms(to: .image) { return true }
            return false
        }
    }
}
