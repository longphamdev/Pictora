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
- `PictoraTests` covers the typing engine, auto-type controller, text injector, config decoding, hotkey validation, and Camera-mode capture/window logic through a fake camera session. Screen capture, cloud, annotation, and UI have no tests.

## Structure

- `Pictora/PictoraApp.swift`: entry point. `AppDelegate` builds the services by hand and injects them into `AppState`. It skips setup under XCTest.
- `Pictora/App/`: `AppState` (windows, hotkeys, launch, actions), menu bar, Carbon hotkeys.
- `Pictora/Features/`: Capture, Annotation, AutoType, History, Settings, Onboarding.
- `Pictora/Services/`: OS, process, and network boundaries.

## Main flows

- **Capture** (`CaptureCoordinator`): check Screen Recording permission -> `/usr/sbin/screencapture` -> save to disk -> clipboard output (OCR text or image) -> rclone upload if enabled -> history record.
- **Capture modes:** Image, OCR Text and Camera (cycle with the mode shortcut/menu item). Image/Text screen captures sample the mode before the capture starts. Camera mode config is persisted as legacy `clipboardMode: image` plus `cameraModeEnabled: true` so older builds still decode the config; `AppPreferences` restores `.camera` on load. The optional `lastUsedCameraID` config field remembers the chosen camera and is omitted when nil.
- **Camera mode** (`CameraCaptureWindowController` + `CameraCaptureController` + `AVCameraCaptureSession`): either capture shortcut or either capture menu item opens one small Pictora camera window (a second trigger brings the same window forward) instead of capturing the screen, and works without Screen Recording permission from the menu. The window asks for macOS Camera permission only when first used, lists `.continuityCamera`, `.builtInWideAngleCamera` and `.external` devices with live updates, preselects last-used then Continuity Camera then the first available device, enables Take Photo/Return only after video frames flow, bounds the first-frame wait with a 15-second startup timeout that shows an error without creating a history record, and lets Esc cancel in every permission/startup state. The preview may be mirrored, but the photo connection is explicitly not mirrored. The camera session runs only while the window is open and is released on capture, cancel, close, error, timeout and quit. Session configuration stops a running session before `beginConfiguration`/`commitConfiguration`, observes runtime-error and interruption notifications, and restarts cleanly when a camera is selected after an error. Startup prefers photo-capable formats (largest supported photo dimensions, falling back to video dimensions only when no format supports photos), keeps `lockForConfiguration` held through `startRunning`, and sets `maxPhotoDimensions` on `AVCapturePhotoOutput`. All session, device, connection and photo-output changes, including capture and teardown, run on the single serial `sessionQueue`; stale startup/capture tokens are rejected there. Each capture re-reads the currently active format and sets both the output maximum and `AVCapturePhotoSettings.maxPhotoDimensions` to dimensions valid for that format, so a later format change cannot cause a dimensions mismatch crash. It also ignores device-list changes that would switch cameras mid-capture; losing the selected camera during capture fails promptly with one failed record. Cancelling leaves no record or file. Captured data is decoded by `PhotoDecoder` (primary image for multi-image HEIF/JPEG, EXIF orientation applied upright) and always goes through existing Camera capture processing (saved with thumbnail, copied as an image, uploaded if enabled, recorded in history, annotation-eligible) regardless of the mode active when the photo arrives.
- **Camera resources:** `Info.plist` contains `NSCameraUsageDescription` and `NSCameraUseContinuityCameraDeviceType`; `Pictora.entitlements` contains `com.apple.security.device.camera`. No microphone permission is requested.
- **Auto Type** (`AutoTypeController` -> `TypingEngine` -> `CGEventTextInjector`): types clipboard text into the focused app; needs Accessibility permission.
- **Annotation**: opens the newest Image- or Camera-mode capture from this session whose file still exists. Exports a new `-annotated` file and copies it to the clipboard; the original is untouched.

## Things to know before changing code

- **Settings:** stored in `~/.config/pictora/config.json`. A new setting must be added to `AppConfig` (property, init, coding key, decode with a default, encode) and `AppPreferences` (property, init, `persist()`).
- **Config recovery:** missing config migrates from legacy `UserDefaults`. A config that fails to decode is backed up (owner-only, never overwriting an existing backup) before any replacement; valid fields are kept when only some fields are invalid. If the original cannot be read or backed up, it is left untouched and writes are blocked for the session. Keep decoding backward compatible.
- **Settings view:** `SettingsView` is constructed in both `PictoraApp.swift` and `AppState.makeSettingsView`. Update both when its inputs change.
- **Shortcuts:** change them through `AppState.updateKeyboardShortcut`, which rolls back on registration failure. Without Screen Recording permission only the Auto Type shortcut is registered, so duplicates of the others are not detected.
- **History:** in memory only. Image files persist; records do not.
- **Annotation coordinates:** source-image pixels, not view points.
