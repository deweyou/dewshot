# Build, install, and release DewShot

For prerequisites and change-specific checks, see the [development guide](../DEVELOPMENT.md)
or [中文开发指南](../DEVELOPMENT_ZH.md).

## App Variants

The packaging script owns the registered app identity mapping. Callers select a variant instead of entering bundle identifiers manually:

| Variant | App name | Bundle identifier | Output |
| --- | --- | --- | --- |
| `production` (default) | DewShot | `dev.deweyou.dewshot` | `.build/app/DewShot.app` |
| `development` | DewShot Dev | `dev.deweyou.dewshot.dev` | `.build/app/DewShot Dev.app` |

Inspect the resolved configuration without building:

```sh
scripts/package-app.sh --print-configuration
FRAME_APP_VARIANT=development scripts/package-app.sh --print-configuration
```

The release tooling always requests the `production` variant, even if the calling shell has another `FRAME_APP_VARIANT` value.

The different bundle identifiers isolate `UserDefaults` and macOS TCC permissions. Each variant keeps its existing capture history across the rename. Production uses `Application Support/Frame/History` and development uses `Application Support/Frame Dev/History`.

The packaging script also copies app resources from `Sources/FrameApp/Resources` into the app bundle. `DewShot.icns` is written to `Contents/Resources` and referenced by `CFBundleIconFile`; menu bar PNG assets are copied so `StatusItemController` can load `FrameStatusIconTemplate` as a template image.

