# Distribution Preparation (Developer ID, outside the Mac App Store)

**Status: research and preparation only.** Nothing has been signed, notarized, or published. No auto-update mechanism exists, and none is planned for this release (ARCHITECTURE.md, section 2.13).

This document describes the process for a notarized download. Before any release, confirm each requirement against Apple's current documentation. The sources below are the starting points.

## Sources

- Developer ID: <https://developer.apple.com/developer-id/>
- Notarization: <https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution>
- App Sandbox: <https://developer.apple.com/documentation/security/app-sandbox>

The research for this document used a short search, and its results were partly secondary or dated (forum posts and a 2019 study). Treat that material as leads, not as requirements.

## What the research supports

| Topic | Summary | Confidence |
|-------|---------|------------|
| Developer ID signing | Software distributed outside the Mac App Store is signed with a "Developer ID Application" certificate, which requires a paid Apple Developer Program membership. | High (Apple developer-id page; Electron and Flutter guides agree) |
| Hardened Runtime | Notarization requires the Hardened Runtime. It is enabled in the NOVA Release configuration through `ENABLE_HARDENED_RUNTIME = YES`. Each executable must opt in. Plug-ins are covered by the host app's setting. | High (Apple notarization page, as surfaced by search) |
| Secure timestamp | Signing should include a secure timestamp (`codesign --timestamp`). | Medium (search summary of Apple guidance) |
| Notarization tool | Submit with `xcrun notarytool`. `altool` is no longer used for notarization. | Medium (Apple developer page; a forum reply) |
| Staple | Attach the notarization ticket with `xcrun stapler staple` so the app can be verified offline. | Medium (standard practice; confirm in current docs) |
| App Sandbox outside the store | Sandboxing is mandatory for the Mac App Store and optional for direct distribution. NOVA keeps it on, because it has no network entitlement and needs nothing outside its container. | High for NOVA's choice; the optionality claim is medium |
| Temporary exception entitlements | Not used by NOVA. Forum posts say they are not allowed in the store, and they can cause notarization or Gatekeeper problems. Avoid them. | Medium |

## Process (to run when a release is approved)

1. **Preconditions.** Apple Developer Program membership. A "Developer ID Application" certificate in the login keychain. A bundle identifier registered to the team (`com.jacksonbusiness.nova`). A decision on the distribution channel (ARCHITECTURE.md, section 4, item 1), which is still open.
2. **Team and signing.** Set `DEVELOPMENT_TEAM` and switch `CODE_SIGN_STYLE` for the Release configuration. Sign with the Developer ID Application identity and `--options runtime --timestamp`. Do not use `--deep`; sign each nested executable explicitly if any exist. NOVA currently has none beyond the app itself.
3. **Verify the signature.** `codesign --verify --deep --strict --verbose=2 NOVA.app` and `codesign -dv --verbose=4 NOVA.app` (expect `runtime` in the flags and a secure timestamp). Confirm that the entitlements are only `com.apple.security.app-sandbox`, with no `get-task-allow`.
4. **Package.** Create a `.dmg` or `.zip`. Keep the file name and version consistent with CHANGELOG.md.
5. **Notarize.** `xcrun notarytool submit NOVA.zip --keychain-profile <profile> --wait`, then check the log with `xcrun notarytool log <id>`. Store the credentials in a keychain profile, not in the repository.
6. **Staple and check.** `xcrun stapler staple NOVA.app` (or the disk image). Then `spctl --assess --type execute --verbose NOVA.app` should report acceptance from Developer ID.
7. **Test on a clean account.** Install and open on a Mac that has never run NOVA, with the quarantine attribute set. Confirm Gatekeeper accepts it and the first launch works.
8. **Publish.** Only after the manual checklist (TECHNICAL_VALIDATION.md, section 14) is complete for the release, and with explicit approval.

## Not yet decided or verified

- Whether the distribution channel is Developer ID, the Mac App Store, or both (open decision).
- The exact notarytool profile name and credential storage.
- Whether the Release build needs any entitlement beyond the App Sandbox. Current evidence says no.
- The current Apple wording of each requirement above. Verify it on the day of release.
