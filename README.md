# Make macOS Yours

[Русский](README.ru.md) · [Build](#build-a-local-copy) · [What's new](CHANGELOG.md) · [Privacy](PRIVACY.md) · [Contributing](CONTRIBUTING.md)

Create desktop widgets, switch between windows and put a timer next to the camera on your Mac. One native Swift app, with a WidgetKit extension. Free and open source, with no ads or sign-in.

**5.4.0 beta** · Apple silicon · English and Russian · GPL-3.0-only

This is a **source release**. [Build it on your Mac](#build-a-local-copy) using the macOS 27 SDK. The app targets macOS 14 and later. There is no prebuilt DMG for this beta.

![The widget editor with sample batteries and typography controls](website/assets/widgets.png)

## Try it

1. Build the app using the instructions below. Open it from Applications. Widget design and the notch timer work immediately.
2. Press **⌘N** to start a widget. Choose a size, add layers and click **Add to Desktop**. Drag it to a guide, or hold Option while moving to bypass snapping.
3. Hover over the camera cutout. Start a timer, pin the panel or use the playback controls. **⌘6** opens settings, including a virtual panel for screens without a cutout.
4. Hold **⌥Tab** to switch apps on a fresh install. For **⌘Tab**, enable Accessibility and pick the shortcut under **Windows → Controls**. Screen Recording enables previews. Neither permission is required to open the editor.

### Controls in the editor

| Keys | Destination |
| --- | --- |
| ⌘1 / ⌘2 | Browse templates / manage desktop copies |
| ⌘3 | Window switcher, effects, Dock and start at login |
| ⌘4 / ⌘5 | Application launcher / custom trackpad gestures |
| ⌘6 | Notch, timer, power alerts and hover delay |
| ⌘, | Battery layout, colors and device indicators |

![Window switcher controls using example windows](website/assets/switcher.png)

The desktop layer supports unlimited designs and copies while the app runs. WidgetKit supplies built-in layouts and four custom slots through the macOS widget gallery. Quit with ⌘Q to hide the app's desktop layer. System widgets remain, though some data needs the running app to refresh.

## Build a local copy

Use an Apple silicon Mac with Command Line Tools, Swift, the macOS 27 SDK and Python 3. The deployment target is 14.0. Earlier runtime versions have not been fully tested. The first build downloads the pinned MediaRemoteAdapter source and verifies its SHA-256. Later builds can use the cached archive in `build/`. Run the following from the source root.

~~~sh
bash test.sh
bash signing.sh setup
bash build.sh
open build
~~~

The one-time setup adds a non-exportable signing key to your login keychain. Keep the same key for later builds. The script does not install a trusted root. Move **Make macOS Yours.app** to Applications before turning on launch at login. For a newer build signed with the same local key, run `swift Update.swift`. It verifies both bundles, asks the running app to quit and keeps the previous version in build/.

No separate widget engine or notch app is needed. If another app owns the notch or the same keyboard shortcut, turn that feature off there first. AirPods percentages and charging states depend on what the Mac reports. Private trackpad interfaces may change between macOS releases.

## Notch Studio

![Notch Studio with its live preview and six presets](website/assets/notch.png)

**Music without hovering** shows a small cover to the left of the camera and a five-band audio meter to its right. Pause to return to your idle layout. The live meter needs Screen & System Audio Recording permission. It processes the selected app’s sound through ScreenCaptureKit without saving audio. A browser may supply sound from several tabs. Without access or an audio source, the meter shows a stationary waveform. You can turn off this option under **⌘6 → Layout → Music** and keep the expanded player.

**Equalizer color** follows the cover by default. In **⌘6 → Layout → Music**, select Artwork, Notch tint or Custom. Turn on Gradient to blend two colors. Use the system color picker, HEX values or the colors of the current cover. Custom colors stay in your profile when you switch modes.

**Show Now Playing** is on by default. Hover while listening to see artwork, title and artist. Click or drag the timeline to seek. Switch to your modules with the split rectangle, then back with the music note. The active app or browser page controls which details and commands macOS provides. A live broadcast may have no seek bar.

Choose **Notch → Layout → Only on hover** to keep the camera cutout unchanged when idle. Turn off **Music without hovering** to hide playback indicators too. Press **⌘6** to place a timer, media controls, clock, battery or app shortcuts on each side of the notch. Selecting the module already on the other side swaps the pair. Use the six styles as starting points, then edit the color, font, radius, width, motion, delays and alerts. Settings apply immediately. Undo with ⌘Z. The back arrow returns to your previous workspace, including an unfinished widget.

Save named profiles and use the menu in **My Profiles** to rename, update, export or remove them. Imported JSON adds a profile without switching the active panel. The three local app choices stay on your Mac.

## Explore and contribute

After downloading the source, open `website/index.html` in your browser to try the demo with sample data. From a Git clone, run `bash scripts/preview.sh` after building to prepare a self-contained website with local downloads. See [the release guide](docs/RELEASE.md) for details.

The code is licensed under [GNU GPL version 3 only](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md) for the bundled fonts and optional components.

Make macOS Yours is an independent project. macOS is a trademark of Apple Inc.
