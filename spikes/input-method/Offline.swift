// offline <audio>... : transcribe files with and without the term list. No microphone.
import AVFoundation

@main
enum Main {
    static func transcribe(_ path: String, terms: [String]) async throws -> String {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let recognizer = Recognizer(terms: terms)
        try await recognizer.start { _ in }
        while file.framePosition < file.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096)!
            try file.read(into: buffer)
            if buffer.frameLength == 0 { break }
            recognizer.feed(buffer)
        }
        return try await recognizer.finish()
    }
    static func main() async throws {
        print("model installed now:", try await Recognizer.installModelIfNeeded())
        for path in CommandLine.arguments.dropFirst() {
            print((path as NSString).lastPathComponent)
            print("  plain:", try await transcribe(path, terms: []))
            print("  terms:", try await transcribe(path, terms: techTerms))
        }
    }
}
