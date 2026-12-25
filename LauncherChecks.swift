import AppKit

@MainActor enum LauncherChecks {
  static func run() throws {
    let domain = "StudioLauncherTests-" + UUID().uuidString
    let prefs = UserDefaults(suiteName: domain)!
    defer { prefs.removePersistentDomain(forName: domain) }
    let launcher = AppLauncher(defaults: prefs)
    var o = launcher.options
    precondition(o.key == .system && o.columns == 7)
    o.pins = ["b", "b", "a", "gone"]
    o.hidden = ["a"]
    o.columns = 100
    o.tint = -1
    launcher.set(o)
    let saved = AppLauncher(defaults: prefs).options
    precondition(saved.columns == 10 && saved.pins == ["b", "gone"] && saved.tint == 0)
    let items = ["a", "b", "c", "d", "e", "f", "g", "h"].map { id in
      LauncherItem(
        id: id, url: URL(fileURLWithPath: "/\(id).app"), title: id == "c" ? "Погода" : id,
        category: id == "c" ? "Прогноз" : "Тест", names: id == "c" ? ["Weather"] : [])
    }
    func results(_ query: String = "", _ group: String? = nil) -> LauncherResults {
      LauncherResults(
        items: items, recent: Array(items[0...2]), options: saved, query: query, category: group)
    }
    let base = results()
    let calculators = ["Акции", "Графический калькулятор", "Калькулятор"].map {
      LauncherItem(id: $0, url: URL(fileURLWithPath: "/test.app"), title: $0, category: "Тест")
    }
    let filtered = LauncherResults(
      items: calculators, recent: [], options: o, query: "кальк", category: nil)
    precondition(filtered.items.map(\.id) == ["Калькулятор", "Графический калькулятор"])
    precondition(base.featured.map(\.id) == ["b", "c"] && base.rest.count == 5)
    precondition(
      results("ПОГОДА").items == results("weather").items
        && results("weather", "Прогноз").items == [items[2]])
    precondition(
      results("Погода", "Тест").items.isEmpty
        && results("absent").moving(nil, key: 125, columns: 4) == nil)
    precondition(
      base.moving(1, key: 125, columns: 4) == 3 && base.moving(4, key: 126, columns: 4) == 1)
    precondition(
      base.moving(5, key: 125, columns: 4) == 6 && base.moving(6, key: 125, columns: 4) == 6)
    print("PASS launcher search, filters, hidden apps, pins, partial rows and preferences")
  }
  static func spotlight() {
    typealias Panel = SpotlightShortcut.Panel
    typealias Filter = SpotlightShortcut.Filter
    let expected = Panel(pid: 456, number: 123)
    func make(_ w: CGFloat = 640, _ h: CGFloat = 57) -> [String: Any] {
      [
        kCGWindowNumber as String: NSNumber(value: UInt32(123)),
        kCGWindowOwnerPID as String: NSNumber(value: Int32(456)),
        kCGWindowLayer as String: NSNumber(value: 23),
        kCGWindowAlpha as String: NSNumber(value: Float(1)),
        kCGWindowIsOnscreen as String: NSNumber(value: true),
        kCGWindowBounds as String: CGRect(x: -123, y: 208, width: w, height: h)
          .dictionaryRepresentation,
      ]
    }
    func find(_ windows: [[String: Any]], identifier: (pid_t) -> String?) -> Panel? {
      Panel.find(
        windows, screen: { _ in CGRect(x: -123, y: 208, width: 1024, height: 768) },
        identifier: identifier)
    }
    for id in ["com.apple.campo", "com.apple.Spotlight"] {
      for caseSize: CGFloat in [40, 57, 135, 447, 573] {
        precondition(find([make(640, caseSize)]) { _ in id } == expected)
      }
    }
    for other: String? in [
      "com.apple.Safari", "com.apple.finder", "com.apple.Spotlight.Helper", "com.apple.campo.fake",
      "com.apple.Siri", "local.fake.campo", "local.uebersicht.Power", nil,
    ] {
      precondition(find([make()]) { _ in other } == nil)
      precondition(find([make(640, 447)]) { _ in other } == nil)
    }
    var other = make()
    other[kCGWindowOwnerPID as String] = NSNumber(value: 789)
    precondition(
      find([other, make()]) { $0 == 789 ? "com.apple.Safari" : "com.apple.campo" } == expected)
    precondition(find([make(300, 40)]) { _ in "com.apple.campo" } == expected)
    precondition(find([make(874, 425)]) { _ in "com.apple.Spotlight" } == expected)
    precondition(
      Panel.find([make()], screen: { _ in nil }, identifier: { _ in "com.apple.campo" }) == nil)
    precondition(find([]) { _ in "com.apple.campo" } == nil)
    for shape in [make(299, 447), make(640, 39), make(0, 0), make(1024, 768), make(922, 692)] {
      precondition(find([shape]) { _ in "com.apple.campo" } == nil)
    }
    for (key, value) in [
      (kCGWindowLayer, NSNumber(value: 0)), (kCGWindowIsOnscreen, NSNumber(value: false)),
      (kCGWindowAlpha, NSNumber(value: 0.3)), (kCGWindowNumber, NSNumber(value: 0)),
      (kCGWindowOwnerPID, NSNumber(value: 0)),
    ] {
      var row = make()
      row[key as String] = value
      precondition(find([row]) { _ in "com.apple.campo" } == nil)
    }
    print(
      "PASS Spotlight and campo identity, adaptive size and overlay exclusion, hidden/inactive and unrelated windows"
    )
    var filter = Filter()
    var probes = 0
    func test(
      _ code: UInt16, _ flags: CGEventFlags, _ panel: Panel?, down: Bool = true,
      repeating: Bool = false
    ) -> Filter.Result {
      let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
      event.flags = flags
      event.setIntegerValueField(.keyboardEventAutorepeat, value: repeating ? 1 : 0)
      return filter.handle(event, down: down) {
        probes += 1
        return panel
      }
    }
    for k in UInt16(0)...127 where k != 18 {
      precondition(test(k, .maskCommand, expected) == .pass)
    }
    for flags: CGEventFlags in [
      [], .maskControl, .maskShift, [.maskCommand, .maskAlternate], [.maskCommand, .maskControl],
      [.maskCommand, .maskShift], [.maskCommand, .maskSecondaryFn],
    ] {
      precondition(test(18, flags, expected) == .pass)
    }
    precondition(probes == 0)
    precondition(test(18, .maskCommand, nil) == .pass)
    precondition(test(18, .maskCommand, expected, repeating: true) == .pass)
    precondition(test(18, [], nil, down: false) == .pass)
    precondition(test(18, [.maskCommand, .maskAlphaShift], expected) == .show(expected))
    precondition(test(18, .maskCommand, nil, repeating: true) == .consume)
    precondition(test(18, [], nil, down: false) == .consume)
    precondition(test(18, .maskCommand, nil) == .pass)
    precondition(test(18, [], nil, down: false) == .pass)
    precondition(probes == 3)
    print("PASS 127 unrelated keys, modifiers, Cmd-1 outside Spotlight, held key, paired release")
  }
}
