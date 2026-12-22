<p align="center">
  <img src="Sources/FrameApp/Resources/DewShot.iconset/icon_256x256.png" alt="DewShot app icon" width="96" height="96">
</p>

<h1 align="center">DewShot</h1>

<p align="center">
  A native macOS app to capture, preview, copy, and save screenshots and screen recordings.
</p>

<p align="center">
  <a href="https://dewshot.deweyou.me/">Website and support</a> ·
  <a href="README_ZH.md">中文</a>
</p>

## Install and get started

The website download requires an Apple silicon Mac with macOS 26 or later. Download the disk image from the [DewShot website](https://dewshot.deweyou.me/en/), open it, and drag DewShot into Applications. Earlier versions were published as Frame on [GitHub Releases](https://github.com/deweyou/dewshot/releases).

1. Grant Screen Recording access and review both shortcuts on the first page. Click either shortcut and press a new combination to change it. Click × to clear either or both shortcuts. Resolve any remaining conflicts, then select Continue to preview a capture. Take a Screenshot adds DewShot to the menu bar, activates the shortcuts, and starts your first screenshot. If you close setup early, it resumes on the next launch.
2. Press `⌘⇧A` for a screenshot or `⌘⇧R` to start a recording. Both actions are also in the menu bar.
3. Use the corner preview to copy or save the result.

Screenshots and recordings are processed on your Mac. No account is required to use DewShot.

Use Settings → About DewShot → Software Updates to check for and install a newer website release. When you select Take a Screenshot, DewShot shares feature usage, operation timings, and crash diagnostics by default. You can turn sharing off in Settings → Privacy & Permissions.

## Menu bar and previews

In Settings → Capture Toolbar, drag buttons to reorder them, hide actions you rarely use, or show labels below the icons. The label setting also applies to the scrolling screenshot toolbar and to mouse and keyboard hints in recording setup. The Auto Scroll button inside the selection always shows its label. Menu commands and shortcuts stay available.

On multiple displays, previews follow the active window's display. Moving the pointer alone leaves them in place.
By default, DewShot also copies the finished screenshot or recording to the clipboard.
In Settings, use After Capture to turn off automatic copying or choose a save folder. Open History in Settings to change how long captures are kept.
Corner previews close after 30 seconds by default once the capture has been
copied or saved in history. Change the delay in the same settings pane.
The menu keeps Capture Screenshot and Record Screen as separate actions with
their configured shortcuts. It also has direct entries for full-screen capture,
delayed screenshots, scrolling screenshots, and text recognition.
Record Screen defaults to `Command+Shift+R`.
Customize these shortcuts in Settings with Command, Option, or Control
and a letter or number. DewShot checks for known conflicts before saving.

If a shortcut stops working, start a capture from the menu bar or choose
Settings → Shortcuts → Re-register Shortcuts. Both actions re-register your
configured shortcuts and leave cleared shortcuts empty.

## What You Can Do

### Screenshot

- Select an area with `Command+Shift+A`.
- Capture a window, or, with nothing selected, click the desktop and press Return to capture that display.
- Capture long pages or chat threads with a live side preview. In Scrolling Screenshot, click a highlighted scroll area marked with an arrow, or drag a region at least 80 pt tall to begin. Center the selection on the list you want to scroll. You can leave the pointer on the controls or outside the selection. Click the direction arrow to switch between scrolling down and up. Choose Pause to scroll manually. Scroll back manually or switch direction to revisit captured rows without duplicating them. Auto Scroll pauses quietly at the end. To start manually, turn off Auto Scroll in Settings → Capture Toolbar.
- Drag a selection to another display or draw a new one there.
- Save screenshots as PNG files.

### Record

- Click the current format in the recording toolbar to switch between MP4 and GIF. In Settings → Recording, choose a 3- or 5-second countdown or start immediately.
- GIFs capture up to 15 frames per second. Choose the original dimensions, 75%, or 50% in Settings.
- Choose whether to show the cursor, clicks, and pressed keys.
- Pause or resume from the toolbar or menu bar. Restart and discard both ask for confirmation. Play it from the corner preview.

### Preview, Copy, and Save

- Copy a screenshot or recording, or save it to your chosen folder.
- Hover to see a larger preview, pin a screenshot, or drag it into another app.
- Double-click a corner preview or choose **Open in Default App** to open a copy in the app macOS selects for that file type.
- Open a recent screenshot or replay a recent recording from History.
- Clear cached captures from the More Actions menu in History.

### Appearance

- In Settings, choose Follow System, Light, or Dark. The screenshot and
  recording toolbars use Liquid Glass and follow the selected appearance. The Capture group
  contains screenshot, recording, and text recognition settings.

### Start Automatically

- Turn on Launch at Login in Settings to keep DewShot available from the menu bar
  after signing in to your Mac.

## Permissions

DewShot needs the macOS Screen Recording permission so it can see what is on your
screen when you take a screenshot or recording. The name sounds broader than
screenshots, but macOS uses this permission for screenshot apps too.
On first launch, the welcome window guides you through this
permission and checks any assigned shortcuts before your first capture.
If System Settings opens, the DewShot guide shows how to enable it or drag
the app into the list when it is missing.

The welcome window and Settings list Accessibility and Input Monitoring as
optional permissions for automatic scrolling and live keyboard hints. Their
status refreshes after you return from System Settings.

See [macOS Permissions](docs/permissions.md) for more detail.

## Development

See the [development guide](DEVELOPMENT.md) for setup, change-specific checks, and the project knowledge base.
