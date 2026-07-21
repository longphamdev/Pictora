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

<!-- gitnexus:start -->
# GitNexus — Code Intelligence

This project is indexed by GitNexus as **Pictora** (1269 symbols, 4228 relationships, 108 execution flows). Use the GitNexus MCP tools to understand code, assess impact, and navigate safely.

> Index stale? Run `node .gitnexus/run.cjs analyze` from the project root — it auto-selects an available runner. No `.gitnexus/run.cjs` yet? `npx gitnexus analyze` (npm 11 crash → `npm i -g gitnexus`; #1939).

## Always Do

- **MUST run impact analysis before editing any symbol.** Before modifying a function, class, or method, run `impact({target: "symbolName", direction: "upstream"})` and report the blast radius (direct callers, affected processes, risk level) to the user.
- **MUST run `detect_changes()` before committing** to verify your changes only affect expected symbols and execution flows. For regression review, compare against the default branch: `detect_changes({scope: "compare", base_ref: "main"})`.
- **MUST warn the user** if impact analysis returns HIGH or CRITICAL risk before proceeding with edits.
- When exploring unfamiliar code, use `query({query: "concept"})` to find execution flows instead of grepping. It returns process-grouped results ranked by relevance.
- When you need full context on a specific symbol — callers, callees, which execution flows it participates in — use `context({name: "symbolName"})`.

## Never Do

- NEVER edit a function, class, or method without first running `impact` on it.
- NEVER ignore HIGH or CRITICAL risk warnings from impact analysis.
- NEVER rename symbols with find-and-replace — use `rename` which understands the call graph.
- NEVER commit changes without running `detect_changes()` to check affected scope.

## Resources

| Resource | Use for |
|----------|---------|
| `gitnexus://repo/Pictora/context` | Codebase overview, check index freshness |
| `gitnexus://repo/Pictora/clusters` | All functional areas |
| `gitnexus://repo/Pictora/processes` | All execution flows |
| `gitnexus://repo/Pictora/process/{name}` | Step-by-step execution trace |

## CLI

| Task | Read this skill file |
|------|---------------------|
| Understand architecture / "How does X work?" | `.claude/skills/gitnexus/gitnexus-exploring/SKILL.md` |
| Blast radius / "What breaks if I change X?" | `.claude/skills/gitnexus/gitnexus-impact-analysis/SKILL.md` |
| Trace bugs / "Why is X failing?" | `.claude/skills/gitnexus/gitnexus-debugging/SKILL.md` |
| Rename / extract / split / refactor | `.claude/skills/gitnexus/gitnexus-refactoring/SKILL.md` |
| Tools, resources, schema reference | `.claude/skills/gitnexus/gitnexus-guide/SKILL.md` |
| Index, status, clean, wiki CLI commands | `.claude/skills/gitnexus/gitnexus-cli/SKILL.md` |

<!-- gitnexus:end -->
