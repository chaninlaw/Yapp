# local-stt

Runs one `transcribe.cpp` model over a folder of 16 kHz mono WAV files, with and without a term list.

`vendor/` is not kept in the repo. Fill it from transcribe.cpp v0.6.0:

1. Copy `bindings/swift` to `vendor/transcribe-cpp`.
2. Unzip the release's `TranscribeCpp.xcframework.zip` (sha256 `f28118bb9223a5165319fff039af5ba0c8d645b55840ea9644c7d9ca88363ccd`) into `vendor/transcribe-cpp/build-apple`.

Then: `swift run -c release local-stt <model.gguf> <folder> "commit,push,PR"`
