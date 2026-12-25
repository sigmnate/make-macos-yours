import Foundation

// Published WidgetKit kinds retain their identifiers. Studio documents are independent.
struct Slot: RawRepresentable, Hashable, Codable, Identifiable, Sendable {
  let rawValue: String
  private init(_ value: String) { rawValue = value }
  static let allCases: [Slot] = [
    .calendar, .dial, .weather, .notes, .digital, .world, .tasks, .photo, .agenda, .reminders,
    .today, .system, .countdown, .year, .timer, .shortcut, .custom1, .custom2, .custom3, .custom4,
  ]
  static let calendar = Slot("calendar")
  static let dial = Slot("dial")
  static let weather = Slot("weather")
  static let notes = Slot("notes")
  static let digital = Slot("digital")
  static let world = Slot("world")
  static let tasks = Slot("tasks")
  static let photo = Slot("photo")
  static let agenda = Slot("agenda")
  static let reminders = Slot("reminders")
  static let today = Slot("today")
  static let system = Slot("system")
  static let countdown = Slot("countdown")
  static let year = Slot("year")
  static let timer = Slot("timer")
  static let shortcut = Slot("shortcut")
  static let custom1 = Slot("custom1")
  static let custom2 = Slot("custom2")
  static let custom3 = Slot("custom3")
  static let custom4 = Slot("custom4")
  static func project(_ id: UUID = UUID()) -> Slot { Slot("project-" + id.uuidString) }
  var personal: Bool { rawValue.hasPrefix("project-") }
  init?(rawValue: String) {
    if let match = Self.allCases.first(where: { $0.rawValue == rawValue }) {
      self = match
      return
    }
    guard rawValue.hasPrefix("project-"), let id = UUID(uuidString: String(rawValue.dropFirst(8))),
      Self.project(id).rawValue == rawValue
    else { return nil }
    self = Self.project(id)
  }
  init(from decoder: Decoder) throws {
    let key = try decoder.singleValueContainer().decode(String.self)
    guard let slot = Slot(rawValue: key) else { throw CocoaError(.fileReadCorruptFile) }
    self = slot
  }
  func encode(to encoder: Encoder) throws {
    var box = encoder.singleValueContainer()
    try box.encode(rawValue)
  }
  static var root: URL {
    Settings.url.deletingLastPathComponent().appendingPathComponent("cards", isDirectory: true)
  }
  static func documents() throws -> [Slot] {
    guard FileManager.default.fileExists(atPath: root.path) else { return [] }
    let files = try FileManager.default.contentsOfDirectory(
      at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
      options: .skipsHiddenFiles)
    return try files.compactMap { url in
      guard url.pathExtension == "json",
        let item = Slot(rawValue: url.deletingPathExtension().lastPathComponent)
      else { return nil }
      let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
      guard attrs.isRegularFile == true, attrs.isSymbolicLink != true else { return nil }
      return item
    }
  }
  var id: String { rawValue }
  var kind: String { "Studio." + rawValue }
  var custom: Bool { personal || rawValue.hasPrefix("custom") }
  var name: String {
    switch self {
    case .calendar: studioText("Календарь", "Calendar")
    case .dial: studioText("Часы", "Clock")
    case .digital: studioText("Время", "Time")
    case .weather: studioText("Погода", "Weather")
    case .notes: studioText("Заметка", "Note")
    case .world: studioText("Мировые часы", "World Clock")
    case .tasks: studioText("Список", "Checklist")
    case .photo: studioText("Фото", "Photo")
    case .agenda: studioText("События", "Events")
    case .reminders: studioText("Напоминания", "Reminders")
    case .today: studioText("Сегодня", "Today")
    case .system: studioText("Система", "System")
    case .countdown: studioText("До события", "Countdown")
    case .year: studioText("Ход года", "Year Progress")
    case .timer: studioText("Таймер", "Timer")
    case .shortcut: studioText("Ссылки", "Links")
    default:
      personal
        ? studioText("Мой виджет", "My Widget")
        : studioText("Свой виджет ", "Custom Widget ") + rawValue.suffix(1)
    }
  }
  var symbol: String {
    switch self {
    case .calendar: "calendar"
    case .dial: "clock"
    case .digital: "deskclock"
    case .weather: "cloud.sun"
    case .notes: "note.text"
    case .world: "globe"
    case .tasks: "checklist"
    case .photo: "photo"
    case .agenda: "calendar.day.timeline.left"
    case .reminders: "list.bullet.circle"
    case .today: "sun.max"
    case .system: "cpu"
    case .countdown: "calendar.badge.clock"
    case .year: "chart.pie"
    case .timer: "timer"
    case .shortcut: "link"
    default: "rectangle.on.rectangle"
    }
  }
  var file: URL {
    Self.root.appendingPathComponent(
      rawValue + ".json")
  }
  func load() throws -> DesignFile {
    guard FileManager.default.fileExists(atPath: file.path) else { return DesignFile(name: name) }
    return try DesignFile.read(file)
  }
}

