# Privacy in Make macOS Yours

Make macOS Yours runs on your Mac. It has no account system, analytics service or built-in cloud sync. You can create widgets and use the notch timer without granting Accessibility or Screen Recording. Weather requests, links you open and software updates can contact external services.

## What can leave the Mac

| Feature | When it connects | Data exposed |
| --- | --- | --- |
| City search | When you submit a search | The search text and request parameters go to `geocoding-api.open-meteo.com`. |
| Forecast | When the app or WidgetKit loads or refreshes weather for a selected city | The city's latitude and longitude and the requested forecast fields go to `api.open-meteo.com`. The app does not request the Mac's location. |
| Links | When you open an HTTPS link | The URL is passed to macOS to open in the default handler. The destination may receive the complete path and query. |
| GitHub updates (1.1.0 and later) | By default, shortly after launch and every six hours while running. Turn off **Check automatically** in **Make macOS Yours → Updates…** for manual checks only. | The app requests the latest public release from `api.github.com` with the app name as its user agent. It compares versions locally without a GitHub account, cookies or a token. Choosing **Update** downloads the disk image from GitHub and its delivery network. |
| Optional Sparkle builds | These builds use their configured feed in place of the GitHub update checker. | The configured feed server receives an HTTPS request that can identify the app and version. Downloads may contact the release host or its delivery network. |

These services can see your IP address and standard request headers. Weather uses an ephemeral URL session with cookies and its URL cache disabled. See [Open-Meteo](https://open-meteo.com/) for the weather service. The app does not send project files, window previews, gesture recordings, calendars or reminders to the weather service or update feed.

**Sharing a project is a separate action.** Exported JSON can contain text, checklist items, embedded photos, links, the selected city and its coordinates, including data in other layouts. Review the file before sharing it. EventKit records are kept outside project exports. On import, weather locations are cleared and link layers are hidden until you enable them. Files saved to a synced folder may be uploaded by that folder's provider.

## Permissions and local processing

**Accessibility.** The app can inspect and control other apps' windows, including their titles, positions and focus. This enables individual window selection, bringing a window forward, minimizing or closing it, and minimizing the active window from the Dock. It also enables handling ⌘Tab, recognizing the shortcut in Spotlight, keeping a desktop swipe from interrupting the switcher, and sending configured shortcuts or media keys. This is a broad macOS permission. Grant it only to a build you trust.

**Screen Recording.** With permission, the switcher uses ScreenCaptureKit to make window previews. Some transitions also use an image of the area behind the selected window. These images can show private content. They are processed in memory for previews and transitions, without writing a recording or screenshots to disk. Without this permission, the switcher can show app icons. Widget alignment uses window positions from macOS.

**Keyboard and trackpad.** Global event handlers process keyboard, pointer and swipe events locally for shortcuts, the Dock and switcher navigation. The app does not keep a log of your typing. If you save a custom gesture, its name, finger count, normalized movement path and action are stored in preferences. An action can include the key and modifiers of a shortcut or the path of an application. Gesture recognition uses a private macOS multitouch interface. Disable gestures under **Trackpad** to stop recognition.

**Calendars and Reminders.** Each source is optional and must be connected in the editor. EventKit requests Full Access. The app uses it to read upcoming events across calendars for the next seven days or incomplete reminders across lists. It does not edit the originals. For each source, a local cache holds up to eight entries with a shortened title and relevant times or all-day status. Notes, attendees, locations and calendar identifiers stay out of this cache. The cache directory is marked for exclusion from backup. Widgets stop displaying a snapshot after 24 hours without a refresh. Disconnect the source in the editor to remove its cache for all widgets.

**Apps and windows.** The launcher indexes application bundles in `/Applications`, `/System/Applications` and `~/Applications`. Recent app activity and the switcher's window history are kept in memory. Pins, hidden or excluded apps and other preferences may persist by identifier or path.

**Battery and notch.** IOKit supplies power information. While running, the app also reads the local Bluetooth report using `system_profiler` at launch, after waking and about once a minute. This report can contain paired device names and addresses. The accessory cache omits both and stores generic symbols, charge levels, status flags and timing information. Earbud and case charging indicators require live power data. The notch keeps the running timer in memory. The compact media module sends system media keys. The app does not use the camera or microphone.

**Now Playing.** With Music without hovering enabled, a local MediaRemoteAdapter process listens for playback changes while the notch is enabled on an active display. With this option off, it runs only while the panel is expanded. Disabling Show Now Playing stops both modes. The app uses the source, title, artist, timing, available commands and artwork supplied by macOS. Playback controls target the current system player. Track data stays in memory and is excluded from files, logs and profiles. The app does not download artwork. Automatic colors are derived in memory from the supplied thumbnail. Profiles can store your selected mode, gradient setting and manual color codes, including colors you choose to copy from the cover. Someone viewing your screen may see the current cover.

**Audio meter.** While the compact music panel is visible and playing, the app uses ScreenCaptureKit with your Screen Recording permission to request audio from the identified player app. Browser audio can include multiple tabs in that browser. A short in-memory sample buffer is used to calculate five frequency levels. The meter requests no microphone or video output, saves no samples and does not transmit sound. It never falls back to listening to all apps. macOS may show a capture indicator. Turning off Music without hovering stops the meter.

**Notch Studio.** Exported profiles contain a name, layout, appearance, behavior, font name and alert and timer settings. The font files, running countdown and local app choices stay out of JSON. The three app choices are stored locally. Importing a profile never starts an application.

## Where to find your data

- `~/Library/Application Support/local.uebersicht.Power/` holds widget designs, embedded images, presets, display positions and local caches. The folder name is retained for compatibility. On first use, recent levels may be carried over from an existing `charge.json` into `accessories.json`. Subsequent refreshes use the new file.
- WidgetKit has read access to `style.json`, `accessories.json`, `cards/` and `schedule/` in that folder. Widget content can be visible on screen to anyone nearby or in a screen share. macOS controls WidgetKit's refresh schedule.
- The app stores preferences under the `local.uebersicht.Power` defaults domain. These include the window switcher, launcher, trackpad, notch, and enabled schedule sources.
- If you enable launch at login, the app creates `~/Library/LaunchAgents/local.uebersicht.Power.login.plist` with the executable path and a background launch flag. Turn it off under **Windows → Controls** before removing the app.
- These files are local to your account and have no additional app-level encryption. Backups, exported files, items in the Trash and system logs may outlast an app uninstall. Local error logs can include file names or system error descriptions.

## Change access or stop the app

Open **System Settings → Privacy & Security** to review or revoke permissions. Disconnect Calendars or Reminders inside the app to clear their cached data. Closing the editor leaves background features running. Quit with **⌘Q** to stop the app, then remove any remaining WidgetKit cards through macOS. If removing saved projects as well, back up anything you want to keep before deleting the application support folder. Review exported files separately.
