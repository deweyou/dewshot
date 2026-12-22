# Signing and Development-Device Migration

This runbook records the durable Apple signing setup for DewShot. Use it when onboarding a new development Mac, recovering a signing environment, or checking which credential belongs to which build lane.

## Stable Project Identities

The Explicit App IDs are registered in the Apple Developer account and do not need to be recreated for each Mac:

| Purpose | App name | Bundle identifier |
| --- | --- | --- |
| Public production app | DewShot | `dev.deweyou.dewshot` |
| Development and signing checks | DewShot Dev | `dev.deweyou.dewshot.dev` |

The Apple Developer Team ID is `6JKX7TG2AN`, verified from the signed development bundle on 2026-09-02. This value is not a private key, but it should change only if DewShot deliberately moves to another Apple Developer team.

Do not create another App ID for a replacement Mac. A Bundle ID identifies the app; it is not a certificate, private key, or provisioning profile.

The two variants have separate `UserDefaults`, TCC permission records, and capture-history caches. Production retains `Application Support/Frame/History`; development uses `Application Support/Frame Dev/History`.
When switching from a build with a Frame bundle identifier, macOS uses a new
preferences domain and requires fresh permission grants. Existing capture
history remains in the same directories.

## Build and Signing Lanes

| Lane | Variant | Signing identity | Stable app path | Purpose |
| --- | --- | --- | --- | --- |
| CI package check | `production` | Ad hoc | CI workspace only | Compile and validate bundle structure |
| Daily local GUI work | `development` | Apple Development | `~/Applications/DewShot Dev.app` | Stable development identity for TCC and Launch at Login |
| Public release | `production` | Developer ID Application | `/Applications/DewShot.app` | Hardened, notarized distribution outside the Mac App Store |

Developer ID must never be used for ordinary local iteration. Public artifacts must never fall back to ad-hoc or Apple Development signing.

## Set Up a New Development Mac

