# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build and run

- Build from repo root: `./build.sh`
- Direct build: `xcodebuild -project Pictora.xcodeproj -scheme Pictora -configuration Debug -derivedDataPath .build/DerivedData build`
- Clean + rebuild: `xcodebuild -project Pictora.xcodeproj -scheme Pictora -configuration Debug -derivedDataPath .build/DerivedData clean build`
- Launch built app: `open .build/DerivedData/Build/Products/Debug/Pictora.app`
- Open project in Xcode: `open Pictora.xcodeproj`
- Confirm available scheme/targets: `xcodebuild -list -project Pictora.xcodeproj`

## Tests

- No test target currently exists in `Pictora.xcodeproj`.
- If tests are added, run all tests with:
  - `xcodebuild test -project Pictora.xcodeproj -scheme <TestScheme> -destination 'platform=macOS'`
- Run single test with:
  - `xcodebuild test -project Pictora.xcodeproj -scheme <TestScheme> -destination 'platform=macOS' -only-testing:<TestTarget>/<TestClass>/<testMethod>`

## Architecture overview

- App is macOS menu bar utility (`Pictora` target) built with SwiftUI + AppKit integration.
- Entry point is `Pictora/PictoraApp.swift`; all services are composed manually in `AppDelegate.applicationDidFinishLaunching` and injected into a single shared `AppState`. No property injection or external DI framework.
- `AppState` holds cached references to its window controllers (`onboardingWindowController`, `settingsWindowController`, `historyWindowController`); new windows are created on first show and reused thereafter.
- `Pictora/App/AppState.swift` is central orchestrator for lifecycle, onboarding gate, menu bar actions, window management, and global hotkey registration/update.

## Main runtime flows

- Capture flow is coordinated in `Pictora/Features/Capture/CaptureCoordinator.swift`:
  1) validate Screen Recording permission,
  2) run interactive capture via `/usr/sbin/screencapture -i` (`ScreenCaptureService`),
  3) save locally,
  4) optional OCR (`TextRecognitionService` with Vision),
  5) optional cloud upload (`RcloneUploadService`),
  6) append in-memory record (`CaptureHistoryStore`).
- When `preferences.aiAnswerModeEnabled` is true, the capture flow branches after OCR: `AIAnswerService` sends the extracted text to the configured OpenAI-compatible endpoint and the result is displayed in `AIAnswerOverlayController`. See `AIAnswerService`, `AIAnswerOverlayController`, and `AIAnswerOverlayView`.
- Menu bar UI is defined in `Pictora/App/MenuBar/MenuBarController.swift`; actions delegate back to `AppState` / capture coordinator.
- First-launch and permission onboarding are handled by `OnboardingViewModel` + `ScreenRecordingPermissionService` and routed by `AppState`.

## State and persistence

- User settings persist to `~/.config/pictora/config.json` via `AppConfigStore`.
- `AppConfigStore` includes migration path from legacy `UserDefaults`.
- `AppPreferences` is observable wrapper used directly by settings UI; writes are immediate.
- Changing any AI config field (`aiAnswerBaseURL`, `aiAnswerModel`, `aiAnswerSystemPrompt`, `aiAnswerAPIKey`) calls `handleAIConfigChange()`, which resets `aiAnswerConnectionTestPassed` and `aiAnswerModeEnabled` to false. The enable toggle stays locked until the next successful "Test Connection."
- Capture history is session-only (in-memory); no persisted history store yet.

## Integration boundaries and constraints

- Cloud upload path depends on user-supplied `rclone` binary and config file; keep validation + process invocation behavior intact when editing cloud services.
- Global shortcuts use Carbon APIs in `Pictora/App/HotKey/GlobalHotKeyManager.swift`; shortcut changes should re-register through `AppState.updateKeyboardShortcut()`.
- Launch, permission, and hotkey logic are intentionally coupled in `AppState`; trace changes there first before splitting behavior.

## Build phases and assets

- Xcode target includes custom `Generate Icons` build phase (`scripts/generate_icons.sh`).
- Icons are generated from `icons/AppIcon~ios-marketing.png`; update source asset + script inputs, not generated icon outputs.
- Target also runs `Refresh App Icon Cache` during development builds.
