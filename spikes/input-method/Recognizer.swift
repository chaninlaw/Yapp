// One Utterance through Apple's on-device DictationTranscriber.
import AVFoundation
import Speech

let techTerms = [
    "commit", "push", "pull", "PR", "pull request", "merge", "rebase", "branch", "checkout",
    "repo", "deploy", "build", "test", "debug", "refactor", "function", "component", "state",
    "props", "hook", "API", "endpoint", "request", "response", "database", "query", "migration",
    "schema", "cache", "server", "client", "frontend", "backend", "Docker", "container", "log",
    "error", "bug", "fix", "feature", "review", "issue", "release", "version", "package",
    "import", "async", "await", "array", "string", "object", "type", "interface", "terminal",
    "Cursor", "VS Code", "Slack", "GitHub", "Swift", "React", "TypeScript", "Claude",
]

final class Recognizer: @unchecked Sendable {
    private let transcriber = DictationTranscriber(
        locale: Locale(identifier: "th_TH"), preset: .progressiveShortDictation)
    private let analyzer: SpeechAnalyzer
    private let terms: [String]
    private var converter: AnalyzerInputConverter!
    private let input: AsyncStream<AnalyzerInput>
    private let feedInput: AsyncStream<AnalyzerInput>.Continuation
    private var reading: Task<String, any Error>?

    init(terms: [String]) {
        self.terms = terms
        analyzer = SpeechAnalyzer(modules: [transcriber])
        (input, feedInput) = AsyncStream.makeStream()
    }

    /// Asks macOS for the Thai model if it is missing. Downloads from Apple, once.
    static func installModelIfNeeded() async throws -> Bool {
        let probe = DictationTranscriber(
            locale: Locale(identifier: "th_TH"), preset: .progressiveShortDictation)
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [probe])
        else { return false }
        try await request.downloadAndInstall()
        return true
    }

    /// `onUpdate` receives everything heard so far, including provisional words.
    func start(onUpdate: @escaping @Sendable (String) -> Void) async throws {
        converter = try await AnalyzerInputConverter.converter(compatibleWith: [transcriber])
        if !terms.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = terms
            try await analyzer.setContext(context)
        }
        reading = Task { [transcriber] in
            var settled = "", provisional = ""
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                if result.isFinal { settled += text; provisional = "" } else { provisional = text }
                onUpdate(settled + provisional)
            }
            return settled + provisional
        }
        try await analyzer.start(inputSequence: input)
    }

    /// Call from one thread at a time, after `start`.
    func feed(_ buffer: AVAudioPCMBuffer) {
        for piece in (try? converter.convert(buffer, at: nil)) ?? [] { feedInput.yield(piece) }
    }

    /// Call once no more buffers will arrive.
    func finish() async throws -> String {
        for piece in (try? converter?.flush()) ?? [] { feedInput.yield(piece) }
        feedInput.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        return try await reading?.value ?? ""
    }

    func cancel() async {
        feedInput.finish()
        reading?.cancel()
        await analyzer.cancelAndFinishNow()
    }
}
