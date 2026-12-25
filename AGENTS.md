# Pictora

macOS menu bar app (SwiftUI + AppKit, macOS 14+): screen capture with OCR, rclone upload, image annotation, and clipboard auto-typing.

## Build and test

Requires full Xcode, not just Command Line Tools.

```bash
./build.sh    # Debug build into .build/DerivedData; does not run tests
xcodebuild test -project Pictora.xcodeproj -scheme Pictora -destination 'platform=macOS' -derivedDataPath .build/DerivedData
```

- Every app build regenerates icons in `AppIcons/` and `Pictora/Assets.xcassets`, then restarts Dock and Finder. Check `git status` afterwards.
- Do not edit generated icons. Change `icons/AppIcon~ios-marketing.png` or `scripts/generate_icons.sh`.
- Register new Swift files in `Pictora.xcodeproj/project.pbxproj`; the project does not pick them up automatically.
- `PictoraTests` covers the typing engine, auto-type controller, text injector, config decoding, and hotkey validation. Capture, cloud, annotation, and UI have no tests.

## Structure

- `Pictora/PictoraApp.swift`: entry point. `AppDelegate` builds the services by hand and injects them into `AppState`. It skips setup under XCTest.
- `Pictora/App/`: `AppState` (windows, hotkeys, launch, actions), menu bar, Carbon hotkeys.
- `Pictora/Features/`: Capture, Annotation, AutoType, History, Settings, Onboarding.
- `Pictora/Services/`: OS, process, and network boundaries.

## Main flows

- **Capture** (`CaptureCoordinator`): check Screen Recording permission -> `/usr/sbin/screencapture` -> save to disk -> clipboard output (OCR text or image) -> rclone upload if enabled -> history record.
- **iPhone photo** (`PhotoImportRequestor` + `PhotoImportService`): the status menu's system Continuity Camera item (`NSMenuItem.importFromDeviceIdentifier`) asks the responder chain for a requestor; `AppDelegate.validRequestor` returns the requestor even with no key window. `readSelection(from:)` reads the private service pasteboard, decodes EXIF orientation upright with ImageIO (HEIC/JPEG/TIFF), and sends it through the same save/notify/clipboard/upload/history steps as a screen capture. It does not require Screen Recording permission. Cancelling on the phone never calls `readSelection`, so it leaves no record or file.
- **Auto Type** (`AutoTypeController` -> `TypingEngine` -> `CGEventTextInjector`): types clipboard text into the focused app; needs Accessibility permission.
- **Annotation**: opens the newest Image-mode capture from this session whose file still exists. Exports a new `-annotated` file and copies it to the clipboard; the original is untouched.

## Things to know before changing code

- **Settings:** stored in `~/.config/pictora/config.json`. A new setting must be added to `AppConfig` (property, init, coding key, decode with a default, encode) and `AppPreferences` (property, init, `persist()`).
- **Config recovery:** missing config migrates from legacy `UserDefaults`. A config that fails to decode is backed up (owner-only, never overwriting an existing backup) before any replacement; valid fields are kept when only some fields are invalid. If the original cannot be read or backed up, it is left untouched and writes are blocked for the session. Keep decoding backward compatible.
- **Settings view:** `SettingsView` is constructed in both `PictoraApp.swift` and `AppState.makeSettingsView`. Update both when its inputs change.
- **Shortcuts:** change them through `AppState.updateKeyboardShortcut`, which rolls back on registration failure. Without Screen Recording permission only the Auto Type shortcut is registered, so duplicates of the others are not detected.
- **History:** in memory only. Image files persist; records do not.
- **Annotation coordinates:** source-image pixels, not view points.
