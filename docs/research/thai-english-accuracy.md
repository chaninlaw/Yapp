# Thai + English term accuracy: Apple vs local Whisper (2026-12-23)

Ten sentences (`spikes/input-method/sentences.txt`), one speaker, one take, Bluetooth microphone at 24 kHz, Apple M4. Everything ran on this Mac. Counted by hand on sentences 1-9, which contain 23 technical terms (sentence 10 is English only). Small sample: treat differences of one or two terms as noise.

| Engine | Term in Latin script | Plus terms heard correctly but spelled in Thai |
|---|---|---|
| Apple `DictationTranscriber`, Latin term list | 8/23 (35%) | 14/23 (61%) |
| Whisper large-v3-turbo, prompt with terms | 14/23 (61%) | 15/23 (65%) |

Target is 90%. The term list and the prompt both contained every tested term, so these are best cases.

- **Apple:** term list helps ("Commute" -> commit, "react" -> refactor). Adding Thai spellings fixed re-render but turned Deploy back into Thai. `.shortForm` changed nothing. Ordinary Thai is good. Result 0.02-0.07 s after stopping.
- **Whisper:** better at terms, worse at ordinary Thai (misspellings, one repeated phrase that was never said). About 1.5 s per sentence with whisper.cpp, above the 1 s goal.
- **Both failed:** branch, component, query, database, cache, rebase. Sentence 7 failed everywhere, so the audio itself is a suspect.
- **English only:** neither got "fix the bug and run the tests again" right.
- **Custom language model:** inconclusive. Building one failed for Thai and also for the English control, so the setup is at fault, not proven to be the language. Custom pronunciations are not available: Thai has 0 supported phonemes (en_US has 79).
- **Microphone:** opened with `AVAudioEngine` it takes about 3 s to start. That is the engine, not Bluetooth (see "Opening the microphone"). The recognizer takes 0.07 s.

## Correcting with Apple's built-in LLM (2026-12-23)

Foundation Models on macOS 27.3, on nine misheard sentences (mostly recognizer output *without* the term list, so harder than the real pipeline). Greedy sampling, one run each. Code: `spikes/input-method/Refine.swift`, `RefinePairs.swift`.

| Variant | Sentences fully right | Total time |
|---|---|---|
| `{needsFix, text}`: rewrite the sentence | 0/9 | 0.5-0.8 s (first call 3.5 s) |
| `{needsFix, swaps}`: word pairs limited to the term list | 1/9 (the one that needed no change) | 0.8-1.5 s |

- **Not usable for this.** Rewriting translated Thai to English and damaged correct words. Word pairs turned correct words into wrong terms (push -> commit, Cash -> commit).
- `needsFix` was often wrong or contradicted the second field.
- Streaming gave little: `needsFix` arrived 0-0.3 s before the end.
- Thai is not a supported language. The model also needs Siri set to a supported language, so users with Thai Siri do not have it.

## Fun-ASR MLT Nano (2026-12-23)

Same ten recordings, `Fun-ASR-MLT-Nano-2512` Q8_0 (891 MB) through `transcribe.cpp` v0.6.0 on the M4 GPU. Code: `spikes/local-stt`. One run each, hand counted, letter case ignored. "p r" and "a p i" count as spelled differently, not as Latin.

| Language / term list | Term in Latin script | Plus heard correctly but spelled differently |
|---|---|---|
| auto / none | 9/23 (39%) | 17/23 (74%) |
| Thai / none | 7/23 (30%) | 16/23 (70%) |
| auto / 62 general terms | 8/23 (35%) | 13/23 (57%) |
| Thai / 62 general terms | 10/23 (43%) | 12/23 (52%) |
| auto / only the 20 spoken terms | 14/23 (61%) | 16/23 (70%) |
| Thai / only the 20 spoken terms | 17/23 (74%) | 17/23 (74%) |

- **Speed:** 0.15-0.45 s per sentence once loaded, inside the goal. Loading took about 5 s, so the app must keep the model loaded. No streaming: text appears only after speech ends.
- **A long term list hurts.** On sentence 4 the model recited the list until the engine stopped it, and in others it inserted terms nobody said. The 20-term rows are a best case: an app cannot know the terms in advance. The 62-term list lacks `main` and `re-render`.
- **Best realistic setup:** no list, then map Thai spellings to terms (คอมมิท -> commit) in plain code. The 74% is the ceiling for that; the mapping was not run on this output.
- **Ordinary Thai:** sentence 8 was wrong in every variant. English sentence 10 came out as "Fake the bug" without a list, and one letter off (test/tests) with one.
- **Still missed without a list:** rebase, branch, component, query, database.
- **Licence:** FunASR Model License 1.1. Allows use, modification and sharing with attribution, but contains "reference and learning purposes" wording and no explicit commercial grant. Read it properly before shipping.

