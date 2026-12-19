import XCTest
import AppKit
import Carbon.HIToolbox
@testable import MenuOCRLib

@MainActor
final class UIViewsTests: XCTestCase {
    private func mouseEvent(_ type: NSEvent.EventType, at point: NSPoint, window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )!
    }

    func testOverlaySelectionDragComputesRectAndCompletes() {
        let view = SelectionOverlayView(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        var completed: CGRect?
        var cancelled = false
        view.onComplete = { completed = $0 }
        view.onCancel = { cancelled = true }

        view.mouseDown(with: mouseEvent(.leftMouseDown, at: NSPoint(x: 50, y: 60), window: window))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: NSPoint(x: 250, y: 200), window: window))
        XCTAssertEqual(view.selectionRect, CGRect(x: 50, y: 60, width: 200, height: 140))
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: NSPoint(x: 250, y: 200), window: window))
        XCTAssertEqual(completed, CGRect(x: 50, y: 60, width: 200, height: 140))
        XCTAssertFalse(cancelled)
    }

    func testOverlaySelectionSupportsReverseDrag() {
        let view = SelectionOverlayView(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        var completed: CGRect?
        view.onComplete = { completed = $0 }
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: NSPoint(x: 300, y: 250), window: window))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: NSPoint(x: 100, y: 100), window: window))
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: NSPoint(x: 100, y: 100), window: window))
        XCTAssertEqual(completed, CGRect(x: 100, y: 100, width: 200, height: 150))
    }

    func testOverlayClickWithoutDragCancels() {
        let view = SelectionOverlayView(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        var completed: CGRect?
        var cancelled = false
        view.onComplete = { completed = $0 }
        view.onCancel = { cancelled = true }
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: NSPoint(x: 20, y: 20), window: window))
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: NSPoint(x: 20, y: 20), window: window))
        XCTAssertTrue(cancelled)
        XCTAssertNil(completed)
    }

    func testOverlayEscapeCancels() {
        let view = SelectionOverlayView(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        var cancelled = false
        view.onCancel = { cancelled = true }
        let esc = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false,
            keyCode: 53
        )!
        view.keyDown(with: esc)
        XCTAssertTrue(cancelled)
    }

    func testOverlayDrawsSelectionAndHandlesClippingToBounds() {
        let view = SelectionOverlayView(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: NSPoint(x: -50, y: 420), window: window))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: NSPoint(x: 600, y: -20), window: window))
        XCTAssertEqual(view.selectionRect, view.bounds)
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        let png = rep.representation(using: .png, properties: [:])
        XCTAssertNotNil(png)
        if let dir = ProcessInfo.processInfo.environment["MENUOCR_SNAPSHOT_DIR"], !dir.isEmpty {
            try? png?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("selection_overlay.png"))
        }
    }

    func testStatusItemViewDrawsAndReportsIntrinsicIcon() {
        let view = StatusItemView(frame: NSRect(x: 0, y: 0, width: 34, height: 24))
        XCTAssertTrue(view.toolTip?.contains("拖入图片") == true)
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        XCTAssertNotNil(rep.representation(using: .png, properties: [:]))
        if let dir = ProcessInfo.processInfo.environment["MENUOCR_SNAPSHOT_DIR"], !dir.isEmpty {
            let iconRep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: iconRep)
            try? iconRep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("status_item.png"))
        }
    }

    func testStatusItemRightClickForwardsContextEvent() {
        let view = StatusItemView(frame: NSRect(x: 0, y: 0, width: 34, height: 24))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 34, height: 24), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        var received: NSEvent.EventType?
        view.onClick = { received = $0.type }
        view.rightMouseDown(with: mouseEvent(.rightMouseDown, at: NSPoint(x: 10, y: 10), window: window))
        XCTAssertEqual(received, .rightMouseDown)
    }

    func testStatusItemFilterHandlesCaseAndMailtoURLs() {
        let urls = [
            URL(fileURLWithPath: "/tmp/a.PNG"),
            URL(fileURLWithPath: "/tmp/b.JPEG"),
            URL(fileURLWithPath: "/tmp/c.PDF"),
            URL(fileURLWithPath: "/tmp/d.md"),
            URL(string: "https://example.com/a.png")!,
        ]
        XCTAssertEqual(StatusItemView.filterSupportedURLs(urls).map(\.lastPathComponent), ["a.PNG", "b.JPEG", "c.PDF"])
    }

    func testHotKeyRegistrationAndUnregistration() {
        let shortcut = KeyShortcut(keyCode: 20, modifiers: UInt32(cmdKey | optionKey | controlKey))
        let registered = HotKeyManager.shared.register(id: 9001, shortcut: shortcut, action: {})
        XCTAssertTrue(registered)
        XCTAssertTrue(HotKeyManager.shared.isRegistered(id: 9001))
        HotKeyManager.shared.unregister(id: 9001)
        XCTAssertFalse(HotKeyManager.shared.isRegistered(id: 9001))
    }

    func testStatusMenuPopUpUsesExpectedRepresentedValues() {
        XCTAssertEqual(OCREngine.allCases.map(\.displayName), ["系统 Vision（离线）", "Google OCR", "腾讯 OCR", "百度 OCR"])
        XCTAssertEqual(TranslationEngine.allCases.map(\.displayName), ["Google 翻译（免密钥）", "百度翻译", "OpenAI（ChatGPT）"])
    }

    func testOverlaySnapshotRendersPartialSelectionWhenRequested() throws {
        guard let dir = ProcessInfo.processInfo.environment["MENUOCR_SNAPSHOT_DIR"], !dir.isEmpty else {
            throw XCTSkip("Set MENUOCR_SNAPSHOT_DIR to render UI snapshots")
        }
        let view = SelectionOverlayView(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.orderFrontRegardless()
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: NSPoint(x: 80, y: 60), window: window))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: NSPoint(x: 420, y: 300), window: window))
        view.layoutSubtreeIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("selection_overlay.png"))
        window.orderOut(nil)
    }
}
