// refine : fix mis-heard terms with the LLM built into macOS (Foundation Models).
// Streams {needsFix, text}; needsFix comes first so the app can react early.
import Foundation
import FoundationModels

@Generable
struct Fix {
    @Guide(description: "true if any word was misheard and must change")
    let needsFix: Bool
    @Guide(description: "The corrected sentence. Same as the input when needsFix is false")
    let text: String
}

func instructions(app: String, job: String) -> String {
    """
    You correct speech-to-text output. The speaker is a Thai \(job) using the app \(app). \
    They speak Thai mixed with English technical terms. The recognizer often writes an \
    English term as a similar-sounding wrong word, in Thai or English.
    Replace only misheard technical terms, and write them in English. \
    Keep every other Thai word exactly as it is. Do not translate, answer or rephrase.
    Examples:
    ช่วยพูลโค้ดล่าสุดมาก่อน -> ช่วย pull code ล่าสุดมาก่อน
    วันนี้กินข้าวที่ไหนดี -> unchanged
    """
}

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
        print("availability:", model.availability, "| Thai:", model.supportsLocale(Locale(identifier: "th_TH")))
        guard model.isAvailable else { exit(1) }
        let clock = ContinuousClock()
        for (heard, meant) in cases {
            let session = LanguageModelSession(
                model: model, instructions: instructions(app: "Terminal", job: "software developer"))
            let start = clock.now
            var decided: Duration?
            var last = ""
            do {
                for try await part in session.streamResponse(
                    to: heard, generating: Fix.self, options: .init(sampling: .greedy)) {
                    if decided == nil, part.content.needsFix != nil { decided = clock.now - start }
                    last = "\(part.content.needsFix.map(String.init) ?? "?") \(part.content.text ?? "")"
                }
            } catch { last = "ERROR \(error)" }
            print("\nheard  \(heard)\nmeant  \(meant)\ngot    \(last)\nfield1 \(decided.map { "\($0)" } ?? "-")  total \(clock.now - start)")
        }
    }
}
