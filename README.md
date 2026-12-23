# Yapp

Dictation for macOS that understands people who mix languages. Speak, and the text appears in the app you are using. Everything runs on your Mac.

> **Status: research prototype.** There is no app to download yet. The code in `spikes/` is throwaway code that answers one question at a time, and it is tuned for Thai mixed with English.

## Why

Speech recognizers expect one language at a time. Someone who says "ช่วย push branch นี้ขึ้น main ให้หน่อย" gets the English words back as similar-sounding nonsense. Yapp aims to return what was said, for speakers of any language it can support.

## Principles

- **Any language, not only Thai.** You choose the languages you speak. See [ADR 0005](docs/adr/0005-user-chooses-spoken-languages.md).
- **On your Mac.** No audio or text is sent to a server.
- **Your words.** Misheard words are corrected. Nothing is translated or rephrased.
- **Never worse than nothing.** If correction fails, you get the uncorrected text.
- **Fast.** Goal: corrected text within 1 s of a pause for half of all phrases, 1.5 s for 90%.

## Where to read

| | |
|---|---|
| [docs/development.md](docs/development.md) | Where the project stands, how the prototype works, what is still open |
| [docs/adr/](docs/adr/) | Decisions and the reasons for them |
| [docs/research/](docs/research/) | Measurements and platform research |
| [GLOSSARY.md](GLOSSARY.md) | The words used in this project |
| [spikes/input-method/](spikes/input-method/) | The working prototype |