For local GUI testing, sign the development variant with the exact Apple
Development identity listed by `security find-identity -v -p codesigning`.
See the [local installation flow](#manual-smoke-test) and
[signing setup for a new Mac](signing-and-device-migration.md#set-up-a-new-development-mac).

Production candidates follow the [release and patch SOP](release.md).

## Mac App Store and TestFlight

This lane is paused. Follow the [website release runbook](website-release.md) for current release acceptance.

The Store package uses the production App ID `dev.deweyou.dewshot` with
App Sandbox enabled. Have the App Store Connect app record and these signing
assets ready before building for TestFlight:

- An `Apple Distribution` or `Mac App Distribution` identity and private key.
- A `Mac Installer Distribution` identity and private key. Keychain may show it
  as `3rd Party Mac Developer Installer`.
- A `Mac App Store Connect` provisioning profile for the production App ID and
  its app-signing certificate.

```sh
FRAME_APP_STORE_APP_IDENTITY="Apple Distribution: Your Team (TEAMID)" \
FRAME_APP_STORE_INSTALLER_IDENTITY="3rd Party Mac Developer Installer: Your Team (TEAMID)" \
FRAME_APP_STORE_PROFILE="/path/to/DewShot.provisionprofile" \
scripts/package-app-store.sh
```

Use the exact identity names from `security find-identity -v` and keep the
profile and private keys outside the repository. The script creates a signed
`.pkg` in `.build/app-store/`. Follow the [App Store Connect CLI runbook](store-cli.md#上传与-testflight) to verify and upload the registered package.
For release acceptance, install the selected version and build through TestFlight.
Run that copy, record its version and build, then check capture, saving from History,
and playback of a saved recording. For first-run testing use a fresh test account
or Mac where the production app has not yet requested access. The
bundled privacy manifest declares local app preferences and elapsed-time APIs.

See Apple's [provisioning profile instructions](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile)
and [Mac packaging instructions](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution).

## Sandbox Smoke Test

Build with the existing Apple Development identity:

```sh
FRAME_APP_SANDBOX=1 FRAME_APP_VARIANT=development \
FRAME_CODESIGN_IDENTITY="Apple Development: Your Name (IDENTIFIER)" \
scripts/package-app.sh
frame_dev_source=".build/app-sandbox/DewShot Dev.app"
```

The bundle uses the development App ID and writes its own settings and history
in the sandbox container. To test it at the stable development-app path, follow
step 2 of the [manual smoke test](#manual-smoke-test) in the same shell. Grant Screen Recording if requested, then relaunch.

When testing a first launch without Screen Recording access, confirm the welcome
window shows the configured screenshot and recording shortcuts. Confirm the
menu bar item is absent and the shortcuts do not start captures. Close the
window and relaunch the app to resume setup. Start permission setup, confirm the
guide opens beside System Settings, and drag the app into the list if it is
missing. Enable access and follow any system prompt to relaunch. The welcome
window should resume with its screenshot action available. Test the drag in the
signed app because the destination is a system-owned privacy control.
Confirm that the two optional welcome rows open their respective settings pages
and that the screenshot action is available with both optional permissions off.

1. Capture a region using the global shortcut. Save from Quick Access and choose
   a folder outside the app container. Canceling the picker should leave the
   capture available to save again.
2. Quit and reopen the app. Save another screenshot and a short recording.
   Both should land in the same chosen folder without a second picker.
3. Reset the save location in Settings. The next save should ask for a folder again.
4. With Accessibility and Input Monitoring off, verify manual scrolling capture
   and recording with keystroke hints off. Check automatic scrolling and
   keystroke hints separately if their permissions are granted.

The folder picker, security-scoped bookmark lifecycle, and system permissions
require the installed signed bundle for end-to-end verification.

## Switching between production and Dev

### Local GUI test SOP

DewShot Dev can run alongside production. It has a labeled menu bar item and
uses the menu for captures. Its welcome page requires Screen Recording access.
This workflow uses the existing setup and capture telemetry and needs no
additional event.

1. **Start.** Verify the signed Dev bundle and check for active recordings
   before switching a running app. Use
   `scripts/dev-session.swift start "<verified Dev app path>"` in a retained
   terminal session for parallel operation. Add `--settings` to open Settings
   after onboarding. Verify the Dev process is running from the expected path.
2. **Test global shortcuts.** Use
   `scripts/dev-session.swift start --hotkeys "<verified Dev app path>"`.
   The helper restarts Dev and waits for the running production app to exit.
   Dev then uses the same shortcut checks and registrations as production.
3. **Test or hand off.** Keep Dev open when the user is trying it. For
   agent-only tests, end the session after the checks, including after a failure.
4. **Finish.** Run `scripts/dev-session.swift stop` from a separate terminal,
   even if the start terminal has closed. A shortcut session restores the
   production copy it paused when Dev quits. A parallel session leaves the
   current production process in place. Verify the running paths and retry
   safely if quit or restoration fails.

## Scrolling capture checks

In the signed Dev app use a numbered test page with pinned header and footer in Safari and Chrome. Repeat with a synthetic chat and a sparse document. Choose scrolling capture from the menu and drag a region, then repeat through the regular toolbar. Check the first frame, automatic movement, pause, manual continuation, one-click direction changes, bounce, a fast jump and recovery. Finish immediately after a small scroll. Compare first and last rows and check for missing or repeated text, controls and fixed bars in the PNG. Check the full side preview and independent notices in both appearances. Repeat off center on Retina and secondary displays. Disable Auto Scroll in Capture Toolbar, reopen capture and verify manual start, then restore the preference. Use a test identity without Accessibility to verify fallback. At the canvas limit check peak memory, time to final preview, and preservation of accepted content.

## Manual Smoke Test

1. Choose an Apple Development signing identity from
   `security find-identity -v -p codesigning`, then package the development build:

   ```sh
   FRAME_APP_VARIANT=development \
   FRAME_CODESIGN_IDENTITY="Apple Development: Your Name (IDENTIFIER)" \
   scripts/package-app.sh
   frame_dev_source=".build/app/DewShot Dev.app"
   ```

2. Quit the installed development app, replace it at `~/Applications/DewShot Dev.app`,
   then verify the signature before opening it:

   ```sh
   (
       set -eu
       : "${frame_dev_source:?Select the Dev bundle from the packaging step first}"
       installed="$HOME/Applications/DewShot Dev.app"
       codesign --verify --strict --deep "$frame_dev_source"
       mkdir -p "$HOME/Applications"
       if [ -d "$installed" ]; then
           backup=$(mktemp -d "$HOME/Applications/.frame-update.XXXXXXXX")
           mv "$installed" "$backup/"
           echo "Previous app saved in $backup"
       fi
       ditto "$frame_dev_source" "$installed"
       codesign --verify --strict --deep "$installed"
       codesign -dv --verbose=4 "$installed" 2>&1
   )
   ```

   Confirm an Apple Development authority, the expected Team ID, and
   `Identifier=dev.deweyou.dewshot.dev`. For a sandbox test, also run the
   following command and confirm it prints `True` before opening the app:

   ```sh
   codesign -d --entitlements - --xml "$HOME/Applications/DewShot Dev.app" 2>/dev/null |
       python3 -c 'import plistlib, sys; print(plistlib.loads(sys.stdin.buffer.read())["com.apple.security.app-sandbox"])'
   ```

   Once verified, launch the installed build using the [local GUI test SOP](#local-gui-test-sop).

3. Grant Screen Recording permission when prompted.
4. If a relaunch is required for permission changes, resume the same installed Dev build through the session helper.
5. Open `DewShot -> 设置…` / `DewShot -> Settings...`. Open Capture Toolbar, History, Privacy & Permissions, and About DewShot from the main page. Check that Back returns to the previous scroll position and that About shows the version and support link. Reopen Settings from another display and confirm it centers on that display.
6. Change the language between Follow System, 中文, and English. Confirm the menu, settings window labels, permission alerts opened after the change, Quick Access tooltips, and capture placeholder use the selected language. On the main page, turn Launch at Login on and confirm DewShot appears under System Settings > General > Login Items & Extensions; turn it off and confirm the login item is removed. If macOS reports that approval is required, confirm Settings explains where to approve it. In Privacy & Permissions, verify that granted rows show a checkmark and missing rows link to the matching macOS settings pane. Return to DewShot from System Settings and confirm the states refresh. With a dedicated test app that lacks optional access, verify that automatic scrolling offers Settings and allows manual scrolling, and that recording can start with keystroke hints disabled.
7. In Settings, switch between the Light, Dark, and Follow System appearance previews. Confirm the Settings window updates immediately and both screenshot HUD capsules, icons, dimensions, and tooltips remain readable over light and dark content. Open Capture Toolbar. Toggle button labels, hide an action with its round checkbox, and drag a right-hand grip to reorder the actions. Confirm the preview updates. Quit and reopen DewShot to confirm the choices persist. In After Capture, verify that a custom save folder persists. Open settings from the History window and confirm that the History page opens directly.
8. In Settings, change Window screenshot style between Soft Backdrop, Canvas Glow, Transparent Shadow, and Original. Confirm the labels localize and the selected value persists after reopening Settings.
9. Reset the screenshot save folder and confirm it returns to Desktop.
10. Confirm the menu has separate Capture Screenshot and Record Screen items, displays configured shortcuts, and keeps Record Screen available when its shortcut is unset. Start each flow from its menu item or configured keyboard shortcut.
    In the shortcut recorder, try a single modifier, a duplicate DewShot shortcut,
    an enabled macOS shortcut, and a common app shortcut such as Command+A.
    Confirm that dismissing a conflict or warning preserves the saved shortcut.
11. With no previous selection, confirm the active display shows a centered placeholder instead of a `0 x 0` HUD. After confirming a window capture, quit and reopen DewShot, then start capture again within ten minutes. Confirm the same live window restores as the initial selection without hover preselection, even after moving the window. After confirming a region capture, reopen the overlay and confirm the same rectangle restores without hover preselection. A full-screen capture, closing a remembered window, or waiting for expiry returns to the empty state.
12. Drag to create, move, or resize the region.
13. Press Enter to capture.
14. Confirm the `180x120` preview appears at the active screen's bottom-left corner with equal left and bottom padding.
15. With multiple displays, trigger capture while the active window is on one display and the pointer is on another. Confirm the first preview opens on the active display. Move only the pointer across displays and confirm the preview stays in place. Focus a window on the other display and confirm the existing stack moves together. Repeat with two windows of the same app on different displays.
16. Take multiple screenshots and confirm previews stack upward from the bottom-left corner.
17. Confirm the Quick Access preview cannot be moved by dragging its background.
18. Drag the preview image into a rich-text TextEdit document or Notes note and confirm the target receives image content.
19. Hover the preview and confirm icon-only save, copy, open in default app, pin, and close actions appear in a stable deep-glass action overlay while the captured pixels stay unchanged. Try OCR on a region with no text and confirm the result is centered in the screenshot card, clear of the toolbar, and dismisses automatically.
20. Confirm copy places an image on the pasteboard.
21. Confirm save writes `DewShot yyyy-MM-dd HH.mm.ss.png` to the configured screenshot folder, or Desktop after reset.
22. Double-click an eligible app window, capture it, and confirm the output uses the selected window screenshot style. Confirm Original keeps the cropped raw window output without an added background canvas while region screenshots remain undecorated.
23. Double-click the screenshot in Quick Access and confirm macOS opens a PNG copy. Repeat with Open in Default App and with a double-click in History.
24. Confirm pin closes the originating Quick Access card and opens a persistent image-only pinned window.
25. Confirm the pinned window has no toolbar or visible output buttons, keeps the image edge-to-edge, stays open after focus changes, and closes with the native red traffic-light close button.
26. Right-click the pinned window and confirm Copy and Download work without closing it.
27. Right-click the pinned window and confirm Open in Default App opens a PNG copy while the pinned window stays visible.
28. Use the screenshot shortcut again, draw a region, click the recording HUD button, and confirm the HUD switches into recording setup without closing the overlay.
29. Record a short MP4. Check default immediate preparation and both countdown choices. Cancel once and verify another capture can start. Check separate pointer and click options, then toggle mouse hints off and back on. During recording cancel restart and discard confirmations from both running and paused states. Verify the prior state returns. Confirm restart uses the same region and discard leaves no preview.
30. Pause from the HUD for five seconds, resume from the menu bar, then stop. Compare the active timer to playback and check the paused scene is absent. Repeat with GIF at each resolution. Verify the processing thumbnail is passive and the HUD disappears immediately. With a controlled stream interruption, check the clock freezes and accepted frames can be kept if the encoder is still writable.
31. Confirm the completed recording appears in a bottom-left Quick Access card with Open in Default App, Save, and Copy in that order, a centered play control, and Close in the corner.
32. Click the recording card's center play control once and confirm the built-in player opens with native play, pause, and seek controls, plus Copy and Download. Close the player, double-click the same spot, and confirm only the default app opens a copy. Repeat using Open in Default App from the toolbar.
33. Confirm Copy places the recording file URL on the pasteboard and Download writes `DewShot yyyy-MM-dd HH.mm.ss.mp4` to the configured screenshot folder.
34. Repeat with GIF selected and confirm `DewShot yyyy-MM-dd HH.mm.ss.gif` output is produced.
35. Select an entire single display as the recording region and confirm the recording HUD remains usable but is absent from the output.
36. Confirm local capture history lists recordings separately, opens playable recording files, copies file URLs, saves files, and deletes cached recording records.

Keep using the same `FRAME_CODESIGN_IDENTITY`, the `development` variant, and the same `~/Applications/DewShot Dev.app` path while iterating. Changing any of them can make macOS ask for Screen Recording permission again.

## CI

On pull requests and pushes to `main`, [CI](../.github/workflows/ci.yml) runs
the stable Swift suite, builds the app, packages the production variant, and
checks the executable, Info.plist values and signature metadata. Review the PR
result before merging. For the three local-only AppKit suites and desktop
checks, see [testing](testing.md#ci-expectations).

## Local Permission Reset

Keep existing permissions during routine rebuilds. For first-run testing or a
confirmed stale Dev entry, see [Reset Permission](permissions.md#reset-permission).

### Usage analytics and diagnostics

The optional sharing switch controls Firebase Analytics and Sentry. Local Dev
uses GA4 property 565657202 and Sentry project `dewshot-macos-dev`. TestFlight
uses a separate Apple stream in that GA4 property and the same Sentry project.
Website and App Store installations use property 565664100 and `dewshot-macos`.
Website releases carry the signed `FrameWebsiteDistribution` flag and production
resources only. Store builds verify the StoreKit transaction before routing.
Both paths respect the saved sharing preference. Unidentified bundles stay off.
For `selection_drag`, compare peak input-to-draw latency per gesture by
`drag_kind` and `build_number`. This excludes display presentation time.

Keep the three Firebase client plists in `.local/telemetry/` as
`GoogleService-development.plist`, `GoogleService-testflight.plist`, and
`GoogleService-production.plist`. Keep the two public client DSNs there as
`sentry-development.txt` and `sentry-production.txt`. CI can point
`FRAME_TELEMETRY_ROOT` at a provisioned directory instead. Store packages
require all five files. Apple Development signed sandbox builds also use a Mac
development profile for the Dev bundle ID. Set `FRAME_DEV_PROFILE` or place it
at `development.provisionprofile` in the telemetry directory for Keychain access. Normal source builds can run without telemetry.
The packager validates the registered app IDs, bundle IDs and Sentry project IDs
before signing. Never place an administrative token in this directory.

Every ordinary launch of the local Dev app starts with sharing off, including
after a previous connectivity test. To test delivery, start Dev with
`-FIRDebugEnabled` and turn on sharing in the welcome window or Settings → Privacy & Permissions. This enables both SDKs for that run. For a crash test that needs
collection on the following launch too, explicitly launch the Dev app with
`-shareUsageAndDiagnostics YES` on both runs. Inspect the Dev property's DebugView. Verify the
three custom event names and their documented parameters. Use the identical
build's dSYM when checking Sentry symbolication. TestFlight receipt routing
requires an installation delivered through TestFlight.

The App Store packaging script archives the matching dSYM next to the installer.
With a release-upload credential, upload the archive to both Sentry projects so
the same binary can be symbolicated on TestFlight and in production:

```sh
sentry-cli debug-files upload --org dewey-ou --project dewshot-macos-dev "$DEWSHOT_DSYM_ARCHIVE"
sentry-cli debug-files upload --org dewey-ou --project dewshot-macos "$DEWSHOT_DSYM_ARCHIVE"
```


## Product website

The Nuxt site lives in `website/`. Use Node.js 24 and run `npm ci` there.
Use `npm run dev` while editing. To verify the deployment output, run
`npm run typecheck`, `npm run generate`, and `npm run check:static`. Start the
local Workers preview with `npm run preview`. Nuxt prerenders both languages
into `.output/public/`, including the sitemap and the update files copied from
`public/updates/`. Check direct navigation, language and theme controls, and both download formats.

The Cloudflare Worker `dewshot` watches `website/*` on `main`. Workers Builds runs
`npm run generate` from `website/`, then `npx wrangler deploy` publishes `.output/public/`.
Check the production deployment against the merged commit. For a macOS release,
merge the download manifest and signed appcast in the same PR. See the
[website release procedure](website-release.md#打包验收和上架).
