# Two recognizers, refined phrase by phrase

Apple's `DictationTranscriber` shows Live Text at once, but gets most English terms wrong in Thai speech. So at each pause Qwen3-ASR 1.7B hears the Phrase again, and Qwen3.5 4B corrects it from both Transcripts and replaces the Live Text. Cutting at pauses keeps the wait from growing with the length of the Utterance.

## Consequences

- If the second step fails, Apple's text stays. If nothing was heard, nothing is inserted.
- Each recognizer covers the other's weakness: Apple is better at ordinary Thai, Qwen3-ASR at English terms. This is measured for Thai with English only.
- Not at its goals yet: 77% of English words right (goal 90%), and corrections often take longer than 1 s.

Evidence: [thai-english-accuracy.md](../research/thai-english-accuracy.md).
