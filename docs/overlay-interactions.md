# Overlay Interactions

A first drag on another display starts a new region without an activation
click. A single click or movement below the drag threshold keeps the previous
selection.

Drag inside a fixed selection to move it between displays. The overlay under
the pointer takes over the region, toolbar and aspect lock. The region keeps
its size in points and the pointer offset, clamping to the display edges.
If the destination cannot fit it, the region stays on the last display that
can. Moving a fixed window selection turns it into a region. Creation and
resizing stay on the starting display. A capture always fits one display.

A continuous move uses one `selection_drag` sample with `drag_kind=move`,
including when the pointer crosses several displays. No display identifier
or separate display-switch event is needed.

```mermaid
flowchart TD
    Start["Overlay starts"] --> Restored["Valid remembered selection: restore"]
    Start --> Empty["No valid remembered selection"]
    Empty --> HoverWindow["Hover eligible window: temporary window selection"]
    Restored --> Fixed["Window selection fixed"]
    HoverWindow --> HoverEmpty["Hover empty space: clear temporary selection"]
    HoverWindow --> Click["Click suggested window: keep window selection"]
    Click --> Fixed
    HoverWindow --> DragInside["Drag inside suggested window: create manual region"]
    Outside["Outside selection"] --> Create["Crosshair: create a new region"]
    Inside["Inside non-fullscreen selection"] --> Move["Open hand: move the region"]
    Edge["Selection edge"] --> EdgeResize["Horizontal or vertical resize"]
    Corner["Selection corner"] --> CornerResize["Diagonal resize"]
    HUD["HUD controls"] --> Pointer["Pointer cursor and delayed overlay tooltip"]
```

The screenshot overlay should make every drag affordance visible before the user
clicks. Cursor shape and drag behavior must stay aligned.

## Rules

- A confirmed screenshot selection is remembered in user preferences for ten
  minutes, including across Frame restarts. The next overlay revalidates a
  remembered window ID against the current global window list, while a
  remembered region restores its saved rectangle. Either restored selection
  skips hover preselection. A full-screen capture, expiration, or a missing
  remembered window clears the memory.
- Without a valid remembered selection, a new capture starts empty. While the user
  has not clicked or dragged, hovering an eligible app window temporarily
  selects that window; hovering empty space clears it.
- Clicking the suggested window exits automatic window preselection and keeps
  that window selected. Dragging inside the suggested window exits automatic
  mode and starts a manual region selection from that point instead of moving
  the suggested window rectangle.
- The temporary hover-selected window keeps the crosshair cursor until the user
  clicks to fix it as the active window selection. Move and resize cursors apply
  only after a selection is fixed or manually drawn.
- Outside the selection uses the crosshair cursor and starts a new region.
  A small drag previews the rectangle immediately. Releasing before either
  dimension reaches 8 points preserves the click behavior. Both dimensions
  must reach 8 points before the size controls appear or capture is available.
- Dragging reuses the corner colors and redraws the old and new selection and
  toolbar bounds. Changes to the empty-state dimming still redraw the display.
  Corner contrast updates in the background once the selection settles.
- Inside a non-fullscreen selection uses the move cursor and drags the selected
  region. Fullscreen selections keep crosshair behavior inside so users can draw
  a smaller region again.
- Four corners and four edge centers are visible white handles. Corners resize
  diagonally; edges resize one dimension.
- Locked-ratio or Shift resize applies to corners and edges. Edge resize keeps
  the dragged edge fixed on its axis and adjusts the other dimension from the
  selection center.
- Scrolling screenshots require a selection at least 80 pt tall. A shorter selection stays editable with a brief height hint. The normal screenshot minimum remains 8 pt.
- The height hint and scrolling feedback share a noninteractive toast. Center it 16 pt above the selection, avoid the toolbar, and move below when space is tight. For edge-to-edge captures, use the upper part of the visible area. Brief hints fade after two seconds. Actionable errors and permissions remain visible while relevant.
- In scrolling mode, hovering over a window with no committed selection highlights a detected vertical scroll area. Click the marked area to start a region capture. If no scroll area is exposed, ordinary window selection remains available. Releasing a valid newly drawn region starts capture immediately. Moving or resizing a remembered selection keeps it editable. The scrolling action in the standard screenshot toolbar starts capture directly. The scrolling toolbar reads Show Button Labels at the start of each capture. The in-selection scroll control always shows its action beside the icon. For selections smaller than 144 × 120 pt on either axis, the action returns to the toolbar and follows its label setting. Starting in manual mode shows a two-second hint. Pausing does not show it. A persistent failed match shows a two-second prompt to scroll back, once until alignment recovers. The arrow shows the current direction. Clicking it switches direction and resumes automatic scrolling if paused. Changing direction automatically scrolls through previously captured rows and extends the preview at the opposite edge. Scrolling back over captured content and reaching the end of a moving list show no notice. At the end, the toolbar switches to Resume. Auto-scroll starts at the crop center and may retry inside the same detected pane without moving the pointer. If startup stalls, a two-second hint suggests manual scrolling. Brief obstructions and snapshot failures are retried silently. Persistent failures offer Resume or Retry. Capture limits and permission guidance stay visible until handled.
- HUD controls use pointer cursors. Buttons with captions below the icon omit hover tooltips. Overlay-owned tooltips are delayed and
  default below the control, falling back above only when needed.

## Key Files

- [Sources/FrameApp/SelectionOverlayWindow.swift](../Sources/FrameApp/SelectionOverlayWindow.swift) owns overlay hit-testing, cursor rectangles, resize behavior, handles, and HUD tooltip placement.
- [Sources/FrameApp/SelectionOverlayController.swift](../Sources/FrameApp/SelectionOverlayController.swift) owns the persisted ten-minute remembered selection lifecycle, region restoration, and window revalidation before overlays open.
- [Sources/FrameApp/HUDSizeControl.swift](../Sources/FrameApp/HUDSizeControl.swift) owns size HUD buttons, ratio menu state, and tooltip hover callbacks.

---
*Last updated 2026-12-14 for cross-display selection and movement.*
