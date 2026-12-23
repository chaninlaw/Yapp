import Foundation

// Thai spellings a listener might write for each term.
let thaiSpellings: [String: [String]] = [
    "commit": ["คอมมิต", "คอมมิท"], "push": ["พุช"], "pull": ["พูล"], "PR": ["พีอาร์"],
    "merge": ["เมิร์จ", "เมิร์ช"], "rebase": ["รีเบส"], "branch": ["บรานช์", "แบรนช์"],
    "main": ["เมน"], "checkout": ["เช็กเอาต์"], "deploy": ["ดีพลอย"], "build": ["บิลด์"],
    "test": ["เทสต์", "เทส"], "debug": ["ดีบัก"], "refactor": ["รีแฟกเตอร์", "รีแฟคเตอร์"],
    "function": ["ฟังก์ชัน"], "component": ["คอมโพเนนต์"], "re-render": ["รีเรนเดอร์"],
    "API": ["เอพีไอ"], "database": ["ดาต้าเบส"], "query": ["คิวรี", "คิวรี่"],
    "cache": ["แคช"], "server": ["เซิร์ฟเวอร์"], "error": ["เออเรอร์"], "review": ["รีวิว"],
    "bug": ["บั๊ก"], "feature": ["ฟีเจอร์"], "issue": ["อิชชู"], "release": ["รีลีส"],
]

/// Longest spelling first, so คอมโพเนนต์ is never cut by a shorter one.
private let spellingPairs = thaiSpellings
    .flatMap { term, spellings in spellings.map { (thai: $0, term: term) } }
    .sorted { $0.thai.count > $1.thai.count }

/// Stops "เมน" (main) from matching in "เมนต์": no vowel or tone mark, or silent consonant, may follow.
private let notInsideWord = "(?![\u{0E31}\u{0E34}-\u{0E3A}\u{0E47}-\u{0E4E}]|[ก-ฮ]\u{0E4C})"

/// Same result as spikes/refine-llm/mapping.py.
func replaceThaiSpellings(in text: String) -> String {
    spellingPairs
        .reduce(text) {
            $0.replacingOccurrences(of: $1.thai + notInsideWord, with: " \($1.term) ", options: .regularExpression)
        }
        .replacingOccurrences(of: " +", with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}
