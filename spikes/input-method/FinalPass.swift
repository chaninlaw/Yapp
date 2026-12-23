// After the user stops talking: Qwen3-ASR hears the whole recording again, a plain spelling map
// restores known terms, and Qwen3.5 4B fixes the rest. Everything runs on this Mac.
import AVFoundation
import TranscribeCpp

let supportURL = URL.applicationSupportDirectory.appending(path: "YappSpike", directoryHint: .isDirectory)

/// Microphone samples of one dictation, in memory only.
final class Recording: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []
    private var rate = 0.0

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        lock.withLock {
            rate = buffer.format.sampleRate
            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        }
    }

    /// Everything so far as one buffer.
    func buffer() -> AVAudioPCMBuffer? {
        lock.withLock {
            guard !samples.isEmpty,
                  let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
            else { return nil }
            buffer.frameLength = buffer.frameCapacity
            samples.withUnsafeBufferPointer {
                buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count)
            }
            return buffer
        }
    }

    /// 16 kHz mono, what the speech model expects.
    func pcm16k() throws -> [Float] {
        guard let source = buffer() else { return [] }
        let from = source.format, rate = from.sampleRate
        if rate == 16_000 {
            return Array(UnsafeBufferPointer(start: source.floatChannelData![0], count: Int(source.frameLength)))
        }
        let to = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let room = AVAudioFrameCount(Double(source.frameLength) * 16_000 / rate) + 1024
        let result = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room)!
        var given = false
        var failure: NSError?
        AVAudioConverter(from: from, to: to)!.convert(to: result, error: &failure) { _, status in
            status.pointee = given ? .endOfStream : .haveData
            defer { given = true }
            return given ? nil : source
        }
        if let failure { throw failure }
        return Array(UnsafeBufferPointer(start: result.floatChannelData![0], count: Int(result.frameLength)))
    }
}

