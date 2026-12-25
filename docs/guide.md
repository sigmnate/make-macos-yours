[Make macOS Yours](../README.md) / **English** / [Русский](guide.ru.md)

# User guide

Move **Make macOS Yours.app** to Applications and open it. Choose **Continue** on the welcome screen. You can create a widget or start a timer immediately. To review permissions later, use the app menu or open **Windows → Access**.

| Shortcut in the editor | Where it takes you |
| --- | --- |
| ⌘1 | Gallery and saved designs |
| ⌘2 | Desktop copies |
| ⌘3 | Window switcher, Dock and launch at login |
| ⌘4 | App launcher |
| ⌘5 | Trackpad gestures |
| ⌘6 | Dynamic notch |
| ⌘N | New widget |
| ⌘, | Battery editor |

## Make your first widget

1. Press **⌘1**, then **⌘F**. Search by name or by a layer such as “memory” or “RAM”. Open a template or choose **Create a Widget**.
2. Pick a size. New designs share one layout across sizes. Turn off **Share Layout Across Sizes** to arrange each size separately. Templates already have independent layouts.
3. Click the plus beside **Layers** or press **⌘F**, type a layer name and press Return. Drag the layer to move it or drag the blue corner to resize. Hold Option for free movement. **Position & Size** gives you precise control.
4. Use **⌘S** to save a project in the gallery or **⇧⌘D** to place it on your desktop. **Apply** updates every copy of the design.
5. Undo with **⌘Z** and redo with **⇧⌘Z**. **Restore Layout** brings back a cleared layout. The more menu can restore the entire saved widget.

The **Mine** tab holds saved projects and favorites. When you reopen a project, the editor selects the size of its first desktop copy or its last saved size.

## Place, duplicate and remove widgets

| How you add a widget | What happens when you quit with ⌘Q |
| --- | --- |
| **Add to Desktop** or the plus in the gallery | The app hides the widget and restores its position next time. |
| Right-click the desktop and choose **Edit Widgets → Make macOS Yours** | macOS keeps the widget visible and controls its refresh schedule. Some data needs the app to be running. |

The system gallery includes built-in widgets and four custom slots. macOS controls their outer shape. The app’s desktop layer supports unlimited designs and copies.

- **Align** a widget by dragging it near a screen edge or another widget. Guides show matching centers and available space. Hold Option to bypass snapping. The app can detect visible system widgets, but macOS controls where they go.
- **Resize or duplicate** a copy from its right-click menu. Each copy has its own size and position. Copies share the same design.
- **Remove one copy** with ⌘2. You have nine seconds to undo. The project stays in your gallery. To remove a system widget, use its macOS context menu.
- **Delete a project** by right-clicking it in the gallery and moving it to the Trash. Confirm to remove all its desktop copies. The trash button in the layers panel deletes only the selected layer.

## Dynamic notch

Open **Notch** with ⌘6. On displays with a camera cutout, hover over it or click to open the panel. On a display without a cutout, enable the virtual notch. Move away to collapse it. Click the pin to keep it open or the gear to edit settings. The back arrow returns to your previous page and unfinished design.

### Keep the camera area clear

Choose **Layout → Only on hover**. Move the pointer over the camera and down into the panel to reach the controls. Adjust the opening and closing delays in **Motion**. This mode suspends pinning and alert expansion. Timers still run and can play a sound. Disable **Music without hovering** too if you want to hide playback indicators.

### Music and the equalizer

Start playback. Cover art appears to the left of the camera and five frequency bands appear to the right. Pausing restores the idle layout. Hover to see the track, artist and controls. Drag the playhead or click the timeline to seek. A track change cancels an unfinished drag. The split-panel button returns to your modules. The music note reopens the player. Turn off **Show Now Playing** to keep your modules in view.

In **Layout → Music**, choose a color source for the equalizer.

