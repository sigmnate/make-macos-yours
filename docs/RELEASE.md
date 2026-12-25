# Release runbook

Version 1 includes source and a self-signed Apple silicon disk image. See the [installation guide](../README.md#install) and [test limitations](QA.md). The notarization steps below apply to future Developer ID builds. Keep credentials, release identities, local casks and generated files outside version control.

## Verify the source

1. Review the product name and marks against [Apple's trademark guidelines](https://www.apple.com/legal/intellectual-property/guidelinesfor3rdparties.html) before distributing a binary.
2. Check the source inventory, [privacy notes](../PRIVACY.md), [third-party terms](../THIRD_PARTY_NOTICES.md), image provenance, bundled OFL files and [GPLv3 text](../LICENSE). Keep corresponding source, build instructions and license with each public release.
3. Test in an interactive macOS session on Apple silicon. Use a clean account, a signed upgrade, a display with and without a cutout, light and dark appearances, reduced motion, two Spaces and a Bluetooth accessory. Check timers on sleep/wake and after a display reconnect. Review [the test record](QA.md).
4. The CI workflow is a template for a current Apple silicon macOS runner with a compatible SDK. It has no signing or publishing jobs. Confirm SDK and WindowServer availability on the selected runner. Check that the workflow executes on a fork before requiring it.
5. Keep the legacy bundle IDs, scheme and local signing label for existing installs. For a public channel, review unique reverse-DNS IDs under the maintainer's control and plan migration explicitly before changing IDs. A Developer ID signature is a different signing identity. Test permissions again on that channel.

## Local build and preview

~~~sh
bash test.sh
bash signing.sh setup
bash build.sh
bash scripts/preview.sh
open build/preview/site/index.html
MMY_BUILD=check-updater bash build.sh
~~~

The preview uses the Git index for its source ZIP. Stage the reviewed files first. A checkout without Git can supply an existing corresponding source ZIP as the second argument after the output directory. The local DMG includes an Applications shortcut. Its signature belongs to the local keychain and has no notarization ticket. Keep the automatic preview separate from public release assets. The local cask contains absolute file URLs and must stay private.

The initial build fetches the upstream MediaRemoteAdapter 0.9.1 source archive. The script checks the pinned SHA-256 before extracting and building. To build offline, supply the same archive in build/mediaremote-adapter-0.9.1.tar.gz. Verify the nested framework signature and the bundled BSD notice before distribution. Recheck Now Playing on each macOS release because the adapter uses a private framework.

The optional `check-updater` build verifies the pinned Sparkle SDK and compiles the Developer ID configuration. It discards the temporary app without changing the local build or contacting a feed. Only the Sparkle updater is enabled in that configuration.

## GitHub updates for self-signed builds

Starting with 1.1.0 the default build checks the latest stable release of `sigmnate/make-macos-yours`. Older versions need one manual upgrade. For each new update:

1. Increment both the three-part version and integer build number for the app and widget. Keep their existing bundle identifiers, designated requirements and signing certificate. A build signed with a different key cannot update this installation.
2. Attach exactly one `Make-macOS-Yours-X.Y.Z-arm64.dmg` to the matching `vX.Y.Z` release. Keep the image under 256 MiB. Verify that the GitHub API reports the asset as uploaded with its full size and a matching SHA-256 digest. Publish the matching source and checksums. Drafts and prereleases are excluded.
3. Verify the update from an earlier supported build in a writable Applications folder. Check **Updates…**, cancel a download, cancel a restart with an unsaved project, then finish the update. Confirm relaunch at the same path and recheck projects, login preferences, Accessibility and Screen Recording.

The installer verifies signatures before copying, after staging and when replacing the app. It keeps the previous bundle through relaunch and swaps it back if launch fails and the new app is no longer running. A source build signed with a personal key can be updated with `swift Update.swift` after rebuilding with that key.

## Self-signed disk image for v1.1.0

The [release](https://github.com/sigmnate/make-macos-yours/releases/tag/v1.1.0) uses build 48 from tag v1.1.0, signed with a local certificate. The image contains the app, an Applications shortcut and a hidden `.Notices` directory with licenses and the pinned adapter source. The image uses dmgbuild 1.6.5 with its bundled background. A new local key produces a different identity and checksum.

Keep the public image and SHA256SUMS paired with the matching tag. Verify signatures after copying from the mounted image. Avoid Finder metadata changes on signed bundles. Publish checksums and installation instructions that clearly explain the lack of Apple notarization. Never include signing keys or the local preview cask.

## Future Developer ID releases

Only proceed after explicit release approval and a naming decision. The following steps involve Apple services, GitHub or a public web host.

- Obtain a Developer ID Application identity and a separate notarytool keychain profile. Follow [Apple notarization guidance](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
- Prepare a dedicated signing environment. Run `bash scripts/sparkle.sh` and use `build/Sparkle/bin/generate_keys` once per update channel. Keep the private update key in the keychain and a secure backup. Review [Sparkle's distribution instructions](https://sparkle-project.org/documentation/). No private key belongs in a Git checkout.
- Set `DEVELOPER_ID` to the exact certificate name, `NOTARY_PROFILE` to the notarytool profile, `GITHUB_REPOSITORY` to owner/repository, `MMY_PUBLIC_ED_KEY` to the public Sparkle key and `MMY_FEED_URL` to the stable HTTPS address for appcast.xml.
- Increase both version fields in build.sh. Tag the reviewed source with v followed by CFBundleShortVersionString. Build from a clean working tree. Run `bash scripts/release.sh --submit-to-apple` only when submitting to Apple is intended. It signs nested components, signs the image, submits it, staples the ticket and generates an appcast and a cask under build/releases/. It does not push anything.
- Validate on a second Mac using Gatekeeper, the WidgetKit extension, launch at login, the two permission rows and a signed upgrade. Check the Sparkle item signature and exact HTTPS enclosure URL before serving the feed. The helper generates a single-version feed. Preserve older feeds and archives separately if older OS versions need them.
- Attach the stapled DMG, checksums and matching source archive to the reviewed tag. Use `git archive --format=zip --prefix=Make-macOS-Yours/ HEAD` with output redirected to a ZIP. Distribute the complete corresponding source alongside the app. Host the feed at the configured URL only after the matching release is downloadable.
- Test the generated release cask in a private tap with `brew audit --cask` and a clean install and uninstall. Publish Casks/make-macos-yours.rb to an approved homebrew-tap repo. The future command would be `brew install --cask OWNER/tap/make-macos-yours`. No public tap exists in this checkout.
- Replace the two links under #links with the real release and source URLs. Replace both languages of the local build notice. Check the static site over HTTPS, then publish just the approved site. Never deploy build/preview or the private file URL cask.
- After GitHub Sponsors enrollment, replace the commented example with an approved account and save it as .github/FUNDING.yml. Keep contributions optional.
