# Architecture

```mermaid
flowchart TD
    HotKey[Hot key or menu] --> Overlay[Selection overlays]
    Overlay --> Selection[Region or window selection]
    Selection --> Capture[CaptureService]
    Selection --> Scrolling[ScrollingScreenshotSessionController]
    Scrolling --> Stitching[ScrollingScreenshotStitcher]
    Scrolling --> Capture
    Stitching --> Capture
    Selection --> Recording[RecordingService]
    Recording --> InputHints[Input hint event timeline and renderer]
    Capture --> History[Local capture history]
    Capture --> QuickAccess[Quick Access preview]
    Recording --> History
    Recording --> QuickAccess
    QuickAccess --> VideoPreview[Video preview]
    VideoPreview --> VideoEditing[MP4 trim and speed export]
    QuickAccess --> Output[Copy, save/download, drag, preview, pin]
    QuickAccess --> Workspace[Image workspace]
    History --> Workspace
    History --> VideoPreview
    History --> Output
    Settings[SettingsStore and AppStrings] --> Overlay
    Settings --> Recording
    Settings --> QuickAccess
    Settings --> Output
    Settings --> History
    Settings --> LoginItem[LaunchAtLoginService]
```

DewShot is a native macOS menu bar app. AppKit owns the runtime because the product depends on system-level behavior: status items, global hotkeys, Screen Recording permission, full-screen overlay windows, ScreenCaptureKit recording, pasteboard access, and local file output.

The first release routes screenshots and recordings to the macOS default app when users choose Open in Default App. The built-in editor implementations described below remain in the codebase. The recording preview uses native playback controls and supports copying and saving the original.

## Targets

- `DewShot`: executable entry point.
- `FrameApp`: AppKit adapters and user-facing capture flow.
- `FrameCore`: deterministic helpers that can be tested without AppKit.
- `FrameCoreTests`: unit tests for core behavior.
- `FrameAppTests`: AppKit component E2E tests for stable HUD and interaction behavior.

## Runtime Flow

See `DESIGN.md` for interface principles, including the native deep glass HUD,
white icon contrast, quiet HUD boundaries, and direct-manipulation capture
behavior.

