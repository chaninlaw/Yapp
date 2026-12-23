# Everything runs on the device

Speech recognition and Refinement run on the user's Mac; no audio or text goes to a cloud service. Dictation carries private speech and work content, and it should work offline. The cost is about 5 GB of model files in the prototype, memory while Yapp runs, and accuracy limited to models that fit on a Mac.

## Considered Options

- **Cloud speech or LLM services:** likely faster and more accurate, but speech would leave the Mac.
- **Apple's built-in LLM:** no download, but it damaged correct words in our test, does not support Thai, and depends on the user's Siri language.
