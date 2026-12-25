# Contributing

Build with the steps in [README](README.md). Submit focused changes with steps to reproduce the old behavior and verify the new behavior. Use a temporary defaults suite and synthetic data for tests. Keep on-disk IDs independent of language. Add Russian and English text with `studioText` and use system symbols in native controls.

Run `xcrun swift-format format -i File.swift` on edited files, then `bash test.sh` and `bash build.sh`. Test both appearances, keyboard navigation and Reduce Motion for UI changes. The full-screen switcher and physical AirPods need separate hardware checks. Prefer small screen recordings of mock windows over full desktop captures.

Keep signing materials, personal paths, Bluetooth reports and private credentials out of commits. Report sensitive findings privately to the maintainer before sharing reproduction details publicly. Contributions are offered under GPL-3.0-only.