enum PieceKind: String, Codable, CaseIterable, Identifiable, Sendable {
  case text, symbol, photo, shape, progress, link, time, date, calendar, dial, world, countdown,
    timer, year, weather, battery, disk, memory, checklist, agenda, reminders
  var id: String { rawValue }
  var label: String {
    switch self {
    case .text: studioText("Текст", "Text")
    case .symbol: studioText("Символ", "Symbol")
    case .photo: studioText("Фото", "Photo")
    case .shape: studioText("Фигура", "Shape")
    case .progress: studioText("Прогресс", "Progress")
    case .link: studioText("Ссылка", "Link")
    case .time: studioText("Время", "Time")
    case .date: studioText("Дата", "Date")
    case .calendar: studioText("Календарь", "Calendar")
    case .dial: studioText("Циферблат", "Clock Face")
    case .world: studioText("Часовой пояс", "Time Zone")
    case .countdown: studioText("Дни до события", "Days Until")
    case .timer: studioText("Таймер", "Timer")
    case .year: studioText("Ход года", "Year Progress")
    case .weather: studioText("Погода", "Weather")
    case .battery: studioText("Заряд", "Battery")
    case .disk: studioText("Диск", "Storage")
    case .memory: studioText("Память (ОЗУ)", "Memory (RAM)")
    case .checklist: studioText("Список", "Checklist")
    case .agenda: studioText("События", "Events")
    case .reminders: studioText("Напоминания", "Reminders")
    }
  }
  var icon: String {
    switch self {
    case .text: "textformat"
    case .symbol: "heart"
    case .photo: "photo"
    case .shape: "square.on.circle"
    case .progress: "chart.bar"
    case .link: "link"
    case .time: "deskclock"
    case .date: "calendar.day.timeline.left"
    case .calendar: "calendar"
    case .dial: "clock"
    case .world: "globe"
    case .countdown: "calendar.badge.clock"
    case .timer: "timer"
    case .year: "chart.pie"
    case .weather: "cloud.sun"
    case .battery: "battery.75percent"
    case .disk: "internaldrive"
    case .memory: "memorychip"
    case .checklist: "checklist"
    case .agenda: "calendar.badge.plus"
    case .reminders: "list.bullet.circle"
    }
  }
  var temporal: Bool { [.time, .dial, .world].contains(self) }
  var privateSource: Bool { self == .agenda || self == .reminders }
}

struct Piece: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var kind: PieceKind
  // Frame coordinates are percentages, measured from the card's centre axes.
  var x = 50.0, y = 50.0, w = 80.0, h = 26.0
  var title = "", text = "", color = "FFFFFF", accent = "52A8FF"
  var font = "SF Pro", weight = 500, fontSize = 24.0
  var digitFont: String?
  var digitWeight: Int?
  var zone = "", target = Date(timeIntervalSince1970: 0)
  var opacity = 1.0, angle = 0.0, corner = 12.0, value = 65.0, line = 0.0, tracking = 0.0
  var alignment = 0, option = 0
  var hidden = false, locked = false, shadow = false
  var place: ForecastPlace?
  var image: Data?
  var url: URL? {
    guard kind == .link, let url = URL(string: text), url.scheme == "https",
      url.host?.isEmpty == false, url.user == nil, url.password == nil
    else { return nil }
    return url
  }
  static func make(_ kind: PieceKind) -> Self {
    var p = Piece(kind: kind)
    switch kind {
    case .text: p.text = studioText("Ваш текст", "Your text")
    case .symbol:
      p.text = "heart.fill"
      p.w = 30
    case .photo:
      p.w = 80
      p.h = 80
    case .shape:
      p.h = 45
      p.w = 68
      p.color = "488CFF"
    case .progress: p.h = 7
    case .link:
      p.title = studioText("Открыть сайт", "Open Website")
      p.text = "https://www.apple.com/"
      p.fontSize = 15
    case .time:
      p.h = 40
      p.fontSize = 48
      p.weight = 600
    case .date: p.fontSize = 17
    case .timer:
      p.target = Date().addingTimeInterval(3600)
      p.h = 34
    case .countdown:
      p.target = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
      p.title = studioText("До события", "Countdown")
      p.h = 70
    case .checklist:
      p.text = studioText("План на день\nПрогулка\n[x] Кофе", "Today’s plan\nWalk\n[x] Coffee")
      p.h = 67
    case .world:
      p.zone = "Asia/Tokyo"
      p.title = studioText("Токио", "Tokyo")
    default:
      p.w = 82
      p.h = 82
    }
    return p
  }
  var isValid: Bool {
    (0...100).contains(x) && (0...100).contains(y) && (1...140).contains(w) && (1...140).contains(h)
      && (0...1).contains(opacity) && (-180...180).contains(angle) && (0...100).contains(corner)
      && (0...100).contains(value) && (0...20).contains(line) && (-5...20).contains(tracking)
      && (1...200).contains(fontSize) && (100...900).contains(weight)
      && (-1...1).contains(alignment)
      && (0...20).contains(option) && (image?.count ?? 0) <= 1_200_000
      && text.utf8.count <= 16000 && title.count <= 160 && font.count <= 64
      && (digitWeight == nil || (digitFont != nil && (100...900).contains(digitWeight ?? 0)))
      && (digitFont.map { $0.utf8.count <= 64 && StudioFonts.digitNames.contains($0) } ?? true)
      && (zone.isEmpty || TimeZone(identifier: zone) != nil)
      && [color, accent].allSatisfy { $0.count == 6 && $0.allSatisfy(\.isHexDigit) }
      && abs(target.timeIntervalSince1970) < 32_000_000_000
  }
}

