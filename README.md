<p align="right"><strong>English</strong> &nbsp; / &nbsp; <a href="README.ru.md">Русский</a></p>

<p align="center"><img src="website/assets/yours.png" width="88" alt=""></p>
<h1 align="center">Make macOS Yours</h1>

<p align="center"><strong>Your Mac. Your rules.</strong><br>
Design desktop widgets, switch windows with a swipe and turn your Mac’s notch into a music player.</p>

<p align="center">
  <a href="https://github.com/sigmnate/make-macos-yours/releases/download/v1.1.0/Make-macOS-Yours-en.mp4"><picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/trailer-en.jpg">
    <img src="docs/media/trailer-en.webp" width="768" alt="Make macOS Yours trailer with English titles, showing the notch player, widgets, window switching and trackpad gestures.">
  </picture></a><br>
  <a href="https://github.com/sigmnate/make-macos-yours/releases/download/v1.1.0/Make-macOS-Yours-en.mp4"><strong>Download the trailer with sound</strong></a> <sub>0:30&nbsp;·&nbsp;MP4&nbsp;·&nbsp;19.7&nbsp;MB</sub>
</p>

<p align="center"><a href="https://github.com/sigmnate/make-macos-yours/releases/download/v1.1.0/Make-macOS-Yours-1.1.0-arm64.dmg"><img src="docs/install/download-en.svg" width="238" height="48" alt="Download DMG"></a><br>
<sub>v1.1.0 for Apple silicon · macOS 14+ · Self-signed, not notarized by Apple</sub></p>

<p align="center"><a href="#install"><strong>How to install</strong></a> &nbsp; · &nbsp; <a href="docs/guide.md">User guide</a> &nbsp; · &nbsp; <a href="PRIVACY.md">Privacy</a> &nbsp; · &nbsp; <a href="CHANGELOG.md">Release notes</a></p>

**Free and open source.** One native Swift app for Apple silicon Macs. No accounts, ads, subscriptions or analytics.

## Install

