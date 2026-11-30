// Drag — drags one file from a small window of its own onto the middle of another process's
// largest window, with an AppKit dragging session moved by mouse events posted through the window
// server: the target receives it as it receives a file dragged out of Finder, from another process.
//   Drag <file> <pid>   prints began=yes|no and the operation the drop ended with
import AppKit
import CoreGraphics
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
guard args.count == 3, let pid = Int(args[2]) else { print("usage: Drag <file> <pid>"); exit(2) }
let file = URL(fileURLWithPath: args[1]).standardizedFileURL

func targetWindow(_ pid: Int) -> CGRect? {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
    var best: CGRect?
    for w in list where (w[kCGWindowOwnerPID as String] as? Int) == pid && (w[kCGWindowLayer as String] as? Int) == 0 {
        guard let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
        if r.width * r.height > (best.map { $0.width * $0.height } ?? 0) { best = r }
    }
    return best
}
let source = CGEventSource(stateID: .hidSystemState)
func post(_ type: CGEventType, _ p: CGPoint) {
    let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
    e?.setIntegerValueField(.mouseEventClickState, value: 1)
    e?.post(tap: .cghidEventTap)
}

final class Source: NSView, NSDraggingSource {
    var began = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) { NSColor.systemOrange.setFill(); bounds.fill() }
    override func mouseDown(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: file as NSURL)
        item.setDraggingFrame(bounds.insetBy(dx: 20, dy: 20), contents: NSWorkspace.shared.icon(forFile: file.path))
        beginDraggingSession(with: [item], event: event, source: self)
        began = true
    }
    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation {
        c == .outsideApplication ? [.copy, .link, .generic, .move] : []
    }
    func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) {
        print("began=yes operation=\(operation.contains(.copy) ? "copy" : operation.isEmpty ? "none" : "raw\(operation.rawValue)")")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { exit(0) }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let view = Source(frame: NSRect(x: 0, y: 0, width: 110, height: 110))
let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
window.level = .floating
window.contentView = view
if let s = NSScreen.screens.first { window.setFrameTopLeftPoint(NSPoint(x: s.visibleFrame.minX + 16, y: s.visibleFrame.maxY - 16)) }
window.orderFrontRegardless()
DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) {
    var c = NSPoint.zero
    DispatchQueue.main.sync { let r = window.convertToScreen(view.convert(view.bounds, to: nil)); c = NSPoint(x: r.midX, y: r.midY) }
    let h = CGDisplayBounds(CGMainDisplayID()).height
    let start = CGPoint(x: c.x, y: h - c.y)
    guard let t = targetWindow(pid) else { print("began=no target=missing"); exit(3) }
    let end = CGPoint(x: t.midX, y: t.midY)
    CGWarpMouseCursorPosition(start); post(.mouseMoved, start); usleep(300_000)
    post(.leftMouseDown, start); usleep(250_000)
    for i in 1...6 { post(.leftMouseDragged, CGPoint(x: start.x + CGFloat(3 * i), y: start.y + CGFloat(3 * i))); usleep(30_000) }
    let from = CGPoint(x: start.x + 18, y: start.y + 18)
    for i in 1...60 { let k = CGFloat(i) / 60; post(.leftMouseDragged, CGPoint(x: from.x + (end.x - from.x) * k, y: from.y + (end.y - from.y) * k)); usleep(20_000) }
    for i in 0..<26 { post(.leftMouseDragged, CGPoint(x: end.x + CGFloat(i % 2), y: end.y)); usleep(60_000) }
    post(.leftMouseDragged, end); usleep(600_000)
    post(.leftMouseDragged, end); usleep(300_000)
    post(.leftMouseUp, end)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 25) { print("began=\(view.began ? "yes" : "no") operation=unended"); exit(4) }
if #available(macOS 14.0, *) { app.activate() } else { app.activate(ignoringOtherApps: true) }
app.run()
