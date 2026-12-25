import AppKit
import Carbon.HIToolbox

enum GestureTarget: String, Codable, CaseIterable, Identifiable {
  // The first three raw values also identify actions in existing v1 profiles.
  case panel = "Показать панель"
  case next = "Следующее окно"
  case previous = "Предыдущее окно"
  case launcher = "Панель приложений"
  case spotlight = "Spotlight"
  case missionControl = "Mission Control"
  case desktop = "Показать рабочий стол"
  case appWindows = "Окна приложения"
  case spaceLeft = "Рабочий стол слева"
  case spaceRight = "Рабочий стол справа"
  case application = "Открыть приложение"
  case shortcut = "Сочетание клавиш"

  var id: String { rawValue }
  var switchesWindows: Bool { self == .panel || self == .next || self == .previous }
}

struct GestureShortcut: Codable, Hashable {
  let code: UInt16
  let modifiers: UInt
  private let label: String

  private static let allowed: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
  private static let primary: NSEvent.ModifierFlags = [.control, .option, .command]
  private static let labels: [UInt16: String] = [
    36: "↩", 48: "⇥", 49: studioText("Пробел", "Space"), 51: "⌫", 76: "⌤", 115: "↖", 116: "⇞",
    117: "⌦", 119: "↘", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑",
    122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
    101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
    106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
  ]

  init?(event: NSEvent) {
    guard event.type == .keyDown, !event.isARepeat else { return nil }
    code = event.keyCode
    modifiers = event.modifierFlags.intersection(Self.allowed).rawValue
    label = Self.labels[code] ?? event.charactersIgnoringModifiers?.uppercased() ?? ""
    guard valid else { return nil }
  }
  var valid: Bool {
    let flags = NSEvent.ModifierFlags(rawValue: modifiers)
    return code < 127 && !(53...63).contains(code) && !(72...74).contains(code)
      && !label.isEmpty && label.count <= 12
      && label.rangeOfCharacter(from: .controlCharacters) == nil
      && flags.isSubset(of: Self.allowed) && !flags.isDisjoint(with: Self.primary)
  }
  var title: String {
    let flags = NSEvent.ModifierFlags(rawValue: modifiers)
    // Old shortcuts store the key label in the language used while recording.
    // Resolve Space for display only, preserving the recorded key and keyboard layout.
    let key = code == UInt16(kVK_Space) ? (Self.labels[code] ?? label) : label
    return (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
      + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key
  }
}

// Only explicit gesture assignments reach this dispatcher. No event monitor is
// installed for keyboard playback, and disabled system bindings stay disabled.
@MainActor enum GestureActions {
  static func appURL(_ path: String?) -> URL? {
    guard let path, path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
    let url = URL(fileURLWithPath: path).standardizedFileURL
    guard url.pathExtension.lowercased() == "app", let bundle = Bundle(url: url),
      let type = bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String,
      type == "APPL" || type == "FNDR",
      let executable = bundle.executableURL,
      FileManager.default.isExecutableFile(atPath: executable.path)
    else { return nil }
    return url
  }

  struct Binding: Equatable {
    let code: UInt16
    let flags: CGEventFlags
    struct Press {
      let key: UInt16
      let down: Bool
      let flags: CGEventFlags
      var isModifier = false
    }
    var sequence: [Press] {
      let modifiers: [(CGEventFlags, Int)] = [
        (.maskControl, kVK_Control), (.maskAlternate, kVK_Option), (.maskShift, kVK_Shift),
        (.maskCommand, kVK_Command),
      ]
      var held: CGEventFlags = []
      var events = [Press]()
      for (mask, code) in modifiers where flags.contains(mask) {
        held.insert(mask)
        events.append(Press(key: UInt16(code), down: true, flags: held, isModifier: true))
      }
      events.append(Press(key: code, down: true, flags: flags))
      events.append(Press(key: code, down: false, flags: flags))
      for (mask, code) in modifiers.reversed() where flags.contains(mask) {
        held.remove(mask)
        events.append(Press(key: UInt16(code), down: false, flags: held, isModifier: true))
      }
      return events
    }
  }

  static func systemHotKeys() -> [String: Any] {
    let domain = UserDefaults.standard.persistentDomain(forName: "com.apple.symbolichotkeys")
    return domain?["AppleSymbolicHotKeys"] as? [String: Any] ?? [:]
  }

  static func spaceBindings(profile: [String: Any]) -> [Binding] {
    var result = [Binding]()
    // Each direction has a companion shortcut for the slow transition.
    let directions: [(GestureTarget, String)] = [(.spaceLeft, "80"), (.spaceRight, "82")]
    for (direction, slowID) in directions {
      let normal = systemBinding(direction, profile: profile)
      if let normal { result.append(normal) }
      let base = normal ?? (profile[slowID] == nil ? nil : systemBinding(direction, profile: [:]))
      let shifted = base.map { Binding(code: $0.code, flags: $0.flags.union(.maskShift)) }
      if let slow = binding(slowID, profile: profile, fallback: shifted) { result.append(slow) }
    }

    // Direct desktop shortcuts are off by default. The digit key codes are
    // physical keys in 1…9, 0 order, with Option added for desktops 11…16.
    let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]
    for n in 0..<16 {
      let id = String(118 + n)
      guard profile[id] != nil else { continue }
      let flags: CGEventFlags = n < 10 ? .maskControl : [.maskControl, .maskAlternate]
      let fallback = Binding(code: digits[n % 10], flags: flags)
      if let key = binding(id, profile: profile, fallback: fallback) { result.append(key) }
    }
    return result
  }

