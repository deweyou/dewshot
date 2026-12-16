# macOS Permissions

DewShot needs macOS Screen Recording permission because it captures pixels directly from the display instead of using the system screenshot picker.

The first page requires Screen Recording and offers optional Accessibility and
Input Monitoring setup. Each opens its System Settings page with a drag guide.
When global shortcuts are enabled, a card above the permissions shows both shortcuts. Both shortcut fields are directly editable, with conflicts marked on the affected field.
Continue requires Screen Recording and no unresolved shortcut conflicts. Both fields are optional. Use × in setup or Settings to clear either shortcut and use the menu bar instead.
The second page previews a selection. Take a Screenshot begins the first screenshot.
Until the user selects it, DewShot has no menu bar item or active global
shortcuts. Closing the welcome window quits the app. The next launch resumes
setup, including after a permission-related relaunch.

On recent macOS versions, the permission prompt may mention bypassing the system private window picker or directly accessing screen and audio. That wording is expected for apps that request Screen Recording or Screen & System Audio Recording access.

When DewShot opens the Screen Recording pane, it shows a guide at the bottom right of System
Settings. It moves from the source window when available on the same display, unless Reduce Motion is on. Turn on DewShot if it is already listed. If it is missing, drag the app
from the guide into the list or use the system add button. Follow any macOS
prompt to quit and reopen. The guide dismisses when DewShot can detect access. Back dismisses it and returns to the originating DewShot window if it is still open.

DewShot's Settings permission section also reports two feature-specific permissions:

- Accessibility allows DewShot to post automatic scroll events for scrolling screenshots.
- Input Monitoring allows live keyboard hints during recordings.

Screenshot and recording capture only require Screen Recording. In DewShot's
Privacy & Permissions pane, granted access shows a checkmark. Missing access shows a link
to the corresponding macOS settings pane. DewShot checks again when the
Privacy & Permissions pane appears or the app becomes active.

When Accessibility access is missing, the automatic scrolling control in the
capture HUD explains how to open Settings and leaves manual scrolling available.
If Input Monitoring is missing, the recording setup marks keystroke hints as
unavailable. Selecting that control offers a link to System Settings. The
recording can still start with keystroke hints off. Opening System Settings
closes the full-screen selection so that System Settings can receive input.

## Development Signing

TCC authorization is tied to app identity, path, and code signature. Ad-hoc signing is useful for CI and first-time setup, but it can make macOS treat rebuilt bundles as new apps.

For repeat local testing, sign the `development` variant with Apple
Development and keep one installed path, `~/Applications/DewShot Dev.app`.
When upgrading from a build with a Frame bundle identifier, grant Screen
Recording and any optional capture permissions again for the new app identity.
Follow the [local installation flow](development.md#manual-smoke-test).
Authorize that installed copy, then quit and reopen it before testing capture.

## Reset Permission

Use this only to reproduce first-run authorization or after confirming a stale
Dev entry. With authorization to clear its Screen Recording grant, run:

```sh
tccutil reset ScreenCapture dev.deweyou.dewshot.dev
```

Then reopen the current app bundle and request permission again.

## Distribution Note

For public ZIP or DMG distribution, sign the production variant with
Developer ID Application and submit it for Apple notarization.

The existing `setup_step` and `capture_step` events cover the first screenshot success rate. Clearing a shortcut needs no separate event. Moving between welcome pages does not count as a new setup visit.

The production and development bundle identifiers have separate TCC records:

- `dev.deweyou.dewshot` for DewShot
- `dev.deweyou.dewshot.dev` for DewShot Dev

See [Signing and development-device migration](signing-and-device-migration.md) before setting up or replacing a development Mac.

The welcome window shows Screen Recording as required for screenshots and recordings. Accessibility and Input Monitoring are optional. The drag guide pins the on-screen Settings window by its WindowServer ID and follows its position. When that window disappears, the guide hides, including while another Settings window is visible.
