# Changelog

## Unreleased

### DewShot 1.2.0

- DewShot re-registers configured shortcuts after wake, when your session becomes active, and when you start a capture from the menu bar. You can also choose Re-register Shortcuts in Settings. Switching away while editing a shortcut now ends editing and restores global shortcuts.

- Clear either or both shortcuts in the welcome window or Settings. Screenshot and recording commands remain available in the menu bar.

- Usage statistics and diagnostics now default to on when you finish setup. To turn them off, open Settings → Privacy & Permissions. Existing choices are preserved.

- The welcome window shows the screenshot shortcut on the left and the recording shortcut on the right, with each label close to its field. Translucent setup cards fade away as a lavender and peach sunset comes into focus for the selection demo. On macOS 26, the DewShot logo sits on a glass tile above setup, and both pages use untinted Liquid Glass buttons. The permission guide uses lighter borders, names the list to drag DewShot into, and places a Back button beside the draggable app row.

- Keep the scrolling screenshot preview close to the selection as the image grows taller and narrower.

- Keep the recording setup toolbar below the selection when switching from a screenshot. Both toolbars use the same placement near screen edges.

- Click MP4 or GIF in the recording toolbar to switch formats directly. With toolbar labels enabled, the button shows a Format caption. Otherwise, hover to see which format comes next.

- Avoid asking you to scroll back when manual scrolling stops and the same unmatched frame is sampled again. Reduce false matches when jumping between distant rows in a list.

- Show scrolling capture guidance in a dark toast centered above the selection, clear of the toolbar.

- Reduce unexpected stops when scrolling back up through faint images in short selections.

- Fix stalls and repeated rows when capturing short lists such as WeChat conversations.

- Click the direction arrow once to reverse automatic scrolling. Returning through captured content now tolerates small differences in scroll distance and localized rendering changes in chat text.
- Hide redundant tooltips on buttons with captions in the capture toolbar, scrolling screenshots and recording setup.

- Show a compact, labeled Auto Scroll, Pause or Resume button inside the scrolling screenshot selection, even when toolbar labels are hidden.

- Pause quietly at the end of a scrolling screenshot and skip previously captured rows when scrolling back manually. Retry brief window obstructions and failed captures before asking for help. Shorter hints explain when to retry, scroll manually or finish.

- Capture manual scrolling continuously and refresh the preview up to five times a second. Scrolling screenshots require a selection at least 80 pt tall. Automatic scrolling adjusts to selection height and stitching speed, ramps up after direction changes and tops out at 120 pt/s. It no longer scrolls backward to retry a missed match. Brief hints disappear on their own.

- Keep scrolling automatically when reversing direction through captured content. Only newly revealed rows extend the screenshot.

- Retry window detection when the selection overlay briefly blocks the first automatic scroll. Resume can now recover the original target.

- Fix automatic scrolling in Feishu and other apps with click-through windows above their content.

- Keep scrolling screenshots moving through temporary list animations. Verify small automatic steps against the image and retry uncertain matches before pausing.

- Click a highlighted scroll area to capture a detected list. Manual region selection remains available.

- Retry auto-scroll with a standard mouse wheel step when a list does not respond to pixel scrolling.

- Show labels below scrolling screenshot controls when Show Button Labels is enabled in Capture Toolbar settings.

- Use a checkmark for Finish in the scrolling toolbar. Place Play and Pause inside the selection when space allows, keeping them out of the saved image. A separate arrow shows the current direction.

- Start and resume auto-scroll with the pointer outside the selection. Wheel events target the original window at the center of the crop.

- Keep the scrolling preview and toolbar above the dimmed background. Highlight the full Finish button, explain missing auto-scroll permission and retry once if the page does not move at startup.

- Clear click and keyboard hints on pause and report disk space errors during recording.

- Choose MP4 or GIF from the toolbar. Set an optional countdown, GIF resolution, cursor visibility and click highlighting in Recording settings. Cancel preparation before the first frame.

- Pause or resume from the recording controls or menu bar. Confirm before restarting or discarding. See a preview while the file finishes and keep usable footage after interruptions.

- Copy recordings to history in the background and preserve existing files when save names collide.

- Stream GIFs at up to 15 fps and encode only changed areas. Reuse recording overlay buffers.

