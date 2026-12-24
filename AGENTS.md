# Pictora

macOS menu bar app (SwiftUI + AppKit, macOS 14+): screen capture with OCR, AI answers, rclone upload, image annotation, and clipboard auto-typing.

## Build and test

Requires full Xcode, not just Command Line Tools.

```bash
./build.sh    # Debug build into .build/DerivedData; does not run tests
xcodebuild test -project Pictora.xcodeproj -scheme Pictora -destination 'platform=macOS' -derivedDataPath .build/DerivedData
```

- Every app build regenerates icons in `AppIcons/` and `Pictora/Assets.xcassets`, then restarts Dock and Finder. Check `git status` afterwards.
- Do not edit generated icons. Change `icons/AppIcon~ios-marketing.png` or `scripts/generate_icons.sh`.
- Register new Swift files in `Pictora.xcodeproj/project.pbxproj`; the project does not pick them up automatically.
- `PictoraTests` covers the typing engine, auto-type controller, text injector, config decoding, and hotkey validation. Capture, AI, cloud, annotation, and UI have no tests.

## Structure

- `Pictora/PictoraApp.swift`: entry point. `AppDelegate` builds the services by hand and injects them into `AppState`. It skips setup under XCTest.
- `Pictora/App/`: `AppState` (windows, hotkeys, launch, actions), menu bar, Carbon hotkeys.
- `Pictora/Features/`: Capture, AIAnswer, Annotation, AutoType, History, Settings, Onboarding.
- `Pictora/Services/`: OS, process, and network boundaries.

## Main flows

- **Capture** (`CaptureCoordinator`): check Screen Recording permission -> `/usr/sbin/screencapture` -> save to disk -> clipboard output (OCR text or image) -> AI answer if enabled -> rclone upload if enabled -> history record.
- **AI answer** (`AIAnswerService`): sends the captured image to the configured OpenAI-compatible endpoint, plus OCR text when the clipboard mode is OCR.
- **Auto Type** (`AutoTypeController` -> `TypingEngine` -> `CGEventTextInjector`): types clipboard text into the focused app; needs Accessibility permission.
- **Annotation**: opens the newest Image-mode capture from this session whose file still exists. Exports a new `-annotated` file and copies it to the clipboard; the original is untouched.

## Things to know before changing code

- **Settings:** stored in `~/.config/pictora/config.json`, including the AI API key in plain text. A new setting must be added to `AppConfig` (property, init, coding key, decode with a default, encode) and `AppPreferences` (property, init, `persist()`).
- **Config failures are silent:** write errors are ignored, and a file that fails to decode is overwritten with defaults or legacy `UserDefaults` values. Keep decoding backward compatible.
- **AI settings:** changing the base URL, model, system prompt, or API key disables AI mode and clears the connection test.
- **Settings view:** `SettingsView` is constructed in both `PictoraApp.swift` and `AppState.makeSettingsView`. Update both when its inputs change.
- **Shortcuts:** change them through `AppState.updateKeyboardShortcut`, which rolls back on registration failure. Without Screen Recording permission only the Auto Type shortcut is registered, so duplicates of the others are not detected.
- **History:** in memory only. Image files persist; records do not.
- **Annotation coordinates:** source-image pixels, not view points.
