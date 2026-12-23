// Opens a text view, asks the input method to stream into it, prints what arrived.
import Carbon
import Cocoa

func keyboard() -> String {
    let s = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
    return Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(s, kTISPropertyInputSourceID)!)
        .takeUnretainedValue() as String
}

@main
enum Main {
    @MainActor static func main() async {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let window = NSWindow(
            contentRect: NSRect(x: 200, y: 400, width: 560, height: 140),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Yapp spike self-test (closes itself)"
        let view = NSTextView(frame: window.contentView!.bounds)
        view.font = .systemFont(ofSize: 22)
        view.string = "ก่อน||หลัง"
        window.contentView = view
        app.finishLaunching()
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        window.makeFirstResponder(view)
        view.setSelectedRange(NSRange(location: 5, length: 0))

        let before = keyboard()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            print("active=\(app.isActive) key=\(window.isKeyWindow)")
            DistributedNotificationCenter.default().postNotificationName(
                .init("com.chaninlaw.inputmethod.YappSpike.selftest"), object: nil,
                userInfo: nil, deliverImmediately: true)
            var last = ""
            for tick in 0..<50 {
                let now = "marked=\(view.hasMarkedText()) \(view.string)"
                if now != last { print("\(tick * 100)ms \(now)"); last = now }
                try? await Task.sleep(for: .milliseconds(100))
            }
            let ok = view.string == "ก่อน|อยากให้ commit, push และเปิด PR|หลัง" && !view.hasMarkedText()
            print("keyboard \(before) -> \(keyboard())")
            print(ok ? "PASS" : "FAIL")
            exit(ok ? 0 : 1)
        }
        app.run()
    }
}
