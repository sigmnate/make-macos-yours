import AppKit
import SwiftUI

@main @MainActor struct SwitchChecks {
  static func checkDemoContinuity(_ panel: NSPanel) {
    let demo = SwitchDemoView(frame: panel.contentView!.bounds)
    demo.wantsLayer = true
    panel.contentView = demo
    func play(_ style: SwitchEntranceStyle, _ replay: Int, reduced: Bool = false) {
      demo.update(style.preset, replay: replay, reduceMotion: reduced)
      demo.layoutSubtreeIfNeeded()
    }
    play(.none, 0)
    guard let root = demo.layer, let front = root.sublayers?.last,
      let photo = front.sublayers?.first, photo.contents != nil
    else { preconditionFailure("Missing demo scene") }
    for (i, style) in SwitchEntranceStyle.allCases.enumerated() {
      play(style, i + 1)
      precondition(front.superlayer === root && photo.superlayer === front)
      precondition(front.opacity == 1 && front.animation(forKey: "handoff") == nil)
      guard style.needsImage else { continue }
      let motion: CAAnimation?
      switch style {
      case .particles: motion = photo.mask?.animation(forKey: "wave")
      case .fade: motion = front.animation(forKey: "opacity")
      case .spring: motion = front.animation(forKey: "transform.scale")
      default: motion = front.animation(forKey: "position")
      }
      guard let group = motion as? CAAnimationGroup,
        let prepare = group.animations?.first as? CABasicAnimation,
        let entrance = group.animations?.last
      else { preconditionFailure("Missing preparation for \(style.rawValue)") }
      precondition(prepare.fromValue != nil && prepare.duration > 0)
      precondition(prepare.duration == entrance.beginTime)
      let active = root.sublayers?.last
      play(style, i + 1)
      precondition(root.sublayers?.last === active)
    }
    play(.particles, 99, reduced: true)
    precondition(front.animationKeys()?.isEmpty ?? true)
    precondition(photo.mask?.animationKeys()?.isEmpty ?? true)
    print("PASS persistent preview, smooth first frame, no opacity handoff and reduced motion")
  }

