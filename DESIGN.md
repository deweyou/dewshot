# DewShot Design

DewShot is a quiet native macOS utility. Its interface should feel like a small
system tool, not a branded dashboard.

For the first release, active surfaces focus on capture, preview, copy, and
save. Open in Default App opens a separate copy. The editor design below
documents the retained implementations for a future release.

## Brand assets

The welcome screen’s [logo](assets/brand/dewshot-logo.svg),
[DewShot wordmark](assets/brand/dewshot-wordmark.svg), and
[stacked combination](assets/brand/dewshot-lockup.svg) are available as
transparent SVGs. The lettering uses vector outlines. When embedding an SVG
inline, set CSS `color` to black on light backgrounds or white on dark ones.

## Product Feel

- Prefer native macOS behavior and system materials over custom-drawn controls.
- Keep permanent UI minimal. Show state and direct manipulation before adding
  buttons.
- Use SF Symbols for compact actions and always provide accessibility labels or
  tooltips.
- Keep copy short, factual, and Chinese-first for user-facing controls.

## Settings

- Use a 560 × 680 pt scrollable Settings window with one main page. Keep theme
  previews, language, launch at login, shortcuts, Capture, and After Capture
  on this page. Use lightly shaded groups, quiet dividers, system typography,
  and a shared trailing edge for controls.
- Open Capture Toolbar, History, Privacy & Permissions, and About DewShot in the
  same window. Use the native back button to return to the main page. Link
  directly to History from the History window. Keep version information,
  website updates, and support in About DewShot.
- Mark the active theme on its preview. Put the Capture Toolbar row below
  Launch at Login. On the toolbar page, give the label switch its own row below
  the preview. Edit button visibility and order in 42 pt rows with circular
  checkboxes on the left and drag handles on the right. Align the reset icon
  with the handles.
- Group screenshot style and OCR languages under Capture. Recording groups the optional countdown, GIF resolution, pointer, click highlights and their color.
  Put the save folder, clipboard, and preview delay under After Capture. Display
  the abbreviated save path on one line with middle truncation. Open the folder
  chooser from the whole row. Give custom locations a separate reset icon.
- Use inline shortcut recorders. Accept a letter or number with Command,
  Option, or Control, with Shift available as an additional modifier. Reject
  duplicates within DewShot and enabled macOS shortcuts before saving. Use
  exclusive registration to detect other exclusive reservations. Ask for
  confirmation on common application commands such as Command+A.
- Keep separate Screen Recording, Accessibility, and Input Monitoring rows.
  Explain each permission's purpose and show granted status or a single link to
  the corresponding System Settings pane. Recheck when the pane appears or
  DewShot becomes active. Explain optional permissions when the user selects
  automatic scrolling or keystroke hints.
- In Capture, show the selected OCR language count and open the language
  chooser as a sheet from the entire row.

## Screenshot Overlay

- The selected region stays undimmed; the area outside the selection is dimmed.
- Selection chrome is border-first: a subtle white outline plus clear corner
  handles.
- Use recognizable resize affordances: L-shaped corner handles and small
  mid-edge handles, kept in the black/white system rather than introducing an
  accent color.
- Cursor shape should explain the next action: crosshair outside the selection,
  move inside a non-fullscreen selection, edge resize on edges, and diagonal
  resize on corners.
- Avoid filling the selected area with color. Users need to inspect the content
  they are selecting.

## Capture HUD

- The menu bar menu exposes Capture Screenshot and Record Screen as separate
  direct actions. Show configured shortcuts using native menu key equivalents;
  use Command+Shift+R as the default for Record Screen, and keep the menu
  action available when the shortcut is unset.
- Group full-screen capture, delayed screenshots, scrolling screenshots, and
  text recognition below the main capture actions. Full-screen capture
  runs immediately. For the other actions, use the existing selection overlay
  and run the chosen action on Return.

- Use untinted AppKit Regular Liquid Glass for both capture HUD capsules.
  The glass and tooltip follow the app appearance. Pair the native material
  with charcoal icons in light appearance and soft light gray icons in dark
  appearance.
- Keep the HUD small and low-priority. It should not compete with the selected
  content.
- Keep HUD width stable while users edit size, toggle ratio lock, or open ratio
  presets. Avoid adding extra persistent buttons when an inline icon can carry
  the interaction.