### Where model and language data comes from

T3 Code and Handy use `@handy-computer/models` (npm, MIT): each model's download address, checksum, size, licence and measured error per language, plus a function that recommends models for given languages. Thai error on FLEURS (Thai only, no English mixed in): Qwen3-ASR-1.7B 6.89, Fun-ASR MLT Nano 7.28, Whisper large-v3 8.78, Qwen3-ASR-0.6B 8.81, Whisper large-v3-turbo 13.15.

## Correcting with a small local LLM: Qwen3.5 2B and 4B (2026-12-23)

Pipeline: recording -> Apple (62-term list) or Fun-ASR (no list) -> raw text -> LLM -> final text. Qwen3.5 Q4_K_M GGUF on llama.cpp b13642, M4 GPU, thinking off, temperature 0, JSON output `{needs_fix, text}`, prompt with app, occupation, four examples and the 62 general terms. One run each. Latin terms out of 23, letter case ignored, counted by script. Code: `spikes/refine-llm`.

| Step after speech recognition | Apple | Fun-ASR | Added time, median (max) |
|---|---|---|---|
| Nothing | 7 | 9 | 0 |
| Qwen3.5 2B | 9 | 11 | 0.42-0.45 s (0.54) |
| Qwen3.5 4B | 14 | 15 | 0.84-0.85 s (1.01) |
| Spelling map in plain code, no LLM | 14 | 15 | not measured, plain text replacement |
| Spelling map, then 4B | 17 (74%) | 17 (74%) | 0.79-0.84 s (0.96) |

- **The spelling map alone matches 4B.** The map was written by us with these terms in mind, so its score is a best case.
- **What 4B adds:** March บาน -> Merge branch, Cash -> Cache, รีเอ็นเดอร์ -> re-render, p r -> PR.
- **What nothing fixes:** Company leader / คอมพูดอัน (component), Kelly (query), d b เจ็ด men (rebase จาก main). The sound is already lost in the raw text.
- **Damage:** no correct term was lost in raw text by the script's count, but the LLMs did change other words. 2B translated one already correct sentence to English and, without the term list, turned พีอาร์ into โปรเจกต์. 4B left all ten correct sentences alone, but on misheard ones added a word (นี่เป็น base) and guessed wrong (นี่เบส -> "branch", should be rebase). Without the term list it turned เข้าเมล into อีเมล.
- `needs_fix` is unreliable: often true when nothing changed, and false on some sentences that needed fixing.
- **Latency:** recognition plus 4B is about 0.9 s with Apple and 1.0-1.1 s with Fun-ASR, against a p50 goal of 1 s.
- Apple scored 7 here and 8 in the first table: this run used the 62-term list only.

## Qwen3-ASR 1.7B (2026-12-23)

Same recordings and same second half (unchanged spelling map, Qwen3.5 4B with the 62-term prompt). `Qwen3-ASR-1.7B` Q8_0, 2.19 GB, Apache-2.0, through `transcribe.cpp` v0.6.0 (`spikes/local-stt`). One run each. Latin terms out of 23, counted by script.

| Qwen3-ASR input | Raw | + map | + 4B | + map + 4B |
|---|---|---|---|---|
| no list | 2 | 11 | 11 | 17 (74%) |
| 62 general terms | 7 | 13 | 15 | **19 (83%)** |
| 62 terms + context sentence | 9 | 12 | 15 | 16 (70%) |

- **Best so far, below the 90% goal.** Apple and Fun-ASR both reached 17 with the same second half. The 62-term row is the best of three, on ten sentences, so 19 vs 17 is close to noise.
- **Why it works:** it writes terms in Thai letters but keeps the sound (คิวรี, รีเบท, เมิร์จบาน), which the map and the LLM can recover. Raw Latin count alone is misleading for it.
- **Missed in the best row:** function (left as ฟังก์ชัน), database ("data เปิด"), and component and re-render, heard as คอมพิวเตอร์นี้เรียนรู้.
- **New damage:** without the list 4B turned คิวเล่เดต้า into "Claude ข้อมูล". With the context sentence, sentence 9 came out partly in Japanese. The language hint `th` made the English sentence come out in Thai letters, so keep it on auto.
- **Term list:** did not trigger list reciting as it did in Fun-ASR.
- **Ordinary Thai:** sentence 8 still wrong (ไปชมกัน / ไปชุมกัน for ประชุมกัน). English sentence 10 is right except test/tests.
- **Too slow:** 0.49-0.99 s for recognition (median 0.68 s) plus 0.75-1.07 s for 4B. Added per sentence: median about 1.45 s, slowest about 1.96 s. Goals are p50 1 s and p90 1.5 s.

