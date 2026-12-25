#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build/Fonts
cp Fonts/*.ttf build/Fonts/
cp Prism.json Quartz.json build/
xcrun swift-format lint --strict *.swift
bash -n signing.sh
bash -n build.sh
for script in scripts/*.sh; do bash -n "$script"; done
swiftc -warnings-as-errors -typecheck Update.swift
base=(Language.swift Glass.swift Power.swift AccessoryPower.swift Style.swift Fonts.swift Model.swift)
swiftc -j 6 -D STUDIO_TESTS -warnings-as-errors -parse-as-library "${base[@]}" NativeCharge.swift Checks.swift -o build/battery-check
build/battery-check
swiftc -j 6 -D STUDIO_TESTS -warnings-as-errors -parse-as-library "${base[@]}" DigitText.swift Face.swift DesktopGrid.swift Desktop.swift Board.swift Workflow.swift Composer.swift BoardFace.swift Templates.swift Complications.swift Forecast.swift Schedule.swift ProjectChecks.swift -o build/project-check
build/project-check
swiftc -j 6 -D STUDIO_TESTS -warnings-as-errors -parse-as-library DesktopGrid.swift GridChecks.swift -o build/grid-check
build/grid-check
ui=(LanguageChecks.swift GitHubUpdates.swift GitHubUpdateChecks.swift UpdateTrust.swift UpdateTrustChecks.swift UpdateInstaller.swift StudioUpdates.swift StudioUpdateChecks.swift NotchChecks.swift Gallery.swift StudioView.swift Inspector.swift ProjectEditor.swift LayerInspector.swift DesktopControls.swift GlassControls.swift DigitControls.swift ScheduleSetup.swift ForecastSetup.swift SwitchExamples.swift SwitchGestureSettings.swift AppCatalog.swift AppLauncher.swift SpotlightShortcut.swift ArtworkPalette.swift Playback.swift NotchAudio.swift NotchMusicWings.swift NotchPlayerView.swift Notch.swift NotchStyle.swift NotchProfiles.swift NotchStudio.swift NotchInspector.swift LauncherStudio.swift GestureActions.swift GestureChecks.swift LauncherChecks.swift SwitchPalette.swift SwitchStudio.swift)
swiftc -j 6 -D STUDIO_TESTS -warnings-as-errors -parse-as-library "${base[@]}" "${ui[@]}" SwitchGestures.swift SwitchTouch.swift SwitchLogin.swift SwitchOptions.swift SwitchController.swift DockClick.swift SwitchEntrance.swift SwitchEffectTile.swift SwitchParticles.swift SwitchShortcut.swift SwitchCatalog.swift SwitchSurface.swift Composer.swift Workflow.swift Desktop.swift DesktopGrid.swift Board.swift BoardFace.swift Templates.swift Complications.swift Forecast.swift Schedule.swift DigitText.swift Face.swift SwitchChecks.swift -o build/switch-check
build/switch-check
MMY_TEST_LANGUAGE=en build/switch-check
