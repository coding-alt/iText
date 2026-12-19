import AppKit
import CoreGraphics

public protocol ScreenshotCapturing {
    func capture(rectInTopLeftScreenCoordinates rect: CGRect) async throws -> CGImage
}

public final class SystemScreenCapture: ScreenshotCapturing {
    public init() {}

    public static func hasPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    public static func requestPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public func capture(rectInTopLeftScreenCoordinates rect: CGRect) async throws -> CGImage {
        let x = Int(rect.origin.x.rounded(.toNearestOrAwayFromZero))
        let y = Int(rect.origin.y.rounded(.toNearestOrAwayFromZero))
        let w = max(1, Int(rect.size.width.rounded(.toNearestOrAwayFromZero)))
        let h = max(1, Int(rect.size.height.rounded(.toNearestOrAwayFromZero)))
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("menuocr-capture-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-R", "\(x),\(y),\(w),\(h)", "-t", "png", tempURL.path]
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              FileManager.default.fileExists(atPath: tempURL.path),
              let image = NSImage(contentsOf: tempURL),
              let cg = ImageLoader.cgImage(from: image) else {
            if !Self.hasPermission() {
                throw OCRError.screenRecordingPermission
            }
            throw OCRError.invalidImage
        }
        return cg
    }
}

public enum CaptureGeometry {
    /// Converts an AppKit global rect (bottom-left origin, primary display at 0,0) to
    /// the top-left-origin coordinate space used by `screencapture -R`.
    public static func topLeftRect(fromAppKit rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryScreenHeight - rect.origin.y - rect.size.height,
            width: rect.size.width,
            height: rect.size.height
        )
    }
}

@MainActor
public final class CaptureOverlayCoordinator {
    public typealias Completion = (Result<CGRect, Error>) -> Void
    private var windows: [SelectionOverlayWindow] = []
    private var completion: Completion?
    private var permissionProvider: () -> Bool

    public init(permissionProvider: @escaping () -> Bool = { SystemScreenCapture.hasPermission() }) {
        self.permissionProvider = permissionProvider
    }

    /// Shows one borderless overlay on every display. Completion receives the selection
    /// rect in AppKit global coordinates.
    public func beginSelection(completion: @escaping Completion) {
        cancel()
        self.completion = completion
        for screen in NSScreen.screens {
            let window = SelectionOverlayWindow(screen: screen)
            window.overlayView.onComplete = { [weak self, weak window] viewRect in
                guard let self = self, let window = window else { return }
                let globalRect = window.convertToScreen(viewRect)
                self.finish(.success(globalRect))
            }
            window.overlayView.onCancel = { [weak self] in
                self?.finish(.failure(OCRError.noTextFound))
            }
            windows.append(window)
            window.orderFrontRegardless()
        }
        NSApp.activate(ignoringOtherApps: true)
        windows.first?.makeKey()
        NSCursor.crosshair.push()
    }

    /// Exposed for tests: completes the current selection without mouse events.
    public func completeSelection(appKitGlobalRect: CGRect) {
        finish(.success(appKitGlobalRect))
    }

    public func cancel() {
        guard completion != nil || !windows.isEmpty else { return }
        finish(.failure(CocoaError(.userCancelled)))
    }

    private func finish(_ result: Result<CGRect, Error>) {
        let callback = completion
        completion = nil
        for window in windows {
            window.overlayView.onComplete = nil
            window.overlayView.onCancel = nil
            window.orderOut(nil)
        }
        windows.removeAll()
        if NSCursor.current == .crosshair {
            NSCursor.pop()
        }
        callback?(result)
    }
}

public final class SelectionOverlayWindow: NSWindow {
    public let overlayView: SelectionOverlayView

    public init(screen: NSScreen) {
        overlayView = SelectionOverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        setFrame(screen.frame, display: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        contentView = overlayView
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }
}

public final class SelectionOverlayView: NSView {
    public var onComplete: ((CGRect) -> Void)?
    public var onCancel: (() -> Void)?
    public private(set) var selectionRect: CGRect?
    private var startPoint: CGPoint?
    private var trackingArea: NSTrackingArea?

    public override var acceptsFirstResponder: Bool { true }
    public override var isFlipped: Bool { false }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea = trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    public override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        startPoint = convert(event.locationInWindow, from: nil)
        selectionRect = CGRect(origin: startPoint ?? .zero, size: .zero)
        needsDisplay = true
    }

    public override func mouseDragged(with event: NSEvent) {
        guard let start = startPoint else { return }
        let current = convert(event.locationInWindow, from: nil)
        let rect = CGRect(
            x: min(start.x, current.x),
            y: min(start.y, current.y),
            width: abs(current.x - start.x),
            height: abs(current.y - start.y)
        ).intersection(bounds)
        selectionRect = rect
        needsDisplay = true
    }

    public override func mouseUp(with event: NSEvent) {
        guard let rect = selectionRect, rect.width >= 3, rect.height >= 3 else {
            onCancel?()
            return
        }
        onComplete?(rect)
    }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onCancel?()
        } else {
            super.keyDown(with: event)
        }
    }

    public override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(bounds)
        let dimPath = CGMutablePath()
        dimPath.addRect(bounds)
        let selection = selectionRect?.intersection(bounds)
        if let selection = selection, selection.width > 0, selection.height > 0 {
            dimPath.addRect(selection)
        }
        context.addPath(dimPath)
        context.setFillColor(NSColor.black.withAlphaComponent(0.32).cgColor)
        context.fillPath(using: .evenOdd)

        if let selection = selection, selection.width > 0, selection.height > 0 {
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(3.0)
            context.stroke(selection)
            context.setStrokeColor(NSColor.controlAccentColor.cgColor)
            context.setLineWidth(1.5)
            context.stroke(selection)

            // Corner handles.
            context.setFillColor(NSColor.white.cgColor)
            context.setStrokeColor(NSColor.controlAccentColor.cgColor)
            let handle: CGFloat = 6
            for point in [
                CGPoint(x: selection.minX, y: selection.minY),
                CGPoint(x: selection.maxX, y: selection.minY),
                CGPoint(x: selection.minX, y: selection.maxY),
                CGPoint(x: selection.maxX, y: selection.maxY),
            ] {
                let handleRect = CGRect(x: point.x - handle / 2, y: point.y - handle / 2, width: handle, height: handle)
                context.fill(handleRect)
                context.stroke(handleRect)
            }

            let label = "\(Int(selection.width)) × \(Int(selection.height))"
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.white,
            ]
            let textSize = (label as NSString).size(withAttributes: attributes)
            var labelRect = CGRect(
                x: selection.minX,
                y: selection.maxY + 6,
                width: textSize.width + 12,
                height: textSize.height + 4
            )
            if labelRect.maxY > bounds.maxY - 4 {
                labelRect.origin.y = selection.minY - labelRect.height - 6
            }
            let labelPath = CGPath(roundedRect: labelRect, cornerWidth: 4, cornerHeight: 4, transform: nil)
            context.setFillColor(NSColor.black.withAlphaComponent(0.7).cgColor)
            context.addPath(labelPath)
            context.fillPath()
            (label as NSString).draw(at: CGPoint(x: labelRect.minX + 6, y: labelRect.minY + 2), withAttributes: attributes)
        }
    }
}