actor FinalPass {
    static let shared = FinalPass()
    struct Output { let heard, other, text: String; let hearing, fixing: Duration }
    struct NotLoaded: Error {}

    private var session: Session?
    private var corrector: Corrector?

    /// Keeps both models in memory. Throws if a file is missing.
    func load() async throws {
        let models = supportURL.appending(path: "models")
        let session = try Model(path: models.appending(path: "Qwen3-ASR-1.7B-Q8_0.gguf").path).session()
        _ = try hear([Float](repeating: 0, count: 16_000), with: session) // compile GPU code now, not on first use
        let corrector = try Corrector(
            server: supportURL.appending(path: "llama/llama-server"),
            model: models.appending(path: "Qwen3.5-4B-Q4_K_M.gguf"))
        try await corrector.warmUp()
        (self.session, self.corrector) = (session, corrector)
    }

    func unload() { session = nil; corrector = nil }

    /// No language hint: "th" spells English sentences in Thai letters.
    private func hear(_ pcm: [Float], with session: Session) throws -> String {
        try session.run(pcm, options: RunOptions(vocabulary: techTerms)).text
            .replacingOccurrences(of: "<\\|.*?\\|>", with: "", options: .regularExpression) // the model sometimes leaks its end marker
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `apple` gives Apple's text for the same speech, or "" if it has none.
    func run(_ recording: Recording, apple: @Sendable () async -> String = { "" }) async throws -> Output {
        guard let session, let corrector else { throw NotLoaded() }
        let clock = ContinuousClock(), start = clock.now
        let heard = try hear(recording.pcm16k(), with: session)
        let hearing = clock.now - start
        let other = replaceThaiSpellings(in: await apple())
        let middle = clock.now
        let mapped = replaceThaiSpellings(in: heard)
        var fixed = (try? await corrector.fix(mapped, other: other)) ?? mapped
        // Thai has no full stop; the speech model adds one now and then.
        if fixed.hasSuffix("."), fixed.range(of: "[ก-๙]", options: .regularExpression) != nil { fixed.removeLast() }
        return Output(heard: heard, other: other, text: fixed, hearing: hearing, fixing: clock.now - middle)
    }
}

/// Qwen3.5 4B in a llama-server child process that only this process can use.
final class Corrector: Sendable {
    static let system = """
        You correct speech-to-text output from a Thai programmer who mixes Thai with English technical terms.
        Two recognizers heard the same speech. Both often write an English term in Thai letters or as a similar-sounding wrong word. A is usually better at English terms, B at ordinary Thai words.
        Rules:
        - Start from A. Use B to find out what was said where A makes no sense.
        - Restore English technical terms to their normal English spelling.
        - Fix a wrong word only when it sounds like the right one and the sentence needs it.
        - Never translate, rephrase, add or remove words. Keep all other Thai exactly as it is.
        - If nothing is wrong, copy A unchanged.
        - Reply with the corrected text only.
        Current app: Cursor (code editor). User's occupation: software developer.
        Likely terms: \(techTerms.joined(separator: ", "))
        """
    static let examples = [
        (pair("เปิดอิชชูใหม่ในกิตฮับให้ที", "เปิดอีกชูใหม่ในกิจฮับให้ที"), "เปิด issue ใหม่ใน GitHub ให้ที"),
        (pair("เย็นนี้กินข้าวที่ไนดี", "เย็นนี้กินข้าวที่ไหนดี"), "เย็นนี้กินข้าวที่ไหนดี"),
        (pair("ด็อกเกอร์คอนเทนเนอร์มันไม่ขึ้น", "ด็อกเตอร์คอนเทนเนอร์มันไม่ขึ้น"), "Docker container มันไม่ขึ้น"),
        (pair("swim package โหลดไม่ด้าย", "สวิงแพ็กเกจโหลดไม่ได้"), "Swift package โหลดไม่ได้"),
        (pair("open the settings page", "โอเพ่นเดอะเซตติ้งเพจ"), "open the settings page"),
    ]
    static func pair(_ a: String, _ b: String) -> String { "A: \(a)\nB: \(b)" }
    struct Failed: Error {}

    private let process = Process()
    private let leash = Pipe()
    private let base: URL
    private let key = UUID().uuidString

    init(server: URL, model: URL) throws {
        for file in [server, model] where !FileManager.default.fileExists(atPath: file.path) {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: file.path])
        }
        let port = Int.random(in: 20_000...60_000)
        base = URL(string: "http://127.0.0.1:\(port)")!
        // The shell waits on our pipe, so the server stops even if this process crashes.
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = [
            "-c", #""$0" "$@" & server=$!; cat >/dev/null; kill $server"#, server.path,
            "-m", model.path, "--host", "127.0.0.1", "--port", "\(port)", "-ngl", "99", "-c", "4096", "-np", "1",
        ]
        process.environment = ["LLAMA_API_KEY": key, "PATH": "/usr/bin:/bin"]
        process.standardInput = leash
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    deinit { try? leash.fileHandleForWriting.close() }

    func warmUp() async throws {
        for _ in 0..<240 {
            if let (_, reply) = try? await URLSession.shared.data(from: base.appending(path: "health")),
               (reply as? HTTPURLResponse)?.statusCode == 200 {
                _ = try await fix("สวัสดี") // fills the prompt cache
                return
            }
            guard process.isRunning else { break }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw Failed()
    }

    /// `text` is Qwen3-ASR's, `other` is Apple's. Prompt measured in ../refine-llm/two.py.
    func fix(_ text: String, other: String = "") async throws -> String {
        struct Message: Codable { let role, content: String }
        struct Body: Encodable {
            let messages: [Message]
            let temperature = 0, max_tokens = 400
            let chat_template_kwargs = ["enable_thinking": false]
        }
        struct Reply: Decodable { struct Choice: Decodable { let message: Message; let finish_reason: String }; let choices: [Choice] }
        guard !text.isEmpty else { return text }
        let shots = Self.examples.flatMap { [Message(role: "user", content: $0.0), Message(role: "assistant", content: $0.1)] }
        var request = URLRequest(url: base.appending(path: "v1/chat/completions"), timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(
            messages: [Message(role: "system", content: Self.system)] + shots + [Message(role: "user", content: Self.pair(text, other.isEmpty ? text : other))]))
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let choice = try JSONDecoder().decode(Reply.self, from: data).choices.first,
              choice.finish_reason == "stop" else { throw Failed() }
        let fixed = choice.message.content.trimmingCharacters(in: .whitespacesAndNewlines)
        // A correction keeps roughly the same length; anything else is the model misbehaving.
        guard !fixed.isEmpty, fixed.count < text.count * 2 + 20, fixed.count * 2 + 20 > text.count else { throw Failed() }
        return fixed
    }
}

/// YappSpike --check <folder of wav> <raw.json> <out.json>: the same path without a microphone or window,
/// and without Apple's text, so it scores lower than --check-phrases.
func check(_ arguments: [String]) async throws {
    let clock = ContinuousClock()
    print("models ready after", try await clock.measure { try await FinalPass.shared.load() })
    var raw: [String] = [], final: [String] = [], totals: [Duration] = []
    let files = try FileManager.default.contentsOfDirectory(at: URL(filePath: arguments[0]), includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
    for url in files {
        let file = try AVAudioFile(forReading: url), recording = Recording()
        while file.framePosition < file.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048)!
            try file.read(into: buffer)
            recording.append(buffer)
        }
        let output = try await FinalPass.shared.run(recording)
        raw.append(output.heard); final.append(output.text); totals.append(output.hearing + output.fixing)
        print(url.lastPathComponent, "hear", output.hearing, "fix", output.fixing, output.heard, " -> ", output.text)
    }
    totals.sort()
    print("total: median", totals[totals.count / 2], "p90", totals[totals.count * 9 / 10], "max", totals.last!)
    try JSONEncoder().encode(["prototype": raw]).write(to: URL(filePath: arguments[1]))
    try JSONEncoder().encode(["prototype | glossary": ["texts": final]]).write(to: URL(filePath: arguments[2]))
    await FinalPass.shared.unload()
}