**Updating from v1.0.0 or v1.0.1?** Install v1.1.0 manually once. Save your work, quit Make macOS Yours with ⌘Q, then follow step 1 and choose **Replace** in Finder. You can install [future updates](#one-click-updates) from the gallery.

**1. Drag the app into Applications.** [Download the DMG](https://github.com/sigmnate/make-macos-yours/releases/download/v1.1.0/Make-macOS-Yours-1.1.0-arm64.dmg), double-click it and drag **Make macOS Yours** onto the **Applications** folder. Eject the disk image, then open the app from Applications.

<p align="center"><img src="docs/install/finder.png" width="600" alt="Finder disk image with Make macOS Yours on the left and the Applications shortcut on the right"></p>

**2. Review the first launch warning.** This build is self-signed. It has no Apple Developer ID signature or notarization. If macOS can’t verify the developer, dismiss the warning. Only if you trust this release and have checked the file, go to **System Settings → Privacy & Security → Security** and choose **Open Anyway** for Make macOS Yours. Confirm when prompted. [Apple’s guide with screenshots](https://support.apple.com/en-us/102445) shows this step.

If macOS reports damage or malware, or the checksum differs, stop. Keep Gatekeeper enabled.

<details>
<summary>Verify the download with SHA-256</summary>

Run this in Terminal if you saved the file in Downloads.

```sh
shasum -a 256 ~/Downloads/Make-macOS-Yours-1.1.0-arm64.dmg
```

Compare the first 64 characters with the [release checksum](https://github.com/sigmnate/make-macos-yours/releases/download/v1.1.0/SHA256SUMS) below.

```text
fda444be5b1de32c29405a0845b79e0f2910d145c9926da40efab1a7616beee9
```

A match confirms that the file is identical to the release asset. It does not establish developer identity.

</details>

**3. Choose what to enable.** Click **Continue** to design widgets and use the timer. Both permissions are optional. You can grant them later in **Windows** (⌘3).

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/install/welcome-en-dark.png"><img src="docs/install/welcome-en.png" width="510" alt="Welcome screen with optional Accessibility and Screen Recording controls and the Continue button"></picture></p>

## One-click updates

Starting with v1.1.0, Make macOS Yours checks GitHub for a new release at launch and every six hours while running. When **Update** appears in the gallery, click it to download the new version and restart. If a project has unsaved changes, you can save it or cancel the restart.

Open **Make macOS Yours → Updates…** to check now, read the release notes or turn off automatic checks.

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/install/updates-en-dark.png"><img src="docs/install/updates-en.png" width="350" alt="Updates panel showing v1.1.0, the last check, automatic checks and Check Now"></picture></p>

The updater verifies the download and checks that the app and widget signatures match your installed copy. Your projects and settings stay in place. macOS may still ask you to confirm permissions.

## A desktop that fits your day

Put your next meeting, the weather and your AirPods battery level on the same desktop. Start with a template or press <kbd>⌘ N</kbd> to build a widget from individual layers. Change the type, corner radius and glass tint, then drag the widget into place. Hold <kbd>⌥</kbd> to move it without snapping.

![Battery widget editor showing four charge rings, a row of themes and corner controls](website/assets/widgets.png)

**Add to Desktop** lets you place as many designs and copies as you like while the app runs. Prefer the macOS widget gallery? The WidgetKit extension includes built-in layouts and four custom slots.

## Switch to the right window

Hold <kbd>⌥ Tab</kbd>, type part of a title or glide across windows with two fingers. Release the modifier to bring your choice forward. For <kbd>⌘ Tab</kbd>, enable Accessibility and choose the shortcut in **Windows → Controls**.

![Interactive demo cycling through sample window choices](docs/media/switcher.gif)

**Trackpad** lets you record a gesture with three, four or five fingers. Assign it to Mission Control, a keyboard shortcut or an app. In **Apps**, choose how to open the launcher, then browse by category or type a name.

## A closer look

| Window Switcher | Dynamic Notch |
| :--- | :--- |
| [![Switching styles and animation settings](website/assets/switcher.png)](website/assets/switcher.png) | [![Notch Studio showing a timer, media controls and six presets](website/assets/notch.png)](website/assets/notch.png) |
| <kbd>⌘ 3</kbd> Preview nine transitions, tune haptics and choose what a second Dock click does. | <kbd>⌘ 6</kbd> Seek through a track, start a timer or pin app shortcuts. A virtual notch works on external displays. |

![Dynamic notch during music playback, with artwork and an animated five-band equalizer](docs/media/notch.gif)

The equalizer picks up colors from the album cover. Use a custom color or a two-color gradient in **Notch → Layout → Music**. To keep the camera cutout clear, enable **Only on hover** and disable **Music without hovering**.

## Build from source

Use an Apple silicon Mac with Swift, Python 3 and Xcode or Command Line Tools that include the **macOS 27 SDK**. The deployment target is macOS 14. See [tested configurations](docs/QA.md) for details.

```sh
git clone https://github.com/sigmnate/make-macos-yours.git
cd make-macos-yours
bash test.sh
bash signing.sh setup
bash build.sh
open build
```

Move **Make macOS Yours.app** to Applications and open it. The signing step creates a non-exportable key in your login keychain. Keep it for updates. The first build downloads the pinned MediaRemoteAdapter source and checks its SHA-256.

<details>
<summary><strong>Permissions and updates</strong></summary>

You can design widgets and run a timer without granting additional permissions.

| Optional access | What it enables |
| --- | --- |
| Accessibility | Individual windows, ⌘Tab, Dock interaction and system shortcuts |
| Screen & System Audio Recording | Window previews, some transitions and the live equalizer |
| Calendars and Reminders | Upcoming events and tasks in the widgets you choose |

The audio meter processes sound locally without saving it. Browsers can supply audio from multiple tabs. Artwork, seeking and accessory readings depend on what the source reports.

**Built from source?** Build a newer version with your original key and run `swift Update.swift`. It checks both signatures and keeps the previous version in `build/`. [Build and release guide](docs/RELEASE.md).

</details>

## Try the demo or contribute

Open `website/index.html` locally to try the interactive demo with sample data. The animations above use demo content. Found a bug? [Open an issue](https://github.com/sigmnate/make-macos-yours/issues/new/choose) or read the [contributing guide](CONTRIBUTING.md).

[GPL-3.0-only](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md) · [Русская версия](README.ru.md)

Make macOS Yours is an independent project. macOS is a trademark of Apple Inc.
