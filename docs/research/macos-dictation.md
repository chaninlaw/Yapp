# macOS dictation: replace system Dictation, or correct its output?

Researched 2026-12-23. Local checks: read-only, on one Mac running macOS 27.3 (26C62). Nothing was recorded, tapped or changed.

## Update: input method spike (2026-12-23)

Section 3 missed that system Dictation is itself a *palette* input method (`InputMethodType` = `palette` in `DictationIM.app`). Third parties can build the same kind with InputMethodKit. A spike in `spikes/input-method/` streams fake provisional text as marked text, then replaces it with a corrected sentence. **This is now the preferred way to insert text in strategy A; Cmd+V paste becomes the fallback.**

| App | Result | Evidence |
|---|---|---|
| Own `NSTextView` window | pass | automated self-test, text compared |
| Terminal.app | pass | user saw it; log shows stream and replacement completed |
| T3 Code (Electron) | completed 4 times | log only; one run ended with the cursor at 44 instead of 31, unexplained |
| Zed | completed | log only |
| Cursor, VS Code, Slack, iTerm2, TUIs | not tested | |

- Runs with `AXIsProcessTrusted() == false` and does not touch the clipboard. A Carbon hot key (Control+Option+Command+Y) also works without that permission.
- The Thai keyboard layout stayed selected throughout.
- The user must approve the input method once in System Settings. Until then `TISEnableInputSource` returns 0 but nothing is enabled.
- The hot key never fired with `GetApplicationEventTarget()`; it works with `GetEventDispatcherTarget()`.
- If focus moves mid-stream, the spike commits the uncorrected text shown so far. The real behaviour is an open design decision.

## Short answer

**Build strategy A (Yapp records, transcribes and pastes).** Strategy B has no public signal that Dictation started or ended, and it must rewrite text in place, which terminals do not support and which Chromium/Electron apps appear not to implement through `AXSelectedText`.
Do not count on swallowing fn/Globe to silence the system's own action: most projects that address it say a tap cannot, and nobody has published a measurement. Ask the user to move the Dictation shortcut off fn, or use another trigger.
C (Apple `DictationTranscriber`) supports `th_TH` and custom phrases. It is an engine to test inside A, not a separate way to integrate.
On macOS 27.3, an active event tap or synthetic paste needs "System & App Protection Override", a much scarier grant than the old Accessibility one.

Confidence labels: **documented** (Apple or vendor docs), **observed locally**, **source code**, **anecdotal** (forum, third-party project claim), **inference**, **unknown**.

## 1. fn/Globe interception