## 30 new sentences (2026-12-23)

`spikes/input-method/sentences-2.txt`: 22 mixed (59 English words), 4 Thai only, 4 English only. Same speaker, AirPods. The spelling map, term list and LLM prompt were frozen before recording. 31 of the 59 words are in the term list, 28 are not. One run each. Scored by `spikes/refine-llm/score.py`. "Error" is character edits / characters over all 30 sentences, ignoring case, spaces and punctuation. LLM = Qwen3.5 4B.

| Pipeline | English words right | Error | Fully right |
|---|---|---|---|
| Apple | 17/59 (29%) | 30% | 3/30 |
| Apple + map | 20/59 (34%) | 27% | 4/30 |
| Apple + LLM | 32/59 (54%) | 23% | 7/30 |
| Apple + map + LLM | 33/59 (56%) | 19% | 7/30 |
| Qwen3-ASR (62 terms) | 14/59 (24%) | 30% | 6/30 |
| Qwen3-ASR + map | 23/59 (39%) | 25% | 6/30 |
| Qwen3-ASR + LLM | 41/59 (69%) | 14% | 10/30 |
| Qwen3-ASR + map + LLM | **43/59 (73%)** | **12%** | 10/30 |

- **LLM contribution:** with Apple, +22 percentage points on top of the map (34% -> 56%), +25 without it. With Qwen3-ASR, +34 (39% -> 73%). It recovered 13 of the 39 words still missing after the map with Apple, and 20 of 36 with Qwen3-ASR.
- **The first ten sentences were too kind.** Apple + map + LLM fell from 74% to 56%, Qwen3-ASR from 83% to 73%. The map helped most there because it was written for those terms: +3 words here with Apple.
- **Neither meets the 90% goal.** Qwen3-ASR's lead over Apple (10 words of 59) now holds on unseen sentences.
- **LLM damage (Apple + map):** closer to the target in 17 sentences, further away in 2. Invented or dropped words: "repo" -> push (should be deploy), dropped the misheard log, เขียนก์ชั่น -> เขียนฟังก์ชัน (should be migration), and a nonsense English sentence 30.
- **Already correct text:** 4B left all 30 untouched. Thai-only sentences were not changed; 3% error comes from recognition.
- **English-only speech:** Apple's Thai recognizer turns it into nonsense (58% error before the LLM, 43% after). Qwen3-ASR: 10%.
- **Timing not usable:** the machine was busy (load average up to 37), so 4B took 1.0-1.2 s instead of the 0.8 s measured before.
- **Apple's `en_US` recognizer** handled the same English recordings far better ("Add loading state to the submit button"), so Apple needs the app to choose the language per utterance.

## Prototype with both engines (2026-12-23)

Installed as the `YappSpike` input method. Apple shows words while speaking. After the stop key, Qwen3-ASR hears the recording again, the spelling map and Qwen3.5 4B correct it, and the result replaces Apple's text. If the second stage fails, Apple's text stays. If Apple heard nothing, nothing is inserted. Code: `spikes/input-method` (`FinalPass.swift`).

- **Checked without a microphone** (`YappSpike --check`, same code path, 30 recordings): 41/59 words (69%), 14% error, no sentence made worse by the LLM. Within noise of the 43/59 above; the app resamples audio differently.
- **LLM now answers in plain text, not `{needs_fix, text}`.** Measured alternately on the same busy machine: median 1.27 s against 1.96 s, same 43/59 words. Drafting tokens from the input gave no gain.
- **Time after the stop key is not settled.** Median 1.9 s, p90 2.7 s with other heavy work running (load average 55-95). Needs a run on a quiet machine. Goal: p50 1 s, p90 1.5 s.
- **Cost:** 4.9 GB of model files, and the models stay in memory. Loading took 4 s warm and 19-56 s cold on a busy machine.
- The LLM runs in a child process on 127.0.0.1 with a random key. A request without the key was refused, and the process ended when the app was killed.
- `AnalyzerInputConverter`, used to feed Apple's recognizer, needs macOS 27. Supporting macOS 26 needs another converter.
- Removed to save disk: Fun-ASR Nano and Qwen3.5 2B. Repeating those tests needs a new download.

## Phrase by phrase (2026-12-23)

First live use: 26 s of speech, then a 7.0 s wait after the stop key (4.1 s Qwen3-ASR, 3.0 s LLM), because everything was corrected at once.

