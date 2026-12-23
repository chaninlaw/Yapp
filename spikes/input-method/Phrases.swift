// Cuts continuous speech into phrases at pauses, so each one is corrected while the next is spoken.
import AVFoundation

/// Finds pauses from loudness alone, in 20 ms steps.
struct Pauses {
    static let pause = 0.7
    /// After `long` seconds of speech without a pause, a shorter gap is enough.
    static let long = 10.0, shortPause = 0.3

    /// Seconds of speech since the last cut, and of silence since the last speech.
    private(set) var speech = 0.0, silence = 0.0
    private(set) var heardAnything = false
    private(set) var level: Float = 0
    private var floor: Float = 0.001

    /// True when the phrase should end here.
    mutating func feed(_ samples: UnsafeBufferPointer<Float>, rate: Double) -> Bool {
        let step = Int(rate / 50)
        for start in stride(from: 0, to: samples.count, by: step) {
            let frame = samples[start..<min(start + step, samples.count)]
            level = (frame.reduce(0) { $0 + $1 * $1 } / Float(frame.count)).squareRoot()
            // Background noise: falls at once, rises about 5% a second.
            floor = max(0.0003, min(level, floor * 1.001))
            if level > max(0.004, floor * 4) {
                speech += Double(frame.count) / rate
                silence = 0
            } else { silence += Double(frame.count) / rate }
        }
        if speech >= 0.2 { heardAnything = true }
        return speech >= 0.2 && silence >= (speech > Self.long ? Self.shortPause : Self.pause)
    }

    mutating func cut() { speech = 0 }
}

/// One stretch of speech: its samples and Apple's live guess.
final class Phrase: @unchecked Sendable {
    let recording = Recording()
    private let recognizer = Recognizer(terms: techTerms)
    private let lock = NSLock()
    private var ready = false
    @MainActor var text = ""
    /// Set once the phrase has ended; gives the text to insert.
    @MainActor var result: Task<String, Never>?

    func start(onUpdate: @escaping @Sendable (String) -> Void) async throws {
        try await recognizer.start(onUpdate: onUpdate)
        lock.withLock {
            // Speech that arrived while the recognizer was starting.
            if let early = recording.buffer() { recognizer.feed(early) }
            ready = true
        }
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            recording.append(buffer)
            if ready { recognizer.feed(buffer) }
        }
    }

    private(set) var output: FinalPass.Output?

    func finish(speech: Double, keep: Bool = true) async -> String {
        let listening = Task { [recognizer] in
            do { return try await recognizer.finish() } catch { log("Apple finish FAILED: \(error)"); return "" }
        }
        var final: FinalPass.Output?
        do { final = try await FinalPass.shared.run(recording) { await listening.value } } catch { log("final pass FAILED: \(error)") }
        let apple = await listening.value
        output = final
        // A click or a breath: Apple heard no words, and the second model may imagine some.
        var text = apple.isEmpty && speech < 0.5 ? "" : final?.text ?? apple
        // On short or unclear sounds the second model may answer in Chinese or Japanese.
        // The corrector then makes up Thai from it, so check what was heard too.
        if ((final?.heard ?? "") + text).range(of: #"[\p{Han}\p{Hiragana}\p{Katakana}]"#, options: .regularExpression) != nil {
            log("second model used another script: kept Apple's text")
            text = apple
        }
        guard keep else { return text }
        append("\(apple)\t\(final?.heard ?? "")\t\(text)", to: transcriptsURL)
        if let final { log(String(format: "phrase speech=%.1fs", speech) + " hear=\(final.hearing) fix=\(final.fixing)") }
        return text
    }

    func cancel() { Task { await recognizer.cancel() } }
}

/// Receives microphone audio on the audio thread and hands it to the current phrase.
final class Listener: @unchecked Sendable {
    private let lock = NSLock()
    private var pauses = Pauses()
    private var phrase: Phrase
    private var cutting = false
    private var lastAudio = ContinuousClock.now
    private let onPause: @Sendable () -> Void

    init(first: Phrase, onPause: @escaping @Sendable () -> Void) {
        phrase = first
        self.onPause = onPause
    }

    /// Seconds since the microphone last delivered anything, silence included.
    var starved: Double { lock.withLock { (ContinuousClock.now - lastAudio) / .seconds(1) } }
    var state: Pauses { lock.withLock { pauses } }

    func feed(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
        let paused = lock.withLock {
            lastAudio = .now
            phrase.feed(buffer)
            guard pauses.feed(samples, rate: buffer.format.sampleRate), !cutting else { return false }
            cutting = true
            return true
        }
        if paused { onPause() }
    }

    /// Later audio goes to `next`. Returns the seconds of speech in the phrase that ended.
    func cut(next: Phrase) -> Double {
        lock.withLock {
            defer { pauses.cut(); phrase = next; cutting = false }
            return pauses.speech
        }
    }
}
