import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

enum StudioColorCode {
  static func normalized(_ input: String) -> String? {
    var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.first == "#" { value.removeFirst() }
    guard value.utf8.count == 3 || value.utf8.count == 6,
      value.allSatisfy({ $0.isASCII && $0.isHexDigit })
    else { return nil }
    if value.count == 3 { value = value.map { String(repeating: String($0), count: 2) }.joined() }
    return value.uppercased()
  }
}

enum Panel: String, CaseIterable, Identifiable {
  case layout = "Макет"
  case colors = "Цвета"
  case fonts = "Текст"
  case devices = "Устройства"
  case alerts = "Заряд"
  var id: Self { self }
  var icon: String {
    switch self {
    case .layout: return "square.grid.2x2"
    case .colors: return "paintpalette"
    case .fonts: return "textformat"
    case .devices: return "laptopcomputer.and.iphone"
    case .alerts: return "bolt.batteryblock"
    }
  }
}

struct Theme: Codable, Identifiable {
  var title: String
  var style: Style
  var id: String { title }
  static let builtIn: [Theme] = {
    func make(
      _ title: String, _ layout: FaceLayout, _ base: String, _ track: String, _ accent: String,
      _ text: String, _ font: String, _ second: String? = nil
    ) -> Theme {
      var s = Style()
      s.background = base
      s.layout = layout
      s.ring = accent
      s.track = track
      s.ink = text
      s.iconColor = layout == .digits ? accent : text
      s.fontName = font
      s.showPercent = true
      s.showNames = layout == .bars || layout == .digits
      s.gradient = second != nil
      s.background2 = second ?? base
      s.showEmpty = false
      return Theme(title: title, style: s)
    }
    var lagoon = make(
      studioText("Лагуна", "Lagoon"), .rings, "102B31", "275359", "60E5D7", "DDFDF7", "SF Rounded",
      "122126")
    lagoon.style.showEmpty = true
    lagoon.style.stroke = 4
    var iris = make(
      studioText("Ирис", "Iris"), .bars, "25203C", "504767", "BDABFF", "F7F4FF", "Manrope", "131324"
    )
    iris.style.perDevice = [
      "airpodpro.left": "A4BFFF", "airpodpro.right": "8DD5EE",
      "airpodspro.chargingcase.wireless": "F9BFFF",
    ]
    var linen = make(
      studioText("Лён", "Linen"), .digits, "F3EFE5", "DED9CA", "88613E", "33281D", "Lora")
    linen.style.fontWeight = 600
    var amber = make(
      studioText("Янтарь", "Amber"), .focus, "281908", "543515", "FFB441", "FFE8BD", "SF Mono",
      "140F0A")
    amber.style.striped = true
    amber.style.stroke = 4
    amber.style.rounded = false
    var graph = make(
      studioText("Графит", "Graphite"), .bars, "191A1C", "36383E", "DDDFE2", "F7F8FA", "Inter")
    graph.style.showIcons = false
    graph.style.stroke = 4
    var sky = make(
      studioText("Небо", "Sky"), .focus, "E4F3FF", "BCD6F7", "226BD4", "0C3468", "Nunito", "BBD6FF")
    sky.style.showNames = true
    var neon = make(
      studioText("Орбита", "Orbit"), .rings, "170F24", "3A2854", "DB94FF", "FFF1F8", "Montserrat",
      "3D1632")
    neon.style.stroke = 7
    neon.style.showEmpty = true
    neon.style.showIcons = false
    neon.style.perDevice = [
      "airpodpro.left": "FF77AD", "airpodpro.right": "FFBC70",
      "airpodspro.chargingcase.wireless": "9FA6FF",
    ]
    return [
      Theme(title: studioText("Оригинал", "Original"), style: Style()), lagoon, iris, linen, amber,
      graph,
      sky, neon,
    ]
  }()
}

extension Style {
  func validated() throws -> Style {
    let colors =
      [background, background2, ring, ink, iconColor, track, lowColor, chargeColor]
      + Array(perDevice.values)
    guard glass?.valid != false, CardCorners.range.contains(cornerRadius ?? 0),
      digitFont.map({ $0.utf8.count <= 64 && StudioFonts.digitNames.contains($0) }) ?? true,
      digitWeight == nil || (digitFont != nil && (100...900).contains(digitWeight ?? 0)),
      colors.allSatisfy({ $0.count == 6 && $0.allSatisfy(\.isHexDigit) }),
      (2...10).contains(stroke), (0...360).contains(angle), (4...18).contains(gap),
      (0.75...1.25).contains(textScale), (0.75...1.25).contains(iconScale),
      (0.75...1).contains(contentScale), (100...900).contains(fontWeight),
      (1...100).contains(lowThreshold), StudioFonts.names.contains(fontName),
      names.values.allSatisfy({ $0.count <= 28 })
    else { throw CocoaError(.fileReadCorruptFile) }
    return self
  }
}

