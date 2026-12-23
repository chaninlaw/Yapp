# Injection through an input method

Yapp delivers text as a palette input method (InputMethodKit), the way macOS Dictation itself does. This lets Live Text be replaced in place, leaves the clipboard and the user's keyboard layout alone, and needs no Accessibility permission. The user must approve the input method once in System Settings.

## Considered Options

- **Paste with a synthetic Cmd+V:** common in similar apps, but it uses the clipboard and needs a permission that macOS 27.3 makes hard to grant. Kept as a fallback.
- **Correct macOS Dictation's own output:** no public signal says when it starts or ends, and terminals do not allow text to be rewritten.

Evidence: [macos-dictation.md](../research/macos-dictation.md).
