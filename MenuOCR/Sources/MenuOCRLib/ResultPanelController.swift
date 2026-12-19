import AppKit
import SwiftUI

public final class ResultPanel: NSPanel {
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }
}

@MainActor
public final class ResultPanelController {
    public let panel: ResultPanel
    private let controller: AppController
    private let hostingView: NSHostingView<ResultPanelView>
    private var keyMonitor: Any?
    private var lastAnchorRect: CGRect?

    public init(controller: AppController) {
        self.controller = controller
        panel = ResultPanel(
            contentRect: NSRect(x: 0, y: 0, width: 508, height: 537),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        hostingView = NSHostingView(rootView: ResultPanelView(controller: controller))
        hostingView.frame = NSRect(x: 0, y: 0, width: 508, height: 537)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.animationBehavior = .utilityWindow
        panel.level = .normal

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            return self.handleKeyDown(event)
        }
    }

    deinit {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    public var preferredSize: CGSize {
        let translated = controller.showTranslation
        if controller.settings.showImage {
            return CGSize(width: 508, height: 537)
        } else {
            return CGSize(width: 380, height: translated ? 420 : 360)
        }
    }

    public func updatePanelSize() {
        let size = preferredSize
        guard panel.frame.size != size else { return }
        if panel.isVisible, let anchor = lastAnchorRect {
            panel.setFrame(NSRect(origin: panel.frame.origin, size: size), display: true)
            position(anchorRect: anchor)
        } else {
            panel.setFrame(NSRect(origin: panel.frame.origin, size: size), display: true)
        }
    }

    public func applyLevel() {
        let alwaysOnTop = controller.settings.alwaysOnTop
        panel.level = alwaysOnTop ? .floating : .normal
        panel.isFloatingPanel = alwaysOnTop
        panel.becomesKeyOnlyIfNeeded = false
    }

    public func show(anchorRect: CGRect?) {
        lastAnchorRect = anchorRect
        applyLevel()
        updatePanelSize()
        position(anchorRect: anchorRect)
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    public func hide() {
        panel.orderOut(nil)
    }

    private func position(anchorRect: CGRect?) {
        let size = preferredSize
        // On recent macOS versions menu-bar status items are hosted by Control Center
        // and their NSWindow coordinates can be virtual/off-screen. Only trust an anchor
        // rect that actually lies on a real screen; otherwise dock under the menu bar
        // at the top-right corner, like iText's result panel.
        var usableAnchor: CGRect?
        var targetScreen: NSScreen?
        if let anchor = anchorRect, anchor.width > 0, anchor.height > 0,
           let ownerScreen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) }) {
            usableAnchor = anchor
            targetScreen = ownerScreen
        } else {
            targetScreen = NSScreen.main ?? NSScreen.screens.first
        }
        guard let screen = targetScreen else {
            panel.setFrame(NSRect(origin: panel.frame.origin, size: size), display: true)
            return
        }
        let visible = screen.visibleFrame
        var x: CGFloat
        var y: CGFloat
        if let anchor = usableAnchor {
            x = anchor.midX - size.width / 2
            y = anchor.minY - size.height - 6
        } else {
            x = visible.maxX - size.width - 12
            y = visible.maxY - size.height - 12
        }
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard panel.isVisible, panel.isKeyWindow else { return event }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if event.keyCode == 53 && flags.isEmpty { // Esc
            controller.hidePanel()
            return nil
        }
        guard flags == .command else { return event }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "c":
            if let textView = panel.firstResponder as? NSTextView, textView.selectedRange().length > 0 {
                return event
            }
            controller.copyAllText()
            return nil
        case "t":
            controller.toggleTranslation()
            return nil
        case "i":
            controller.toggleShowImage()
            return nil
        case "h":
            controller.toggleAutoHideAction()
            return nil
        case "p":
            controller.toggleAlwaysOnTopAction()
            return nil
        case "w":
            controller.hidePanel()
            return nil
        default:
            return event
        }
    }
}

public extension AppController {
    func clearResult() {
        originalText = ""
        showTranslation = false
        translatedText = ""
        image = nil
        statusMessage = nil
        resultPanelController.updatePanelSize()
        scheduleAutoHide()
    }
}

