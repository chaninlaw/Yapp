---
status: accepted
---

# The user chooses their Spoken Languages

Yapp is for speakers of any language it can support, not only Thai: native English speakers, and speakers of Chinese, Japanese, Korean and others. The user picks their Spoken Languages from a list. With one language, speech recognition alone should be enough. With two or more, Yapp expects Code-switching and adds LLM Refinement, as tested with Thai and English.

The reason for the split: words from a second language are what recognizers get wrong, and the LLM step costs time, memory and a large download that a single-language user may not need.

## Considered Options

- **Guess from macOS language settings:** those say how the user reads, not what they speak.
- **Detect the language automatically:** Apple's recognizer needs one language up front. Its Thai recognizer turned English sentences into nonsense.
- **Always run the LLM:** simplest, but slower and larger for people who may gain nothing.

## Still open

- Which recognizer serves a single language: Apple alone, or Qwen3-ASR as well. Not measured.
- Whether LLM Refinement helps pairs other than Thai with English. Not measured.
- Which language Live Text uses when several are chosen, since Apple's recognizer takes one.
- Whether a single-language user who dictates many technical terms can turn Refinement on.