  // AXPress bypasses hit testing. Send mouse events only to this test panel so a
  // clipped preview covering the toolbar fails the test without moving the cursor.
  static func checkStudioTabs() {
    let g = NotchGeometry(
      frame: CGRect(x: -1600, y: 200, width: 1600, height: 900), inset: 32, leftWidth: 710,
      rightWidth: 710)
    precondition(
      g.closed.midX == -800 && g.closed.maxY == 1100 && g.open.maxY == 1100
        && g.open.width > g.closed.width && g.hasCutout)
    print("PASS dynamic notch anchored to the top edge on a secondary display")
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let battery = Studio(readPower: { [] })
    let composer = Composer(battery: battery)
    composer.switcherPage()
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
    checkDemoContinuity(panel)
    let workspace = WorkspaceView(composer: composer, battery: battery)
    let host = NSHostingView(rootView: workspace)
    host.sizingOptions = []
    panel.contentView = host
    panel.orderBack(nil)
    defer { panel.orderOut(nil) }

    func click(_ x: CGFloat, expecting page: WorkspacePage) {
      host.layoutSubtreeIfNeeded()
      let point = NSPoint(x: x, y: host.bounds.height - 28)
      func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
          pressure: type == .leftMouseDown ? 1 : 0)!
      }
      let down = event(.leftMouseDown)
      app.postEvent(event(.leftMouseUp), atStart: true)
      panel.sendEvent(down)
      if let up = app.nextEvent(
        matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true)
      {
        panel.sendEvent(up)
      }
      RunLoop.current.run(until: Date().addingTimeInterval(0.10))
      precondition(composer.page == page, "Toolbar click at \(point) failed to open \(page)")
    }
    for size in [
      CGSize(width: 1240, height: 800), CGSize(width: 1000, height: 635),
      CGSize(width: 1140, height: 720), CGSize(width: 1640, height: 744),
    ] {
      panel.setContentSize(size)
      RunLoop.current.run(until: Date().addingTimeInterval(0.15))
      let compact = size.width == 1000
      let windows: CGFloat = compact ? 132 : 160
      let notch: CGFloat = compact ? 397 : 478
      click(60, expecting: .library)
      click(windows, expecting: .switcher)
      click(compact ? 221 : 265, expecting: .applications)
      click(compact ? 318 : 382, expecting: .trackpad)
      click(notch, expecting: .notch)
      click(compact ? 476 : 570, expecting: .creator)
      composer.doc.name = "Черновик"
      RunLoop.current.run(until: Date().addingTimeInterval(0.10))
      click(notch, expecting: .notch)
      composer.backFromNotch()
      precondition(composer.page == .creator && composer.dirty && composer.doc.name == "Черновик")
      composer.doc = composer.saved
      click(windows, expecting: .switcher)
      composer.batteries()
      RunLoop.current.run(until: Date().addingTimeInterval(0.10))
      click(60, expecting: .library)
      click(windows, expecting: .switcher)
    }
    print(
      "PASS Studio toolbar at four sizes, including opening notch settings without losing a draft")
  }

  static func checkTrackpad() throws {
    var p = TrackpadPreferences()
    func frames(_ values: [(Int, Double, Double)], record: Bool = false) -> [GestureCommand] {
      var session = GestureSession()
      var result = [GestureCommand]()
      for (i, sample) in values.enumerated() {
        let frame = TouchFrame(
          device: 1, time: Double(i) * 0.05, count: sample.0, x: sample.1, y: sample.2)
        result += session.push(frame, preferences: p, record: record)
      }
      return result
    }
    let tap = [
      (2, 0.1, 0.2), (3, 0.3, 0.3), (4, 0.4, 0.4), (4, 0.41, 0.4), (2, 0.8, 0.3), (0, 0.0, 0.0),
    ]
    precondition(frames(tap) == [.invoke(.panel)])
    precondition(frames(tap, record: true).isEmpty)
    precondition(frames([(3, 0.5, 0.3), (0, 0, 0)]).isEmpty)
    precondition(frames([(4, 0.1, 0.1), (4, 0.2, 0.15), (0, 0, 0)]).isEmpty)
    precondition(frames(Array(repeating: (4, 0.5, 0.5), count: 9) + [(0, 0.0, 0.0)]).isEmpty)
    p.trigger = .swipe
    let swipe = [
      (4, 0.4, 0.4), (4, 0.48, 0.4), (4, 0.6, 0.4), (4, 0.44, 0.4), (1, 0.11, 0.4), (0, 0, 0),
    ]
    precondition(frames(swipe) == [.step(1), .step(1), .step(-1), .lift])
    precondition(frames(swipe, record: true).isEmpty)
    precondition(frames([(4, 0.4, 0.4), (4, 0.55, 0.8), (0, 0, 0)]).isEmpty)
    print(
      "PASS trackpad taps, partial lift, long contact, wrong fingers, horizontal navigation and release"
    )
    let path = [
      CGPoint(x: 0.2, y: 0.7), CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.2, y: 0.3),
      CGPoint(x: 0.4, y: 0.3), CGPoint(x: 0.6, y: 0.3),
    ]
    let trace = GestureTrace(fingers: 3, path: path)!
    let similar = path.map { CGPoint(x: $0.x * 0.7 + 0.21, y: $0.y * 0.7 + 0.07) }
    precondition(GestureTrace(fingers: 2, path: path) == nil)
    precondition(GestureTrace(fingers: 4, path: Array(repeating: path[0], count: 8)) == nil)
    p.trigger = .custom
    p.custom = [SavedGesture(trace: trace, target: .previous, name: "Угол")]
    precondition(frames(similar.map { (3, $0.x, $0.y) } + [(0, 0, 0)]) == [.invoke(.previous)])
    precondition(frames(similar.map { (4, $0.x, $0.y) } + [(0, 0, 0)]).isEmpty)
    precondition(frames(similar.reversed().map { (3, $0.x, $0.y) } + [(0, 0, 0)]).isEmpty)
    p.pulse = .level
    let decoded = try JSONDecoder().decode(TrackpadPreferences.self, from: JSONEncoder().encode(p))
    precondition(decoded.safe == p)
    p.custom.append(SavedGesture(trace: trace, target: .next, name: "Дубль"))
    precondition(p.match(trace) == nil)
    precondition(TrackpadPulse.allCases.count == 3)
    print("PASS gesture normalization, scale, direction, ambiguity, haptics and roundtrip")
  }

  static func checkRows() {
    var profile = TrackpadPreferences()
    profile.trigger = .swipe
    var session = GestureSession()
    var time = 0.0
    func input(_ n: Int, _ x: Double, _ y: Double, _ opened: Bool = true) -> [GestureCommand] {
      time += 0.05
      return session.push(
        TouchFrame(device: 22, time: time, count: n, x: x, y: y), preferences: profile,
        record: false, panelOpen: opened)
    }
    precondition(input(2, 0.4, 0.4, false).isEmpty)
    precondition(input(2, 0.4, 0.6, false).isEmpty)
    precondition(input(0, 0, 0, false).isEmpty)
    precondition(input(2, 0.4, 0.4).isEmpty)
    precondition(input(2, 0.41, 0.53) == [.row(-1)])
    precondition(input(2, 0.41, 0.40) == [.row(1)])
    precondition(input(2, 0.54, 0.4) == [.step(1)])
    precondition(input(2, 0.55, 0.401).isEmpty)
    precondition(input(0, 0, 0) == [.lift])
    precondition(input(4, 0.4, 0.4, false).isEmpty)
    precondition(input(4, 0.48, 0.4, false) == [.step(1)])
    precondition(input(4, 0.48, 0.53) == [.row(-1)])
    session.panelClosed()
    precondition(input(4, 0.68, 0.53, false).isEmpty)
    precondition(input(0, 0, 0, false).isEmpty)
    precondition(input(2, 0.32, 0.22).isEmpty)
    precondition(input(2, 0.42, 0.32).isEmpty)
    print("PASS trackpad changes direction, ignores diagonal drift and stops at dismissal")
    precondition(
      SwitchSelection.row(4, delta: 1, count: 7, columns: 5, preferred: 4, wrap: true) == 6)
    precondition(
      SwitchSelection.row(6, delta: -1, count: 7, columns: 5, preferred: 4, wrap: true) == 4)
    precondition(
      SwitchSelection.row(1, delta: -1, count: 3, columns: 3, preferred: 1, wrap: true) == 0)
    precondition(
      SwitchSelection.row(5, delta: 1, count: 29, columns: 5, preferred: 0, wrap: false) == 10)
    precondition(
      SwitchSelection.row(5, delta: 1, count: 7, columns: 5, preferred: 0, wrap: false) == 5)
    for count in 1...65 {
      for columns in 1...9 {
        for index in 0..<count {
          for direction in [-1, 1] {
            let expected = index % columns
            let target = SwitchSelection.row(
              index, delta: direction, count: count, columns: columns, preferred: expected,
              wrap: true)
            precondition((0..<count).contains(target))
            precondition(
              SwitchSelection.row(
                target, delta: -direction, count: count, columns: columns, preferred: expected,
                wrap: true) == index)
          }
        }
      }
    }
    let wheel = CGEvent(
      scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)!
    wheel.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
    precondition(SwitchScrollGuard.consumes(.scrollWheel, event: wheel))
    wheel.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
    precondition(!SwitchScrollGuard.consumes(.scrollWheel, event: wheel))
    precondition(!SwitchScrollGuard.consumes(.keyDown, event: wheel))
    print("PASS row and page boundaries, preferred column, one row and scroll filtering")
  }

  // Use local events only. No Space changes are sent to the system.
  static func checkSpaceGuard() {
    var filter = SwitchSpaceFilter()
    let bindings = GestureActions.spaceBindings(profile: [:])
    let event = CGEvent(source: nil)!
    let movement = [124, 129, 130].map { CGEventField(rawValue: UInt32($0))! }
    func swipe(_ phase: Int64, axis: Int64 = 1, subtype: Int64 = 23, primed: Bool = false) -> Bool {
      event.type = SwitchSpaceFilter.dockControl
      event.setIntegerValueField(CGEventField(rawValue: 110)!, value: subtype)
      event.setIntegerValueField(CGEventField(rawValue: 123)!, value: axis)
      event.setIntegerValueField(CGEventField(rawValue: 132)!, value: phase)
      for field in movement { event.setDoubleValueField(field, value: -0.75) }
      return filter.consumes(event.type, event: event, primed: primed)
    }
    func key(_ code: Int64, _ flags: CGEventFlags, up: Bool = false, repeating: Bool = false)
      -> Bool
    {
      let input = CGEvent(keyboardEventSource: nil, virtualKey: UInt16(code), keyDown: !up)!
      input.flags = flags
      input.setIntegerValueField(.keyboardEventAutorepeat, value: repeating ? 1 : 0)
      return filter.consumes(input.type, event: input, primed: false)
    }
    precondition(!swipe(1) && !swipe(2) && !swipe(4))
    precondition(movement.allSatisfy { event.getDoubleValueField($0) == -0.75 })
    precondition(swipe(1, primed: true) && !key(123, .maskControl))
    filter.begin(navigate: true, activation: .maskCommand, shortcuts: bindings)
    precondition(swipe(2) && !swipe(2, axis: 2) && !swipe(2, subtype: 22))
    filter.end()
    precondition(filter.pending && swipe(2))
    let consumedEnd = swipe(4)
    if #available(macOS 27, *) {
      precondition(!consumedEnd && movement.allSatisfy { event.getDoubleValueField($0) == 0 })
    } else {
      precondition(consumedEnd)
    }
    precondition(!filter.pending && !swipe(1))
    filter.begin(navigate: false, activation: .maskCommand, shortcuts: bindings)
    precondition(swipe(1) && swipe(2))
    precondition(key(123, [.maskControl, .maskSecondaryFn, .maskNumericPad]))
    precondition(key(124, [.maskControl, .maskShift, .maskCommand]))
    precondition(key(124, [], up: true) && !key(124, [], up: true))
    for code: Int64 in [0, 18, 48, 53, 124, 125, 126] {
      precondition(!key(code, []) && !key(code, .maskCommand))
    }
    filter.end()
    precondition(!swipe(1) && key(123, .maskControl, repeating: true))
    precondition(key(123, [], up: true) && !filter.pending)
    precondition(!key(123, .maskControl) && !key(123, .maskControl, up: true))
    let arrow = CGEvent(keyboardEventSource: nil, virtualKey: 123, keyDown: true)!
    arrow.flags = [.maskControl, .maskSecondaryFn]
    filter.begin(navigate: true, activation: .maskControl, shortcuts: bindings)
    precondition(filter.consumes(.keyDown, event: arrow, primed: false))
    precondition(filter.arrowStep(arrow) == -1)
    filter.end()
    precondition(filter.arrowStep(arrow) == nil)
    var session = GestureSession()
    var p = TrackpadPreferences()
    p.trigger = .swipe
    let frame = TouchFrame(device: 2, time: 0.1, count: 4, x: 0.5, y: 0.5)
    precondition(session.push(frame, preferences: p, record: false).isEmpty)
    precondition(session.reservesSwipe(frame, preferences: p))
    p.fingers = 3
    precondition(!session.reservesSwipe(frame, preferences: p))
    p.fingers = 4
    session.panelClosed()
    precondition(!session.reservesSwipe(frame, preferences: p))
    print(
      "PASS Spaces swipes, late lift, fresh gesture, activation modifiers, key release and search")
  }

  static func checkEntranceProfiles() throws {
    var original = SwitchOptions()
    original.key = .commandTab
    original.minimizeFromDock = false
    original.palette = SwitchColors(outlineHex: "8ABCFC", tintHex: "FA856C", width: 1.5)
    let off = SwitchEntrance(style: .none, duration: 0.08, intensity: 0.46, density: 1)
    var legacy = original
    legacy.entrance = off
    let encoded = try JSONEncoder().encode(legacy)
    precondition(!String(decoding: encoded, as: UTF8.self).contains("otherEntrances"))
    var profile = try JSONDecoder().decode(SwitchOptions.self, from: encoded).safe
    precondition(profile.entrance == off)
    profile.chooseEntrance(.particles)
    precondition(profile.entrance == SwitchEntranceStyle.particles.preset)
    precondition(profile.entrance.duration == 0.44)
    profile.entrance.duration = 0.50
    profile.entrance.density = 0.87
    profile.entrance.scatter = 0.39
    profile.entrance.colorHex = "E34CAE"
    let custom = profile.entrance
    profile.chooseEntrance(.glass)
    precondition(profile.entrance == SwitchEntranceStyle.glass.preset)
    profile.entrance.colorHex = "9955FF"
    profile.entrance.intensity = 0.4
    let glass = profile.entrance
    profile.chooseEntrance(.none)
    profile = try JSONDecoder().decode(SwitchOptions.self, from: JSONEncoder().encode(profile)).safe
    precondition(profile.entrance == off)
    precondition(profile.effect(.glass) == glass && profile.effect(.particles) == custom)
    profile.chooseEntrance(.particles)
    precondition(profile.entrance == custom)
    profile.entrance = SwitchEntranceStyle.particles.preset
    profile.chooseEntrance(.glass)
    precondition(
      profile.entrance == glass
        && profile.effect(.particles) == SwitchEntranceStyle.particles.preset)
    profile.resetEntrances()
    precondition(profile == original)
    print("PASS independent effect profiles, legacy disabled mode, colors and scoped resets")
  }

  static func checkEntrance() throws {
    try checkEntranceProfiles()
    let legacy = try JSONEncoder().encode(SwitchOptions())
    precondition(!String(decoding: legacy, as: UTF8.self).contains("savedEntrance"))
    var profile = try JSONDecoder().decode(SwitchOptions.self, from: legacy)
    precondition(profile.entrance.style == .glassFocus && profile.entrance.duration == 0.18)
    let invalid = SwitchEntrance(
      style: .particles, duration: .nan, intensity: 1.8, colorHex: "QXYZ12",
      density: -.infinity, scatter: -1
    ).safe
    precondition(invalid.duration == 0.18 && invalid.intensity == 1 && invalid.colorHex == nil)
    precondition(invalid.scatter == 0.1 && invalid.density == SwitchEntrance().density)
    let box = CGRect(x: 192, y: 120, width: 320, height: 208)
    let card = CGRect(x: 70, y: 38, width: 132, height: 85)
    let desktop = SwitchEntrancePlayer.windowFrame(
      CGRect(x: -600, y: -340, width: 410, height: 220), primaryTop: 900)
    precondition(desktop == CGRect(x: -600, y: 1020, width: 410, height: 220))
    let image = SwitchEntranceLayers.image(SwitchExamples.images["ex2"])
    precondition(image != nil)
    for style in SwitchEntranceStyle.allCases {
      precondition(NSImage(systemSymbolName: style.symbol, accessibilityDescription: nil) != nil)
      profile.entrance = SwitchEntrance(
        style: style, duration: 0.48, intensity: 0.55, colorHex: "E34CAE", density: 1, scatter: 0.32
      )
      let restored = try JSONDecoder().decode(
        SwitchOptions.self, from: JSONEncoder().encode(profile))
      precondition(restored.safe == profile)
      let settings = restored.entrance
      precondition(settings.resolved(reduceMotion: true, hasImage: true).style == .none)
      precondition(
        settings.resolved(reduceMotion: false, hasImage: false).style
          == (style.needsImage ? .focus : style))
      let canvas = CALayer()
      canvas.frame = CGRect(x: 0, y: 0, width: 700, height: 450)
      SwitchEntranceLayers.draw(
        in: canvas, window: box, from: card, settings: settings,
        image: style.needsImage ? image : nil, radius: 12)
      let layers = canvas.sublayers ?? []
      precondition(layers.isEmpty == (style == .none))
      if style == .glassFocus {
        precondition(layers.contains { ($0 as? CAShapeLayer)?.fillRule == .evenOdd })
        precondition(layers.contains { $0 is CAGradientLayer })
      }
      if style == .card {
        guard let sheet = layers.last?.sublayers?.last,
          let move = sheet.animation(forKey: "position") as? CAKeyframeAnimation
        else { preconditionFailure("Missing card flight") }
        precondition(move.path?.currentPoint == sheet.position)
        precondition(sheet.animation(forKey: "transform.scale") != nil)
        precondition(sheet.sublayers?.first?.contents != nil)
      }
      if style == .particles {
        let parts = layers.last?.sublayers ?? []
        precondition(parts.contains { $0.mask?.animation(forKey: "wave") != nil })
        let sparks = parts.last?.sublayers ?? []
        precondition(sparks.count == 1200)
        precondition(
          sparks.allSatisfy { grain in
            guard let flight = grain.animation(forKey: "flight") as? CAKeyframeAnimation,
              let end = flight.path?.currentPoint
            else {
              return false
            }
            return grain.contents != nil && grain.opacity == 0
              && abs(end.x - grain.position.x) < 0.001 && abs(end.y - grain.position.y) < 0.001
              && flight.duration > 0 && flight.duration <= settings.duration
          })
      }
    }
    print(
      "PASS 9 release effects, image fallback, reduced motion, card trajectory and particle wave")
  }

  static func checkDockClick() throws {
    let screens = [
      CGRect(x: 0, y: 0, width: 1440, height: 900),
      CGRect(x: -1600, y: -300, width: 1600, height: 900),
    ]
    func candidate(_ pid: Int64, _ x: CGFloat, _ y: CGFloat) -> Bool {
      DockPress.isCandidate(target: pid, dock: 5, point: CGPoint(x: x, y: y), displays: screens)
    }
    precondition(candidate(5, 720, 880) && candidate(0, 720, 880))
    precondition(candidate(0, -1580, 200) && candidate(0, -30, 200))
    precondition(!candidate(7, 720, 880) && !candidate(0, 720, 480))
    precondition(!candidate(0, 700, 10) && !candidate(0, -1800, 0))
    let press = DockPress(point: CGPoint(x: -105, y: 125), time: 100)
    precondition(press.accepts(press.point, at: 6_500_100, flags: []))
    precondition(press.accepts(CGPoint(x: -102, y: 121), at: 90_000_100, flags: []))
    precondition(!press.accepts(CGPoint(x: -104, y: 131), at: 90_000_100, flags: []))
    precondition(!press.accepts(press.point, at: 450_000_100, flags: []))
    precondition(!press.accepts(press.point, at: 99, flags: []))
    for modifier: CGEventFlags in [
      .maskCommand, .maskAlternate, .maskControl, .maskShift, .maskSecondaryFn,
    ] {
      precondition(!DockPress.plain(modifier))
      precondition(!press.accepts(press.point, at: 90_000_100, flags: modifier))
    }
    let running = URL(fileURLWithPath: "/Applications/Make macOS Yours.app")
    let duplicate = URL(fileURLWithPath: "/tmp/Make macOS Yours.app")
    precondition(
      DockPress.sameApplication(
        icon: running, running: running, iconID: nil, appID: nil, unique: false))
    precondition(
      !DockPress.sameApplication(
        icon: duplicate, running: running, iconID: "one", appID: "one", unique: false))
    precondition(
      !DockPress.sameApplication(
        icon: duplicate, running: running, iconID: "two", appID: "one", unique: true))
    precondition(
      DockPress.sameApplication(
        icon: duplicate, running: running, iconID: "one", appID: "one", unique: true))
    let old = try JSONEncoder().encode(SwitchOptions())
    var settings = try JSONDecoder().decode(SwitchOptions.self, from: old)
    precondition(settings.minimizeFromDock)
    settings.minimizeFromDock = false
    let saved = try JSONDecoder().decode(SwitchOptions.self, from: JSONEncoder().encode(settings))
    precondition(!saved.safe.minimizeFromDock && saved.safe.entrance == settings.entrance)
    print("PASS Dock click, drag, hold, modifier guards, duplicate apps and saved preference")
  }

  static func checkReleaseSettings() throws {
    var profile = SwitchOptions()
    profile.key = .commandTab
    profile.release = true
    profile.popScale = 1.21
    let data = try JSONEncoder().encode(profile)
    var legacy = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    for enabled in [true, false] {
      legacy["previewSelected"] = enabled
      let restored = try JSONDecoder().decode(
        SwitchOptions.self, from: JSONSerialization.data(withJSONObject: legacy))
      precondition(restored.safe == profile)
      let saved = try JSONEncoder().encode(restored)
      precondition(!String(decoding: saved, as: UTF8.self).contains("previewSelected"))
    }
    print("PASS old preview setting discarded, Cmd-Tab release and card scale preserved")
  }

  static func checkColors() throws {
    var old = SwitchOptions()
    old.systemAccent = false
    old.accent = "AABBCC"
    let data = try JSONEncoder().encode(old)
    precondition(!String(decoding: data, as: UTF8.self).contains("colors"))
    var new = try JSONDecoder().decode(SwitchOptions.self, from: data)
    precondition(new.palette.outlineHex == old.accent && new.palette.tintHex == old.accent)
    new.palette.outlineHex = "FF7400"
    new.palette.tintHex = "ABCDEF"
    precondition(new.popScale == 1.16)
    new.popScale = 1.8
    precondition(new.popScale == 1.35)
    new.popScale = 0.95
    precondition(new.popScale == 1)
    new.popScale = 1.22
    new.palette.width = 5.5
    let decoded = try JSONDecoder().decode(SwitchOptions.self, from: JSONEncoder().encode(new))
    precondition(decoded.safe == new)
    new.palette.tintHex = nil
    precondition(new.palette.outlineHex == "FF7400" && new.palette.tintHex == nil)
    new.palette.width = 7
    new.palette.outlineHex = "ABC１２３"
    precondition(new.safe.palette.width == 6 && new.safe.palette.outlineHex == nil)
    print("PASS old accent, independent outline and tint, thickness and invalid color fallback")
  }

  static func checkLaunch() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let job = StudioLoginAgent(directory: dir, executable: URL(fileURLWithPath: "/usr/bin/true"))
    try job.set(true)
    try job.set(true)
    let on = try job.installed()
    let plist =
      try PropertyListSerialization.propertyList(from: Data(contentsOf: job.file), format: nil)
      as! [String: Any]
    precondition(
      on && plist["ProgramArguments"] as? [String] == ["/usr/bin/true", "--studio-background"])
    precondition(plist["RunAtLoad"] as? Bool == true && plist["KeepAlive"] == nil)
    try job.set(false)
    precondition(!FileManager.default.fileExists(atPath: job.file.path))
    let unrelated = Data("different job".utf8)
    try unrelated.write(to: job.file)
    do {
      try job.set(false)
      preconditionFailure()
    } catch StudioLoginAgent.Failure.conflict {}
    let preserved = try Data(contentsOf: job.file)
    precondition(preserved == unrelated)
    print(
      "PASS isolated background login agent, repeat enable, disable and unrelated file protection")
  }

  static func checkStableSelection() {
    var p = TrackpadPreferences()
    p.trigger = .swipe
    p.spacing = 0.06
    var clock = 0.0
    var input = GestureSession()
    func sample(_ count: Int, _ x: Double, _ y: Double, open: Bool = true, dt: Double = 0.024)
      -> [GestureCommand]
    {
      clock += dt
      return input.push(
        TouchFrame(device: 2, time: clock, count: count, x: x, y: y), preferences: p, record: false,
        panelOpen: open)
    }
    precondition(sample(4, 0.35, 0.32, open: false).isEmpty)
    precondition(sample(4, 0.39, 0.33, open: false) == [.step(1)])
    precondition(sample(4, 0.39, 0.405) == [.row(-1)])
    for index in 1...20 {
      let err = Double(index % 3 - 1) * 0.009
      precondition(sample(4, 0.39 + err, 0.405 - err).isEmpty)
    }
    precondition(sample(4, 0.39, 0.33).isEmpty)
    precondition(sample(4, 0.39, 0.28) == [.row(1)])
    precondition(sample(3, 0.73, 0.59).isEmpty)
    precondition(sample(4, 0.425, 0.26).isEmpty)
    precondition(sample(4, 0.49, 0.26) == [.step(1)])
    precondition(sample(2, 0.1, 0.1).isEmpty)
    precondition(sample(0, 0, 0) == [.lift])
    print("PASS short activation, top-row bounce, reversal hysteresis, partial contact recovery")
    for fingers in [2, 4] {
      for segments in [1, 5, 20, 50, 100] {
        var events = [GestureCommand]()
        for i in 0...segments {
          let t = Double(i) / Double(segments)
          events += sample(fingers, 0.26 + t * 0.006, 0.25 + t * 0.09, dt: 0.025)
        }
        precondition(events == [.row(-1)])
        precondition(sample(0, 0, 0) == [.lift])
      }
    }
    precondition(sample(2, 0.2, 0.25).isEmpty)
    input.panelClosed()
    precondition(sample(2, 0.24, 0.32, dt: 2).isEmpty)
    precondition(sample(2, 0.25, 0.41) == [.row(-1)])
    print("PASS slow motion, fast motion, two and four fingers, stale cancellation recovery")
    for total in 2...55 {
      for width in 1...9 {
        for boundary in stride(from: width, to: total, by: width) {
          for wrap in [false, true] {
            precondition(
              SwitchSelection.next(boundary - 1, delta: 1, count: total, wrap: wrap) == boundary)
            precondition(
              SwitchSelection.next(boundary, delta: -1, count: total, wrap: wrap) == boundary - 1)
          }
        }
        for index in 0..<total {
          for delta in [-6, -1, 1, 6] {
            if total > width {
              let k = SwitchSelection.row(
                index, delta: delta, count: total, columns: width, preferred: index % width,
                wrap: false)
              if delta < 0 && index < width { precondition(k == index) }
              if delta > 0 && index / width == (total - 1) / width { precondition(k == index) }
            }
          }
        }
      }
    }
    print("PASS horizontal movement between rows and bounded vertical trackpad movement")

    // One two-finger gesture across a five-column grid with a short last row.
    p.transitionGain = 1.2
    for wrap in [false, true] {
      input = GestureSession()
      var selection = 4
      func swipe(_ x: Double) -> Int {
        for command in sample(2, x, 0.4) {
          guard case .step(let delta) = command else { preconditionFailure() }
          selection = SwitchSelection.next(selection, delta: delta, count: 7, wrap: wrap)
        }
        return selection
      }
      precondition(swipe(0.40) == 4)
      precondition(swipe(0.44) == 5)
      precondition(swipe(0.38) == 4)
      precondition(swipe(0.49) == 6)
      precondition(swipe(0.54) == (wrap ? 0 : 6))
      precondition(swipe(0.48) == (wrap ? 6 : 5))
      precondition(sample(0, 0, 0) == [.lift])
    }
    print("PASS continuous two-finger row crossing, reversal, fast swipe and optional wrap")
  }

  static func checkTransitionGain() throws {
    var p = TrackpadPreferences()
    p.spacing = 0.06
    p.trigger = .swipe
    let legacy = try JSONEncoder().encode(p)
    precondition(!String(decoding: legacy, as: UTF8.self).contains("savedTransitionGain"))
    p = try JSONDecoder().decode(TrackpadPreferences.self, from: legacy)
    precondition(p.transitionGain == 1.15)
    func run(_ trace: [Double], horizontal: Bool = false) -> [GestureCommand] {
      var session = GestureSession()
      return trace.enumerated().flatMap { index, v in
        session.push(
          TouchFrame(
            device: 2, time: Double(index) * 0.04, count: 4, x: horizontal ? v : 0.32,
            y: horizontal ? 0.4 : v),
          preferences: p, record: false, panelOpen: true)
      }
    }
    let shortStroke = [0.4, 0.42, 0.44, 0.455, 0.457]
    precondition(run(shortStroke) == [.row(-1)])
    precondition(run([0.4, 0.455]).isEmpty)
    precondition(run([0.4, 0.342]) == [.row(1)])
    precondition(run([0.4, 0.437], horizontal: true) == [.step(1)])
    precondition(run([0.4, 0.363], horizontal: true) == [.step(-1)])
    precondition(run([0.4, 0.333, 0.43]) == [.row(1), .row(-1)])
    precondition(run([0.4, 0.457, 0.372]) == [.row(-1)])
    precondition(run([0.4, 0.457, 0.34]) == [.row(-1), .row(1)])
    p.transitionGain = 1.0
    precondition(run(shortStroke).isEmpty)
    precondition(run([0.4, 0.342]).isEmpty)
    precondition(run([0.4, 0.437], horizontal: true).isEmpty)
    precondition(run([0.4, 0.363], horizontal: true).isEmpty)
    precondition(run([0.4, 0.333, 0.43]) == [.row(1)])
    p.transitionGain = 1.3
    let saved = try JSONDecoder().decode(TrackpadPreferences.self, from: JSONEncoder().encode(p))
    precondition(saved.safe.transitionGain == 1.3 && run([0.4, 0.450]) == [.row(-1)])
    precondition(run([0.4, 0.35]) == [.row(1)])
    p.transitionGain = 1.60
    precondition(run([0.4, 0.45, 0.37]) == [.row(-1)])
    p.transitionGain = 0.30
    precondition(run([0.4, 0.50]).isEmpty && run([0.4, 0.52], horizontal: true).isEmpty)
    print(
      "PASS shared sensitivity across four directions, slow stroke, drift protection, bounds and migration"
    )
  }

  static func main() throws {
    if ProcessInfo.processInfo.environment["MMY_TEST_LANGUAGE"] == "en" {
      try LanguageChecks.run()
      return
    }
    try GitHubUpdateChecks.run()
    try UpdateTrustChecks.run()
    try StudioUpdateChecks.run()
    try NotchChecks.run()
    try GestureChecks.run()
    try LauncherChecks.run()
    LauncherChecks.spotlight()
    try checkTransitionGain()
    checkStableSelection()
    checkRows()
    try checkTrackpad()
    checkSpaceGuard()
    try checkColors()
    try checkReleaseSettings()
    try checkDockClick()
    try checkEntrance()
    try checkLaunch()
    var filter = CommandTabFilter()
    for flags: CGEventFlags in [
      [], .maskShift, .maskAlternate, .maskControl,
      [.maskCommand, .maskControl], [.maskCommand, .maskAlternate],
      [.maskCommand, .maskSecondaryFn],
    ] {
      precondition(filter.action(code: 48, down: true, flags: flags) == .pass)
      precondition(filter.action(code: 48, down: false, flags: flags) == .pass)
    }
    for code in 0...127 where code != 48 {
      precondition(filter.action(code: Int64(code), down: true, flags: .maskCommand) == .pass)
    }
    precondition(filter.action(code: 48, down: true, flags: .maskCommand) == .forward)
    precondition(filter.action(code: 48, down: false, flags: []) == .consume)
    precondition(
      filter.action(code: 48, down: true, flags: [.maskShift, .maskCommand, .maskAlphaShift])
        == .reverse)
    precondition(filter.action(code: 48, down: false, flags: .maskCommand) == .consume)
    precondition(filter.action(code: 48, down: false, flags: .maskCommand) == .pass)
    print("PASS Cmd-Tab, reverse, early release and unrelated key passthrough")
    let appIcon = NSImage(size: CGSize(width: 32, height: 32))
    func example(_ n: Int, _ name: String, _ pid: pid_t = 7, _ current: Bool = false) -> SwitchItem
    {
      SwitchItem(
        id: String(n), pid: pid, title: name, appName: pid == 7 ? "Finder" : "Фото", icon: appIcon,
        isCurrent: current)
    }
    let items = [example(0, "Книга", 7, true), example(1, "Папка"), example(2, "Закат", 3)]
    let options = SwitchOptions()
    let order = ["1": 2, "2": 1, "0": 3]
    precondition(SwitchCatalog.sorted(items, options, order).map(\.id) == ["0", "2", "1"])
    var o = options
    o.groupByApp = true
    precondition(SwitchCatalog.sorted(items + items, o, order).map(\.id) == ["0", "2"])
    o.currentApp = true
    precondition(SwitchCatalog.sorted(items, o, order).count == 3)
    o.sort = .alphabetical
    precondition(SwitchCatalog.sorted(items, o, order).first?.id == "2")
    precondition(SwitchSelection.matching(items, "  фОто заК ").map(\.id) == ["2"])
    precondition(SwitchSelection.matching(items, "Кни find").map(\.id) == ["0"])
    precondition(SwitchSelection.matching(items, "не найдено").isEmpty)
    print("PASS switcher filtering, Cyrillic search, grouping, current app and order")
    precondition(SwitchSelection.initial(items, steps: 1, wrap: true) == 1)
    precondition(SwitchSelection.initial(items, steps: -1, wrap: true) == 2)
    precondition(SwitchSelection.initial(items, steps: -1, wrap: false) == 0)
    precondition(SwitchSelection.initial([], steps: 1, wrap: true) == 0)
    precondition(SwitchSelection.page(4, delta: 1, count: 6, capacity: 5, wrap: true) == 5)
    precondition(SwitchSelection.page(5, delta: 1, count: 6, capacity: 5, wrap: true) == 0)
    precondition(SwitchSelection.page(1, delta: -1, count: 6, capacity: 5, wrap: true) == 5)
    precondition(SwitchSelection.page(5, delta: 1, count: 6, capacity: 5, wrap: false) == 5)
    for layout in SwitchLayout.allCases {
      for count in [0, 1, 2, 3, 4, 10, 26, 300] {
        for columns in [1, 4, 9] {
          for size in [
            CGSize(width: 560, height: 320), CGSize(width: 1300, height: 720),
            CGSize(width: 3000, height: 1400),
          ] {
            for scale in [0.7, 1.0, 1.45] {
              o.layout = layout
              o.scale = scale
              o.columns = columns
              o.radius = 50
              o.gap = 24
              let g = SwitchGeometry(o, count: count, available: size, searching: true)
              precondition(g.tile.width > 0 && g.tile.height > 0 && g.capacity > 0)
              precondition(
                g.frame.width <= size.width + 0.01 && g.frame.height <= size.height + 0.01)
              precondition(g.columns <= columns && (layout != .list || g.columns == 1))
            }
          }
        }
      }
    }
    print("PASS switcher navigation, empty results, partial pages and 648 layouts")
    o.columns = 0
    o.scale = .infinity
    o.gap = 77
    o.accent = "xyz"
    let safe = o.safe
    precondition(
      safe.gap == 24 && safe.scale == 1 && safe.accent == options.accent && safe.columns == 1)
    let domain = "StudioSwitcherTests-" + UUID().uuidString
    let prefs = UserDefaults(suiteName: domain)!
    defer { prefs.removePersistentDomain(forName: domain) }
    let controller = WindowSwitcher(defaults: prefs)
    var custom = options
    custom.enabled = false
    custom.key = .commandTab
    custom.motion = .slide
    custom.layout = .list
    custom.excluded = ["example.app"]
    controller.set(custom)
    let restored = WindowSwitcher(defaults: prefs)
    precondition(restored.options == custom)
    prefs.set(Data("{}".utf8), forKey: "studio.windowSwitcher.v1")
    let bad = WindowSwitcher(defaults: prefs)
    precondition(bad.options == options && !bad.warning.isEmpty)
    print("PASS switcher saved settings, recovery and invalid values")
    checkStudioTabs()
  }
}