- Place compact action icons on the left and the size readout on the right.
  Keep both screenshot HUD capsules 42 pt high for icons only and 44 pt high
  with captions. Space labeled button centers 40 pt apart so adjacent 40 pt
  hover circles touch. Keep a 2 pt inset along each end arc and reserve
  extra space only for the recording divider.
  Keep accessibility labels for all actions. Omit hover tooltips when a caption appears below the icon.
  Prefer placing the screenshot HUD outside
  the selection, below when space allows and above for bottom-edge selections.
- Use a dashed selection rectangle for area capture and a framed vertical
  arrow for scrolling capture. Show a thin divider before recording setup when
  it follows all other visible actions. Use the same tint for all six icons
  and reserve red for Start Recording in setup. Show screenshot tooltips
  after 350 ms of hover.
- The scrolling screenshot toolbar follows the capture toolbar label setting. Keep it 42 pt high for icons and 44 pt high with captions. Show the current direction on the arrow button. One click switches direction without opening a menu. Label the available auto-scroll action. The separate in-selection control always pairs a 12 pt symbol with a 13 pt action label. Use 32 pt height, 12 pt horizontal padding, 8 pt corners and a 12 pt bottom inset.
- Default to six icons without captions. In Settings → Capture Toolbar,
  preview changes to order, visibility and optional captions below the icons.
  Keep at least one button visible. Preserve the position of hidden buttons
  and keep direct menu commands and shortcuts available.
- Size is persistent in screenshot modes. If a mode cannot edit size, disable
  editing rather than hiding or moving the size position.
- Size editing uses fixed-width numeric fields. Commit edited dimensions on
  Enter, blur, or related control actions; do not apply partial input while the
  user is typing.
- Stack the editable W and H values in the 110 pt size capsule, with width
  above height. Use monospaced W and H labels and align the digits.
  Keep inputs transparent on hover and focus. Show the I-beam pointer
  and preserve the native insertion point and text selection.
  Place the open or closed padlock and the ratio preset chevron to the right
  of a vertical divider. Open the preset menu on mouse-down. Point the
  chevron up while the menu is open and down when closed, without animation.
  Reset the chevron on dismissal or selection, before the native menu finishes
  fading out. Use the same layout in recording setup.
- Shift-drag temporarily behaves like ratio lock, then restores the prior lock
  state when Shift is released.
- Do not show a persistent confirmation button. Enter confirms; Esc cancels.
- Prefer direct manipulation. Window capture should primarily use hover
  highlight plus click/Enter, not a heavy button workflow.
- With no active screenshot selection, click the desktop to select the clicked
  display and press Enter to capture it. A single click on the desktop
  preserves an active selection. Double-click the desktop to switch an
  active window selection to that display, or double-click a window to
  select it. Drag to draw a new region.
- After confirming a screenshot selection, remember it for the next ten minutes,
  including after DewShot restarts. A window selection revalidates its window ID
  against the current global window list before restoring it, while a region
  selection restores its saved rectangle. Either valid selection suppresses
  hover-based window preselection. A full-screen capture, a missing remembered
  window, or expiration clears the memory.
- Hover state is a circular background behind the icon, not a full cell or
  whole-toolbar highlight.
- Tooltips should be delayed and owned above the overlay/HUD layer. Default
  placement is below the hovered control, flipping above only when there is not
  enough space.
- Group the two capsules in a native glass container and use the material's own
  edge. Keep the selection scrim around the controls and reveal the desktop
  directly through the glass. Choose icon colors from the app appearance and
  keep hover fills subtle.
- Delay screenshot countdowns are passive: after the user starts the countdown,
  keep a prominent semi-transparent red countdown near the current screen's
  bottom center while letting underlying apps receive mouse interaction. Hide
  the selection HUD for the countdown so it cannot obstruct the desktop. Avoid
  a white outline around the countdown.

## Recording HUD

- The recording setup inherits the screenshot HUD appearance, with compact
  controls and delayed tooltips. Keep setup below the selection with a 10 pt gap.
  Use the same edge fallbacks as the screenshot toolbar. Both setup capsules are 44 pt high. Inset
  the 36 pt red Start Recording capsule by 4 pt and size it to its localized
  white title. Use adjacent 40 pt mouse and keyboard controls and follow the
  capture toolbar label preference. Keep MP4/GIF visible in either mode.
