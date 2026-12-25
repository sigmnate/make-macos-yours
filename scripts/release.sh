#!/bin/bash
# Manual maintainer step. Submits a DMG to Apple. Nothing is published to GitHub.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "${1:-}" == --submit-to-apple ]] || { echo "See docs/RELEASE.md before submitting to Apple." >&2; exit 2; }
: "${NOTARY_PROFILE:?Missing notarytool profile}" "${GITHUB_REPOSITORY:?Set OWNER/REPO}"
[[ "$GITHUB_REPOSITORY" =~ ^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$ ]] || exit 2
MMY_BUILD=release bash build.sh
app='build/Make macOS Yours.app'
version=$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")
out="build/releases/$version"
mkdir -p "$out/Casks"
dmg="$out/Make-macOS-Yours-$version.dmg"
bash scripts/dmg.sh "$dmg"
codesign --sign "$DEVELOPER_ID" --timestamp "$dmg"
xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature -v "$dmg"
build/Sparkle/bin/generate_appcast --download-url-prefix \
    "https://github.com/$GITHUB_REPOSITORY/releases/download/v$version/" "$out"
python3 scripts/cask.py "$dmg" --repo "$GITHUB_REPOSITORY" >"$out/Casks/make-macos-yours.rb"
(cd "$out" && shasum -a 256 *.dmg > SHA256SUMS)
echo "Review $out before publishing. Nothing has been pushed."
