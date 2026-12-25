import AppKit

@MainActor enum GestureChecks {
  private static func checkSpaceBindings() {
    let defaults: [GestureActions.Binding] = [
      .init(code: 123, flags: .maskControl), .init(code: 123, flags: [.maskControl, .maskShift]),
      .init(code: 124, flags: .maskControl), .init(code: 124, flags: [.maskControl, .maskShift]),
    ]
    precondition(GestureActions.spaceBindings(profile: [:]) == defaults)
    let on = ["enabled": true]
    let off = ["enabled": false]
    let enabled = ["79": on, "80": on, "81": on, "82": on]
    precondition(GestureActions.spaceBindings(profile: enabled) == defaults)
    func mapped(_ code: Int, _ flags: CGEventFlags) -> [String: Any] {
      [
        "enabled": true,
        "value": ["type": "standard", "parameters": [65535, code, Int(flags.rawValue)]],
      ]
    }
    let profile: [String: Any] = [
      "79": mapped(43, .maskCommand), "81": off, "82": mapped(47, .maskAlternate),
      "118": on, "119": off, "127": on, "128": on, "132": mapped(40, [.maskControl, .maskCommand]),
      "133": on, "134": on, "32": on, "36": on,
    ]
    precondition(
      GestureActions.spaceBindings(profile: profile) == [
        .init(code: 43, flags: .maskCommand), .init(code: 43, flags: [.maskCommand, .maskShift]),
        .init(code: 47, flags: .maskAlternate), .init(code: 18, flags: .maskControl),
        .init(code: 29, flags: .maskControl),
        .init(code: 18, flags: [.maskControl, .maskAlternate]),
        .init(code: 40, flags: [.maskControl, .maskCommand]),
        .init(code: 22, flags: [.maskControl, .maskAlternate]),
      ])
    let invalid: [String: Any] = [
      "79": off, "81": off, "118": mapped(65535, .maskControl), "119": mapped(18, []),
      "120": ["enabled": true, "value": "invalid"], "121": ["value": [:]],
      "122": ["enabled": true, "value": ["type": "standard", "parameters": [0]]],
    ]
    precondition(GestureActions.spaceBindings(profile: invalid).isEmpty)
    print(
      "PASS Spaces shortcuts, shifted variants, enabled desktop numbers, custom and invalid keys")
  }

