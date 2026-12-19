import AppKit
import Carbon.HIToolbox
import SwiftUI

public enum PreferencesTab: String, CaseIterable, Identifiable {
    case shortcut
    case account
    case general

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .shortcut: return "快捷键"
        case .account: return "账户"
        case .general: return "通用"
        }
    }

    public var systemImage: String {
        switch self {
        case .shortcut: return "keyboard"
        case .account: return "person.crop.circle"
        case .general: return "gearshape"
        }
    }
}

public struct PreferencesView: View {
    @ObservedObject var settings: SettingsStore
    @State private var launchError: String?
    @State private var selectedTab: PreferencesTab = .shortcut

    public init(settings: SettingsStore, initialTab: PreferencesTab = .shortcut) {
        self.settings = settings
        _selectedTab = State(initialValue: initialTab)
    }

    public var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                tabBar
                Divider()
                Group {
                    switch selectedTab {
                    case .shortcut:
                        shortcutTab
                    case .account:
                        accountTab
                    case .general:
                        generalTab
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(width: 620, height: 600)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var tabBar: some View {
        HStack(spacing: 8) {
            ForEach(PreferencesTab.allCases) { tab in
                let selected = selectedTab == tab
                Button {
                    selectedTab = tab
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 12.5, weight: .medium))
                        Text(tab.title)
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(selected ? Color.accentColor : Color.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(selected ? Color.accentColor.opacity(0.14) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(
                                selected ? Color.accentColor.opacity(0.28) : Color(nsColor: .separatorColor).opacity(0.35),
                                lineWidth: 0.5
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private var shortcutTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                sectionHeader("全局快捷键")
                card {
                    VStack(spacing: 10) {
                        shortcutRow("截图识字", shortcut: $settings.captureShortcut)
                        Divider()
                        shortcutRow("显示识别结果", shortcut: $settings.resultShortcut)
                        Divider()
                        shortcutRow("选择图片文件", shortcut: $settings.fileShortcut)
                    }
                }
                Text("点击右侧按键区域后按下新的组合键（需包含 ⌘、⌥ 或 ⌃）。这些快捷键在应用退出前始终有效。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Text("菜单中另提供 iText 同款单键快捷键：C 截图、S 选择文件、R 显示结果（菜单打开时生效）。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .padding(22)
        }
    }

    private var accountTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                sectionHeader("文字识别")
                card {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("OCR 引擎")
                            Spacer()
                            Picker("", selection: $settings.ocrEngine) {
                                ForEach(OCREngine.allCases) { engine in
                                    Text(engine.displayName).tag(engine)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 230, alignment: .trailing)
                        }
                        HStack {
                            Text("识别语言")
                            Spacer()
                            Picker("", selection: $settings.recognitionLanguage) {
                                ForEach(RecognitionLanguage.allCases) { language in
                                    Text(language.displayName).tag(language)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 230, alignment: .trailing)
                        }
                        Toggle("自动优化排版（段落、标点、中英文间距）", isOn: $settings.optimizationEnabled)
                        if settings.ocrEngine == .googleCloud {
                            Divider()
                            SecureField("Google Cloud Vision API Key", text: $settings.ocrGoogleAPIKey)
                                .textFieldStyle(.roundedBorder)
                            Text("在 Google Cloud Console 启用 Cloud Vision API 后创建 API Key。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        if settings.ocrEngine == .tencent {
                            Divider()
                            TextField("腾讯 OCR AppID", text: $settings.ocrTencentAppID)
                                .textFieldStyle(.roundedBorder)
                            SecureField("腾讯 OCR AppKey", text: $settings.ocrTencentAppKey)
                                .textFieldStyle(.roundedBorder)
                            Text("在腾讯 AI 开放平台创建文字识别应用后获取 AppID 与 AppKey。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        if settings.ocrEngine == .baidu {
                            Divider()
                            SecureField("百度 OCR API Key", text: $settings.ocrBaiduAPIKey)
                                .textFieldStyle(.roundedBorder)
                            SecureField("百度 OCR Secret Key", text: $settings.ocrBaiduSecretKey)
                                .textFieldStyle(.roundedBorder)
                            Text("在百度智能云“文字识别”控制台创建应用后获取 API Key 与 Secret Key。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        if settings.ocrEngine == .vision {
                            Text("系统 Vision 在本机离线识别，支持简体中文、繁体中文、英文、日文、韩文等。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                sectionHeader("翻译")
                card {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("翻译引擎")
                            Spacer()
                            Picker("", selection: $settings.translationEngine) {
                                ForEach(TranslationEngine.allCases) { engine in
                                    Text(engine.displayName).tag(engine)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 230, alignment: .trailing)
                        }
                        HStack {
                            Text("默认目标语言")
                            Spacer()
                            Picker("", selection: $settings.targetLanguageID) {
                                ForEach(AppLanguage.all) { language in
                                    Text(language.name).tag(language.id)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 230, alignment: .trailing)
                        }
                        if settings.translationEngine == .googleFree {
                            Text("使用 Google 翻译公共接口，无需密钥；受网络环境影响。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        if settings.translationEngine == .baidu {
                            Divider()
                            TextField("百度翻译 AppID", text: $settings.translateBaiduAppID)
                                .textFieldStyle(.roundedBorder)
                            SecureField("百度翻译密钥", text: $settings.translateBaiduKey)
                                .textFieldStyle(.roundedBorder)
                            Text("在百度翻译开放平台创建“通用翻译”应用后获取 AppID 与密钥。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        if settings.translationEngine == .openAI {
                            Divider()
                            TextField("Base URL", text: $settings.openAIBaseURL)
                                .textFieldStyle(.roundedBorder)
                            SecureField("API Key", text: $settings.openAIAPIKey)
                                .textFieldStyle(.roundedBorder)
                            TextField("模型", text: $settings.openAIModel)
                                .textFieldStyle(.roundedBorder)
                            Text("兼容 OpenAI Chat Completions 接口，可填写第三方兼容服务的 Base URL。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(22)
        }
    }

    private var generalTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                sectionHeader("通用")
                card {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("登录时启动", isOn: launchBinding)
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle")
                            Text(launchError ?? "系统登录项状态：\(LaunchAtLogin.statusDescription)")
                        }
                        .font(.system(size: 11.5))
                        .foregroundStyle(launchError == nil ? Color.secondary : Color.red)
                        Toggle("截图时播放系统提示音", isOn: $settings.screenCapturingSound)
                    }
                }

                sectionHeader("识别结果窗口")
                card {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("显示原图（双栏校对）", isOn: $settings.showImage)
                        Toggle("自动隐藏（3 秒；鼠标悬停时暂停）", isOn: $settings.autoHide)
                        Toggle("总在最前（开启后不自动隐藏）", isOn: $settings.alwaysOnTop)
                        Toggle("连续识别（新结果追加到已有文字后）", isOn: $settings.continuous)
                    }
                }

                sectionHeader("统计")
                card {
                    HStack {
                        Text("本月已识别 \(settings.monthlyCount) 次")
                        Spacer()
                        Button("重置计数") { settings.resetMonthlyCount() }
                    }
                }

                HStack {
                    Text("iText 仅驻留菜单栏。右键菜单可切换 OCR 服务、识别语言与翻译服务。")
                    Spacer()
                    Text("版本 \(AppInfo.version)")
                }
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            }
            .padding(22)
        }
    }

    private var launchBinding: Binding<Bool> {
        Binding(
            get: { settings.autoLaunch },
            set: { newValue in
                do {
                    try LaunchAtLogin.setEnabled(newValue)
                    settings.autoLaunch = newValue
                    launchError = nil
                } catch {
                    settings.autoLaunch = LaunchAtLogin.isEnabled
                    launchError = "无法更新登录项：\(error.localizedDescription)"
                }
            }
        )
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 2)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5)
            )
    }

    private func shortcutRow(_ title: String, shortcut: Binding<KeyShortcut>) -> some View {
        HStack {
            Text(title)
            Spacer()
            ShortcutRecorder(shortcut: shortcut)
                .frame(width: 150, height: 26)
        }
    }
}

public final class PreferencesWindowController: NSWindowController {
    public init(settings: SettingsStore) {
        let hosting = NSHostingView(rootView: PreferencesView(settings: settings))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 600),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "iText 偏好设置"
        window.contentView = hosting
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("iTextPreferencesWindow")
        super.init(window: window)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func showWindow(_ sender: Any?) {
        keepWindowOnScreen()
        window?.makeKeyAndOrderFront(sender)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// A stale autosaved frame (or a menu-bar coordinate quirk) must never
    /// leave preferences outside the usable screen area.
    private func keepWindowOnScreen() {
        guard let window = window,
              let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let frame = window.frame
        let intersection = frame.intersection(visible)
        if intersection.isNull || intersection.width < 120 || intersection.height < 120 {
            window.setFrame(
                NSRect(
                    x: visible.midX - frame.width / 2,
                    y: visible.midY - frame.height / 2,
                    width: frame.width,
                    height: frame.height
                ),
                display: false
            )
        }
    }
}

public struct ShortcutRecorder: NSViewRepresentable {
    @Binding var shortcut: KeyShortcut

    public init(shortcut: Binding<KeyShortcut>) {
        self._shortcut = shortcut
    }

    public func makeNSView(context: Context) -> ShortcutRecorderNSView {
        let view = ShortcutRecorderNSView(frame: NSRect(x: 0, y: 0, width: 150, height: 26))
        view.setAccessibilityRole(.button)
        view.setAccessibilityLabel("录制快捷键")
        view.shortcut = shortcut
        view.onChange = { newValue in
            shortcut = newValue
        }
        return view
    }

    public func updateNSView(_ nsView: ShortcutRecorderNSView, context: Context) {
        if nsView.shortcut != shortcut {
            nsView.shortcut = shortcut
        }
        nsView.needsDisplay = true
    }
}

public final class ShortcutRecorderNSView: NSView {
    public var shortcut: KeyShortcut? {
        didSet { needsDisplay = true }
    }
    public var onChange: ((KeyShortcut) -> Void)?
    private var isRecording = false

    public override var acceptsFirstResponder: Bool { true }
    public override var intrinsicContentSize: NSSize { NSSize(width: 150, height: 26) }

    public override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        (isRecording ? NSColor.controlAccentColor.withAlphaComponent(0.14) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = isRecording ? 1.5 : 1
        path.stroke()

        let text = isRecording ? "请按下快捷键…" : (shortcut?.displayString ?? "未设置")
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: isRecording ? NSColor.controlAccentColor : NSColor.labelColor,
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(
            at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
            withAttributes: attributes
        )
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isRecording = true
        needsDisplay = true
    }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc cancels recording
            isRecording = false
            needsDisplay = true
            window?.makeFirstResponder(nil)
            return
        }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        var carbon: UInt32 = 0
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        guard carbon & UInt32(cmdKey | optionKey | controlKey) != 0 else {
            NSSound.beep()
            return
        }
        let newShortcut = KeyShortcut(keyCode: UInt32(event.keyCode), modifiers: carbon)
        shortcut = newShortcut
        onChange?(newShortcut)
        isRecording = false
        needsDisplay = true
        window?.makeFirstResponder(nil)
    }

    public override func resignFirstResponder() -> Bool {
        isRecording = false
        needsDisplay = true
        return true
    }
}