- The screenshot HUD may switch into recording setup without closing the
  selection overlay. Setup controls stay compact and cover start recording,
  MP4/GIF format, cursor visibility, and keyboard hint visibility. Use a 40 pt button that switches directly between MP4 and GIF. Show the Format caption when labels are enabled. Otherwise center the current format and name the next format on hover. The mouse button
  toggles the last enabled combination of cursor and click highlights.
- Mouse hint color is a recording output preference in Settings. Keep the
  recording setup HUD focused on showing or hiding mouse hints, while Settings
  owns a small curated preset set. In Settings, present it as a quiet preset-only
  swatch picker with a checkmark selected state; avoid custom color wells and
  reset actions for this preference.
- Keyboard hint visibility is retained as a setup option, but recording start
  must not show a static placeholder hint. Reintroduce a keyboard hint overlay
  only when it reflects real key activity.
- Start immediately by default. Offer three and five seconds in Settings.
  The preparation panel stays cancellable through the first accepted frame.
- Active recording freezes the selected rectangle and replaces size editing
  with elapsed recording time. The action group contains pause/resume, stop, restart, and
  delete. Pause turns the timer orange. Restart and delete pause while
  awaiting inline confirmation. Cancel restores the prior running state. Keep these actions icon-only. Use the same untinted Regular Liquid
  Glass capsule as recording setup, with a 44 pt height, 40 pt circular
  highlights, and 2 pt leading inset. Keep the stop icon and elapsed time
  red. Adapt restart and delete icons to the current appearance.
- During active recording, keep a visible non-interactive mask and selected
  region around the recorded rectangle while allowing desktop apps below it to
  receive mouse and keyboard interaction. Follow the screenshot selection visual
  language instead of switching the selection chrome to red.
- The recording HUD should sit outside the selected region when space allows.
  For full-screen selections it may sit inside the screen so controls remain
  reachable, but DewShot-owned HUDs, recording boundaries, and keyboard hint
  overlays must not be recorded into the output.
- Stop actions acknowledge immediately: close the HUD and mask, then show a disabled
  Quick Access preview until the file is ready. Interruptions stop the clock
  and offer to finish the accepted frames, restart or discard.
- Do not add a stop-recording keyboard shortcut in this version. The HUD and
  red menu bar recording state are the stop surfaces.

## HUD And Workspace Chrome

- HUD-like controls share one visual language across capture, Image Workspace,
  video preview/editing, and Quick Access surfaces.
- Use capsule geometry to group related controls in the capture launcher and
  image editor. Center the editor's markup tools in one quiet capsule. Give
  standalone actions pill backgrounds and keep the window header aligned
  with the native window controls. Center the text and chevron as one group
  inside menu pills, with equal padding at both ends.
- Scrolling capture starts on selection. Use the same Regular Liquid Glass capsule as the capture toolbar. Center Pause or Resume inside the selection, 12 pt from its lower edge. Keep Finish, direction and Cancel outside. Keep all controls together outside for selections narrower than 144 pt or shorter than 120 pt, and for permission or retry actions. Show guidance separately so controls stay in place. Fit the complete image inside the side preview without a dark backing or status dot. Keep the visible image edge 12 pt from the selection as the image narrows on either side.
- Use short visible labels for starting recording and the recording format. Keep secondary actions compact and give
  icon-only buttons a tooltip and accessibility label.
- Actions that are visible before their behavior is implemented stay disabled:
  no pointer cursor, no hover fill, and disabled tint.
- Use a circular or capsule-shaped highlight with an accent tint and a light
  glyph for selected tools. Use the same shape for pointer feedback.
- The window action row extends behind the native traffic lights. Give the
  editor toolbar, inspector, and canvas surround a shared neutral background.
  In the expanded workspace, leave the same gap above and beside the canvas.
  Give secondary output actions a quiet resting appearance.
- Workspace windows should open with the image area matching the screenshot
  aspect ratio so the initial preview does not show letterbox/pillarbox edges.
- Workspace resize keeps the image area at the screenshot aspect ratio while the
  top toolbar keeps a fixed height. This avoids empty preview fill during normal
  window resizing.
- During a live corner resize, keep the initial resize axis stable until the drag
  ends so AppKit and DewShot do not alternate competing aspect-ratio corrections.
- Resizable workspace windows must set a minimum width that keeps the full
  toolbar visible at the smallest allowed size.
- Image Workspace panels use the native macOS window shadow because the surface
  behaves like a real movable and resizable window. Avoid custom shadow gutters
  unless the workspace becomes a borderless HUD-like surface again.
