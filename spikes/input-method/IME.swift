// Throwaway spike: a palette input method that dictates Thai mixed with English terms.
// Apple's DictationTranscriber shows words while the user speaks. At every pause, FinalPass corrects
// the phrase that just ended and its text replaces Apple's.
// Everything runs on this Mac. No audio is saved.
import AVFoundation
import Carbon
import Cocoa
import InputMethodKit

let bundleID = Bundle.main.bundleIdentifier!
let logURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/YappSpike.log")

/// What was dictated, as text: time, Apple, Qwen3-ASR, final.
let transcriptsURL = logURL.deletingLastPathComponent()
    .appendingPathComponent("YappSpike-transcripts.tsv")

/// Logs event names, app bundle IDs and ranges only. Never logs the user's text.
func log(_ message: String) { append(message, to: logURL) }

func append(_ message: String, to url: URL) {
    let line = "\(ISO8601DateFormatter().string(from: Date()))\t\(message)\n"
    if let handle = try? FileHandle(forWritingTo: url) {
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
        try? handle.close()
    } else {
        FileManager.default.createFile(
            atPath: url.path, contents: Data(line.utf8), attributes: [.posixPermissions: 0o600])
    }
}

/// MainActor.assumeIsolated without its executor check, which crashed inside the Swift runtime when
/// InputMethodKit called us from a nested run loop (macOS 27.3).
func onMain<T>(_ body: @MainActor () -> T) -> T {
    precondition(Thread.isMainThread)
    return withoutActuallyEscaping(body) { unsafeBitCast($0, to: (() -> T).self)() }
}

/// Provisional text in the focused app, until it is replaced or the user takes over.
@MainActor
final class Composition {
    static let nowhere = NSRange(location: NSNotFound, length: 0)
    let client: any IMKTextInput
    let app: String
    private var shown = ""
    private var sawMarked = false

    init(_ client: any IMKTextInput) {
        self.client = client
        app = client.bundleIdentifier() ?? "?"
    }

    /// Clicking or typing makes the app keep the provisional text and drop its marking,
    /// without telling us. Inserting after that would land at the new cursor.
    var userTookOver: Bool {
        guard !shown.isEmpty else { return false }
        let marked = client.markedRange().location != NSNotFound
        if marked { sawMarked = true }
        return sawMarked && !marked
    }

    func show(_ text: String) {
        guard !text.isEmpty, text != shown else { return }
        shown = text
        client.setMarkedText(
            NSAttributedString(
                string: text, attributes: [.underlineStyle: NSUnderlineStyle.single.rawValue]),
            selectionRange: NSRange(location: text.utf16.count, length: 0),
            replacementRange: Self.nowhere)
    }

    func commit(_ text: String? = nil) {
        let text = text ?? shown
        guard !text.isEmpty else { return }
        client.insertText(text, replacementRange: Self.nowhere)
        shown = ""
        sawMarked = false
    }

    /// Replaces everything provisional: `text` stays, `rest` is still provisional.
    func settle(_ text: String, rest: String) {
        if !text.isEmpty { commit(text) }
        else if rest.isEmpty, !shown.isEmpty { // nothing was said after all
            client.setMarkedText("", selectionRange: NSRange(location: 0, length: 0), replacementRange: Self.nowhere)
            shown = ""
            sawMarked = false
        }
        show(rest)
    }

    /// The screen that holds the text cursor, if the app tells us.
    var screen: NSScreen? {
        var line = NSRect.zero
        client.attributes(forCharacterIndex: 0, lineHeightRectangle: &line)
        return line == .zero ? nil : NSScreen.screens.first { $0.frame.contains(line.origin) }
    }
}

@MainActor
final class Streamer {
    static let shared = Streamer()
    static let partials = [
        "อยาก", "อยากให้", "อยากให้คอม", "อยากให้คอมพูด",
        "อยากให้คอมพูดและ", "อยากให้คอมพูดและเปิด", "อยากให้คอมพูดและเปิดผู้ร",
    ]
    static let final = "อยากให้ commit, push และเปิด PR"
    static let maxSeconds = 300
    /// Seconds of silence that end the dictation: after speech, and before any.
    static let patience = 5.0, firstPatience = 10.0

    weak var active: YappInputController?
    var showStatus: (String) -> Void = { _ in }

    private var composition: Composition?
    private var work: Task<Void, Never>?
    private var watch: Task<Void, Never>?
    private var microphone: Microphone?
    private var listener: Listener?
    /// Not inserted yet, in spoken order. The last one is still being spoken while `listener` exists.
    private var phrases: [Phrase] = []
    private var settling = false
    private var insertedAny = false
    private var listening = false
    private var finishing = false
    private let pill = Pill()