**Seeing it** (source code). fn arrives as `flagsChanged`, keycode 63 (`kVK_Function`, `HIToolbox/Events.h`), with `maskSecondaryFn`. Globe keyboards also send keyDown/keyUp 179 right after a short tap ([VoiceInk `Shortcut.swift` L236-L237](https://github.com/Beingpax/VoiceInk/blob/8d69152b702dad65cb99ab8c4a6823f94a2ea9a3/VoiceInk/Features/Shortcuts/Models/Shortcut.swift#L236-L237)). When Globe is set to start Dictation, it can instead emit keycode `0xB0` ([handy-keys `keycode.rs`](https://github.com/handy-computer/handy-keys/blob/ac7ffc34a5b69a829634328e48dbde9aa127b593/src/platform/macos/keycode.rs#L132-L135)). Use a session tap: `CGEvent.h` says only root may tap at `kCGHIDEventTap`.

**Swallowing it** (contested, so **unknown**). An active tap can return nil, which removes the event for apps downstream. Whether that stops the emoji picker, input-source switch or Dictation is disputed:

- Say no, the action runs below the tap: [OpenWhispr L57-L63](https://github.com/OpenWhispr/openwhispr/blob/8ace947e1738b1dd65b679dcf56f3ea112b3f8f1/resources/macos-globe-listener.swift#L57-L63), [Google's Jot `FnUsageAdvisor.swift`](https://github.com/google-gemini/jot-gemini-transcribe-macOS/blob/8f2d7a44d533dedc432351caa41227e65b0a4cec/JotCore/Sources/HotkeyEngine/FnUsageAdvisor.swift), [Yap `FnKey.swift`](https://github.com/0xdeafcafe/yap/blob/47cb197e6a51b791375595dd2bdad4fd0a64455f/Sources/Yap/FnKey.swift#L79-L81).
- Says yes: [whisper-master PR #131](https://github.com/corkkam/whisper-master/pull/131) drops keycode 63 and says macOS then runs no Globe action. Its own checklist still listed the emoji-picker confirmation as open.
- A [third project's research](https://github.com/jparker2006/lexicon/blob/research/fn-key/docs/research/fn-key.md) found the same split and left it to a hardware probe.

Swallowing also has a cost: fn+Delete, fn+arrows and fn+F-keys broke in Handy while it consumed bare fn ([Handy PR #1767](https://github.com/cjpais/Handy/pull/1767), open when checked).

**Permissions** (documented by Apple DTS in forums). A listen-only tap needs Input Monitoring. A modifying tap (`.defaultTap`) and event posting need the `PostEvent` service, shown under Accessibility up to 27.2 ([Quinn, thread 857997](https://developer.apple.com/forums/thread/857997)). From 27.3 ordinary apps are listed under **System & App Protection Override**; "Accessibility" is reserved for assistive technology ([same thread](https://developer.apple.com/forums/thread/857997), [27.3 release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes)). Consequences:

- No system prompt: the user adds the app by hand and confirms several warnings ([TidBITS](https://tidbits.com/2026/12/08/macos-27-3-makes-powerful-app-permissions-scarier-and-more-confusing/); VoiceInk's source says the same, [`ControlPermission.swift`](https://github.com/Beingpax/VoiceInk/blob/8d69152b702dad65cb99ab8c4a6823f94a2ea9a3/VoiceInk/Infrastructure/SystemIntegration/Accessibility/ControlPermission.swift#L4-L31)).
- The "Choose Apps" limited grant still passes `AXIsProcessTrusted()`, but posted events are dropped and the tap receives nothing (source code comment, same file).
- An assistive-technology entitlement exists, with details "available soon" (release notes). Whether a dictation app qualifies: **unknown**.
- This applies to A and B alike.

**Alternatives**

| Option | Notes | Confidence |
|---|---|---|
| `IOHIDManager` | Reads below the tap; needs Input Monitoring. Seizing the keyboard means re-posting every other key ([TN2150](https://developer.apple.com/library/archive/technotes/tn2150/_index.html)). Privileges needed to seize today | unknown |
| Karabiner-style virtual HID | Works below everything, but needs a system extension and a root daemon ([DriverKit-VirtualHIDDevice](https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice)). Too heavy for Yapp | inference |
| `hidutil` remap of fn | `UserKeyMapping` is documented ([TN2450](https://developer.apple.com/library/archive/technotes/tn2450/_index.html)); the fn usage `0xFF00000003` comes from a [gist](https://gist.github.com/andelink/9df452c8cafb6790f196277705c45ef1). Changes fn for the whole system, so fn+key combinations are lost, and it does not survive a reboot | anecdotal / inference |

**Failure modes**

- Tap disabled by timeout or user input (`kCGEventTapDisabledByTimeout`, `CGEventTypes.h`): re-enable and reset key state ([VoiceInk](https://github.com/Beingpax/VoiceInk/blob/8d69152b702dad65cb99ab8c4a6823f94a2ea9a3/VoiceInk/Features/Shortcuts/Coordination/ShortcutMonitor.swift#L340-L341)). Keep the callback short and off the main thread.
- Secure Input: taps stop getting keyboard events ([TN2150](https://developer.apple.com/library/archive/technotes/tn2150/_index.html)). Handy reports keyDown/keyUp stop while `flagsChanged` still flows ([`secure_input.rs`](https://github.com/cjpais/Handy/blob/cbde284ecdd9c157a9fea81ee7459b4967f9d840/src-tauri/src/secure_input.rs#L1-L18), anecdotal). Terminal's "Secure Keyboard Entry" triggers it.

## 2. System Dictation and Globe settings

| Setting | Where | Observed here |
|---|---|---|
| Globe single press | `com.apple.HIToolbox` `AppleFnUsageType`: 0 nothing, 1 input source, 2 emoji, 3 Dictation ([Yap](https://github.com/0xdeafcafe/yap/blob/47cb197e6a51b791375595dd2bdad4fd0a64455f/Sources/Yap/FnKey.swift#L79-L100), [Jot](https://github.com/google-gemini/jot-gemini-transcribe-macOS/blob/8f2d7a44d533dedc432351caa41227e65b0a4cec/JotCore/Sources/HotkeyEngine/FnUsageAdvisor.swift)) | Key **absent**, while `TISGetFnUsageType()` returned 1 |
| Dictation shortcut | `com.apple.symbolichotkeys` `AppleSymbolicHotKeys` 164 | `enabled=1, type=modifier, parameters=(262144, …)`. 262144 is the Control flag, so likely "Press Control Key Twice" (inference) |
| Dictation enabled | `com.apple.assistant.support` `Dictation Enabled`; `com.apple.HIToolbox` `AppleDictationAutoEnable` | both 1. Exact meaning of the second: unknown |
| Languages, offline flags | `com.apple.speech.recognition.AppleSpeechRecognition.prefs` `DictationIM*` | keys present |

Shortcut choices offered by macOS 27.3 include "Press Fn (Function) Key Twice", "Press 🌐 Twice", "Press Control Key Twice" and either/left/right Command twice (observed: `KeyboardSettings.appex` `Localizable.loctable`).

- **Read:** yes, with `CFPreferences` (synchronize first), as Yapp is not sandboxed. All keys are undocumented. An absent key means "system default", so for Globe prefer the private `TISGetFnUsageType` (observed: resolves with `dlsym`).
- **Change live:** for Globe, only through private `TISUpdateFnUsageType`, which OpenWhispr uses and restores afterwards ([source](https://github.com/OpenWhispr/openwhispr/blob/8ace947e1738b1dd65b679dcf56f3ea112b3f8f1/resources/macos-globe-listener.swift#L57-L170)); it says a plain preference write is ignored until next login (source code claim). For hotkey 164, writing the plist and running `activateSettings -u` is folklore: **unknown**, do not ship it.
- **By hand:** System Settings > Keyboard: "Press 🌐 key to", and Dictation > Shortcut ([Apple](https://support.apple.com/guide/mac-help/use-dictation-mh40584/mac)).
- **Deep link:** `x-apple.systempreferences:com.apple.Keyboard-Settings.extension` (used by [Jabber](https://github.com/rselbach/jabber/blob/482abaa1507600f9d929e3c5da7de82e3c8954c8/Sources/Jabber/Services/GlobeKeyAction.swift)). A `?Dictation` anchor is unverified.

**Note for Thai users:** the Globe key is a common way to switch Thai/English. Setting it to "Do Nothing" removes that. Yapp could then switch sources itself on a single tap (`TISSelectInputSource`, public), or use a different trigger.

## 3. Dictation lifecycle

- **Public API or notification for another process: none found** in AppKit, Speech or AX headers/docs. `NSTextInputClient` and `NSTextInputContext` only concern your own views. (documented absence, not proof)
- **`startDictation:`**: `NSApplication` responds to it (observed) but no SDK header declares it, so it is **undocumented**. It is the Edit > Start Dictation action for your own app's first responder ([one project's use](https://github.com/celestinryf/notes-desktop/pull/210)). It does not start dictation in another app. Posting the user's shortcut, or AX-pressing the target's menu item, might: **unknown**.
- **Undocumented signals:** `DictationIM.app` (`com.apple.inputmethod.ironwood`, `/System/Library/Input Methods/`) was not running while idle. Its binary contains the strings `com.apple.DictationIM.running` and `com.apple.DictationIM.startup`; what they are is unknown. None of the four apps in section 5 refers to DictationIM.
- **Microphone state (public API, undocumented mapping):** `kAudioDevicePropertyDeviceIsRunningSomewhere` and, per process, `kAudioProcessPropertyIsRunningInput` / `BundleID` (`CoreAudio/AudioHardware.h`); used for meeting detection by [FluidVoice](https://github.com/altic-dev/FluidVoice/blob/d0fe3cc5a287143ec5efe29937ff645b57a051d5/Sources/Fluid/Services/Meeting/MeetingAutoDetectSignals.swift#L710). A `com.apple.CoreSpeech` audio process object exists here; that it is the one capturing during Dictation is **inference**. Other speech features would look similar.
- **End of audio is not end of text.** Dictation can commit provisional words after the app thinks it stopped ([reported concern](https://github.com/alexec/Agents/issues/449), anecdotal). It also stops by itself after 30 s of silence, on Escape or on the shortcut ([Apple](https://support.apple.com/guide/mac-help/use-dictation-mh40584/mac)).
- **Result text:** only by diffing the focused field (section 4). `kAXValueChangedNotification` does not say who typed, and users can keep typing while dictating (Apple, same page).

## 4. Accessibility text access

`kAXFocusedUIElement`, `kAXValue`, `kAXSelectedText`, `kAXSelectedTextRange` are public, but each app decides what they do. **A success code does not prove the text changed; read it back.** Nothing below was tested on a live app.

**Chromium (basis for Cursor, VS Code, Slack)** (source code, Chromium `main`)

- Enable the tree with `AXManualAccessibility` ([Electron docs](https://www.electronjs.org/docs/latest/tutorial/accessibility)). `AXEnhancedUserInterface` also works but is undocumented, and both put the app in screen-reader mode. OpenWhispr avoids writing either because it [blurred the focused editor in some apps](https://github.com/OpenWhispr/openwhispr/blob/8ace947e1738b1dd65b679dcf56f3ea112b3f8f1/src/helpers/textEditMonitor.js#L44) (anecdotal).
- **Setting `AXSelectedText` looks unimplemented for web content.** It sends [`kReplaceSelectedText`](https://github.com/chromium/chromium/blob/ae586e3787073caa49e892c86cb531542298473c/ui/accessibility/platform/ax_platform_node_cocoa.mm#L3607-L3617), which the renderer lists under [`NOTREACHED()`](https://github.com/chromium/chromium/blob/ae586e3787073caa49e892c86cb531542298473c/content/renderer/accessibility/render_accessibility_impl.cc#L478-L483). Expect a no-op, or worse; test only in a scratch window. Electron ships older Chromium builds, so verify per app.
- Setting `AXValue` works for `<input>`/`<textarea>`, and on contenteditable calls [`setInnerText`](https://github.com/chromium/chromium/blob/ae586e3787073caa49e892c86cb531542298473c/third_party/blink/renderer/modules/accessibility/ax_node_object.cc#L5460-L5510), which flattens formatting, mentions and editor structure.
- Setting `AXSelectedTextRange` is implemented. So "select the range by AX, then paste" is the realistic replace path (inference).

**VS Code (and Cursor, a fork; inference)** (source code)

- Monaco does not expose the document unless screen-reader mode is on. With the textarea input and `editor.accessibilitySupport` off, the textarea holds only the word before the cursor or a short selection ([`textAreaEditContext.ts`](https://github.com/microsoft/vscode/blob/7e53ae08bac0c3f8c1aa260a392e861e59573dcc/src/vs/editor/browser/controller/editContext/textArea/textAreaEditContext.ts#L210-L262)). With `EditContext` (`editor.editContext`, default true), the screen-reader node is [emptied](https://github.com/microsoft/vscode/blob/7e53ae08bac0c3f8c1aa260a392e861e59573dcc/src/vs/editor/browser/controller/editContext/native/screenReaderContentSimple.ts#L46-L70) unless support is enabled.
- When on, it exposes a page of the file, not all of it. Writing that node does not edit Monaco's model (inference).

**Terminals**

- Text already sent to the shell is not an editable field. The only "replace" is sending backspaces/line-editing keys, which breaks in TUIs, and Thai combining marks make character counting risky (inference).
- iTerm2 (source code): [`setAccessibilityValue:` is a no-op](https://github.com/gnachman/iTerm2/blob/156c65f7cf6bbf9cda886673313d3c14214c5777/sources/TerminalView/PTYTextView.m#L7374-L7398). The selected range is settable, and text then *inserted through the text input system* [replaces it by backspacing](https://github.com/gnachman/iTerm2/blob/156c65f7cf6bbf9cda886673313d3c14214c5777/sources/TerminalView/PTYTextView.m#L7803), only if the selection ends at the cursor and no full-screen app runs ([tests](https://github.com/gnachman/iTerm2/blob/156c65f7cf6bbf9cda886673313d3c14214c5777/ModernTests/AccessibilitySelectionReplacementTests.swift)). Added for Voice Control; which release has it, and whether Cmd+V takes that path, are unknown.
- Terminal.app (closed source): the same iTerm2 comment says it exposes no settable `AXValue`.

| App | Read | Write | Replace a range | Confidence |
|---|---|---|---|---|
| VS Code / Cursor editor | partial, needs screen-reader mode | paste or keystrokes; not AX | unreliable | source code |
| Slack composer | likely yes with `AXManualAccessibility` | paste; `AXValue` flattens content | AX select range + paste (test) | source code + inference |
| Terminal.app | screen/scrollback text | paste or keystrokes | no | anecdotal + inference |
| iTerm2 | screen/scrollback text | paste or keystrokes | narrow case above | source code |

## 5. Precedents

| App | fn handling | Text insertion |
|---|---|---|
| [VoiceInk](https://github.com/Beingpax/VoiceInk/blob/8d69152b702dad65cb99ab8c4a6823f94a2ea9a3/VoiceInk/Features/Shortcuts/Coordination/ShortcutMonitor.swift#L655) | Active tap; does **not** suppress `flagsChanged`; ignores the 179 echo (L507) | Pasteboard + posted [Cmd+V](https://github.com/Beingpax/VoiceInk/blob/8d69152b702dad65cb99ab8c4a6823f94a2ea9a3/VoiceInk/Infrastructure/SystemIntegration/Paste/CursorPaster.swift#L415-L437), AppleScript fallback |
| [FluidVoice](https://github.com/altic-dev/FluidVoice/blob/d0fe3cc5a287143ec5efe29937ff645b57a051d5/Sources/Fluid/Services/GlobalHotkeyManager.swift#L743) | Active session tap; Accessibility check | Clipboard paste, [Unicode keystrokes](https://github.com/altic-dev/FluidVoice/blob/d0fe3cc5a287143ec5efe29937ff645b57a051d5/Sources/Fluid/Services/TypingService.swift#L1469), or AX set (`TypingService.swift`) |
| [Handy](https://github.com/cjpais/Handy/blob/cbde284ecdd9c157a9fea81ee7459b4967f9d840/src-tauri/src/paste_tx/macos.rs) (via [handy-keys](https://github.com/handy-computer/handy-keys/blob/ac7ffc34a5b69a829634328e48dbde9aa127b593/src/platform/macos/listener.rs#L744)) | Active tap that can block | Lazy pasteboard promise + paste keystroke; restores only if `changeCount` is unchanged |
| [OpenWhispr](https://github.com/OpenWhispr/openwhispr/blob/8ace947e1738b1dd65b679dcf56f3ea112b3f8f1/resources/macos-globe-listener.swift#L57-L63) | `NSEvent` monitor; sets Globe to Do Nothing via private API and restores it | Pasteboard + [Cmd+V](https://github.com/OpenWhispr/openwhispr/blob/8ace947e1738b1dd65b679dcf56f3ea112b3f8f1/resources/macos-fast-paste.swift#L224-L236), marked transient |

All four record their own audio. **None does strategy B** (searched for DictationIM and the input method ID). That is not proof no app anywhere does. Licences differ (FluidVoice is GPL-3.0; Handy and OpenWhispr are MIT), so check before copying code.

## 6. Apple Speech APIs (strategy C)

Observed on this Mac:

| API | Thai |
|---|---|
| `SpeechTranscriber` (45 locales) | **no** |
| `DictationTranscriber` (54 locales) | **yes, `th_TH`** (assets already installed here) |
| `SFSpeechRecognizer` | `th-TH`, `supportsOnDeviceRecognition` true |

- Vocabulary (documented): [`AnalysisContext.contextualStrings`](https://developer.apple.com/documentation/speech/analysiscontext/contextualstrings) applies to `DictationTranscriber`, at most 100 short phrases; a custom language model with pronunciations is possible through `ContentHint.customizedLanguage`.
- `DictationTranscriber` uses [the same models as on-device system dictation](https://developer.apple.com/documentation/speech/dictationtranscriber) (documented). Without biasing, expect the same kind of garbling (inference).
- **Unknown:** whether Latin-script terms work as contextual strings under `th_TH`, and whether custom language models support Thai. This decides whether C is usable.

## Strategy comparison

| | A. Replace | B. Correct afterwards | C. Apple on-device engine |
|---|---|---|---|
| What it is | Own capture, engine, paste | Rewrite system Dictation's output | `DictationTranscriber` inside A |
| Trigger | Own key; fn needs a settings change | User keeps their habit | Same as A |
| End detection | Own, exact | Heuristic (mic state, AX changes) | Own |
| Input to correction | Audio | Garbled text only | Audio + contextual strings |
| Text operation | Insert once | Find and replace | Insert once |
| Terminals | Works (paste) | Practically no | Works |
| Electron editors | Works (paste) | Fragile | Works |
| Permissions (27.3) | Microphone + Override (paste; tap) | Override; no microphone | Microphone + speech + Override |
| Visible behaviour | One clean insert | Text appears, then changes | One clean insert |
| Main risk | Recognition quality is ours; trigger setup | No supported hook at all | Thai + English term accuracy |

A cheaper cousin of B: the user selects text and presses a "fix" hotkey. It needs no lifecycle detection, but still cannot fix terminal input.

**Trigger recommendation for A:** default to a modifier that has no system action (for example right Command or right Option), and offer fn once spike 1 is run. If fn twice is required, the user must move the Dictation shortcut elsewhere and decide what a single Globe press does.

## Spikes still needed

Run in a throwaway app signed with a stable identity, so permission grants survive rebuilds.

1. **Swallowing fn.** Steps: active session tap that drops keycode 63 (then also 179); try Globe set to input source, emoji, Dictation, and the Dictation shortcut "Fn twice"; single, double and hold. Repeat on an external Apple keyboard. *Pass:* no system action in any case and fn+arrows/F-keys still work. *Fail:* any action fires.
2. **27.3 permission flow.** Steps: fresh user account or VM; create the tap, post Cmd+V, try "Choose Apps" and full override. *Pass:* a documented path gets both working, and the app can detect each state.
3. **Paste matrix.** Steps: paste mixed Thai/English into Cursor editor and chat, VS Code, Slack, Terminal, iTerm2, a TUI; with Thai and US layouts, and with Secure Keyboard Entry on. *Pass:* text arrives intact, clipboard restored.
4. **AX matrix.** Steps: per app, read the four attributes with and without `AXManualAccessibility`; try each write in a scratch document; read back. *Pass:* text matches and undo works. Record renderer crashes on `AXSelectedText`.
5. **Dictation signals** (only if B stays open). Steps: log CoreAudio process objects, process launches, distributed and Darwin notifications, and AX changes over 20 sessions including Escape, timeout and shortcut stop. *Pass:* start and end detected 20/20 with no false positive from another mic user.
6. **Engine accuracy.** Steps: record ~50 Thai sentences with programming terms; compare `DictationTranscriber` (plain, contextual strings, custom LM) against the other candidate engines. *Pass:* set a target term-accuracy before running, and meet it.
7. **Secure input with a modifier trigger.** Steps: enable Secure Keyboard Entry and hold the trigger. *Pass:* press and release both arrive.