/// YappSpike --check-phrases <folder of wav>: all files as one long dictation, cut at pauses.
/// Uses Apple too, like a dictation. The wait assumes speech in real time, with phrases corrected one
/// after another, and Apple done before Qwen3-ASR.
func checkPhrases(_ arguments: [String]) async throws {
    try await FinalPass.shared.load()
    var pauses = Pauses(), phrase = Phrase(), phrases: [String] = [], waits: [Double] = []
    var now = 0.0, free = 0.0
    try await phrase.start { _ in }
    func end() async throws {
        let speech = pauses.speech, spokenUntil = now - pauses.silence
        pauses.cut()
        guard speech >= 0.2 else { return }
        let text = await phrase.finish(speech: speech, keep: false)
        guard let output = phrase.output else { throw FinalPass.NotLoaded() }
        let cost = output.hearing + output.fixing
        free = max(now, free) + Double(cost.components.seconds) + Double(cost.components.attoseconds) / 1e18
        waits.append(free - spokenUntil)
        phrases.append(text)
        print(String(format: "%5.1fs speech %.1fs wait %.1fs  ", now, speech, free - spokenUntil) + text)
        print("    A: \(output.heard)\n    B: \(output.other)")
        phrase = Phrase()
        try await phrase.start { _ in }
    }
    let files = try FileManager.default.contentsOfDirectory(at: URL(filePath: arguments[0]), includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
    for url in files {
        let file = try AVAudioFile(forReading: url), rate = file.processingFormat.sampleRate
        while file.framePosition < file.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(rate / 10))!
            try file.read(into: buffer)
            phrase.feed(buffer)
            now += Double(buffer.frameLength) / rate
            if pauses.feed(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)), rate: rate) {
                try await end()
            }
        }
    }
    try await end()
    waits.sort()
    print(String(format: "%d phrases, wait after the last word: median %.1fs p90 %.1fs max %.1fs",
                 waits.count, waits[waits.count / 2], waits[waits.count * 9 / 10], waits.last!))
    try JSONEncoder().encode(phrases).write(to: URL(filePath: arguments[1]))
    await FinalPass.shared.unload()
}
