#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mode=${MMY_BUILD:-local}
extra=()
case "$mode" in
  local) bash signing.sh identity >/dev/null ;;
  release|check-updater)
    if [[ "$mode" == release ]]; then
      : "${DEVELOPER_ID:?Set a Developer ID Application identity}"
      : "${MMY_FEED_URL:?Set the HTTPS appcast URL}" "${MMY_PUBLIC_ED_KEY:?Set the public Sparkle key}"
    fi
    bash scripts/sparkle.sh
    extra=(-D SPARKLE -F "$PWD/build/Sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
    ;;
  *) echo "Unknown build mode" >&2; exit 1 ;;
esac
shared=(Language.swift DigitText.swift Glass.swift Power.swift AccessoryPower.swift Style.swift Face.swift Fonts.swift Complications.swift Schedule.swift Forecast.swift Board.swift Templates.swift BoardFace.swift)
target=arm64-apple-macos14.0
mkdir -p build
stage=$(mktemp -d "$PWD/build/stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Make macOS Yours.app"
ext="$app/Contents/PlugIns/ChargeWidget.appex"
mkdir -p "$app/Contents/MacOS" "$ext/Contents/MacOS" "$app/Contents/Resources"
bash scripts/media.sh "$app"
swiftc -whole-module-optimization -O -warnings-as-errors -target "$target" -parse-as-library -application-extension -Xlinker -e -Xlinker _NSExtensionMain ChargeWidget.swift Bundle.swift "${shared[@]}" -o "$ext/Contents/MacOS/ChargeWidget"
swiftc -whole-module-optimization -O -warnings-as-errors -target "$target" -parse-as-library ${extra[@]+"${extra[@]}"} Host.swift GitHubUpdates.swift UpdateTrust.swift UpdateInstaller.swift StudioUpdates.swift Welcome.swift NativeCharge.swift SwitchLogin.swift SwitchGestures.swift SwitchGestureSettings.swift AppCatalog.swift AppLauncher.swift SpotlightShortcut.swift ArtworkPalette.swift Playback.swift NotchAudio.swift NotchMusicWings.swift NotchPlayerView.swift Notch.swift NotchStyle.swift NotchProfiles.swift NotchStudio.swift NotchInspector.swift LauncherStudio.swift GestureActions.swift SwitchTouch.swift SwitchPalette.swift SwitchOptions.swift SwitchController.swift DockClick.swift SwitchEntrance.swift SwitchEffectTile.swift SwitchParticles.swift SwitchShortcut.swift SwitchCatalog.swift SwitchSurface.swift SwitchExamples.swift SwitchStudio.swift "${shared[@]}" Desktop.swift DesktopGrid.swift DesktopControls.swift GlassControls.swift DigitControls.swift Model.swift Workflow.swift StudioView.swift Inspector.swift Composer.swift Gallery.swift ProjectEditor.swift LayerInspector.swift ScheduleSetup.swift ForecastSetup.swift -o "$app/Contents/MacOS/PowerHost"
if [[ "$mode" != local ]]; then
  mkdir -p "$app/Contents/Frameworks"
  ditto build/Sparkle/Sparkle.framework "$app/Contents/Frameworks/Sparkle.framework"
  cp build/Sparkle/LICENSE "$app/Contents/Resources/SPARKLE-LICENSE.txt"
fi
cp LICENSE "$app/Contents/Resources/COPYING.txt"
python3 - "$app" "$ext" <<'PY'
import plistlib, sys, pathlib, os, urllib.parse, base64
for i,root in enumerate(sys.argv[1:]):
    p=dict(CFBundleIdentifier='local.uebersicht.Power'+('.ChargeWidget' if i else ''),CFBundleName='ChargeWidget' if i else 'Make macOS Yours',
    CFBundleDisplayName='Make macOS Yours',CFBundleVersion='48',CFBundleShortVersionString='1.1.0',
    CFBundleExecutable='ChargeWidget' if i else 'PowerHost', CFBundlePackageType='XPC!' if i else 'APPL',
    LSMinimumSystemVersion='14.0', CFBundleSupportedPlatforms=['MacOSX'],CFBundleDevelopmentRegion='en',CFBundleLocalizations=['en','ru'],CFBundleInfoDictionaryVersion='6.0')
    p['ATSApplicationFontsPath']='Fonts'
    p['UIAppFonts']=['Fonts/'+path.name for path in sorted(pathlib.Path("Fonts").glob("*.ttf"))]
    if i: p['NSExtension']={'NSExtensionPointIdentifier':'com.apple.widgetkit-extension'}
    else:
        p['NSPrincipalClass']='NSApplication'
        for lang, calendar, reminder in [
            ('en','Show upcoming events in the widgets you choose.','Show incomplete reminders in the widgets you choose.'),
            ('ru','Показывать ближайшие события на выбранных виджетах.','Показывать незавершённые напоминания на выбранных виджетах.')]:
            permissions = dict(NSCalendarsFullAccessUsageDescription=calendar, NSRemindersFullAccessUsageDescription=reminder)
            if lang == 'en': p.update(permissions)
            folder = pathlib.Path(root)/'Contents/Resources'/(lang+'.lproj')
            folder.mkdir(parents=True,exist_ok=True)
            (folder/'InfoPlist.strings').write_bytes(plistlib.dumps(permissions, fmt=plistlib.FMT_BINARY))
        if os.environ.get('MMY_BUILD') == 'release':
            url, key = os.environ['MMY_FEED_URL'], os.environ['MMY_PUBLIC_ED_KEY']
            parsed = urllib.parse.urlparse(url)
            if parsed.scheme != 'https' or not parsed.hostname or parsed.username or parsed.password or len(base64.b64decode(key,validate=True)) != 32:
                raise SystemExit('Invalid update configuration')
            p.update(SUFeedURL=url, SUPublicEDKey=key, SUEnableAutomaticChecks=True, SUAllowsAutomaticUpdates=True)
        p['CFBundleURLTypes']=[dict(CFBundleURLName='local.uebersicht.Power',CFBundleURLSchemes=['ubcharge'])]
    (pathlib.Path(root)/'Contents/Info.plist').write_bytes(plistlib.dumps(p))
pathlib.Path(sys.argv[1]).with_name("extension.entitlements").write_bytes(plistlib.dumps({'com.apple.security.app-sandbox':True,'com.apple.security.network.client':True,'com.apple.security.temporary-exception.files.home-relative-path.read-only':['/Library/Application Support/local.uebersicht.Power/accessories.json','/Library/Application Support/local.uebersicht.Power/style.json','/Library/Application Support/local.uebersicht.Power/cards/','/Library/Application Support/local.uebersicht.Power/schedule/']}))
PY
for bundle in "$app" "$ext"; do
 mkdir -p "$bundle/Contents/Resources/Fonts"
 cp Fonts/* "$bundle/Contents/Resources/Fonts/"
done
cp Prism.json Quartz.json "$app/Contents/Resources/"
# Preserve the foreground alpha. macOS supplies the icon plate and rounded mask.
iconset="$stage/SkyWidgets.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=""
    if [ "$scale" -eq 2 ]; then suffix="@2x"; fi
    sips --resampleWidth "$((size * scale))" SkyWidgets.png \
      --out "$iconset/icon_${size}x${size}${suffix}.png" >/dev/null
  done
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/SkyWidgets.icns"
plutil -insert CFBundleIconFile -string SkyWidgets.icns "$app/Contents/Info.plist"
case "$mode" in
  local)
    bash signing.sh sign "$app" "$stage/extension.entitlements"
    bash signing.sh verify "$app" ;;
  check-updater)
    otool -L "$app/Contents/MacOS/PowerHost" | grep Sparkle.framework
    exit 0 ;;
  release) bash scripts/sign-release.sh "$app" "$stage/extension.entitlements" ;;
esac
# Publish the verified bundle as a unit. Never sign stale files from a previous build.
python3 - "$app" <<'PY'
import ctypes, os, sys
src = sys.argv[1]
dst = "build/Make macOS Yours.app"
if os.path.lexists(dst):
    if os.path.islink(dst) or not os.path.isdir(dst):
        raise SystemExit("Invalid output path for the app bundle.")
    if ctypes.CDLL(None, use_errno=True).renamex_np(os.fsencode(src), os.fsencode(dst), 2):
        raise OSError(ctypes.get_errno(), "RENAME_SWAP")
else:
    os.rename(src, dst)
PY
