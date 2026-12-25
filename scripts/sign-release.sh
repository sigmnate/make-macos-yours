#!/bin/bash
set -euo pipefail
app=$1
entitlements=$2
[[ "$DEVELOPER_ID" == 'Developer ID Application: '* ]] || exit 1
sign=(/usr/bin/codesign --force --sign "$DEVELOPER_ID" --options runtime --timestamp)
framework="$app/Contents/Frameworks/Sparkle.framework"
version="$framework/Versions/Current"
for nested in "$app/Contents/Frameworks/MediaRemoteAdapter.framework" "$version"/XPCServices/*.xpc "$version/Autoupdate" "$version/Updater.app" "$framework"; do
  "${sign[@]}" "$nested"
done
"${sign[@]}" --entitlements "$entitlements" "$app/Contents/PlugIns/ChargeWidget.appex"
"${sign[@]}" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