@MainActor final class Studio: ObservableObject {
  @Published var items: [PowerItem]
  private let readPower: () -> [PowerItem]
  @Published var linked = false
  @Published var size = CardSize.small
  @Published var panel = Panel.layout
  @Published var sample = false
  @Published var zoom = 1.0
  @Published var canvas = 0
  @Published var fontPicker = false
  @Published var query = ""
  @Published var note = ""
  @Published var custom: [Theme] = []
  @Published var editor = false
  @Published var draft = Settings()
  @Published var saved = Settings()
  struct Edit {
    let document: Settings
    let size: CardSize
  }
  @Published var history = [Edit]()
  @Published var future = [Edit]()
  var onApplied: (() -> Void)?
  var onPowerChange: ((Bool) -> Void)?
  var onSwitch: ((Bool) -> Void)?
  private var noteVersion = 0
  private var powerUpdates: DispatchSourceFileSystemObject?
  private var lastKey = ""
  private var lastEdit = Date.distantPast
  private let library = Settings.url.deletingLastPathComponent().appendingPathComponent(
    "presets.json")
  init(readPower: @escaping () -> [PowerItem] = { PowerItem.current() }) {
    self.readPower = readPower
    items = readPower()
    let initial = Settings.load()
    draft = initial
    saved = initial
    sample = items.isEmpty
    if let data = try? Data(contentsOf: library),
      let themes = try? JSONDecoder().decode([Theme].self, from: data)
    {
      custom = themes
    }
  }
  var style: Style { draft[size] }
  var dirty: Bool { draft != saved }
  var live: [PowerItem] { style.arranged(items) }
  var preview: [PowerItem] { style.arranged(sample ? PowerItem.sample : items) }
  var devices: [PowerItem] {
    var found = Set<String>()
    let group =
      (items + PowerItem.sample + [
        PowerItem(icon: "headphones", value: 0), PowerItem(icon: "keyboard", value: 0),
        PowerItem(icon: "magicmouse.fill", value: 0),
        PowerItem(icon: "rectangle.roundedtop", value: 0),
      ])
      .filter { found.insert($0.icon).inserted }
    return group.sorted {
      (style.order.firstIndex(of: $0.icon) ?? 100) < (style.order.firstIndex(of: $1.icon) ?? 100)
    }
  }
  func message(_ text: String) {
    noteVersion += 1
    let id = noteVersion
    note = text
    DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
      if self?.noteVersion == id { self?.note = "" }
    }
  }
  func change(_ next: Settings, key: String = "") {
    guard next != draft else { return }
    if key.isEmpty || lastKey != key || Date().timeIntervalSince(lastEdit) > 0.4 {
      history = Array((history + [Edit(document: draft, size: size)]).suffix(80))
    }
    lastEdit = Date()
    lastKey = key
    future = []
    draft = next
    note = ""
  }
  func edit(_ key: String = "", _ update: (inout Style) -> Void) {
    var s = style
    update(&s)
    guard s != style else { return }
    var next = draft
    next[size] = s
    change(next, key: key.isEmpty ? "" : size.rawValue + key)
  }
  func bind<T>(_ path: WritableKeyPath<Style, T>, continuous: Bool = false) -> Binding<T> {
    Binding(
      get: { self.style[keyPath: path] },
      set: { v in
        self.edit(continuous ? String(describing: path) : "") { $0[keyPath: path] = v }
      })
  }
  func textVisible(_ s: inout Style) {
    if !s.showNames && !s.showPercent && s.layout != .digits && s.layout != .bars {
      s.showPercent = true
    }
  }
  func undo() {
    guard let value = history.popLast() else { return }
    future.append(Edit(document: draft, size: value.size))
    size = value.size
    draft = value.document
    lastKey = ""
    note = ""
  }
  func redo() {
    guard let value = future.popLast() else { return }
    history.append(Edit(document: draft, size: value.size))
    size = value.size
    draft = value.document
    lastKey = ""
    note = ""
  }
  func choose(_ theme: Theme) {
    edit { s in
      let previous = s
      s = theme.style
      if !custom.contains(where: { $0.id == theme.id }) {
        s.names = previous.names
        s.order = previous.order
        s.hidden = previous.hidden
        s.showOffline = previous.showOffline
      }
    }
  }
  func allSizes() {
    var next = draft
    for f in CardSize.allCases { next[f] = style }
    change(next)
    message(studioText("Стиль скопирован во все размеры", "Style copied to all sizes"))
  }
  func write<T: Encodable>(_ value: T, to url: URL) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try encoder.encode(value).write(to: url, options: .atomic)
  }
  func apply() {
    do {
      try write(draft, to: Settings.url)
      saved = draft
      lastKey = ""
      WidgetCenter.shared.reloadTimelines(ofKind: "UbersichtCharge")
      onApplied?()
      message(studioText("Изменения сохранены", "Changes saved"))
    } catch { report(error) }
  }
  func report(_ error: Error) {
    let alert = NSAlert(error: error)
    alert.runModal()
  }
  func refreshPower() {
    let latest = readPower()
    guard items != latest else { return }
    let needsTimeline = !items.elementsEqual(latest) { old, new in
      if old.icon == "macbook", new.icon == "macbook" { return old.plugged == new.plugged }
      return old == new
    }
    items = latest
    onPowerChange?(needsTimeline)
  }

  // The collector replaces accessories.json atomically. Watch the parent so the
  // subscription survives replacement. The minute tick also covers missed events.
  func observePower() {
    guard powerUpdates == nil else { return }
    let directory = PowerItem.snapshotURL.deletingLastPathComponent()
    let fd = open(directory.path, O_EVTONLY | O_CLOEXEC)
    guard fd >= 0 else {
      if errno != ENOENT { NSLog("Studio: battery updates unavailable (%d)", errno) }
      return
    }
    let source = DispatchSource.makeFileSystemObjectSource(
      fileDescriptor: fd, eventMask: [.write, .rename, .delete, .revoke], queue: .main)
    source.setCancelHandler { close(fd) }
    source.setEventHandler { [weak self] in
      guard let self, let events = self.powerUpdates?.data else { return }
      if !events.isDisjoint(with: [.delete, .rename, .revoke]) {
        self.powerUpdates?.cancel()
        self.powerUpdates = nil
        self.observePower()
      }
      self.refreshPower()
    }
    powerUpdates = source
    source.resume()
  }

  deinit { powerUpdates?.cancel() }

  func refresh() {
    observePower()
    refreshPower()
    WidgetCenter.shared.getCurrentConfigurations { result in
      if case .success(let widgets) = result {
        DispatchQueue.main.async { self.linked = widgets.contains { $0.kind == "UbersichtCharge" } }
      }
    }
  }
  func exitEditor() -> Bool {
    guard dirty else { return true }
    let alert = NSAlert()
    alert.messageText = studioText(
      "Применить изменения к виджету?", "Apply changes to this widget?")
    alert.addButton(withTitle: studioText("Применить", "Apply"))
    alert.addButton(withTitle: studioText("Отмена", "Cancel"))
    alert.addButton(withTitle: studioText("Не сохранять", "Don’t Save"))
    switch alert.runModal() {
    case .alertFirstButtonReturn:
      apply()
      return !dirty
    case .alertThirdButtonReturn:
      draft = saved
      history = []
      future = []
      return true
    default: return false
    }
  }
  func saveTheme() {
    let alert = NSAlert()
    alert.messageText = studioText("Сохранить стиль", "Save Style")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 26))
    field.placeholderString = studioText("Название стиля", "Style Name")
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    alert.addButton(withTitle: studioText("Сохранить", "Save"))
    alert.addButton(withTitle: studioText("Отмена", "Cancel"))
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let name = String(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
    guard !name.isEmpty else {
      message(studioText("Введите название стиля", "Enter a style name"))
      return
    }
    guard !(custom + Theme.builtIn).contains(where: { $0.title.lowercased() == name.lowercased() })
    else {
      message(studioText("Стиль с таким именем уже есть", "A style with this name already exists"))
      return
    }
    let updated = [Theme(title: name, style: style)] + custom
    do {
      try write(updated, to: library)
      custom = updated
      message(studioText("Стиль сохранён", "Style saved"))
    } catch { report(error) }
  }
  func remove(_ theme: Theme) {
    let alert = NSAlert()
    alert.messageText = studioText(
      "Удалить стиль «\(theme.title)»?", "Delete the style “\(theme.title)”?")
    alert.addButton(withTitle: studioText("Удалить", "Delete"))
    alert.addButton(withTitle: studioText("Отмена", "Cancel"))
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let updated = custom.filter { $0.id != theme.id }
    do {
      try write(updated, to: library)
      custom = updated
    } catch { report(error) }
  }
  func exportStyle() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = studioText(
      "Батареи — \(size.label).json", "Batteries — \(size.label).json")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try write(style, to: url)
      message(studioText("Стиль экспортирован", "Style exported"))
    } catch { report(error) }
  }
  func importStyle() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let bytes = try Data(contentsOf: url)
      guard bytes.count < 256000 else { throw CocoaError(.fileReadTooLarge) }
      let new = try JSONDecoder().decode(Style.self, from: bytes).validated()
      edit { $0 = new }
      message(studioText("Стиль импортирован", "Style imported"))
    } catch { report(error) }
  }
}

extension Panel {
  var localizedLabel: String {
    switch self {
    case .layout: studioText(rawValue, "Layout")
    case .colors: studioText(rawValue, "Colors")
    case .fonts: studioText(rawValue, "Text")
    case .devices: studioText(rawValue, "Devices")
    case .alerts: studioText(rawValue, "Battery")
    }
  }
}