- Pinned windows give the image its own surface below the native titlebar.
  Put output actions in the context menu.
- Pinned image windows expose Copy, Download, and Open in Default App through
  the context menu. Keep the pinned window visible when performing these actions.
- Every icon-only action must keep a tooltip and accessibility label.
- Video Preview output actions follow the workspace's traffic-light-safe header
  pattern: a compact, right-aligned group of fixed-width icon cells with a
  centered hover circle. Keep playback, duration, speed, and the timeline in the
  bottom editor bar. Use a few subdued frames in longer MP4 timelines to help
  users find a position without hiding the trim handles or time labels.

## Quick Access

- Quick Access is a small fixed post-capture preview with icon-only hover
  actions. For screenshots, order them as Open in Default App, Save, Recognize
  Text, Pin, and Copy. Keep Close in the corner.
- Double-click the media in a completed preview to open it in the macOS default app.
  A single click on a recording's play control opens the built-in player after
  the system double-click interval.
- Use one tint for enabled hover toolbar actions. Center the screenshot actions
  in equal-height buttons and adjust symbol sizes for their visible bounds.
- Auto-copy is on by default and lives in Capture settings. Copy screenshots
  as images and recordings as files after capture completes, and keep their
  previews available. Copy only the active display's image during a multi-display
  full-screen capture. A scrolling capture copies its final stitched image.
- Each preview auto-dismisses after 30 seconds by default once its result has
  been copied or stored in history. Capture settings offer 10 seconds,
  30 seconds, 1 minute, and Never for subsequent previews. Start the timer
  after final stitching and pause it during hover, pointer interaction, OCR,
  or temporary hiding.
- Keep captured image and video pixels visually true. Apply stable deep glass
  only to hover action overlays, close and duration accessories, fallback
  placeholders, and the larger hover preview shell so arbitrary media or
  wallpaper cannot lower control contrast.
- Keep the OCR spinner on its action button. Show short OCR results in a compact,
  click-through message centered in the screenshot preview. Dismiss it automatically.
- Anchor the preview stack to the active screen's bottom-left corner with equal
  left and bottom padding. Move the stack together when window focus changes
  displays. Pointer movement alone leaves the stack in place.
- Multiple previews stack upward from the bottom-left corner.
- Dragging the preview image outputs image content to targets that accept PNG
  pasteboard drags.
- The built-in image editor uses a movable preview/edit window that stays open across focus
  changes. If there are unsaved edits, Escape or the native close control asks
  Save, Don't Save, or Cancel. Save follows the configured Save Current default;
  only an explicit Ask Every Time preference exposes Replace Current / Save As
  New in this close flow. Pin behavior is handled separately as an image-only
  pinned window.
- Opening workspace again for the same captured screenshot activates the existing
  preview/edit window instead of creating duplicates.
- Undo and Redo sit beside the traffic lights. Center the markup group in the
  remaining space before Copy, Export, and Save Current. Use 36 pt targets
  and 18 pt glyph boxes for markup. Give Save Current the primary treatment.
- Open the right inspector by default. The titlebar toggle hides it and
  returns the width to the canvas. Selecting a tool or object changes the
  inspector's controls. Give shapes a color, width, and line or fill controls.
  Give text a font, size, bold and italic, alignment, and color. Show all four
  redaction modes in a two-column grid with a visible selection. Group the
  current tool’s controls on one quiet surface. Keep compact image commands
  and zoom together at the top of the inspector. Share one low-contrast
  capsule across the image commands. Use a quiet text action for Fit.
- Put Crop, Resize, Transform, and zoom controls in the inspector when it is
  expanded. Crop replaces the tool controls with aspect ratio, pixel dimensions,
  Cancel, and Apply. When the inspector is collapsed, restore a compact editing
  row and footer zoom controls. Keep the window frame stable when toggling.
- Return applies the crop and Escape cancels it. The canvas status row shows
  actual pixel dimensions and feedback. The canvas has an opaque work area and a
  checkerboard where the image has transparent pixels.
- Crop, resize, rotate, flip, and raster adjustments share undo with annotation
  edits. Guides and object handles are visible on canvas only. Shapes use
  corner handles. Lines and arrows use their actual endpoints. Hold Shift
  while drawing to constrain shapes and angles, and hold Option while
  dragging with a drawing tool to draw over an existing annotation.