1. Install Xcode and select its command-line tools. Confirm `xcode-select -p` and `swift --version` succeed.
2. In `Xcode -> Settings -> Accounts`, sign in with the Apple Account and select the paid developer team.
3. Open `Manage Certificates`, create an `Apple Development` identity for this Mac, and wait for it to appear in the login keychain with a private key.
4. Run `security find-identity -v -p codesigning`. The output must list `Apple Development: ...` and at least one valid identity.
5. If Keychain Access reports that the Apple Development certificate is not trusted, inspect its issuer. DewShot's current development identity uses `Apple Worldwide Developer Relations Certification Authority`, organizational unit `G3`. Download and import [Worldwide Developer Relations - G3](https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer), then verify again. Keep Apple certificates on system-default trust settings; do not mark the leaf certificate as Always Trust.
6. Clone DewShot and run `swift test` and `swift build`. Follow the
   [local installation flow](development.md#manual-smoke-test) using the
   Apple Development identity from the previous steps.
7. Grant Screen Recording and any feature-specific permissions to the
   installed DewShot Dev. If you use Launch at Login, enable it in DewShot and
   confirm the entry in System Settings → General → Login Items & Extensions.

## What Moves to a Replacement Mac

| Asset | Migration policy |
| --- | --- |
| Explicit App IDs | Nothing to copy. They remain in the Apple Developer account. |
| Apple Development identity | Prefer creating a new identity from Xcode on the new Mac. Keep the old identity until the new one signs successfully. |
| WWDR G3 intermediate | Let Xcode install it or download it again from Apple PKI if the trust chain is incomplete. |
| Developer ID Application identity | Export the certificate together with its private key as a password-protected `.p12`, keep it in approved secure storage, and import it only on an authorized release machine. |
| Sparkle signing key | Transfer the existing `dewshot-website` key with the release identity. Check the installed public key and the signed feed before publishing. |
| Notarization keychain profile | Recreate it on the new release machine. Do not copy credentials into the repository or shell scripts. |
| TCC permissions | Grant them again on the new Mac. They are local security decisions, not developer-account assets. |
| Launch at Login | Enable it again in DewShot Settings. Service Management registration is local to the Mac and is not stored in the repository or Apple Developer account. |

Apple documents the supported `.p12` export/import flow in [Synchronizing code signing identities with your developer account](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates). Anyone with the `.p12` and its password can sign as the team, so transfer and store them separately.

## Transfer website signing credentials

Use the same signed website release at `/Applications/DewShot.app` on both
Macs. The scripts check its bundle ID, team, Developer ID certificate and
Sparkle public key. They require macOS 15 or later, Xcode command-line tools,
the project's Sparkle tools and the signed production appcast in this checkout.
Run `swift package resolve` if the Sparkle tools are missing.

On the original release Mac, run the following from the repository root in a
local terminal.

```sh
scripts/backup-signing.sh
```

Save two different passwords in Apple Passwords, one for the AES-256 disk
image and one for the PKCS#12 identity. Enter them at the hidden prompts.
Approve the Keychain requests for this export. Only the matching Developer ID
identity and the `dewshot-website` key go into the image. The script checks
the exported identity and verifies the signed appcast before unmounting.
Transfer only the completed `~/Downloads/DewShot Signing.dmg` via AirDrop
or a private iCloud Drive folder. Keep an encrypted offline copy.

On the destination Mac, leave the image unmounted in Downloads and run the
following in a local terminal.

```sh
scripts/restore-signing.sh
```

Both commands also accept a path outside the checkout, for example
`scripts/restore-signing.sh "$HOME/Downloads/DewShot Signing.dmg"`.
Backup refuses to overwrite an image. If interrupted, check that the volume
has been ejected and use a new filename. Restore mounts read-only, checks the
signed feed before importing, and refuses a conflicting Sparkle key. Matching
items are reused, so you can retry after a partial import. If checks fail,
keep the original Mac and backup intact. Do not generate replacement keys.

The scripts do not copy notarization credentials, GitHub sessions or telemetry
settings. Complete the checks below before packaging. The transfer is a
local release operation and generates no product analytics.

## Developer ID and Notarization Recovery

Developer ID Application is the production identity for direct Mac distribution. Apple currently requires the Account Holder role to create it. Follow [Developer ID certificates](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) when the release lane is set up.

On every authorized release machine:

1. Import the password-protected Developer ID `.p12` into the login keychain.
2. Confirm `security find-identity -v -p codesigning` lists `Developer ID Application: ...`.
3. Recreate a notarization profile in the local keychain with `xcrun notarytool store-credentials`. Do not place the Apple ID, app-specific password, App Store Connect API private key, or profile contents in Git.
4. Verify production artifacts with Developer ID signing, Hardened Runtime, timestamping, notarization, stapling, and Gatekeeper before publishing.

Use Apple's [custom notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) as the source of truth for `notarytool` credentials and submission behavior.

## Verification and Troubleshooting

List usable signing identities:

```sh
security find-identity -v -p codesigning
```

Inspect the resolved app mapping without building:

```sh
scripts/package-app.sh --print-configuration
FRAME_APP_VARIANT=development scripts/package-app.sh --print-configuration
```

Inspect an Apple-signed development bundle:

```sh
codesign --verify --deep --strict --verbose=2 ".build/app/DewShot Dev.app"
codesign -dv --verbose=4 ".build/app/DewShot Dev.app"
```

Expected trust chain for the current Apple Development setup:

```text
Apple Development: ...
Apple Worldwide Developer Relations Certification Authority
Apple Root CA
```

If `security find-identity` reports `0 valid identities found`:

1. Confirm the certificate is under `login -> My Certificates` and expands to a private key.
2. Confirm it has not expired or been revoked and the Mac's clock is correct.
3. Install the matching Apple intermediate certificate, currently WWDR G3 for Apple Development.
4. Return any manual trust override to system defaults.
5. Restart Xcode and verify again before recreating or revoking certificates.

## Security Boundaries

Never commit or attach these assets to an issue, pull request, or chat transcript:

- `.p12`, `.cer`, or private-key files intended for distribution
- App Store Connect API `.p8` keys
- app-specific passwords or Apple Account credentials
- notarization keychain exports
- temporary keychains used by CI

Bundle identifiers, Team IDs, certificate fingerprints, and certificate expiry dates are identifiers rather than private keys, but only record them where they are operationally necessary.

---
*Last updated: 2026-09-02 | Reason: register production/development App IDs and document Apple signing recovery for replacement Macs*
