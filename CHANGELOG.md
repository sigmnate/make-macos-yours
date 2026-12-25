# 5.4.0 beta · build 44

- The equalizer now picks its color from the current artwork. Without artwork it uses the notch tint.
- Choose a fixed color or a two-color gradient, sample a favorite cover and edit the color codes. The studio previews the result and saves your choices with your notch profiles.

# 5.3.0 beta · build 43

- During playback the closed notch shows artwork and five live audio bands, then restores the idle layout when playback pauses or stops.
- Turn off Music without hovering to keep the expanded player alone. The meter uses app-specific audio, honors Reduce Motion and shows a stationary symbol when audio is unavailable.

# 5.2.0 beta · build 42

- The expanded notch shows Now Playing artwork, track, artist, elapsed time and player controls. Click or drag the timeline to seek in compatible apps and browser tabs.
- Switch back to your modules in the header or turn off Show Now Playing under Layout. Hover-only mode stays quiet at rest. Closing the notch releases the playback stream and artwork.
- Added a pinned build dependency on MediaRemoteAdapter 0.9.1 for local macOS playback.

# 5.1.1 beta · build 41

- Added a hover-only mode for the built-in camera cutout. The notch stays hidden at rest, including during power alerts and timer completion.

# 5.1.0 beta · build 40

- Added a dedicated Notch Studio workspace with a live preview, six styles, swappable modules and locally configurable app shortcuts.
- Added custom type, color, shape, motion, hover delays, battery alerts, timer controls and undo/redo.
- Added reusable named profiles, explicit replacement, rename, JSON import and export. Previous notch settings are retained.

# 5.0.0 beta · build 39

- Added a native, adjustable notch with a countdown, media controls, power notifications, pinning and a virtual mode.
- Moved Bluetooth battery collection into the Swift host. Charging indicators continue to require explicit evidence from the device.
- Added English alongside Russian, a first-launch permissions panel and localized usage descriptions.
- Renamed the app while preserving the local signing requirement, widget identifiers, existing settings and background login path migration.
- Added a local distribution kit, a release-only Sparkle build path and a bilingual demo.