- Inline text starts on a blank click. Drag for a fixed-width text box.
  Double-click to re-edit text and press Escape to restore it as it was before
  entering that edit. The text editor keeps native selection and clipboard
  shortcuts. With the canvas focused, `V`, `R`, `O`, `L`, `A`, `B`, `T`, `H`,
  and `M` switch tools, and `[` / `]` step through common sizes.
- Mosaic has a compact split control for Region, Brush, Blur, and Solid
  Redaction. Preview the effect during the drag. Block size and brush width
  are independent. Draw solid redactions above the other objects and omit
  text intersecting them from OCR selection. Share a flattened image when
  redaction is used. Editable project files include the underlying image.
- Copy and Export deliver the currently rendered image, show feedback, and
  keep the editor open. The Copy and Export actions leave history as it is.
  Save Current follows the configured default. Replace Current updates the
  history entry and any active originating preview. Save As New creates a
  separate history entry and a preview. If history cannot store the result,
  offer to export it. Keep the editor dirty until the file is written.
  The current session keeps editable objects and undo after a save.
- A local `.frameimage` project stores the current raster and objects so a user
  can continue editing later. An image exported from the same session contains
  the flattened result. Importing a local image opens a new session, so replacing
  the history version leaves the source file in place.
- It should stay lightweight and dismissible, without blocking normal system
  usage.
- Starting a recording temporarily hides existing Quick Access cards; it must
  restore them after recording completes or fails, then stack the new recording
  card with the existing previews instead of clearing the stack.
- Screenshots and recordings share one Quick Access stack and one visual
  language. Recording cards use the centered play affordance to open Preview;
  hover toolbar orders Open in Default App, Save, and Copy. Close stays in the corner. The
  first release uses native controls for MP4 playback. In the retained editing
  mode, MP4 windows hide the native AVPlayer
  playback controls and titlebar filename prominence, keep Save Current, Copy,
  and Download in the same right-aligned header row pattern as screenshot
  editing, and show DewShot's compact grouped bottom media control strip by
  default. The strip uses a mini timeline for progress/seek, start/end trim
  handles, and read-only start/end time labels, with time labels placed inside
  wide selections, outside narrow selections when room allows, and clamped at
  crowded edges. The timeline strip and trim handles use a pointing-hand cursor.
  The bottom row stays minimal and aligned to the mini timeline's visible track:
  a neutral circular play/pause icon button with no native focus ring or blue
  accent fill, a current/selected duration summary that adds output duration
  when speed is not `1x`, and a speed dropdown sized so Chinese labels and the
  longest preset do not clip. Do not add a bottom Trim chip or make the controls
  read as a large form. Use the first decodable recording frame as the thumbnail,
  with a lightweight video placeholder as the fallback.
  Screenshots and recordings should render in the same fixed card size,
  preserving media aspect ratio inside that footprint. Keep the rendered content
  size asserted so the preview cannot collapse into a thin strip.
- Hovering a Quick Access card for two seconds opens a transient rounded
  right-side popover without an arrow. Image and recording previews render larger
  using the original media aspect ratio and aspect-fit scaling so the full image
  or video is visible; recording previews play muted and close with the hover
  state.

## History

- Use History to recover recent captures. Prefer preview
  tiles over table rows so screenshot content remains the primary surface.
- Use a native macOS window with system traffic-light controls, a material
  background, a unified AppKit toolbar, and `fullSizeContentView`. Keep the
  titlebar and window buttons drawn by the system.
- The titlebar chrome should blend with the content background. Keep the
  traffic-light safe area clear and put compact filters at the trailing end of
  the toolbar. Give More Actions its own glass button, with space between it
  and the filters. Start the grid below the system toolbar.
- History tiles follow the Quick Access visual language: rounded image preview,
  fine translucent border, compact metadata, and icon-only hover HUD actions.
- Single-click selects a history tile. Double-click or Return opens the selected
  screenshot as a copy in the default app or recording in DewShot's video preview.
  Restore brings the capture back to the bottom-left Quick Access stack.
  Restored recordings must keep enough media metadata, including duration, for
  the same preview and export actions available after a fresh recording.
- Recording history tiles should use the first decodable recording frame as the
  preview image and fall back to a lightweight video placeholder only when
  decoding fails.
- Keep history actions hidden until the tile is hovered. Place capture time on
  the first line below the preview and keep dimensions and size secondary.
  Empty history offers a capture action, a filter reset, or a route to Settings
  depending on why the grid is empty.
