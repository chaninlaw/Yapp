# Development notes

Last updated 2026-12-23. Update this file when a finding changes the picture. Measurements belong in `research/`, decisions in `adr/`.

## Where the project stands

Research and prototypes. A working input method dictates Thai mixed with English into other apps. The real app has not been started.

| | Goal | Prototype |
|---|---|---|
| English words right in Thai speech | 90% | 77% (91/118, 30 sentences scored two ways, one speaker) |
| Correction time after a pause | p50 1 s, p90 1.5 s | roughly 0.7-3 s, on a busy Mac |
| Opening the microphone | feels instant | 0.05-0.18 s in the last live test |
| Languages | any that the models support | Thai with English only |

## How the prototype works

`spikes/input-method`, started with Control+Option+Command+Y:

1. Open the microphone (`Microphone.swift`) and show a floating control with a stop button (`Pill.swift`).
2. Apple's recognizer shows Live Text while the user speaks (`Recognizer.swift`).
3. A pause of 0.7 s ends a Phrase (`Phrases.swift`). The next one is already being recorded.
4. Qwen3-ASR hears the Phrase again. Known Thai spellings of English terms are replaced in both Transcripts (`Spellings.swift`).
5. Qwen3.5 4B gets both Transcripts and returns the corrected Phrase, which replaces the Live Text (`FinalPass.swift`).
6. Dictation ends after 5 s of silence, on the shortcut, or with the stop button.

`./build.sh install` builds and installs it. It needs macOS 27, `spikes/local-stt/vendor` (see the README there), and in `~/Library/Application Support/YappSpike/`:

- `models/Qwen3-ASR-1.7B-Q8_0.gguf` and `models/Qwen3.5-4B-Q4_K_M.gguf`
- `llama/`, a llama.cpp release that contains `llama-server` (tested with b13642)

`YappSpike --check-phrases <folder of wav> <out.json>` runs the whole path on recordings, without a microphone.

## Making it work for every language

The direction is in [ADR 0005](adr/0005-user-chooses-spoken-languages.md). These parts work only for Thai with English today:

| Part | Now | Needed |
|---|---|---|
| Apple recognizer | `th_TH` in the code | the user's Spoken Language |
| LLM prompt and examples | describe a Thai programmer | built from the Spoken Languages, with tested examples per pair |
| Spelling map | Thai spellings of English terms | a map per pair, or none |
| Guard against wrong scripts | rejects Chinese and Japanese characters | reject only scripts outside the Spoken Languages. **As it stands it would break Chinese and Japanese** |
| Full stop removal | Thai rule | a rule per language |
| Joining Phrases | adds a space | no space for Chinese and Japanese |
| Lexicon | 62 programming terms | terms the user can add, not only for programmers |
| Test sentences and scoring | Thai and English | a set per language or pair, spoken by native speakers |

**Model coverage.** On macOS 27.3 Apple's `DictationTranscriber` lists 33 languages. Qwen3-ASR lists 30. They share 27: Arabic, Cantonese, Chinese, Czech, Danish, Dutch, English, Finnish, French, German, Greek, Hindi, Hungarian, Indonesian, Italian, Japanese, Korean, Malay, Polish, Portuguese, Romanian, Russian, Spanish, Swedish, Thai, Turkish, Vietnamese. The Qwen3-ASR list comes from copies of its model card and should be checked against the original. Being on a list says nothing about quality with a second language mixed in.

## Lessons so far

- **Do not open the microphone with `AVAudioEngine`.** With AirPods it waits 3 s for a format change that never comes. `AVCaptureSession` does not.
- **Use audio once at launch.** The first use in a process can wait 2.5 s for a macOS service to start.
- **Time each method in a fresh process.** Running several in one process hid that second delay.
- **Test a prompt on more than one cut of the audio.** One prompt gained words on whole sentences and lost them on Phrases.
- **Tell the LLM that both recognizers misspell terms.** Told to trust one for Thai, it stopped restoring English terms.
- **A short word in the spelling map can match inside a longer one**, as main did inside deployment.
- **On unclear sounds Qwen3-ASR may answer in Chinese**, and the LLM then makes up a sentence from it.
- **Avoid `MainActor.assumeIsolated` in InputMethodKit callbacks.** It crashed there on macOS 27.3.

## Open questions

- How to reach 90%. Remaining errors are mostly words that both recognizers mishear, such as "merge conflict" and "authentication". Next: collect frequent mistakes from daily use for the Lexicon.
- Correction time on a Mac that is not busy, and on Macs with less memory.
- The LLM drops words the speaker repeats. Filler sounds are kept.
- Which model to recommend for which language, and how to avoid a 5 GB download for people who do not need it.
- macOS 26 support: `AnalyzerInputConverter` needs macOS 27.
- Is 5 s of silence the right limit?
- Not tested: Cursor, VS Code, Slack, iTerm2, full-screen terminal programs.
- What to insert when the user moves to another app in the middle of a Phrase.

## Privacy rules for this repo

Recordings, live transcripts, models and keys never go into the repo. The test sentences were written for testing.
