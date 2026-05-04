# Pictora Redesign Guide

## Product Direction

Pictora is a fast macOS menu bar utility for capture, OCR, clipboard handoff, local history, cloud upload, and optional AI answers. The UI should feel like a focused desktop tool: compact, native, keyboard-friendly, and clear under repeated daily use.

The redesign keeps Pictora close to macOS conventions instead of turning it into a marketing-style interface. Settings use native tabs and forms, history behaves like a visual library, onboarding explains the one required permission, and the floating AI panel stays lightweight while making its current state obvious.

## UX Principles

- Keep capture actions one step away from the menu bar and shortcuts.
- Use native macOS controls first: Settings scenes, Form, TabView, SF Symbols, material surfaces, standard buttons, and segmented pickers.
- Make state visible without extra explanation: permission required, AI verified, rclone found, upload status, loading thumbnails, and error states.
- Keep labels short and scannable. Use footer text for caveats and recovery details.
- Preserve pointer and keyboard ergonomics. Controls should be reachable, have clear focus behavior, and avoid gesture-only actions.
- Avoid fixed white backgrounds. Use semantic colors and materials so light and dark modes remain readable.

## Implemented Redesign

### Settings

Settings were split into four native tabs:

- General: startup and notification behavior.
- Capture: clipboard output mode, history text storage, and shortcut recording.
- AI: base URL, model, system prompt, API key, connection testing, and AI Answer Mode.
- Storage: local save directory and rclone cloud upload configuration.

The new structure reduces scrolling fatigue and groups controls by user intent. Status rows now show connection or executable state with SF Symbol indicators. Cloud upload fields are disabled until rclone upload is enabled, which prevents users from editing inactive settings without context.

Implementation notes:

- Keep future settings inside the closest existing tab before adding another top-level tab.
- Prefer `Section` header labels with SF Symbols for scanability.
- Use section footers for recovery instructions, defaults, and constraints.
- Keep shortcut controls aligned with `LabeledContent` so labels and recorder buttons remain stable.
- Do not add large decorative cards inside settings. Settings should stay compact.

### Onboarding

Onboarding now presents a single permission-focused flow:

- Brand and purpose at the top.
- A material permission status card for Screen Recording.
- Primary action to grant access.
- Secondary action to re-check status after returning from System Settings.

This makes the first-run task concrete and avoids burying the required permission inside body text.

Implementation notes:

- Keep the onboarding window focused on the blocker for first capture.
- If more permissions are added, use one status card per permission and keep the primary action targeted at the next unresolved blocker.
- Continue checking permission when the app becomes active so returning from System Settings updates the state automatically.

### History

History now behaves more like a capture browser:

- A header shows the current capture count.
- The empty state explains the next useful action.
- Capture cards are larger and adaptive.
- Thumbnails load asynchronously and use the thumbnail path when available.
- Upload status is shown as an icon badge with a tooltip.
- Extracted text appears as a two-line preview when available.

Implementation notes:

- Keep history cards for repeated items only.
- Keep card metadata short: date, extracted text preview, and upload state.
- If future actions are added, prefer contextual menus or toolbar actions instead of filling every card with buttons.
- Avoid synchronous image loading in `body`; keep thumbnail work off the main actor.

### AI Answer Overlay

The floating overlay now has a clearer state header:

- Idle: waiting for capture.
- Processing: active AI request.
- Answer ready: selectable text.
- Copied: confirmation state.
- Error: visible recovery state.

The panel uses native material, a state icon, and concise subtitles. The clear button remains explicit, which is more discoverable than relying on tapping the panel.

Implementation notes:

- Keep the overlay small and readable. It should not become a full chat window.
- Preserve text selection for answers.
- Keep state changes visually distinct through icons and semantic colors.
- Avoid adding translucent custom backgrounds that fight system material rendering.

## Visual System

### Layout

- Settings: tabbed, fixed comfortable width, native grouped forms.
- Onboarding: single-column task flow with one status surface.
- History: adaptive grid with stable thumbnail aspect and fixed card spacing.
- Overlay: compact floating panel with header, content, and resize affordance.

### Color

Use semantic and system colors:

- `.primary` and `.secondary` for text.
- `.green`, `.orange`, and `.red` only for state.
- `.accentColor` for active or ready AI states.
- `.regularMaterial` for floating surfaces and repeated capture cards.

Avoid one-note custom palettes and opaque hardcoded backgrounds.

### Iconography

Use SF Symbols for native consistency:

- `camera.viewfinder` for capture and onboarding.
- `keyboard` for shortcuts.
- `sparkles` for AI.
- `externaldrive`, `folder`, and `cloud` for storage.
- Upload states use `clock`, `checkmark.icloud.fill`, `exclamationmark.icloud.fill`, and `minus.circle.fill`.

### Copy

Use short labels for controls and put guidance in section footers. Avoid visible instructional text about UI mechanics unless it explains a required system behavior, such as macOS permissions or notification settings.

## Future Improvements

1. Add a native toolbar to the history window for search, sort, and reveal-in-Finder actions.
2. Add contextual menu actions on history cards: copy image, copy OCR text, reveal file, retry upload, delete capture.
3. Add a compact status area to the menu bar menu showing the active clipboard mode, AI mode, and last capture result.
4. Add drag-and-drop from history cards to Finder or other apps.
5. Add a small first-run checklist after Screen Recording is granted: choose output mode, confirm shortcuts, and optionally configure storage.
6. Add accessibility audits for VoiceOver labels on history thumbnails and AI overlay state changes.
7. Add visual snapshot tests or a lightweight preview harness for Settings, Onboarding, History, and AI overlay states.

## Engineering Guardrails

- Run GitNexus impact analysis before modifying view symbols or app state entry points.
- Keep UI changes in feature view files unless window behavior requires `AppState` or AppKit controller changes.
- Preserve existing user preferences and defaults during layout changes.
- Build with the macOS deployment target in mind. This project currently targets macOS 14, so avoid APIs that require newer OS versions unless guarded.
- Verify with `xcodebuild` after UI changes and inspect the app in a real macOS window before shipping.
