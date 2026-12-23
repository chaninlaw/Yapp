// Runs one speech model over a folder of recordings, with and without a term list.
// usage: local-stt <model.gguf> <folder of wav> [term,term,...] [only this variant]
import AVFoundation
import TranscribeCpp

func load(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)  // the converted copies are 16 kHz mono
    precondition(file.fileFormat.sampleRate == 16_000 && file.fileFormat.channelCount == 1)
    let buffer = AVAudioPCMBuffer(
        pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}

setlinebuf(stdout)
let args = CommandLine.arguments
let terms = args.count > 3 ? args[3].split(separator: ",").map(String.init) : []
// The terms the ten test sentences really contain: a best case, not a realistic list.
let exact = [
    "commit", "push", "PR", "refactor", "function", "test", "deploy", "server", "API", "error",
    "merge", "branch", "main", "review", "component", "re-render", "query", "database", "cache",
    "rebase",
]
let context = "A Thai software developer dictating in a code editor, mixing Thai with English programming terms."
let clips = try FileManager.default
    .contentsOfDirectory(at: URL(fileURLWithPath: args[2]), includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
    .map { ($0.lastPathComponent, try load($0)) }
let clock = ContinuousClock()

// Scoped so the model is released before exit; Metal aborts otherwise.
do {
    var model: Model!
    let loaded = try clock.measure { model = try Model(path: args[1]) }
    let session = try model.session()
    print("loaded \(model.variant) on \(model.backend) in \(loaded), vocabulary \(model.supports(.vocabulary))")
    _ = try session.run(clips[0].1)  // warm up

    let variants: [(String, RunOptions)] = [
        ("auto", RunOptions()),
        ("th", RunOptions(language: "th")),
        ("auto+terms", RunOptions(vocabulary: terms)),
        ("th+terms", RunOptions(language: "th", vocabulary: terms)),
        ("auto+exact", RunOptions(vocabulary: exact)),
        ("th+exact", RunOptions(language: "th", vocabulary: exact)),
    ] + (!model.supports(.contextPrompt) ? [] : [
        ("auto+context", RunOptions(prompt: context)),
        ("auto+context+terms", RunOptions(vocabulary: terms, prompt: context)),
    ])
    for (name, options) in variants where args.count < 5 || args[4] == name {
        print("\n== \(name)")
        for (clip, pcm) in clips {
            var text = ""
            let took = clock.measure {
                do { text = try session.run(pcm, options: options).text }
                catch { text = "FAILED \(String(describing: error).prefix(160))" }
            }
            let seconds = Double(took.components.attoseconds) / 1e18 + Double(took.components.seconds)
            print(String(format: "%@ audio %.1fs took %.2fs  ", clip, Double(pcm.count) / 16_000, seconds) + text)
        }
    }
}
