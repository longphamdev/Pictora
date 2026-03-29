# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build and run

- Build the app from repo root: `./build.sh`
- Build directly with Xcode tooling: `xcodebuild -project Pictora.xcodeproj -scheme Pictora -configuration Debug -derivedDataPath .build/DerivedData build`
- Open in Xcode: `open Pictora.xcodeproj`

## Tests

- There is currently no test target in `Pictora.xcodeproj`. If tests are added later, prefer `xcodebuild test -project Pictora.xcodeproj -scheme <TestScheme> -destination 'platform=macOS'`.

## Project structure

- `Pictora/` contains a macOS menu bar app built with SwiftUI plus AppKit integration. The app target is `Pictora`, with macOS deployment target 14.0.
- App startup is wired in `Pictora/PictoraApp.swift`. `AppDelegate.applicationDidFinishLaunching` manually composes the app’s services and creates a single `AppState` object.
- `Pictora/App/AppState.swift` is the main application orchestrator. It owns window controllers, the menu bar controller, global hotkey registration, launch flow, and permission-gated onboarding vs normal app behavior.
- `Pictora/App/MenuBar/MenuBarController.swift` defines the NSStatusItem menu. Menu actions delegate back into `AppState` or the capture pipeline.
- `Pictora/Features/Capture/CaptureCoordinator.swift` is the central capture workflow. A capture runs in this order: check Screen Recording permission, invoke `ScreenCaptureService`, save the image locally, optionally OCR it, optionally upload it with rclone, then append a `CaptureRecord` to the in-memory history store.
- `Pictora/Services/Capture/ScreenCaptureService.swift` shells out to `/usr/sbin/screencapture -i`, so capture is interactive and depends on macOS system tooling.
- OCR is isolated in `Pictora/Services/OCR/TextRecognitionService.swift` using Vision `VNRecognizeTextRequest`. When extract mode is enabled, recognized text is copied to the clipboard and optionally persisted in history.
- Cloud upload is isolated in `Pictora/Services/Cloud/RcloneUploadService.swift` and `RcloneConfigValidator.swift`. Uploads call the user-supplied `rclone` executable and config file, so changes in this area should preserve path validation and process invocation behavior.
- Preferences are persisted as JSON at `~/.config/pictora/config.json` via `AppConfigStore`; the store also migrates older values from `UserDefaults` on first load.
- `AppPreferences` is the observable wrapper around persisted config. Settings UI binds directly to it, so preference changes are written immediately.
- `CaptureHistoryStore` is currently in-memory only. `HistoryView` shows the current session’s records; there is no on-disk history persistence yet.
- On first launch, the app gates usage on Screen Recording permission. `OnboardingViewModel` and `ScreenRecordingPermissionService` handle the permission request and deep-link to System Settings.
- Global shortcut handling lives in `Pictora/App/HotKey/GlobalHotKeyManager.swift` using Carbon hotkey APIs. Shortcut updates come from the settings screen and are re-registered through `AppState.updateKeyboardShortcut()`.

## Assets and build phases

- The Xcode target has a custom `Generate Icons` build phase that runs `scripts/generate_icons.sh`.
- `scripts/generate_icons.sh` generates both app icons and menu bar icons from `icons/AppIcon~ios-marketing.png`; icon source updates should flow through that script rather than editing generated icon files by hand.
- There is also a `Refresh App Icon Cache` build phase that touches the built app and restarts Dock/Finder to refresh icon caching during development.

## Notes for future edits

- This repository is a raw Xcode project without Swift Package Manager or CocoaPods configuration.
- Because most wiring is done manually in `AppDelegate`, feature work usually starts by tracing dependencies from `Pictora/PictoraApp.swift` into `AppState` and then into the relevant service or feature view.
- Be careful with changes that affect launch flow, permissions, or hotkey registration: those concerns are coupled through `AppState` rather than a separate coordinator layer.