- Reduce peak memory while scrolling in either direction and exporting long screenshots as PNG.

- Start scrolling captures directly after selection. Auto-scroll takes small steps in either direction and waits for each frame to finish processing. Turn it off in Capture Toolbar settings to start manually.
- Ignore small local animations on stationary lists, target the selected display and region, capture the last visible content on Finish, and keep previous progress available after a capture error.
- Match scrolling controls to the capture toolbar, separate guidance from controls, and show the whole stitched image without a dark backdrop.

- Keep scrolling through regularly spaced text, retain fixed headers and taller footers once, and generate the live preview from the same pixels as the final capture.

### Development and release workflow

- Back up and restore the website Developer ID and Sparkle signing key in an encrypted disk image.

- Run DewShot Dev alongside production by default. Use the Dev menu for captures or start a dedicated global-shortcut test session.

- Name new release branches with the full version, such as `release/1.0.0`. Delete website release branches after verifying the merge and published tag.

- Mirror published website release DMGs and ZIPs to GitHub Packages by version after production verification.

- Open Draft PRs early for Store releases and patches, then merge after Apple confirms the version is live.

- Use App Store Connect CLI to upload registered Mac packages, sync localized metadata, validate submissions, and check the attached build and review state.

- Keep Mac App Store copy, declarations, and localized screenshots in the repository. Continue release work from verified Apple states and give explicit handoffs for blocked steps.

- Prepare Mac App Store releases and patches locally from temporary branches. Record candidate checksums and confirm the published Apple build before tagging and merging back.

- Preselect optional diagnostics and usage sharing on the App Store and TestFlight welcome screen.

- Exclude browser download metadata from the provisioning profile embedded in
  Mac App Store packages.

- Reuse the authorized save folder when saving a recording from History in the
  Mac App Store build.

- Prepare Mac App Store installer packages and include a privacy manifest.

- Add a local App Sandbox test build. It asks for a destination folder on first
  save and remembers permission to save screenshots and recordings there.

## 1.1.0 - 2026-12-14

- Redesigned screenshot and recording toolbars with customizable capture buttons.
- Smoother selection. Drag a selection to another display or draw a new one there.
- Quickly select a window or display. Start captures and recognize text from the menu bar.
- History opens, filters, and scrolls faster.
- Change your theme, shortcuts, and save location directly in the redesigned Settings window.

- Enable optional usage and diagnostics reporting in website builds, including selection response times.

## 1.0.1 - 2026-12-09

- Fix excessive memory usage.

## 1.0.0 - 2026-12-09

- Display the website edition as DewShot in Finder and macOS settings.

- Use the website as the default distribution channel. Check for newer releases from General Settings and install signed updates in the app with Sparkle.

- Prepare a bilingual website download for macOS and require Developer ID signing and notarization for direct distribution packages.

- Make website distribution the default release skill path. Open a Draft PR early, confirm changelog copy, package and verify the build locally, then publish the GitHub Release. Merge the download manifest and signed update feed together so Cloudflare deploys both from `main`.

- Add a bilingual website changelog starting with DewShot 1.0.0.

- Use the same Home and Changelog navigation and footer controls across the website.

- Show the latest version on the homepage and offer DMG and ZIP from its download menu.

- Link to each published version’s DMG and ZIP from its website changelog entry.

- Build the website with Nuxt and shadcn-vue, prerender both languages, and share release-note copy with the app updater.

- Show the new version’s release notes in the in-app update dialog before installation.

- Group system permissions, diagnostics sharing, and the privacy policy in Privacy & Permissions settings. Display the privacy policy as a standalone text link below diagnostics sharing. Use the standard grouped row for email support in General settings.

- Publish the DewShot product website at https://dewshot.deweyou.me/ with setup help, support contact, privacy policy, and a footer link to the GitHub repository.

- Activate the menu bar item and global shortcuts only after Get Started. Closing unfinished setup resumes it on the next launch.

- Use a subtle background tint when recording a shortcut in onboarding or Settings.

- Show required and optional permissions and separate screenshot and recording shortcut rows with compact conflict indicators and hover details. The welcome window uses a larger, theme-aware DewShot mark, a centered wordmark, and a monochrome Get Started button. Its start button requires screen access and two available shortcuts. Keep the permission guide beside the Settings window when a dialog opens.

