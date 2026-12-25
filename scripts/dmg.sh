#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app='build/Make macOS Yours.app'
out=${1:-build/Make-macOS-Yours-local.dmg}
codesign --verify --deep --strict "$app"
stage=$(mktemp -d "$PWD/build/dmg.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/content"
ditto --noextattr --noqtn "$app" "$stage/content/Make macOS Yours.app"
ln -s /Applications "$stage/content/Applications"
cp LICENSE "$stage/content/COPYING.txt"
if [[ -f THIRD_PARTY_NOTICES.md ]]; then cp THIRD_PARTY_NOTICES.md "$stage/content/"; fi
codesign --verify --deep --strict "$stage/content/Make macOS Yours.app"
hdiutil create -quiet -volname 'Make macOS Yours' -fs HFS+ -format UDZO \
    -srcfolder "$stage/content" "$stage/image.dmg"
hdiutil verify -quiet "$stage/image.dmg"
mkdir -p "$(dirname "$out")"
mv "$stage/image.dmg" "$out"
shasum -a 256 "$out"
