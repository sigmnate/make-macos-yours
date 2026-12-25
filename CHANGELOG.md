# Make macOS Yours

## v1.0.1 · Smoother Dynamic Notch

[Download the DMG](https://github.com/sigmnate/make-macos-yours/releases/download/v1.0.1/Make-macOS-Yours-1.0.1-arm64.dmg) · [Install](README.md#install) · [Установка](README.ru.md#установка) · [SHA-256](https://github.com/sigmnate/make-macos-yours/releases/download/v1.0.1/SHA256SUMS)

- The notch now expands evenly around the camera, including when music is playing.
- The outline follows the display’s refresh rate. Moving the pointer away and back mid-animation reverses the motion from the current position.
- The clock and controls fade between layouts without overlapping. The menu bar becomes clickable again as soon as the panel closes.

**По-русски.** Чёлка раскрывается от центра камеры и движется плавнее, в том числе при воспроизведении музыки. Если увести курсор и сразу вернуть, анимация продолжится с текущего положения. Часы и кнопки больше не накладываются друг на друга.

This Apple silicon build uses a local signature and has no Apple notarization ticket. See the [test notes](docs/QA.md).

## v1.0.0

First public release for Apple silicon Macs. Available in English and Russian.

[Download the DMG](https://github.com/sigmnate/make-macos-yours/releases/download/v1.0.0/Make-macOS-Yours-1.0.0-arm64.dmg) · [Install](README.md#install) · [Установка](README.ru.md#установка) · [SHA-256](https://github.com/sigmnate/make-macos-yours/releases/download/v1.0.0/SHA256SUMS)

The app is self-signed without Apple Developer ID or notarization. macOS may block first launch.

- **Desktop widgets.** Combine clocks, battery levels, weather and calendar events. Adjust fonts, corners and glass, then snap widgets into place with alignment guides.
- **Window switching.** Choose an individual window with the keyboard or trackpad. Release the shortcut to bring it forward. Customize transitions and haptic feedback.
- **Trackpad and apps.** Record a gesture and assign it to a shortcut or an app. Open the launcher to browse applications by category.
- **Dynamic notch.** See artwork and a live equalizer beside the camera. Hover for playback controls and seeking. Switch to a timer or shortcuts, or use a virtual notch on an external display.

See the [build instructions](README.md#build-from-source), [permissions](PRIVACY.md) and [test notes](docs/QA.md).