- **Artwork** samples the current cover and adjusts dark colors for contrast. If the cover is missing, the notch tint takes over.
- **Notch tint** uses the panel’s accent color.
- **Custom** lets you pick colors, enter HEX values or copy colors from a cover. Your choices survive mode changes.

Enable **Gradient** to blend two colors. The editor previews your choices even without playback.

The meter needs Screen & System Audio Recording permission. It uses ScreenCaptureKit to analyze the current player locally, without recording files or listening to the microphone. macOS may show a capture indicator. Browser audio can include several tabs. Silence produces five dots. Missing audio produces a stationary waveform. With Reduce Motion on, brightness changes instead of bar height.

The media source determines which details and controls are available. A note replaces missing artwork. Some sites and live streams disable seeking. If a seek fails, the playhead returns to the reported time. The compact module’s system media keys require Accessibility.

### Layout, timer and profiles

Preview the closed panel, open panel or an alert. Start with one of six presets.

| Tab | What to change |
| --- | --- |
| Layout | Place a timer, media controls, clock, battery or app shortcuts on each side. Picking the other side’s module swaps them. Choose up to three local apps. |
| Style | Adjust the panel width, corner radius, accent and number font. |
| Motion | Change animation, delays and pinning. The system Reduce Motion setting takes priority. |
| Timer | Set 1–99 minutes, choose a sound and start, pause or reset. Changing styles keeps the countdown running. Quitting stops it. |
| Alerts | Configure power changes, a low-battery threshold of 5–40% and a display time of 1–8 seconds. Preview alerts on screen. |

Edits apply immediately. Use ⌘Z and ⇧⌘Z to undo and redo. Save a named profile, then use **My Profiles** to rename, replace, export or delete it. Importing JSON adds a copy without activating it. Profiles store font names. Font files, app choices and the active countdown stay on this Mac. Switching profiles preserves the panel’s enabled state and virtual display mode.

## Appearance and sharing

- **Photos and colors.** Choose a photo under Background and adjust its opacity. Click the color code to copy or edit it. Three or six HEX digits work with or without a leading #.
- **Liquid Glass.** Start with Prism or Quartz. Adjust the glass, tint, edge, highlight and contrast in Background or in the battery editor’s Colors tab. WidgetKit renders a static effect. Reduce Transparency keeps the background opaque.
- **Numbers.** Select a time or weather layer and open the number font picker. Compare 66 fonts using percentages, temperatures, time or digits. Some support extra weights. Reset returns to the text font. In the battery editor use the Text tab.
- **Corners.** For a small or large widget, choose Background and adjust the radius from 0 to 40 points. Battery widgets use the Layout tab. Custom shapes apply to desktop copies managed by the app.
- **Export and import.** Use the more menu to share a design as JSON. Check all layouts for text, photos, links and weather locations first. Calendar and reminder records are excluded. After importing, reselect the city and check hidden links before enabling them with the eye button.

## Batteries and AirPods

Open **Batteries**. Switch between **My Devices** and **Preview** to compare real readings with sample data. Choose rings, bars, digits or focus and try the eight styles. The battery layer in the custom editor uses the built-in MacBook battery.

A bolt on an earbud or case indicates a charging status supplied by macOS. A percentage alone does not imply charging. A combined report uses one ring. On a MacBook the bolt means external power, even at 100%.

A clock marks a previous reading. Hide disconnected devices in **Devices** to hide those values. A lost signal can leave readings visible for ten minutes. A single disconnected pair without fresh percentages can retain its last reading for up to a day.

Pick the charging color in **Power**. The last edited matching rule takes priority. A uniform color pauses other rules until you enable them again. macOS can dim system widgets according to Desktop & Dock settings.

The app reads battery data through IOKit and refreshes fallback Bluetooth readings at launch, after waking and roughly once a minute. Check **My Devices** if a system widget is slow to update.

## Windows and Dock

Open **Windows** with ⌘3. Choose **Try It** to preview the switcher. Escape dismisses it without switching. Under **Access**, grant Accessibility for individual windows, ⌘Tab and Dock controls. Screen Recording enables thumbnails and snapshot effects. Without those permissions the switcher can still show app icons. If macOS requests a restart, save your work first.