1. `FrameApplication` starts `NSApplication` with accessory activation policy.
2. `AppDelegate` creates the menu bar item, hotkey controller, overlay controller, capture, scrolling screenshot, and recording services, active-screen resolver, preview controllers, and output writers. It rejects new capture shortcut entries while selection, scrolling screenshot, recording countdown, active recording, paused recording, or recording finalization is already in progress.
3. `StatusItemController` exposes menu commands for screenshot, capture history, settings, and quit. While recording, it switches to a red recording icon and adds a stop-recording action.
4. `SettingsWindowController` hosts the SwiftUI settings window, including Launch at Login, custom screenshot and recording shortcut recorders, screenshot save location, window screenshot style selection, local history controls, language selection, Screen Recording permission checks, and about/version details. `LaunchAtLoginService` keeps `SMAppService.mainApp` behind a testable project-owned boundary and reports the operating system's real registration or approval state instead of persisting a duplicate preference.
5. `SettingsStore` persists user-facing app settings in `UserDefaults`: screenshot shortcut values, an optional recording shortcut, screenshot save directory, window screenshot style, remembered screenshot selection, local history preferences, recording options, OCR languages, and language preference. The recording shortcut defaults to unset, and the window screenshot style defaults to Original.
6. `AppStrings` centralizes user-facing copy for Simplified Chinese and English. The language setting can follow the system language or force either supported language.
7. `HotKeyController` registers the selected screenshot shortcut and, when configured, the recording shortcut through Carbon and routes them to separate screenshot and recording setup flows.
8. `ScreenRecordingPermission` checks and requests macOS Screen Recording access.
9. `SelectionOverlayController` creates one overlay per connected `NSScreen`, owns window candidate lookup, and persists the last confirmed screenshot selection for ten minutes. It restores region selections from their saved rectangle, and revalidates window IDs against the current global window list so an eligible remembered window can move or survive a DewShot restart. It otherwise starts from an empty localized placeholder.
10. `SelectionOverlayWindow` shows a single active editable selection across displays, supports drag create/move/edge-resize/corner-resize interactions, and starts in an automatic window hover-preselection mode only when no remembered selection is restored and no user click or drag has occurred. In that mode, hovering an eligible application window marks it as a temporary window selection, moving over empty space clears it, clicking the suggested window fixes it as the active window selection, and dragging inside the suggested window starts a manual region selection from that point. It still supports double-clicking an eligible application window as an explicit marked window selection and clears selection on empty double-clicks. Without a current selection, the active overlay shows a centered localized placeholder instead of a `0 x 0` HUD. Its fixed-width HUD includes numeric width/height editing, current-ratio locking, preset ratios, anchored ratio resizing, and temporary Shift ratio locking without changing the HUD width. The same HUD can start vertical scrolling screenshots or switch into recording setup without closing the overlay. Starting dismisses selection, then shows a cancellable preparation panel. The floating recording controls and menu bar share the same session. Delay screenshot countdowns snapshot the current selection, hide the selection HUD, show a semi-transparent red countdown near the current screen's bottom center without a white outline, and make the overlay mouse-passive until capture completes.
11. `WindowCandidateProvider` adapts CoreGraphics window-list metadata into eligible ordinary application window candidates while excluding transient DewShot overlay/HUD surfaces and obvious non-application surfaces. Ordinary DewShot Settings and History windows remain eligible for window screenshots.
12. `CaptureService` converts the selected Cocoa rectangle into a Quartz capture rectangle and returns PNG data plus `NSImage`. Window captures pass through `WindowScreenshotDecorator` unless the selected window screenshot style is Original, which keeps the cropped window image raw.
13. `ScrollingScreenshotSessionController` starts on selection and serializes raw region captures from `CaptureService`. Only one frame is in flight. Automatic mode sends a private-source wheel event at the native pointer location, capped at 20 pixels. It waits 150 ms before sampling and classifies that frame before sending another event. Three unchanged samples, a historical repeat or a rejected match pause automatic scrolling. Users can switch direction, scroll manually or finish. After a capture error they can retry or keep the accepted pixels. `ScrollingScreenshotIncrementalPipeline` owns one full-resolution accumulator with bounded history and a canvas byte limit. The live path stores full-resolution RGBA spans in logical order. After 8 MiB of writes it moves them to an unlinked temporary file. Prepending splits a span after the fixed header. Appending replaces the old footer. Only successful writes change the logical image. Matching reads up to three content frames at the tail and one viewport at the head. The default 256 MiB logical canvas limit still applies. For previews up to 440 × 640 pixels, it caches quarter-width rows when the preview fits that width. The cache keeps source row indices and refreshes only the changed edge, including any fixed band. Skipped updates trigger a rebuild. The full-resolution canvas alone determines overlap and export. The nonactivating side panel fits the whole image outside the selection. Finish closes the HUD, drains pending work, samples once more after scrolling settles when possible, and streams the accepted rows through one zlib stream into PNG. Encoded output above 8 MiB uses a separate read-only file mapping that outlives the session. Quick Access uses a bounded preview with extra detail for center cropping. History and the clipboard receive full-resolution PNG, with TIFF generated on request. The existing `scroll_finalize` duration and outcome cover completion latency and failures. Memory and per-frame timing stay in local benchmarks.
14. `RecordingService` owns ScreenCaptureKit capture for one selected display region, hides DewShot-owned HUD windows from output, honors separate cursor and click choices, records held-key keyboard hints through `RecordingOverlayEventStore` plus `RecordingOverlayRenderer`, writes MP4 or GIF through the encoder boundary, and exposes pause, resume, stop, and cancel through `RecordingSessionControlling`. The sample queue accepts complete frames, drains before finalization and keeps overlay timestamps on the original clock. Encoders subtract pauses from media time. GIF retains one BGRA reference frame and one compressed block. It compares rows, encodes the changed rectangle with a local palette, extends unchanged frames and streams blocks to disk at up to 15 fps. MP4 skips overlay work during encoder backpressure. Recording keyboard hints prefer a listen-only `CGEvent` tap so ordinary background key-down/key-up events such as letters, numbers, space, and fn can be tracked; this path depends on macOS Accessibility/Input Monitoring approval and falls back to `NSEvent` monitors when the event tap cannot be created.
15. `ActiveScreenResolver` uses AppKit's active display for Quick Access. It falls back to the frontmost window or the first available display. While previews are visible, Quick Access checks for a change in active display and moves the stack together. Display configuration changes also trigger layout.
16. `QuickAccessPanelController` presents fixed-position screenshot and recording previews at the active screen's bottom-left corner, stacks mixed media cards upward with one shared card size, exposes localized icon-only hover actions, acts as the drag source for screenshot image content, and routes recording cards to a centered play preview affordance plus hover actions for download, copy, open in default app, and close. Recording start clears managed Quick Access previews. Stop shows a disabled thumbnail while the encoder finishes and history copies the file off the main thread. The history index is published on the main actor. The final recording card uses the original file when history is disabled or cannot import it. Its captured pixels remain unmodified; the hover action overlays, close/status/duration accessories, fallback placeholder, and two-second rounded right-side preview use shared deep HUD chrome. Image and recording hover previews use aspect-fit scaling at the original media ratio, and recording previews play muted in that panel.
17. Recording thumbnails use the first decodable MP4 or GIF frame when available, otherwise Quick Access and History show a lightweight video placeholder.
18. `VideoPreviewWindowController` opens a playable AVKit preview for local recording files. In the retained editing mode, MP4 previews hide native AVPlayer playback controls and the titlebar filename, place Save Current, Copy, and Download in a right-aligned, fixed-width output group aligned with the traffic-light titlebar controls like the screenshot editing workspace, and show DewShot's compact grouped bottom editor/control bar by default. The header and editor use the shared deep HUD chrome; the editor remains a timeline workbench rather than a duplicated toolbar. The bar provides a mini timeline for progress seek, trim handles, and read-only 0.01-second start/end labels, with the labels placed inside wide selections, outside narrow selections when room allows, and clamped at crowded edges. The timeline strip and trim handles use a pointing-hand cursor. The bottom row stays limited to a circular play/pause control, current/selected duration summary, and fixed speed presets from 0.5x through 8x through a dropdown. Preview playback is constrained to the selected trim range and pauses at the trim end. GIF previews stay preview/copy/download only. Copy and Download export the current dirty MP4 edit before output; Save Current asks whether to replace the current in-memory recording preview or create a new Quick Access preview. Closing a dirty MP4 preview asks for Replace Current, Save As New, Don't Save, or Cancel.
19. `ImageWorkspacePanelController` presents movable and resizable preview/edit workspace windows for preview sessions, plus separate image-only pinned windows. Preview/edit windows use native macOS close controls plus a top toolbar that leaves captured pixels unobstructed. Its toolbar shares `FrameHUDChrome` with video and Quick Access control surfaces. Initial windows use the image's original display size when it fits inside the visible screen margin; larger images are reduced to fit. Extra-tall images that cannot preserve their aspect ratio without exceeding the screen instead use a screen-bounded viewport, open fitted to width, allow pinch-out down to the whole-image fit, and use two-finger scrolling to reach the remaining vertical content. Normal screenshots keep aspect-locked window resizing. Trackpad magnification zooms the image content inside both preview/edit and pinned windows without changing the window frame; after zooming, two-finger scroll pans the enlarged image within clamped bounds so the viewport can inspect other areas without showing blank space. The OCR text-selection overlay shares the same image zoom and pan state so hit targets stay aligned. The workspace hosts an `ImageAnnotationCanvasView` for object-based screenshot annotations, opens with pointer/select active, lays rectangle/oval/line/arrow shape tools out as direct toolbar buttons, and only keeps mosaic as a split tool whose main icon activates the current mosaic mode while the adjacent chevron opens Region/Brush mosaic options. Its contextual header control uses a chevron-free color swatch plus palette and a contextual size slider; text sizes reach 96 pt, and the image canvas backdrop stays opaque black. Copy and download render the current edited screenshot and close both the preview/edit workspace and the originating Quick Access preview on success. Save Current follows the configured default; Replace Current updates the workspace's current edited screenshot and any still-active Quick Access preview in memory without overwriting external user files, while Save As New creates another Quick Access preview and keeps the workspace open. Closing a workspace with unsaved edits offers Save, Don't Save, and Cancel for direct defaults, while Ask Every Time retains the explicit Replace Current / Save As New branch. Pinned windows expose copy, download, and open in default app through a context menu while keeping the pinned image open.
20. `ClipboardWriter` writes captured images or recording file URLs to `NSPasteboard`.
21. `ScreenshotFileWriter` and `RecordingFileWriter` save output files to the configured screenshot directory, defaulting to Desktop when no custom directory is stored.
22. `CaptureHistoryStore` writes recent captures to `Application Support/Frame/History`, stores metadata in a JSON index, enforces retention and size limits, and keeps these cached files separate from user-saved files.
23. `CaptureHistoryWindowController` lists recent local captures, uses first-frame thumbnails for recording tiles when available, and reuses copy, save, delete, and restore behavior for tile actions. Restoring screenshots or recordings routes them back into the bottom-left Quick Access stack; restored recordings derive their duration from the cached media file so MP4 edit controls have a valid source duration.