  static func run() throws {
    checkSpaceBindings()
    let path = [
      CGPoint(x: 0.16, y: 0.60), CGPoint(x: 0.29, y: 0.60), CGPoint(x: 0.44, y: 0.60),
      CGPoint(x: 0.44, y: 0.43), CGPoint(x: 0.44, y: 0.29),
    ]
    let trace = GestureTrace(fingers: 4, path: path)!
    let old = SavedGesture(trace: trace, target: .previous, name: "Переход")
    let encoded = try JSONEncoder().encode(old)
    var legacy = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    legacy.removeValue(forKey: "enabled")
    let restored = try JSONDecoder().decode(
      SavedGesture.self, from: JSONSerialization.data(withJSONObject: legacy))
    precondition(restored == old && restored.enabled)
    var p = TrackpadPreferences()
    p.trigger = .swipe
    p.transitionGain = 0.84
    p.custom = [restored]
    func runPath(_ points: [CGPoint], fingers: Int = 4, record: Bool = false, panel: Bool = false)
      -> [GestureCommand]
    {
      var session = GestureSession()
      var result = [GestureCommand]()
      for (index, point) in (points + [.zero]).enumerated() {
        result += session.push(
          TouchFrame(
            device: 111, time: Double(index) * 0.04, count: index == points.count ? 0 : fingers,
            x: point.x, y: point.y),
          preferences: p, record: record, panelOpen: panel)
      }
      return result
    }
    for target in GestureTarget.allCases {
      p.custom[0].target = target
      let output = runPath(path)
      precondition(output == [p.custom[0].command])
      precondition(runPath(path, record: true).isEmpty)
      precondition(runPath(path, fingers: 2).isEmpty)
      precondition(!runPath(path, fingers: 2, panel: true).isEmpty)
    }
    p.custom[0].target = .spotlight
    precondition(!runPath(path, panel: true).contains(.invoke(.spotlight)))
    p.custom.append(SavedGesture(trace: trace, target: .launcher, name: "Дубль"))
    precondition(runPath(path).isEmpty)
    p.custom[1].enabled = false
    precondition(runPath(path) == [.invoke(.spotlight)])
    let straight = (0...5).map { CGPoint(x: 0.16 + 0.06 * Double($0), y: 0.6) }
    precondition(runPath(straight) == [.step(1), .lift])
    p.trigger = .custom
    p.custom[0].enabled = false
    precondition(runPath(path).isEmpty)
    p.custom[0].enabled = true
    p.enabled = false
    precondition(runPath(path).isEmpty)
    print(
      "PASS global gestures, window priority, ambiguous matches, recording and independent toggles")

    func chord(_ key: UInt16, _ modifiers: NSEvent.ModifierFlags) -> GestureShortcut? {
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers,
        timestamp: 0, windowNumber: 0, context: nil, characters: "k",
        charactersIgnoringModifiers: "k", isARepeat: false, keyCode: key)!
      return GestureShortcut(event: event)
    }
    precondition(chord(40, []) == nil && chord(40, .shift) == nil && chord(53, .command) == nil)
    let shortcut = chord(40, [.command, .shift])!
    precondition(shortcut.title == "⇧⌘K" && shortcut.valid)
    let app = "/System/Library/CoreServices/Finder.app"
    precondition(GestureActions.appURL(app)?.path == app)
    for bad in ["/bin/sh", "./Fake.app", "https://example.invalid/Fake.app", "/tmp/test.txt"] {
      precondition(GestureActions.appURL(bad) == nil)
    }
    let prefsKey = "studio.switchGestures.v1"
    let domain = "GestureTests-" + UUID().uuidString
    let prefs = UserDefaults(suiteName: domain)!
    defer { prefs.removePersistentDomain(forName: domain) }
    prefs.set(try JSONEncoder().encode(p), forKey: prefsKey)
    let source = SwitchGestures(defaults: prefs)
    precondition(!source.assign(id: old.id, name: "App", target: .application, appPath: "/bin/sh"))
    precondition(!source.assign(id: old.id, name: "Broken", target: .shortcut))
    precondition(source.assign(id: old.id, name: "App", target: .application, appPath: app))
    precondition(source.preferences.custom.first?.appPath == app)
    precondition(source.assign(id: old.id, name: "Button", target: .shortcut, shortcut: shortcut))
    let saved = SwitchGestures(defaults: prefs).preferences
    let entry = saved.custom[0]
    precondition(!saved.enabled && saved.transitionGain == 0.84 && entry.trace == trace)
    precondition(
      entry.shortcut == shortcut && entry.appPath == nil && entry.title == shortcut.title)
    precondition(GestureActions.systemBinding(.desktop, profile: ["36": ["enabled": false]]) == nil)
    let spotlight = GestureActions.systemBinding(.spotlight, profile: [:])!
    precondition(spotlight.sequence.map(\.key) == [55, 49, 49, 55])
    precondition(spotlight.sequence.map(\.down) == [true, true, false, false])
    precondition(spotlight.sequence.last?.flags == [])
    let mapped: [String: Any] = [
      "32": [
        "enabled": true, "value": ["type": "standard", "parameters": [65535, 43, 1_048_576]],
      ]
    ]
    precondition(
      GestureActions.systemBinding(.missionControl, profile: mapped)
        == .init(code: 43, flags: .maskCommand))
    precondition(GestureActions.systemBinding(.spaceLeft, profile: [:])?.code == 123)
    precondition(GestureActions.systemBinding(.spaceRight, profile: [:])?.code == 124)
    print(
      "PASS v1 migration, explicit application and shortcut validation, stored assignments and system remapping"
    )
  }
}