1. The default shortcut is **⌥Tab**. To replace the system switcher, choose **⌘Tab** under Controls. Disable the same shortcut in any competing switcher.
2. Hold the modifier and press Tab to advance. Add Shift to reverse. Use the arrow keys, a trackpad or the pointer, or type to find an app or window.
3. Release to bring your selection forward. Turn off selection on release to confirm with Return instead. Use the panel buttons to minimize or close a window. While searching, W and M are text input.

Choose a different shortcut, disable the switcher or quit to restore the system shortcut.

**Panel** controls previews, icons, lists, spacing, labels, corners and tint. A zero-width outline hides the selection border. Set the selected card scale from 100% to 135%. The Windows tab provides filters, exclusions, sorting and grouping.

**Effects** lets you hover to preview and click to select. Slow motion affects only the preview. Each style stores its own settings. Reset restores Liquid Glass + Focus at 180 ms. Snapshot transitions fall back to Focus when a capture is unavailable. Choose no animation to skip transitions.

In **Controls**, enable Dock click minimization to bring a background app forward on the first click and minimize its active window on the next. Dragging, holding, modifier clicks and full-screen windows retain their usual behavior.

Enable background launch to start the app when you sign in. Closing the editor leaves desktop features running. Reopen it from Applications or the menu bar. Press ⌘Q to quit completely.

## App launcher

Open **Apps** with ⌘4. With the Spotlight binding, press ⌘Space and then ⌘1 in the search field. If macOS opens its own grid, choose a different shortcut. You can also use the menu or a gesture.

Type to search. Use arrows and Return to launch, Escape to close. Click a category again to clear its filter. Right-click an app to pin, hide or reveal it in Finder. Restore hidden apps at the bottom of settings. Recent launches stay in memory until you quit.

## Trackpad

In **Trackpad** (⌘5), enable gestures and choose **Record Gesture**. Move three, four or five fingers and lift them. Pick an action, name the gesture and save. Choose an app bundle to open an app or record a shortcut with Command, Control or Option to send it to the active app. Click a saved gesture to change its action, record it again or disable it.

If two gestures are too similar the app skips them. Use different finger counts for custom gestures and window switching to avoid waiting for lift-off. Check macOS Trackpad settings for conflicts. Private trackpad interfaces can change with system updates.

- In tap mode, a four-finger touch opens the switcher by default. Tap again to confirm.
- While holding ⌘ after ⌘Tab, slide two fingers across the trackpad. Passing the end of a row moves to the next one. Slide vertically to change rows while keeping your column where possible. Wraparound links the first and last items.
- In swipe mode, start horizontally and continue up or down to change rows. Higher sensitivity means shorter movements on both axes. Enable selection on lift to confirm when you finish.
- Choose haptic feedback and test it on a supported Force Touch trackpad.

With Accessibility enabled, the switcher temporarily blocks desktop swipes and assigned Spaces shortcuts while open. After selection, macOS may move to the Space containing the selected window.

## Widget data

Clocks use the Mac’s time and your chosen time zone. The desktop timer is silent. Use the notch timer for an audible alert. Storage and memory readings refresh on redraw.

Notes and lists stay local. Connect calendars and reminders in the editor. macOS requests full access, but the app only reads records. Titles and times can remain visible for up to 24 hours after a refresh. Disconnecting a source for all widgets removes its cached records.

City search sends your query to [Open-Meteo](https://open-meteo.com/). Forecasts use the selected city’s coordinates without requesting the Mac’s location. [GeoNames](https://www.geonames.org/) provides place data under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

Projects live under `~/Library/Application Support/local.uebersicht.Power/` for compatibility. Fonts are registered only inside the app and its WidgetKit extension.

[Privacy and permissions](../PRIVACY.md) · [Fonts and licenses](../Fonts/SOURCES.md) · [Русский](guide.ru.md)