struct Board: Codable, Equatable, Sendable {
  var base = "1D222E", second = "354D69", gradient = true, angle = 115.0
  var glass: GlassSettings?
  var cornerRadius: Double?
  var layers = [Piece]()
  var visible: [Piece] { layers.filter { !$0.hidden && $0.opacity > 0 } }
  var place: ForecastPlace? { visible.first(where: { $0.kind == .weather })?.place }
  var isValid: Bool {
    glass?.valid != false && CardCorners.range.contains(cornerRadius ?? 0)
      && layers.count <= 32 && layers.allSatisfy(\.isValid)
      && Set(layers.map(\.id)).count == layers.count
      && layers.filter({ $0.kind == .weather }).count <= 1
      && (0...360).contains(angle)
      && [base, second].allSatisfy { $0.count == 6 && $0.allSatisfy(\.isHexDigit) }
      && layers.reduce(0) { $0 + ($1.image?.count ?? 0) } < 3_500_000
  }
}

struct DesignFile: Codable, Equatable, Sendable {
  var name: String
  var shared: Board?
  var sizes: [String: Board] = [:]
  var lastSize: CardSize?
  var preferredSize: CardSize {
    if let lastSize, shared != nil || sizes[lastSize.rawValue]?.visible.isEmpty == false {
      return lastSize
    }
    if shared != nil { return .small }
    return CardSize.allCases.first { !(sizes[$0.rawValue]?.visible.isEmpty ?? true) } ?? .small
  }
  var activeBoards: [Board] { Array(sizes.values) + [shared].compactMap { $0 } }
  // An imported project cannot initiate a request or activate a URL without user action.
  mutating func prepareForImport() {
    func scrub(_ board: Board) -> Board {
      var b = board
      for i in b.layers.indices {
        b.layers[i].place = nil
        if b.layers[i].kind == .link { b.layers[i].hidden = true }
      }
      return b
    }
    shared = shared.map(scrub)
    sizes = sizes.mapValues(scrub)
  }
  func board(_ slot: Slot, _ size: CardSize) -> Board {
    if let active = savedBoard(slot, size) { return active }
    return Board.template(slot, size)
  }
  func savedBoard(_ slot: Slot, _ size: CardSize) -> Board? {
    if let exact = sizes[size.rawValue], !exact.layers.isEmpty { return exact }
    if let shared { return shared }
    if slot.custom || slot == .timer || slot == .countdown { return sizes[preferredSize.rawValue] }
    return nil
  }
  var valid: Bool {
    name.count <= 80 && sizes.keys.allSatisfy { CardSize(rawValue: $0) != nil }
      && sizes.values.allSatisfy(\.isValid) && shared?.isValid != false
  }
  static func read(_ url: URL) throws -> Self {
    guard let n = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, n < 30_000_000 else {
      throw CocoaError(.fileReadTooLarge)
    }
    let file = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    guard file.valid else { throw CocoaError(.fileReadCorruptFile) }
    return file
  }
}