## Boundaries

`FrameCore` contains code that should stay independent from AppKit side effects:

- screenshot and recording shortcut defaults, validation, display formatting, storage migration, duplicate checks, and reserved-shortcut rules
- screenshot filename generation
- recording filename generation
- recording options and elapsed-time accounting
- deterministic video editing state, trim validation, speed presets, and output duration calculations
- Desktop save URL composition
- selection rectangle normalization and validation
- deterministic selection sizing, ratio fitting, and center-preserving rectangle adjustment
- selection capture metadata for region selections and window selections with window IDs
- deterministic scrolling screenshot overlap detection and vertical image stitching
- window screenshot decoration style
- workspace close policy, selected editing tool state, and deterministic screenshot annotation document state

AppKit-specific code stays in `FrameApp`. Keep permission, capture, recording, pasteboard, panels, settings, localization, window metadata, and window behavior behind narrow adapters so future ScreenCaptureKit migration or UI changes are local.

## Current Tradeoffs

- `CaptureService` keeps capture platform calls isolated. Region captures still use `CGWindowListCreateImage` rectangular on-screen pixels. Window captures prefer ScreenCaptureKit single-window capture with shadow framing disabled, crop transparent or shadow-only margins, then either decorate the clean window image with the selected `Soft Backdrop`, `Canvas Glow`, or `Transparent Shadow` style or keep the cropped image raw when `Original` is selected. Window capture falls back to CoreGraphics with bounds framing ignored before using a region fallback.
- Scrolling screenshots reuse the rectangular region capture path repeatedly. Automatic scrolling defaults on and falls back to manual when macOS denies event posting. Before the first successful automatic step, two unchanged samples trigger one small line-based wheel event. If the list moves, the session keeps using line events, including after a pause. Once scrolling has progressed, reaching the bottom never triggers this fallback. ScrollingPaneDetector uses accessibility hit testing to locate vertical scrollbars and estimate list bounds within web scroll areas from row and group geometry. Detection reads no page text. The session checks the original window and the detected pane before posting a wheel event. Without a pane it uses the crop as the pointer boundary. The incremental engine bounds retained state and rejects unreliable samples instead of corrupting the accepted canvas. A static footer is retained once, while repeated historical content stops automatic assist. Region capture remains behind `CaptureService` so its current CoreGraphics adapter can be migrated to ScreenCaptureKit without changing stitching or session control.
- `RecordingService` is intentionally limited to one display per recording session. A full-screen recording is modeled as selecting the full screen on one display, not as a simultaneous multi-display recording.
- Selection overlay windows, recording HUDs, recording boundary overlays, and transient DewShot panels opt out of system capture sharing so DewShot controls are visible to the user but absent from screenshot or recording output. Mouse click highlights and held-key keyboard hints are output enhancements and are composited into recording frames instead of relying on capturing DewShot control windows.
- Local GUI development uses the `development` app variant and an Apple Development identity selected through `FRAME_CODESIGN_IDENTITY`. Keep the installed path stable to reduce TCC permission churn.
- Launch at Login uses `SMAppService.mainApp`. Its source of truth is macOS Service Management rather than `UserDefaults`; a replacement Mac must enable the login item again, and a `requiresApproval` state remains visibly requested until the user approves DewShot in System Settings.
- Screen Recording permission is sensitive to bundle identity, path, and signature. Keep local testing on a stable app path such as `~/Applications/DewShot Dev.app`, separate from the production `DewShot.app`.
- Localization currently uses the code-level `AppStrings` boundary instead of `.strings` resources to keep SwiftPM packaging simple for v0.1. Keep callers on `AppStrings` so a future resource-backed migration stays local.
- Local history is a recovery cache, not the user's saved-file library. Its defaults are enabled, 7-day retention, and a 2 GB capacity limit. Cleanup deletes only DewShot-owned cached files under Application Support. The production and development variants keep their existing `Frame/History` and `Frame Dev/History` directories across the rename.
- Screenshot and recording shortcut settings validate only local key/modifier shape, DewShot-reserved shortcuts, and duplicates between DewShot's two capture actions. The recording shortcut can be unset, so DewShot only registers it when a value is configured. DewShot does not proactively inspect system-wide macOS or third-party shortcut conflicts; Carbon registration failure rolls back to the previous working shortcuts.
- Audio recording is reserved in the recording options model but not implemented yet.

---
*Last updated: 2026-09-02 | Reason: add the Service Management boundary for Launch at Login*