Speech is now cut at pauses and each phrase is corrected while the next one is spoken (`spikes/input-method/Phrases.swift`). Cut after 0.7 s of silence, or 0.3 s once a phrase passes 10 s. Dictation ends by itself after 5 s of silence (10 s if nothing was said).

- **30 recordings played as one 134 s dictation** (`--check-phrases`, no microphone, no Apple text): 29 phrases, no sentence split. 45/59 words, 11% error, so cutting did not cost accuracy.
- **From the last spoken word to corrected text:** median 2.4 s, p90 3.2 s, with other work running (load 15-22). 0.7 s of that is waiting to be sure it is a pause. The wait does not grow with the length of the dictation.
- **Crash fixed, cause partly inferred:** the first live attempt crashed in `MainActor.assumeIsolated`, called by InputMethodKit. The check is now bypassed and opening the microphone no longer blocks the main thread. Not reproduced on purpose.

## Second live test and opening the microphone (2026-12-23)

Two dictations in a real app. Cutting at pauses and stopping after silence worked both times, with no crash. Correcting a phrase took 1.0-3.9 s. Three problems:

- **Opening the microphone took 6 s, then 3 s.** Measured with AirPods Pro, two rounds each (`./build.sh micbench`), time to the first audio: `AVAudioEngine` 3.3 / 3.2 s, of which 3.1 s is only creating `inputNode`; `AVCaptureSession` 0.10 / 0.06 s; a Core Audio device callback 0.05 / 0.05 s. The prototype now uses `AVCaptureSession` (`Microphone.swift`). Not yet timed in live use, and the sound quality of the first instants is not checked.
- **The spelling map damaged a word:** เมน (main) matched inside เมนต์, so "deployment" became "ดีพอย main". A spelling no longer matches when a vowel mark, tone mark or silenced consonant follows.
- **Chinese was inserted** after 0.6 s of unclear speech. If a phrase contains Chinese or Japanese characters, Apple's text is now kept. Dictating those languages will need a different rule.
- **After these changes**, `--check-phrases` gave the same text for 28 of 29 phrases; the other lost a wrong extra "main". The Chinese guard has not been triggered in a test.

### Correction: two separate delays (third live test, 2026-12-23)

With `AVCaptureSession` the first live opening still took 2.98 s. The benchmark above always ran `AVAudioEngine` first, in the same process, and that hid a second delay. The system log shows both:

- **`AVAudioEngine`, every time:** `SetBluetoothAudioFormatAndWait: Waiting for format change timed out`, 3.0 s, with AirPods.
- **First audio use after launch:** the process asks `AudioComponentRegistrar`, a system service, for the installed audio components. When macOS had to start that service it took 2.5 s, almost all in its scan of old x86 components. The first 6 s opening contained both delays.

The app now does the second step at launch (`Microphone.warmUp`), without opening the microphone. `./YappSpike --check-mic cold|warm` times it. It cannot force macOS to stop the service, so the 2.5 s case itself was not repeated.

Same live test: 6 phrases, corrected in 0.7-2.3 s each. The Chinese guard worked once (a filler sound, for which Apple's text was kept).

## Both recognizers' text to the LLM (2026-12-23)

After preparing audio at launch, the microphone opened in 0.18 s and 0.05 s in live use. The remaining errors were mostly ordinary Thai words that Apple had heard correctly, so the LLM now sees both texts (A: Qwen3-ASR, B: Apple, both after the map). Measured with `spikes/refine-llm/two.py` on the same 30 recordings, as single sentences and as phrases cut by the app:

| Prompt | Words, sentences | Error | Words, phrases | Error | Exact, of 59 |
|---|---|---|---|---|---|
| Qwen3-ASR only (before) | 43/59 | 11.8% | 45/59 | 10.7% | 18 |
| Both, "B is better at ordinary Thai" | 45/59 | 10.3% | 42/59 | 13.5% | 23 |
| Both, "both spell English in Thai letters" (**used**) | 47/59 | 9.5% | 44/59 | 10.6% | 24 |
| Both, B only as a hint | 46/59 | 9.4% | 44/59 | 10.4% | 23 |

- **Small gain:** 88 -> 91 of 118 words. Both sets come from the same recordings and the prompt was chosen on them, so new sentences may show less.
- **The first prompt looked better on one set and worse on the other.** Told to trust B for Thai, the LLM stopped restoring English terms spelled in Thai.
- **No measurable cost in time:** median 0.76 s against 0.71-0.75 s.
- Earlier ten sentences: 19/23 words before and after.
- Phrases from live use, run again: three wrong endings or terms came out right. It still drops words the speaker repeats.
- When Qwen3-ASR answers in Chinese, the LLM made up a Thai phrase, so Apple's text is now used directly.