    private func open(onlyIn expected: String? = nil) -> Composition? {
        guard composition == nil else { log("start ignored: busy"); return nil }
        guard let client = active?.client() else { log("start FAILED: no active client"); return nil }
        let new = Composition(client)
        if let expected, expected != new.app { log("start refused: focus is in \(new.app)"); return nil }
        log("start app=\(new.app) selected=\(client.selectedRange())")
        composition = new
        watch = Task {
            for tick in 1... {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
                if new.userTookOver { return abandon("user took over") }
                guard listening, let listener else { continue }
                // Headset disconnected, or the microphone never delivered.
                if listener.starved > 3 { finishDictation("no audio from the microphone"); continue }
                let state = listener.state
                let patience = state.heardAnything ? Self.patience : Self.firstPatience
                pill.state.level = state.level
                pill.state.phase = state.silence > patience - 2 ? .closing : .listening
                if state.silence > patience { finishDictation("silence") }
                else if tick > Self.maxSeconds * 10 { finishDictation("too long") }
            }
        }
        return new
    }

    // MARK: Dictation

    func toggleDictation() {
        if listening { finishDictation("hotkey") }
        else if microphone != nil { abandon("stopped before the microphone was ready") }
        else { startDictation() }
    }

    private func startDictation() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            log("asking for microphone")
            NSApp.activate(ignoringOtherApps: true)
            return AVCaptureDevice.requestAccess(for: .audio) { log("microphone allowed=\($0)") }
        default: return log("start FAILED: microphone denied")
        }
        guard let composition = open() else { return }
        pill.show(on: composition.screen) { [weak self] in
            log("stop button")
            guard let self else { return }
            if listening { finishDictation("button") } else { abandon("stopped before the microphone was ready") }
        }
        let first = newPhrase()
        let listener = Listener(first: first) { Task { @MainActor in Streamer.shared.phraseEnded() } }
        self.listener = listener
        let microphone = Microphone { listener.feed($0) }
        self.microphone = microphone
        showStatus("⏳ Yapp")
        let pressed = ContinuousClock.now
        work = Task {
            do {
                try await microphone.start()
                guard self.microphone === microphone else { return }
                listening = true
                pill.state.phase = .listening
                showStatus("🔴 Yapp")
                log("listening after \(ContinuousClock.now - pressed) ms:\(microphone.steps)")
            } catch {
                log("dictation FAILED: \(error)")
                if self.microphone === microphone { abandon("error") }
            }
        }
    }

    private func newPhrase() -> Phrase {
        let phrase = Phrase()
        phrases.append(phrase)
        Task {
            do {
                try await phrase.start { text in
                    Task { @MainActor in
                        guard phrase.result == nil else { return } // finish() returns the full text
                        phrase.text = text
                        self.refresh()
                    }
                }
            } catch { log("Apple start FAILED: \(error)") }
        }
        return phrase
    }

    private var pending: String {
        let text = phrases.map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
        return text.isEmpty || !insertedAny ? text : " " + text
    }

    private func refresh() {
        guard let composition, !composition.userTookOver else { return }
        composition.show(pending)
    }

    /// The speaker paused: correct this phrase while listening to the next.
    private func phraseEnded() {
        guard !finishing, let listener, let phrase = phrases.last else { return }
        close(phrase, speech: listener.cut(next: newPhrase()))
    }

    private func close(_ phrase: Phrase, speech: Double) {
        phrase.result = Task { await phrase.finish(speech: speech) }
        guard !settling, let composition else { return }
        settling = true
        Task {
            while self.composition === composition, let first = phrases.first, let result = first.result {
                let text = await result.value
                guard self.composition === composition else { return }
                if composition.userTookOver { return abandon("user took over") }
                phrases.removeFirst()
                let spaced = text.isEmpty || !insertedAny ? text : " " + text
                insertedAny = insertedAny || !text.isEmpty
                composition.settle(spaced, rest: pending)
            }
            guard self.composition === composition else { return }
            settling = false
            if finishing { log("done app=\(composition.app)"); reset() }
        }
    }

    private func finishDictation(_ reason: String) {
        guard composition != nil, !finishing, let listener, let last = phrases.last else { return }
        log("finishing: \(reason)")
        finishing = true
        stopMicrophone()
        pill.state.phase = .fixing
        showStatus("✨ Yapp")
        let speech = listener.state.speech
        if speech >= 0.1 || !last.text.isEmpty { return close(last, speech: speech) }
        phrases.removeLast()
        last.cancel()
        if phrases.isEmpty { log("done"); reset() } // otherwise the phrases being corrected end it
    }

    private func stopMicrophone() {
        microphone?.stop() // waits its turn if the microphone is still opening
        microphone = nil
        listening = false
    }

    // MARK: Fake text, for testing insertion alone

    func streamFake(onlyIn expected: String? = nil) {
        guard let composition = open(onlyIn: expected) else { return }
        work = Task {
            for text in Self.partials {
                composition.show(text)
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled || composition.userTookOver { return }
            }
            try? await Task.sleep(for: .milliseconds(700))
            if Task.isCancelled || composition.userTookOver { return }
            composition.commit(Self.final)
            log("final app=\(composition.app)")
            reset()
        }
    }

    // MARK: Ending

    /// Focus is leaving: keep the text shown so far.
    func commitEarly(_ reason: String) {
        guard let composition else { return }
        if !composition.userTookOver { composition.commit() }
        abandon(reason)
    }

    private func abandon(_ reason: String) {
        log("stopped: \(reason)")
        stopMicrophone()
        for phrase in phrases where phrase.result == nil { phrase.cancel() }
        reset()
    }

    private func reset() {
        work?.cancel(); watch?.cancel()
        work = nil; watch = nil; composition = nil; finishing = false
        listener = nil; phrases = []; settling = false; insertedAny = false
        pill.hide()
        showStatus("Yapp?")
    }
}