- Start each local Dev session with usage statistics and diagnostics turned off.

- Add optional usage statistics and crash diagnostics with separate development and production projects.

- Assign a filename when taking a screenshot and keep it in History. Reuse an
  identical PNG in the save folder and keep different screenshots with colliding
  filenames as separate files.

- Show the destination folder after saving a capture from History.

- Show screenshot and recording shortcuts in the welcome window, with a bottom
  action card for Screen Recording access and a first screenshot.
  Accessibility and Input Monitoring are available as optional setup steps.

- Show a small permission guide beside System Settings when DewShot needs
  Screen Recording access. Drag the DewShot icon into the list if it is missing.
  The guide waits for the Settings window while the system permission prompt is open.

- Double-click a screenshot or recording in Quick Access to open it in the macOS default app.

- Align Quick Access screenshot toolbar icons and use a consistent color for enabled actions.

- Put Open in Default App and Save first in Quick Access for screenshots and recordings, with Copy at the end.

- Open Quick Access on the active display and move existing previews together when window focus switches displays.

- Use a continuous outline around the rounded edges of screenshot and recording previews.

- Apply the system accent color to the selected Capture History filter on first open.

- Add Clear History to its own menu alongside the Capture History filters, with confirmation before deleting cached screenshots and recordings.

- Keep Capture History tile actions visible while the pointer is over the tile and hide them immediately when it leaves.

- Use a native unified toolbar and system window controls in Capture History, with compact filters and no duplicate caption.

- Center short text-recognition results in the Quick Access screenshot preview, clear of its toolbar.

- Focus the first release on capture, preview, copy, and save. Open copies of screenshots and recordings in the macOS default app while the built-in editors are deferred.

- Automatically dismiss corner previews after 30 seconds by default. Choose
  10 seconds, 30 seconds, 1 minute, or Never in Capture settings.

- Use Command+Shift+R as the default shortcut for starting a recording.

- Allow one modifier for capture shortcuts. Check for enabled macOS shortcuts
  and exclusive reservations, and warn about common app shortcuts before saving.

- Match Settings dropdown arrows to the smaller disclosure arrows and use
  standard-size menu items.

- Automatically copy finished screenshots and screen recordings to the clipboard
  while keeping their corner previews. Turn this off in Capture settings.

- Simplify the recording player header and separate pinned-image window controls
  from the image.

- Give Capture History a window title, clearer tile metadata, and actions that
  match empty, filtered, or disabled history.

- Label scrolling capture’s Start and Finish controls, clarify its toolbar icon,
  and emphasize copy and save in Quick Access.

- Reduce the initial height of short OCR results and soften unselected text
  outlines. Give the recording stop action more visual weight than delete.

- Organize Settings into four panes and preview each appearance before selecting it.
  Use the native macOS split-view sidebar and a unified window header.

- Refine Settings spacing and control styling, with compact appearance previews,
  quieter shortcut fields, and save paths and permission status under their labels.

- Give Settings sidebar items more breathing room and use smaller navigation icons.

- Show permission purposes and granted status in Settings. Provide a single
  Settings link for missing access and explain optional permissions where
  automatic scrolling and recording keystroke hints are used.

- Choose Follow System, Light, or Dark in Settings. Both screenshot HUD capsules
  use untinted Regular Liquid Glass and follow the selected appearance. The desktop
  shows through the capsules while the surrounding selection stays dimmed.
  Use softer icon and dimension colors in both appearances.

- Require macOS 26 or later.

- Open a copy of a history screenshot in the default app or play a recording
  with a double-click or Return.

- Switch OCR results between selectable full text and individual blocks. DewShot
  remembers the last view.

- Explain when scrolling capture stops and how to continue or finish with the
  portion already captured.

- Confirm successful Quick Access copies and show the destination after saving.

- Keep the Start Recording title visible on its red button.

- Add a Launch at Login setting backed by macOS Service Management, with
  approval and failure feedback that reflects the system's real login-item state.

