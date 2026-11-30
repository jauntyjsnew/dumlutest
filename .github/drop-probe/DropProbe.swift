// DropProbe — a sandboxed AppKit window that takes ONE dropped file and says whether the App
// Sandbox let it read that file. Generic: no project code, no project data.
//   PROBE_MODE=peek    reads the dragged URLs (NSURL from the drag pasteboard) when the drag
//                      ENTERS the window, before anything is dropped
//   PROBE_MODE=nopeek  looks only at the pasteboard's TYPES until the drop
// Either way the URL is read again at the drop (performDragOperation) and the file is opened
// with open(2). The log goes to the app's own container: Documents/probe.log.
import AppKit
import Foundation

let mode = ProcessInfo.processInfo.environment["PROBE_MODE"] ?? "peek"
let logURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("probe.log")
func log(_ s: String) {
    let line = "[\(mode)] \(s)\n"
    if let h = try? FileHandle(forWritingTo: logURL) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
    else { try? Data(line.utf8).write(to: logURL) }
}

final class Target: NSView {
    override init(frame: NSRect) { super.init(frame: frame); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) { NSColor.systemTeal.setFill(); bounds.fill() }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if mode == "peek" {
            let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            log("entered: peeked \(urls.count) url(s)")
        } else {
            log("entered: types only (fileURL=\(sender.draggingPasteboard.types?.contains(.fileURL) ?? false))")
        }
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard let first = urls.first else { log("RESULT no-url"); return false }
        let u = (first as NSURL).filePathURL ?? first
        let fd = open(u.path, O_RDONLY)
        let e = errno
        var got = -1
        if fd >= 0 { var b = [UInt8](repeating: 0, count: 8); got = read(fd, &b, 8); close(fd) }
        log(fd >= 0 ? "RESULT read-ok bytes=\(got)" : "RESULT read-denied errno=\(e)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) }
        return true
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
// Control: a file outside the container, read without a drop, must be refused (the sandbox is real).
if let outside = ProcessInfo.processInfo.environment["PROBE_OUTSIDE"], !outside.isEmpty {
    let fd = open(outside, O_RDONLY)
    log(fd >= 0 ? "CONTROL outside-read-allowed" : "CONTROL outside-read-denied errno=\(errno)")
    if fd >= 0 { close(fd) }
}
let frame = NSRect(x: 0, y: 0, width: 520, height: 360)
let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
window.title = "DropProbe"
window.contentView = Target(frame: frame)
window.center()
window.orderFrontRegardless()
app.activate(ignoringOtherApps: true)
DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { window.orderFrontRegardless(); NSApp.activate(ignoringOtherApps: true); log("window up") }
DispatchQueue.main.asyncAfter(deadline: .now() + 120) { log("RESULT no-drop"); exit(2) }
app.run()