@objc(YappInputController)
final class YappInputController: IMKInputController {
    override func activateServer(_ sender: Any!) {
        onMain {
            Streamer.shared.active = self
            log("activate app=\(client()?.bundleIdentifier() ?? "?")")
        }
    }
    override func deactivateServer(_ sender: Any!) {
        onMain {
            log("deactivate app=\(client()?.bundleIdentifier() ?? "?")")
            guard Streamer.shared.active === self else { return }
            Streamer.shared.commitEarly("deactivate")
            Streamer.shared.active = nil
        }
    }
    override func commitComposition(_ sender: Any!) {
        onMain { Streamer.shared.commitEarly("commitComposition") }
    }
    // Real keys always go straight to the app.
    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "Yapp?"
        let menu = NSMenu()
        menu.addItem(withTitle: "⌃⌥⌘Y: start / stop dictation", action: nil, keyEquivalent: "")
        menu.addItem(withTitle: "Stream Fake Text in 3 Seconds", action: #selector(streamSoon), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Enable Input Method…", action: #selector(enable), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Show Transcripts", action: #selector(showTranscripts), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Show Log", action: #selector(showLog), keyEquivalent: "").target = self
        statusItem.menu = menu
        Streamer.shared.showStatus = { [statusItem] in statusItem?.button?.title = $0 }

        // Carbon hot keys need no privacy permission.
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in
            onMain {
                log("hotkey pressed")
                Streamer.shared.toggleDictation()
            }
            return noErr
        }, 1, &spec, nil, nil)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_Y), UInt32(controlKey | optionKey | cmdKey),
            EventHotKeyID(signature: 0x59415050, id: 1), GetEventDispatcherTarget(), 0, &ref)

        DistributedNotificationCenter.default().addObserver(
            forName: .init("\(bundleID).selftest"), object: nil, queue: .main
        ) { _ in
            onMain { Streamer.shared.streamFake(onlyIn: "com.chaninlaw.YappSpikeClient") }
        }
        log("launched pid=\(getpid()) handler=\(installed) hotkey=\(status) trusted=\(AXIsProcessTrusted())")
        if CommandLine.arguments.contains("--enable") { enable() }
        Microphone.warmUp()
        Task {
            statusItem.button?.title = "Yapp…"
            let clock = ContinuousClock()
            do { log("models ready after \(try await clock.measure { try await FinalPass.shared.load() })") }
            catch { log("models FAILED, Apple only: \(error)") }
            statusItem.button?.title = "Yapp?"
        }
    }

    /// Asks macOS to enable this input method; macOS may show its own approval dialog.
    @objc func enable() {
        let filter = [kTISPropertyInputSourceID as String: bundleID] as CFDictionary
        guard let source = (TISCreateInputSourceList(filter, true)?.takeRetainedValue()
            as? [TISInputSource])?.first else { return log("enable FAILED: not registered") }
        NSApp.activate(ignoringOtherApps: true)
        log("enable=\(TISEnableInputSource(source)) select=\(TISSelectInputSource(source))")
    }

    /// Works without the hot key: pick this, then click into the app to test.
    @objc func streamSoon() {
        log("menu countdown")
        Task {
            try? await Task.sleep(for: .seconds(3))
            Streamer.shared.streamFake()
        }
    }

    @objc func showTranscripts() { NSWorkspace.shared.activateFileViewerSelecting([transcriptsURL]) }
    @objc func showLog() { NSWorkspace.shared.open(logURL) }
}

@main
enum Main {
    @MainActor static func main() {
        let arguments = CommandLine.arguments
        if arguments.count == 5, arguments[1] == "--check" {
            Task.detached {
                do { try await check(Array(arguments[2...])); exit(0) } catch { print("check FAILED:", error); exit(1) }
            }
            dispatchMain()
        }
        if arguments.count == 4, arguments[1] == "--check-phrases" {
            Task.detached {
                do { try await checkPhrases(Array(arguments[2...])); exit(0) } catch { print("check FAILED:", error); exit(1) }
            }
            dispatchMain()
        }
        if arguments.count == 3, arguments[1] == "--check-mic" {
            Task {
                do { try await checkMicrophone(arguments[2]); exit(0) } catch { print("check FAILED:", error); exit(1) }
            }
            NSApplication.shared.run()
        }
        let server = IMKServer(
            name: "YappSpike_1_Connection",
            bundleIdentifier: bundleID)
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        withExtendedLifetime((server, delegate)) { NSApplication.shared.run() }
    }
}