- Separate development packaging (`dev.deweyou.dewshot.dev`)
  from production packaging (`dev.deweyou.dewshot`), and document
  signing setup and recovery for a new development Mac. Builds with these
  identifiers require fresh macOS permissions when upgrading from Frame.

- Make screenshot and screen recording discoverable as separate menu actions,
  with native shortcut labels that follow the configured shortcuts.

- Show Screen Recording, Accessibility, and Input Monitoring together in
  Settings, refresh their state after returning from System Settings, and fully
  localize the Screen Recording permission flow.

- Confirm before permanently deleting a capture-history item, and show a native
  vertical scroller for long recognized-text results.

- Keep recognized-text cut labels readable when the OCR panel uses or switches
  to macOS Dark Mode.

- Show a fixed side preview during scrolling screenshots so users can see
  successfully stitched progress and detect interrupted matching before Finish.

- Build the full-resolution result incrementally from raw capture frames, avoid
  per-sample PNG encoding and retained full-frame history, and encode once at
  Finish without restitching the capture.

- Run incremental ingest and final encoding through an explicit background-safe
  worker boundary so starting a scrolling capture cannot violate MainActor
  isolation.

- Keep the last accepted preview and session available when a sample cannot be
  matched, with bounded canvas memory and historical-position fingerprints.

- Make automatic scrolling wait for each classified sample, confirm the bottom
  across three no-motion samples, and stop on historical repeats or unreliable
  overlap instead of bouncing back through the page.

- Keep sparse white-background pages stitchable when only a small amount of
  visible content moves between samples.

- Prevent scrolling screenshots from repeating earlier page sections when the
  captured page jumps back to a previously sampled position.

## 0.1.2 - 2026-07-12

- Improve the screenshot editor with a context-aware header style control, an
  icon-only color swatch selector and tiled palette dropdown, canvas tool
  shortcuts, and double-click object context switching.
- Add a setting for the Save Current default behavior so edited screenshots can
  replace the current preview or save as a new preview without prompting every
  time.
- Refine editor close prompts, expand text sizing through 96 pt, use an opaque
  canvas backdrop, hide selection HUD controls during delayed capture, and
  persist the last confirmed screenshot selection for ten minutes across Frame
  restarts.
- Remove the visible blue resize anchor from selected image annotations while
  retaining the top-right resize target.
- Make the image editor's Save Current, Copy, and Download controls a compact,
  evenly sized group, with Save and Copy / Save and Download tooltips.
- Rework the image editor toolbar with stable dark glass, clearer semantic
  groups, centered normalized icon rendering, and an attached Mosaic split
  control with a larger menu target.
- Align image editing, video preview/editing, and Quick Access control chrome
  around stable deep glass while keeping captured image and video pixels
  unmodified.
- Reduce the recording Quick Access duration badge so it stays legible without
  competing with the preview.

## 0.1.1 - 2026-07-06

- Add manual beta release tooling for version bumps, changelog rollover, DMG/ZIP
  artifacts, and SHA-256 checksums.
- Align recording Quick Access copy/download behavior with screenshot actions by
  dismissing the corner preview after successful actions.

## 0.1.0 - 2026-07-02

- Add the menu bar app shell, first-run Screen Recording permission guidance,
  and configurable screenshot and recording shortcuts.
- Add region, window, full-screen, delayed, and manual scrolling screenshot
  capture, including multi-display selection support and per-display full-screen
  output.
- Add the corner Quick Access preview stack with copy, save, close, drag-out,
  pin, larger preview, and edit entry points for recent captures.
- Add image annotation and editing tools for text, arrows, shapes, highlights,
  brush marks, mosaics, undo/redo, pinning, and saving edited results.
- Add local OCR flows for recognizing text from captures, reviewing recognized
  text, and copying selected text.
- Add selected-area recording as MP4 or GIF with cursor, click, and keyboard
  hint overlays, a visible recording boundary, and active recording controls for
  stop, restart, and delete.
- Add recording Quick Access previews with first-frame thumbnails, larger video
  preview playback, MP4 trim controls, speed export, copy, and download actions.
- Add local capture history for screenshots and recordings, including restore to
  Quick Access and configurable retention/storage cleanup.
- Add English and Simplified Chinese app strings for the primary capture,
  settings, history, OCR, editing, and recording surfaces.