  static func systemBinding(_ action: GestureTarget, profile: [String: Any]) -> Binding? {
    let id: String
    let fallback: Binding
    switch action {
    case .spotlight:
      id = "64"
      fallback = .init(code: 49, flags: .maskCommand)
    case .missionControl:
      id = "32"
      fallback = .init(code: 126, flags: .maskControl)
    case .appWindows:
      id = "33"
      fallback = .init(code: 125, flags: .maskControl)
    case .desktop:
      id = "36"
      fallback = .init(code: 103, flags: [])
    case .spaceLeft:
      id = "79"
      fallback = .init(code: 123, flags: .maskControl)
    case .spaceRight:
      id = "81"
      fallback = .init(code: 124, flags: .maskControl)
    default: return nil
    }
    return binding(id, profile: profile, fallback: fallback)
  }

  private static func binding(_ id: String, profile: [String: Any], fallback: Binding?) -> Binding?
  {
    guard let raw = profile[id] else { return fallback }
    guard let entry = raw as? [String: Any], entry["enabled"] as? Bool == true else { return nil }
    guard let rawValue = entry["value"] else { return fallback }
    guard let value = rawValue as? [String: Any], value["type"] as? String == "standard",
      let params = value["parameters"] as? [Int],
      params.count == 3, (0..<127).contains(params[1]), params[2] >= 0
    else { return nil }
    let flags = CGEventFlags(rawValue: UInt64(params[2]))
    guard
      !flags.isDisjoint(with: [.maskControl, .maskCommand, .maskAlternate])
        || (96...113).contains(params[1]) || [118, 120, 122].contains(params[1])
    else { return nil }
    return Binding(code: UInt16(params[1]), flags: flags)
  }

  static func run(
    _ target: GestureTarget, saved: SavedGesture?, report: @escaping @MainActor (String) -> Void
  ) {
    switch target {
    case .panel, .next, .previous: return
    case .launcher:
      #if !STUDIO_TESTS
        AppLauncher.shared.toggle()
      #endif
    case .application:
      guard let url = appURL(saved?.appPath) else {
        report(
          studioText(
            "Приложение недоступно. Выберите его заново.",
            "This app is unavailable. Select it again."))
        return
      }
      #if !STUDIO_TESTS
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, error in
          if error != nil {
            Task { @MainActor in
              report(studioText("Не удалось открыть приложение.", "Could not open the app."))
            }
          }
        }
      #endif
    default:
      let binding: Binding
      if target == .shortcut {
        guard let shortcut = saved?.shortcut, shortcut.valid else {
          report(studioText("Запишите сочетание клавиш заново.", "Record the shortcut again."))
          return
        }
        binding = Binding(
          code: shortcut.code, flags: CGEventFlags(rawValue: UInt64(shortcut.modifiers)))
      } else {
        guard let system = systemBinding(target, profile: systemHotKeys()) else {
          report(
            studioText("Включите сочетание для «", "Enable “") + target.localizedLabel
              + studioText("» в настройках клавиатуры macOS.", "” in macOS Keyboard settings."))
          return
        }
        binding = system
      }
      #if !STUDIO_TESTS
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else {
          report(
            studioText(
              "Разрешите Make macOS Yours «Универсальный доступ» для отправки сочетаний.",
              "Allow Accessibility for Make macOS Yours to send keyboard shortcuts."))
          return
        }
        // Do not combine an assignment with physically held modifiers.
        guard
          CGEventSource.flagsState(.combinedSessionState).isDisjoint(
            with: [.maskCommand, .maskAlternate, .maskControl, .maskShift])
        else { return }
        guard let source = CGEventSource(stateID: .privateState) else { return }
        // Build the complete press/release sequence before submitting anything.
        var events = [CGEvent]()
        for stroke in binding.sequence {
          guard
            let event = CGEvent(
              keyboardEventSource: source, virtualKey: stroke.key, keyDown: stroke.down)
          else {
            report(
              studioText("Не удалось отправить сочетание клавиш.", "Could not send the shortcut."))
            return
          }
          if stroke.isModifier { event.type = .flagsChanged }
          event.flags = stroke.flags
          events.append(event)
        }
        for event in events { event.post(tap: .cghidEventTap) }
      #else
        _ = binding
      #endif
    }
  }
}

extension GestureTarget {
  var localizedLabel: String {
    switch self {
    case .panel: studioText(rawValue, "Show Panel")
    case .next: studioText(rawValue, "Next Window")
    case .previous: studioText(rawValue, "Previous Window")
    case .launcher: studioText(rawValue, "App Launcher")
    case .spotlight: rawValue
    case .missionControl: rawValue
    case .desktop: studioText(rawValue, "Show Desktop")
    case .appWindows: studioText(rawValue, "Application Windows")
    case .spaceLeft: studioText(rawValue, "Move Left a Space")
    case .spaceRight: studioText(rawValue, "Move Right a Space")
    case .application: studioText(rawValue, "Open App")
    case .shortcut: studioText(rawValue, "Keyboard Shortcut")
    }
  }
}
