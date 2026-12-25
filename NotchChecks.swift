#if STUDIO_TESTS
  import AppKit
  import SwiftUI

  @MainActor enum NotchChecks {
    static func run() throws {
      try checkPreferences()
      try checkProfiles()
      try checkPlayback()
      try checkCompactMusic()
      NotchAudio.runChecks()
      ArtworkPalette.runChecks()
      try checkMeterColors()
      checkGeometry()
      checkCenteredTransitions()
      checkDisplayTiming()
      checkTimer()
      try checkEditing()
    }

    private static func checkMeterColors() throws {
      var prefs = NotchPreferences()
      let art = ArtworkPalette(primary: "FF6644", secondary: "E5CC44")
      let flat = ArtworkPalette(primary: art.primary, secondary: art.primary)
      precondition(prefs.meterPalette(cover: art) == flat)
      prefs.meterColors.gradient = true
      precondition(prefs.meterPalette(cover: art) == art)
      prefs.design.accentHex = "88EEFF"
      let accent = ArtworkPalette(primary: "88EEFF", secondary: "88EEFF")
      precondition(prefs.meterPalette(cover: nil) == accent)
      prefs.meterColors.source = .accent
      precondition(prefs.meterPalette(cover: art) == accent)
      prefs.meterColors = MeterColors(
        source: .custom, gradient: true, first: "B0C4EF", second: "11DD22")
      let custom = ArtworkPalette(primary: "B0C4EF", secondary: "11DD22")
      precondition(
        prefs.meterPalette(cover: nil) == custom && prefs.meterPalette(cover: art) == custom)
      prefs.meterColors.source = .artwork
      precondition(prefs.meterPalette(cover: art) == art)
      prefs.meterColors.source = .custom
      precondition(prefs.meterPalette(cover: art) == custom && prefs.design.accentHex == "88EEFF")
      let persisted = try JSONEncoder().encode(prefs)
      precondition(!String(decoding: persisted, as: UTF8.self).contains(art.primary))
      let restored = try JSONDecoder().decode(NotchPreferences.self, from: persisted)
      precondition(restored == prefs)
      let damaged = try JSONDecoder().decode(
        MeterColors.self,
        from: Data(
          ##"{"source":"future","first":"#abc","second":"unusable","gradient":true}"##.utf8))
      precondition(
        damaged.source == .artwork && damaged.first == "AABBCC"
          && damaged.second == MeterColors().second && damaged.gradient)
      print("PASS automatic meter, accent fallback, editable gradient, validation and persistence")

      let bitmap = CGContext(
        data: nil, width: 12, height: 12, bitsPerComponent: 8, bytesPerRow: 48,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      func image(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> String {
        bitmap.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        bitmap.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        return NSBitmapImageRep(cgImage: bitmap.makeImage()!).representation(
          using: .png, properties: [:])!.base64EncodedString()
      }
      let player = NotchPlayback()
      var stream = PlaybackStream()
      let start: [String: Any] = [
        "bundleIdentifier": "local.meter", "playing": true, "title": "Start",
      ]
      player.update(stream.apply(start, diff: false))
      precondition(player.palette == nil)
      player.update(stream.apply(["artworkData": image(1, 0, 0)], diff: true))
      let before = player.palette
      precondition(before?.primary == "FF0000")
      player.update(stream.apply(["elapsedTimeMicros": 23e6], diff: true))
      precondition(player.palette == before)
      player.update(stream.apply(["artworkData": image(0, 1, 1)], diff: true))
      precondition(player.palette?.primary == "00FFFF")
      player.update(stream.apply(["artworkData": NSNull()], diff: true))
      precondition(player.palette == nil && player.artwork == nil)
      player.update(stream.apply(["artworkData": image(0, 1, 0)], diff: true))
      player.update(stream.apply(["title": "Next"], diff: true))
      precondition(player.palette == nil)
      player.update(stream.apply(["artworkData": image(0, 1, 1)], diff: true))
      player.stop()
      precondition(player.palette == nil)
      print("PASS late cover, time-only patch, recoloring, cleared image, next track and teardown")
    }

    private static func checkCompactMusic() throws {
      var prefs = NotchPreferences()
      prefs.hoverOnly = true
      precondition(prefs.showsMusicAtRest && !prefs.idleIndicators)
      prefs.compactMusic = false
      let disabled = try JSONDecoder().decode(
        NotchPreferences.self, from: JSONEncoder().encode(prefs))
      precondition(!disabled.showsMusicAtRest && disabled.showPlayer && disabled.hoverOnly)
      prefs.compactMusic = true
      prefs.showPlayer = false
      precondition(!prefs.showsMusicAtRest)
      let player = NotchPlayback()
      var changes = 0
      player.activityChanged = { changes += 1 }
      var row: [String: Any] = [
        "playing": true, "bundleIdentifier": "com.apple.WebKit.GPU",
        "parentApplicationBundleIdentifier": "local.qa.Web", "processIdentifier": 382,
        "title": "Example",
      ]
      let snapshot = PlaybackSnapshot(row)!
      precondition(snapshot.track.bundleID == "local.qa.Web" && snapshot.track.pid == 382)
      player.update(snapshot)
      player.switchPage()
      player.resetPage()
      precondition(changes == 1 && player.showingPlayer)
      row["elapsedTimeMicros"] = 13e6
      player.update(PlaybackSnapshot(row))
      precondition(changes == 1)
      row["playing"] = false
      player.update(PlaybackSnapshot(row))
      precondition(changes == 2 && player.showingPlayer)
      player.resetPage()
      precondition(!player.showingPlayer)
      row["playing"] = true
      player.update(PlaybackSnapshot(row))
      row["processIdentifier"] = 734
      player.update(PlaybackSnapshot(row))
      player.stop()
      precondition(changes == 5 && player.track == nil)
      print("PASS compact music preferences, parent app, pause, resume and source handoff")

      for indicators in [true, false] {
        for battery in [true, false] {
          let g = NotchGeometry(
            frame: CGRect(x: -1728, y: 200, width: 1728, height: 1117), inset: 32,
            leftWidth: 771.5, rightWidth: 771.5, showIndicators: indicators,
            design: NotchDesign(showBattery: battery))
          precondition(
            g.frame(for: .closed, playing: true)
              == CGRect(x: -1005.5, y: 1285, width: 283, height: 32))
          precondition(
            g.frame(for: .closed) == g.closed && g.frame(for: .open, playing: true) == g.open)
          precondition(g.music.midX == g.open.midX && g.music.maxY == g.open.maxY)
          precondition(g.music.width - g.cutout >= 2 * (18 + 23 + 8))
        }
      }
      print("PASS compact cover and meter clear the physical cutout and keep its idle height")
    }

    private static func checkPlayback() throws {
      let now = Date(timeIntervalSince1970: 1_800_000_000)
      var payload: [String: Any] = [
        "title": " Orbit  ", "artist": "Studio", "bundleIdentifier": "local.sample.Video",
        "parentApplicationBundleIdentifier": "local.sample.Browser",
        "playing": true, "durationMicros": 180e6, "elapsedTimeMicros": 10e6,
        "timestampEpochMicros": (now.timeIntervalSince1970 - 2) * 1e6, "playbackRate": 1.5,
        "supportedCommands": [
          ["id": 24, "enabled": true], ["id": 0], ["id": 1], ["id": 4, "enabled": false],
        ],
      ]
      let playing = PlaybackTrack(payload, now: now)!
      precondition(
        playing.title == "Orbit" && playing.artist == "Studio" && playing.source == "Browser")
      precondition(
        playing.canSeek && !playing.canGoNext && !playing.canGoPrevious && playing.playCommand == 1)
      precondition(
        playing.position(at: now) == 13 && playing.position(at: now.addingTimeInterval(400)) == 180)
      payload["playing"] = false
      var paused = PlaybackTrack(payload, now: now)!
      precondition(
        paused.position(at: now) == 10 && paused.id == playing.id && paused.playCommand == 0)
      paused.move(to: 84.5, at: now)
      precondition(paused.position(at: now.addingTimeInterval(90)) == 84.5)
      payload["supportedCommands"] = [["id": 24, "enabled": false]]
      precondition(PlaybackTrack(payload)?.canSeek == false)
      payload["supportedCommands"] = nil
      payload["prohibitsSkip"] = true
      precondition(PlaybackTrack(payload)?.canSeek == false)
      payload["prohibitsSkip"] = nil
      payload["durationMicros"] = Double.infinity
      precondition(PlaybackTrack(payload)?.canSeek == false)
      payload["durationMicros"] = 180e6
      payload["artworkData"] = "bad image data"
      precondition(PlaybackSnapshot([:]) == nil && PlaybackSnapshot(payload)?.cover == nil)
      print("PASS Now Playing clock, pause, speed, seek permissions, missing cover and live stream")

      var events = PlaybackStream()
      let full = events.apply(payload, diff: false)!
      precondition(full.updatesCover && full.track.artist == "Studio")
      let patch = events.apply(["playing": true, "elapsedTimeMicros": 21e6], diff: true)!
      precondition(!patch.updatesCover && patch.track.isPlaying && patch.track.title == "Orbit")
      let clear = events.apply(["artworkData": NSNull(), "artist": NSNull()], diff: true)!
      precondition(clear.updatesCover && clear.cover == nil && clear.track.artist.isEmpty)
      precondition(events.apply([:], diff: false) == nil)
      precondition(events.apply(["playing": true], diff: true) == nil)
      print("PASS incremental media updates, removal of old metadata and clearing on source exit")
      let player = NotchPlayback()
      player.update(PlaybackSnapshot(payload))
      precondition(!player.showingPlayer && player.track != nil)
      payload["playing"] = true
      player.update(PlaybackSnapshot(payload))
      precondition(player.showingPlayer)
      player.switchPage()
      player.update(PlaybackSnapshot(payload))
      precondition(!player.showingPlayer)
      player.switchPage()
      player.setScrubbing(true)
      payload["title"] = "Other"
      player.update(PlaybackSnapshot(payload))
      precondition(!player.isScrubbing && player.track?.id != playing.id)
      payload["playing"] = false
      player.update(PlaybackSnapshot(payload))
      player.seek(to: 99, trackID: playing.id)
      precondition(player.showingPlayer && player.track?.position(at: now) == 10)
      player.stop()
      precondition(player.track == nil && player.artwork == nil && !player.showingPlayer)
      var settings = NotchPreferences()
      settings.showPlayer = false
      let stored = try JSONEncoder().encode(settings)
      let restored = try JSONDecoder().decode(NotchPreferences.self, from: stored)
      precondition(!restored.showPlayer)
      print("PASS notch player page selection, stale drag cancellation, teardown and persistence")
    }

    private static func checkEditing() throws {
      let domain = "NotchHistory-" + UUID().uuidString
      let defaults = UserDefaults(suiteName: domain)!
      defer { defaults.removePersistentDomain(forName: domain) }
      let controller = NotchController(defaults: defaults)
      let history = NotchHistory(model: controller)
      history.choose(.media, left: true)
      precondition(
        controller.preferences.design.left == .media
          && controller.preferences.design.right == .timer)
      history.designChange({ $0.width = 500 }, group: "width")
      history.designChange({ $0.width = 520 }, group: "width")
      history.undo()
      precondition(
        controller.preferences.design.width == 454 && controller.preferences.design.left == .media)
      history.redo()
      precondition(controller.preferences.design.width == 520)
      history.undo()
      history.undo()
      precondition(controller.preferences.design == NotchDesign())
      history.choose(.clock, left: true)
      precondition(!history.canRedo)
      precondition(NotchController(defaults: defaults).preferences.design.left == .clock)
      let library = NotchProfiles(defaults: defaults)
      try library.save(name: "Night", preferences: controller.preferences)
      let first = library.items[0]
      try library.save(name: "Day", preferences: controller.preferences)
      mustFail { try library.update(first, name: "day", preferences: NotchPreferences()) }
      try library.update(first, name: "Late", preferences: NotchPreferences())
      precondition(
        library.items[0].name == "Late" && library.items[0].id == first.id
          && library.items[0].preferences.design == NotchDesign())
      mustFail { try library.remove(first) }
      print(
        "PASS notch module swap, undo/redo, live persistence and safe profile rename and replacement"
      )
    }

    private static func checkPreferences() throws {
      let legacy = Data(
        #"{"enabled":true,"virtual":false,"hover":false,"delay":0.4,"accent":3,"alerts":true,"sound":false,"minutes":18,"pinOnClick":true}"#
          .utf8)
      let preferences = try JSONDecoder().decode(NotchPreferences.self, from: legacy)
      precondition(
        preferences.showPlayer && preferences.compactMusic && !preferences.hoverOnly
          && preferences.indicators
          && preferences.design == NotchDesign())
      precondition(preferences.meterColors == MeterColors())
      var quiet = preferences
      quiet.hoverOnly = true
      let restored = try JSONDecoder().decode(
        NotchPreferences.self, from: JSONEncoder().encode(quiet))
      precondition(
        restored.hoverOnly && !restored.idleIndicators && restored.pinOnClick && !restored.hover)
      let screen = NotchGeometry(
        frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), inset: 32, leftWidth: 771.5,
        rightWidth: 771.5, showIndicators: restored.idleIndicators, design: restored.design)
      precondition(
        screen.closed.minX > 771.5 && screen.closed.maxX < 956.5 && screen.closed.height <= 32)
      quiet.hoverOnly = false
      precondition(quiet.idleIndicators && quiet.pinOnClick && !quiet.hover)
      print(
        "PASS hover-only cutout, persistence and recovery of prior click and indicator settings")
      precondition(preferences.minutes == 18 && preferences.pinOnClick && !preferences.sound)
      let damaged = Data(
        #"{"left":"media","right":"media","motion":"unknown","width":900,"radius":1,"typeface":"digital","accentHex":" #abcd12 ","speed":"bad","lowThreshold":0,"alertDuration":22}"#
          .utf8)
      let fixed = try JSONDecoder().decode(NotchDesign.self, from: damaged)
      precondition(fixed.left == .media && fixed.right == .timer && fixed.typeface == .digital)
      precondition(fixed.width == 590 && fixed.radius == 10 && fixed.accentHex == "ABCD12")
      precondition(fixed.lowThreshold == 5 && fixed.alertDuration == 8 && fixed == fixed.safe)
      precondition(fixed.motion == NotchDesign().motion && fixed.speed == NotchDesign().speed)
      for preset in NotchDesign.presets {
        let design = preset.design
        let encoded = try JSONEncoder().encode(design)
        let restored = try JSONDecoder().decode(NotchDesign.self, from: encoded)
        precondition(restored == design && design.safe == design && design.left != design.right)
        precondition((design.duration == 0) == (design.motion == .instant))
      }
      print("PASS legacy notch settings, style recovery and built-in preset round trips")
    }

    private static func mustFail(_ operation: () throws -> Void) {
      do {
        try operation()
        preconditionFailure("Unexpectedly accepted an invalid notch profile operation")
      } catch {
        precondition(!error.localizedDescription.isEmpty)
      }
    }

    private static func checkProfiles() throws {
      let suite = "NotchTests-" + UUID().uuidString
      guard let defaults = UserDefaults(suiteName: suite) else {
        preconditionFailure("Missing test preferences")
      }
      defer { defaults.removePersistentDomain(forName: suite) }
      let activeKey = "studio.dynamicNotch.v1"
      let active = try JSONEncoder().encode(NotchPreferences())
      defaults.set(active, forKey: activeKey)
      let fs = FileManager.default
      let directory = fs.temporaryDirectory.appendingPathComponent(suite)
      try fs.createDirectory(at: directory, withIntermediateDirectories: false)
      defer { try? fs.removeItem(at: directory) }
      let file = directory.appendingPathComponent("Profile.json")
      let library = NotchProfiles(defaults: defaults)
      precondition(library.items.isEmpty && library.loadIssue == nil)
      var custom = NotchPreferences()
      custom.enabled = false
      custom.virtual = true
      custom.indicators = false
      custom.hover = false
      custom.delay = 0.8
      custom.minutes = 99
      custom.accent = 3
      custom.meterColors = MeterColors(
        source: .custom, gradient: true, first: "FF8EAC", second: "96E8BF")
      custom.pinOnClick = true
      custom.alerts = false
      custom.sound = false
      custom.design = NotchDesign(
        left: .shortcuts, right: .battery, width: 555, radius: 31, accentHex: "19CD94",
        typeface: .custom, fontName: "Orbitron", showDate: false, showBattery: false,
        time24: true, motion: .smooth, speed: 1.3, exitDelay: 0.55, lowThreshold: 22,
        alertDuration: 4.5, lowAlerts: false, powerAlerts: false)
      try library.save(name: "  Work Day  ", preferences: custom)
      let original = library.items[0]
      precondition(original.name == "Work Day" && original.preferences == custom)
      for name in [
        "", "   ", "work DAY", "WORK   Day", "Work\nDay", "\u{200B}",
        String(repeating: "a", count: 49),
      ] {
        mustFail { try library.save(name: name, preferences: custom) }
      }
      for invalid in [Double.nan, -.infinity, 0.09, 0.81] {
        var wrong = custom
        wrong.delay = invalid
        mustFail { try library.save(name: "Bad", preferences: wrong) }
      }
      for invalid in [-1, 0, 100] {
        var wrong = custom
        wrong.minutes = invalid
        mustFail { try library.save(name: "Bad", preferences: wrong) }
      }
      var wrong = custom
      wrong.accent = 4
      mustFail { try library.save(name: "Bad", preferences: wrong) }
      precondition(library.items == [original])
      let encoded = try NotchProfiles.encoded(original)
      let external = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
      precondition(external?["id"] == nil && external?["version"] as? Int == 1)
      try encoded.write(to: file)
      try library.importFile(at: file)
      try library.importFile(at: file)
      precondition(library.items.map(\.name) == ["Work Day", "Work Day 2", "Work Day 3"])
      precondition(library.items.allSatisfy { $0.preferences == custom })
      precondition(Set(library.items.map(\.id)).count == 3)
      let otherWindow = NotchProfiles(defaults: defaults)
      precondition(otherWindow.items == library.items)
      let longName = String(repeating: "я", count: 48)
      try library.save(name: longName, preferences: custom)
      try NotchProfiles.encoded(library.items[3]).write(to: file)
      try otherWindow.importFile(at: file)
      precondition(otherWindow.items.last?.name == String(longName.prefix(46)) + " 2")
      try library.remove(original)
      mustFail { try otherWindow.remove(original) }
      precondition(otherWindow.items == library.items && library.items.count == 4)
      for index in 1...16 { try library.save(name: "Profile \(index)", preferences: custom) }
      precondition(library.items.count == 20)
      precondition(NotchProfiles(defaults: defaults).items == library.items)
      precondition(defaults.data(forKey: activeKey) == active)
      print("PASS named notch profiles, duplicate names, settings isolation and deletion")

      let key = NotchProfiles.storageKey
      let saved = defaults.data(forKey: key)
      var newer = external ?? [:]
      newer["version"] = 99
      var invalid = external ?? [:]
      var fields = invalid["preferences"] as? [String: Any] ?? [:]
      fields["minutes"] = 150
      invalid["preferences"] = fields
      for bytes in [
        Data(), Data("{".utf8), Data("[]".utf8), Data(repeating: 32, count: 65_537),
        try JSONSerialization.data(withJSONObject: newer),
        try JSONSerialization.data(withJSONObject: invalid),
      ] {
        try bytes.write(to: file)
        mustFail { try library.importFile(at: file) }
        precondition(defaults.data(forKey: key) == saved)
      }
      mustFail { try library.importFile(at: directory) }
      let alias = directory.appendingPathComponent("Alias.json")
      try encoded.write(to: file)
      try fs.createSymbolicLink(at: alias, withDestinationURL: file)
      mustFail { try library.importFile(at: alias) }
      precondition(defaults.data(forKey: key) == saved)
      let damaged = Data("{".utf8)
      defaults.set(damaged, forKey: key)
      let blocked = NotchProfiles(defaults: defaults)
      precondition(blocked.loadIssue != nil)
      mustFail { try blocked.save(name: "Another", preferences: custom) }
      mustFail { try library.remove(library.items[0]) }
      precondition(defaults.data(forKey: key) == damaged)
      precondition(defaults.data(forKey: activeKey) == active)
      print("PASS damaged, unsupported and oversized imports preserve the original library")
    }

    private static func checkGeometry() {
      let frame = CGRect(x: -1600, y: 200, width: 1600, height: 900)
      for indicators in [true, false] {
        let physical = NotchGeometry(
          frame: frame, inset: 32, leftWidth: 706, rightWidth: 714, showIndicators: indicators)
        precondition(physical.hasCutout && physical.indicators == indicators)
        precondition(physical.open.midX == -804 && physical.closed.midX == -804)
        precondition(physical.open.maxY == frame.maxY && physical.closed.maxY == frame.maxY)
        precondition(indicators ? physical.closed.width > 180 : physical.closed.width <= 180)
      }
      let virtual = NotchGeometry(
        frame: frame, inset: 0, leftWidth: 0, rightWidth: 0, showIndicators: false)
      precondition(!virtual.hasCutout && virtual.indicators && virtual.open.midX == frame.midX)
      precondition(virtual.closed.maxY == frame.maxY && frame.contains(virtual.open))
      let withBattery = NotchGeometry(
        frame: frame, inset: 32, leftWidth: 706, rightWidth: 714,
        design: NotchDesign(width: 573))
      let withoutBattery = NotchGeometry(
        frame: frame, inset: 32, leftWidth: 706, rightWidth: 714,
        design: NotchDesign(width: 573, showBattery: false))
      precondition(withBattery.open.width == 573 && withBattery.open == withoutBattery.open)
      precondition(withBattery.closed.minX == withoutBattery.closed.minX)
      precondition(withBattery.closed.maxX > withoutBattery.closed.maxX)
      precondition(withoutBattery.closed.maxX >= frame.maxX - 714)
      let compact = CGRect(x: 200, y: -702, width: 475, height: 702)
      let preview = NotchGeometry(
        frame: compact, inset: 0, leftWidth: 0, rightWidth: 0, design: NotchDesign(width: 590))
      for state in [NotchMode.closed, .open, .toast] {
        precondition(compact.contains(preview.frame(for: state)))
      }
      print("PASS asymmetric camera cutout, hidden indicators and a virtual notch")
    }

    private static func checkCenteredTransitions() {
      // A non-zero display origin and a camera offset from the display midpoint
      // catch accidental use of the main screen or the resized window's center.
      for width in [440.0, 507, 590] {
        for indicators in [true, false] {
          let g = NotchGeometry(
            frame: CGRect(x: -1728, y: 217, width: 1728, height: 1117), inset: 32,
            leftWidth: 767.5, rightWidth: 775.5, showIndicators: indicators,
            design: NotchDesign(width: width))
          let canvas = CGRect(origin: .zero, size: g.open.size)
          let states: [(NotchMode, Bool)] = [
            (.closed, false), (.closed, true), (.toast, false), (.open, false),
          ]
          for (start, music) in states {
            let from = g.frame(for: start, playing: music)
            let first = NotchEdge(surface: g.surface(for: start, playing: music), corner: 23)
            for (end, playing) in states {
              let to = g.frame(for: end, playing: playing)
              let last = NotchEdge(surface: g.surface(for: end, playing: playing), corner: 23)
              let mask = last.layerPath(in: canvas).boundingBoxOfPath
              precondition(mask.maxY == canvas.maxY && mask.midX == canvas.midX)
              precondition(mask.size == to.size)
              for region in [from, from.union(to), to] {
                let rect = g.canvas(in: region)
                precondition(rect.offsetBy(dx: region.minX, dy: region.minY) == g.open)
              }
              for step in 0...20 {
                var edge = first
                var delta = last.animatableData - first.animatableData
                delta.scale(by: Double(step) / 20)
                edge.animatableData += delta
                let outline = edge.path(in: canvas).boundingRect
                precondition(abs(outline.midX - canvas.midX) < 0.001 && outline.minY == 0)
                precondition(
                  abs(outline.width - (from.width + (to.width - from.width) * CGFloat(step) / 20))
                    < 0.001)
              }
            }
          }
        }
      }
      print("PASS centered notch silhouette through hover, playback, alert and reverse transitions")
    }

    private static func checkDisplayTiming() {
      for style in NotchMotion.allCases {
        for speed in [0.6, 1.0, 1.8] {
          let design = NotchDesign(motion: style, speed: speed)
          for playback in [false, true] {
            precondition(NotchTransition(design, reduceMotion: true, playback: playback) == nil)
            let transition = NotchTransition(design, reduceMotion: false, playback: playback)
            guard let transition else {
              precondition(style == .instant)
              continue
            }
            precondition(style != .instant)
            for fps in [48, 60, 120, 144] {
              let animation = transition.animation(maximumFPS: fps)
              let range = animation.preferredFrameRateRange
              precondition(range.maximum == Float(fps) && range.preferred == Float(fps))
              precondition(range.minimum == min(60, Float(fps)))
              precondition(animation.keyPath == "path" && animation.duration > 0)
              if let spring = animation as? CASpringAnimation {
                precondition(style == .spring && !playback)
                precondition(abs(spring.perceptualDuration - design.duration) < 0.0001)
              } else {
                precondition(style == .smooth || playback)
                precondition(animation.duration == (playback ? 0.16 : design.duration))
              }
            }
          }
        }
      }
      print("PASS notch display rates, speed presets, playback, instant and Reduce Motion")
    }

    private static func checkTimer() {
      let now = Date(timeIntervalSince1970: 1_800_000_000)
      var timer = NotchTimer()
      precondition(!timer.active && timer.text(at: now, defaultMinutes: 99) == "99:00")
      timer.end = now.addingTimeInterval(60.2)
      precondition(timer.active && timer.text(at: now, defaultMinutes: 1) == "01:01")
      precondition(timer.seconds(at: now.addingTimeInterval(90), defaultMinutes: 1) == 0)
      timer.end = nil
      timer.paused = 44
      precondition(
        timer.active && timer.text(at: now.addingTimeInterval(3600), defaultMinutes: 5) == "00:44")
      print("PASS notch timer rounding, pause and expiry")
    }
  }
#endif