public struct ResultPanelView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var settings: SettingsStore

    public init(controller: AppController) {
        self.controller = controller
        self._settings = ObservedObject(wrappedValue: controller.settings)
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if settings.showImage {
                    imagePane
                        .frame(width: 254)
                    Divider()
                }
                textPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            toolbar
                .frame(height: 32)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 0.5)
        )
        .onHover { hovering in
            controller.setHovering(hovering)
        }
    }

    private var imagePane: some View {
        ZStack {
            Color(nsColor: .controlBackgroundColor).opacity(0.55)
            if let image = controller.image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(14)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "photo")
                        .font(.system(size: 28, weight: .light))
                    Text("暂无原图")
                        .font(.system(size: 12.5))
                }
                .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private var textPane: some View {
        if controller.showTranslation {
            VStack(spacing: 0) {
                editableText($controller.originalText, placeholder: "识别结果")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                    .padding(.horizontal, 14)
                ZStack(alignment: .topLeading) {
                    if controller.isTranslating {
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        editableText($controller.translatedText, placeholder: "译文")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 8) {
                    Text("翻译为")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                    Menu {
                        ForEach(AppLanguage.all) { language in
                            Button {
                                controller.setTargetLanguage(language)
                            } label: {
                                if settings.targetLanguageID == language.id {
                                    Label(language.name, systemImage: "checkmark")
                                } else {
                                    Text(language.name)
                                }
                            }
                        }
                    } label: {
                        Text(settings.targetLanguage.name)
                            .font(.system(size: 12, weight: .medium))
                        + Text("  ")
                        + Text(Image(systemName: "chevron.down"))
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )
                    .contentShape(Capsule(style: .continuous))
                    .help("目标语言")
                    .accessibilityLabel("目标语言：\(settings.targetLanguage.name)")
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }
        } else {
            editableText($controller.originalText, placeholder: "截图、拖入图片到菜单栏图标，或选择图片开始识别")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func editableText(_ text: Binding<String>, placeholder: String) -> some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: text)
                .font(.system(size: 15.5))
                .lineSpacing(4)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
            if text.wrappedValue.isEmpty {
                Text(placeholder)
                    .font(.system(size: 14.5))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 16)
                    .padding(.top, 12)
                    .allowsHitTesting(false)
            }
        }
    }

    private var toolbar: some View {
        ZStack {
            Group {
                if let message = controller.statusMessage {
                    Text(message)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.green)
                } else if controller.isProcessing {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .allowsHitTesting(false)

            HStack(spacing: 2) {
                ToolbarButton(
                    systemName: "translate",
                    isActive: controller.showTranslation,
                    help: "翻译 (⌘T)"
                ) {
                    controller.toggleTranslation()
                }

                ToolbarButton(
                    systemName: "doc.on.doc",
                    help: "复制全部 (⌘C)",
                    isDisabled: controller.originalText.isEmpty
                ) {
                    controller.copyAllText()
                }

                Spacer(minLength: 4)

                ToolbarButton(
                    systemName: "arrow.triangle.2.circlepath",
                    isActive: controller.isContinuous,
                    help: "连续识别"
                ) {
                    controller.toggleContinuous()
                }

                Rectangle()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 4)

                ToolbarButton(
                    systemName: "rectangle.split.2x1",
                    isActive: settings.showImage,
                    help: "显示原图 (⌘I)"
                ) {
                    controller.toggleShowImage()
                }

                ToolbarButton(
                    systemName: "timer",
                    isActive: settings.autoHide,
                    help: "自动隐藏 (⌘H)"
                ) {
                    controller.toggleAutoHideAction()
                }

                ToolbarButton(
                    systemName: settings.alwaysOnTop ? "pin.fill" : "pin",
                    isActive: settings.alwaysOnTop,
                    help: "总在最前 (⌘P)"
                ) {
                    controller.toggleAlwaysOnTopAction()
                }
            }
        }
        .padding(.horizontal, 8)
    }
}

private struct ToolbarButton: View {
    let systemName: String
    var isActive: Bool = false
    let help: String
    var isDisabled: Bool = false
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .regular))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovering && !isDisabled ? Color.primary.opacity(0.08) : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .foregroundStyle(foregroundColor)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }

    private var foregroundColor: Color {
        if isDisabled { return Color.secondary.opacity(0.4) }
        return isActive ? Color.accentColor : Color.secondary
    }
}
