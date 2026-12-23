// refine pairs : fix mis-heard terms with the LLM built into macOS (Foundation Models).
// Streams {needsFix, text}; needsFix comes first so the app can react early.
import Foundation
import FoundationModels

let lexicon = [
    "commit", "push", "pull", "PR", "merge", "rebase", "branch", "main", "checkout", "deploy",
    "build", "test", "debug", "refactor", "function", "component", "re-render", "API", "server",
    "error", "query", "database", "cache", "review", "bug", "feature", "issue", "release",
]

@Generable
struct Swap {
    @Guide(description: "The misheard words, copied exactly from the sentence")
    let heard: String
    @Guide(description: "The term the speaker meant", .anyOf(lexicon))
    let meant: String
}

@Generable
struct Fix {
    @Guide(description: "true if the sentence contains a misheard technical term")
    let needsFix: Bool
    @Guide(description: "Only the misheard terms. Empty when needsFix is false", .maximumCount(4))
    let swaps: [Swap]
}

let prompt = """
    You find misheard technical terms in speech-to-text output. The speaker is a Thai \
    software developer using the app Terminal, speaking Thai mixed with English terms. \
    The recognizer writes an English term as similar-sounding wrong words, or spells it in Thai.
    For each one, copy the wrong words and choose the term that sounds most alike.
    Ordinary Thai words are correct. Most sentences about daily life need no change.
    Example: ช่วยพูลโค้ดแล้วเช็กเอาต์ฟีเจอร์ -> พูล=pull, เช็กเอาต์=checkout, ฟีเจอร์=feature
    Example: วันนี้กินข้าวที่ไหนดี -> needsFix false
    """

// What Apple's recognizer returned for the recordings, and what was meant.
let cases = [
    ("อยากให้ Commute push แล้วเปิดผู้ร", "อยากให้ commit push แล้วเปิด PR"),
    ("ช่วย react ฟังก์ชันนี้แล้วเขียนเทสต์เพิ่มให้หน่อย", "ช่วย refactor function นี้แล้วเขียน test เพิ่มให้หน่อย"),
    ("Dept ขึ้นเซิร์ฟเวอร์แล้วเอพีไอมัน Error", "deploy ขึ้น server แล้ว API มัน error"),
    ("March บานนี้เข้าเมลได้เลย", "merge branch นี้เข้า main ได้เลย"),
    ("ช่วยรีวิวพีอาร์นี้ให้หน่อย", "ช่วย review PR นี้ให้หน่อย"),
    ("Company leader บ่อยเกินไป", "component นี้ re-render บ่อยเกินไป"),
    ("Kelly Data ช้ามากช่วยใส่ Cash อยู่", "query database ช้ามาก ลองใส่ cache ดู"),
    ("พรุ่งนี้บ่ายสองประชุมที่ออฟฟิศนะ", "พรุ่งนี้บ่ายสองประชุมที่ออฟฟิศนะ"),
    ("นี่เบสจากเมนแล้วค่อย push", "rebase จาก main แล้วค่อย push"),
]

@main
enum Main {
    static func main() async {
        let model = SystemLanguageModel.default
        guard model.isAvailable else { print(model.availability); exit(1) }
        let clock = ContinuousClock()
        for (heard, meant) in cases {
            let session = LanguageModelSession(model: model, instructions: prompt)
            session.prewarm()
            try? await Task.sleep(for: .seconds(1)) // the user is still speaking
            let start = clock.now
            var decided: Duration?
            var result = heard, pairs = ""
            do {
                var fix: Fix?
                let stream = session.streamResponse(
                    to: heard, generating: Fix.self, options: .init(sampling: .greedy))
                for try await part in stream {
                    if decided == nil, part.content.needsFix != nil { decided = clock.now - start }
                    fix = try? Fix(part.rawContent)
                }
                for swap in fix?.swaps ?? [] {
                    pairs += " [\(swap.heard)=\(swap.meant)]"
                    result = result.replacingOccurrences(of: swap.heard, with: " \(swap.meant) ")
                }
                pairs = "\(fix?.needsFix as Any)" + pairs
            } catch { pairs = "ERROR \(error)" }
            print("\nheard \(heard)\nmeant \(meant)\ngot   \(result)\n     \(pairs)\nfield1 \(decided.map { "\($0)" } ?? "-") total \(clock.now - start)")
        }
    }
}
