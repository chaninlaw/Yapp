// experiment <audio>... : compare Apple-only ways to bias recognition on the same files.
// Build together with Recognizer.swift and Spellings.swift.
import AVFoundation
import Speech

let latin = Array(Set(techTerms + ["main", "re-render"])).sorted()
let thai = thaiSpellings.values.flatMap { $0 }.sorted()

func transcribe(
    _ path: String, locale: String = "th_TH", terms: [String] = [],
    hints: Set<DictationTranscriber.ContentHint> = []
) async -> String {
    do {
        let base = DictationTranscriber.Preset.progressiveShortDictation
        let transcriber = DictationTranscriber(
            locale: Locale(identifier: locale), contentHints: base.contentHints.union(hints),
            transcriptionOptions: base.transcriptionOptions, reportingOptions: [],
            attributeOptions: [])
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        if !terms.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = terms
            try await analyzer.setContext(context)
        }
        async let text = transcriber.results.reduce(into: "") { $0 += String($1.text.characters) }
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        if let end = try await analyzer.analyzeSequence(from: file) {
            try await analyzer.finalizeAndFinish(through: end)
        } else { await analyzer.cancelAndFinishNow() }
        return try await text
    } catch { return "ERROR \(error)" }
}

/// Generic carrier phrases only; none of the test sentences.
func customModel(weight: Double) async throws -> SFSpeechLanguageModel.Configuration {
    let folder = URL(fileURLWithPath: "build/lm", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let data = SFCustomLanguageModelData(
        locale: Locale(identifier: "th_TH"), identifier: "com.chaninlaw.yapp.lm", version: "1")
    for term in latin {
        for phrase in [term, "ช่วย \(term) ให้หน่อย", "\(term) นี้", "เอา \(term) ขึ้นก่อน",
                       "แล้ว \(term)", "ลอง \(term) ดู", "\(term) มันพัง"] {
            data.insert(phraseCount: .init(phrase: phrase, count: 100))
        }
    }
    let asset = folder.appending(path: "data.bin")
    try await data.export(to: asset)
    let configuration = SFSpeechLanguageModel.Configuration(
        languageModel: folder.appending(path: "lm"), vocabulary: folder.appending(path: "vocab"),
        weight: NSNumber(value: weight))
    try await SFSpeechLanguageModel.prepareCustomLanguageModel(
        for: asset, configuration: configuration, ignoresCache: true)
    return configuration
}

@main
enum Main {
    static func main() async {
        print("Thai phonemes for custom pronunciations:",
              SFCustomLanguageModelData.supportedPhonemes(locale: Locale(identifier: "th_TH")).count,
              "| en_US:", SFCustomLanguageModelData.supportedPhonemes(locale: Locale(identifier: "en_US")).count)
        var hint: DictationTranscriber.ContentHint?
        do { hint = .customizedLanguage(modelConfiguration: try await customModel(weight: 0.8)) }
        catch { print("custom language model FAILED:", error) }
        for path in CommandLine.arguments.dropFirst() {
            print("\n" + (path as NSString).lastPathComponent)
            print("  latin  ", await transcribe(path, terms: latin))
            print("  thai   ", await transcribe(path, terms: thai))
            print("  both   ", await transcribe(path, terms: Array((latin + thai).prefix(100))))
            print("  short  ", await transcribe(path, terms: latin, hints: [.shortForm]))
            if let hint { print("  custom ", await transcribe(path, terms: latin, hints: [hint])) }
            print("  en_US  ", await transcribe(path, locale: "en_US", terms: latin))
        }
    }
}
