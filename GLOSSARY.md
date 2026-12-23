# Yapp

Dictation for people who speak more than one language, often in the same sentence.

## Language

### Speaking

**Spoken Languages**:
The languages the user says they dictate in, chosen by the user and never guessed from their system settings.
_Avoid_: Locale, input language, primary language

**Code-switching**:
Using words from two or more Spoken Languages within one Utterance.
_Avoid_: Mixed mode, bilingual mode, Tinglish

**Utterance**:
One stretch of speech captured from the moment the user starts dictating until they stop.
_Avoid_: Recording, clip, session

**Phrase**:
A part of an Utterance between two pauses; the unit that is refined and replaced.
_Avoid_: Chunk, segment, sentence

### Text

**Live Text**:
The provisional words shown while the user is still speaking, before Refinement replaces them.
_Avoid_: Partial, preview, draft

**Transcript**:
The text one speech recognizer returns for a Phrase, before Refinement. A Phrase can have several Transcripts.
_Avoid_: Draft, raw text, result

**Refinement**:
The pass that restores misheard words in a Phrase to what was said, without paraphrasing, translating or restructuring it.
_Avoid_: Cleanup, rewrite, polish, post-processing

**Lexicon**:
The set of terms Yapp expects to hear, used to steer both speech recognition and Refinement.
_Avoid_: Dictionary, vocabulary, word list

### Delivery

**Target App**:
The app that holds keyboard focus while the user dictates; it receives the text.
_Avoid_: Active app, destination app, frontmost app

**Injection**:
Delivering text into the Target App at its cursor.
_Avoid_: Typing, insertion, output
