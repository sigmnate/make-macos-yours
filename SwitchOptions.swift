import SwiftUI

enum SwitchKey: String, CaseIterable, Codable {
  case commandTab = "⌘ Tab"
  case optionTab = "⌥ Tab"
  case controlTab = "⌃ Tab"
  case controlOptionTab = "⌃ ⌥ Tab"
  case controlOptionSpace = "⌃ ⌥ Пробел"
  case optionSpace = "⌥ Пробел"
  case optionBacktick = "⌥ `"
  case commandShiftSpace = "⌘ ⇧ Пробел"

  var usesCommand: Bool { self == .commandTab || self == .commandShiftSpace }
}
enum SwitchSort: String, CaseIterable, Codable {
  case recent = "Недавние"
  case alphabetical = "По заголовку"
  case application = "По приложению"
}
enum SwitchLayout: String, CaseIterable, Codable {
  case windows = "Окна"
  case icons = "Значки"
  case list = "Список"
  var symbol: String {
    switch self {
    case .windows: return "macwindow.on.rectangle"
    case .icons: return "square.grid.2x2"
    case .list: return "list.bullet"
    }
  }
}
enum SwitchMotion: String, CaseIterable, Codable {
  case zoom = "Масштаб"
  case spring = "Пружина"
  case slide = "Снизу"
  case glide = "Сбоку"
  case fade = "Плавно"
  case none = "Без анимации"
  var symbol: String {
    switch self {
    case .zoom: return "arrow.up.backward.and.arrow.down.forward"
    case .spring: return "waveform.path"
    case .slide: return "arrow.up"
    case .glide: return "arrow.right"
    case .fade: return "circle.lefthalf.filled"
    case .none: return "minus"
    }
  }
}
enum SwitchEntranceStyle: String, Codable, CaseIterable {
  case glassFocus = "Liquid Glass + Фокус"
  case glass = "Liquid Glass"
  case card = "Из карточки"
  case spring = "Пружина"
  case focus = "Фокус"
  case fade = "Проявление"
  case glow = "Свечение"
  case particles = "Частицы"
  case none = "Без анимации"

  var symbol: String {
    switch self {
    case .glassFocus: return "rectangle.inset.filled.on.rectangle"
    case .glass: return "drop"
    case .card: return "rectangle.expand.vertical"
    case .spring: return "waveform.path"
    case .focus: return "viewfinder"
    case .fade: return "circle.lefthalf.filled"
    case .glow: return "sun.max"
    case .particles: return "circle.grid.3x3"
    case .none: return "minus"
    }
  }
  var needsImage: Bool { self == .card || self == .spring || self == .fade || self == .particles }

  var preset: SwitchEntrance {
    switch self {
    case .glassFocus: return SwitchEntrance()
    case .glass: return SwitchEntrance(style: self, duration: 0.285, intensity: 0.78)
    case .card: return SwitchEntrance(style: self, duration: 0.325, intensity: 0.80)
    case .spring: return SwitchEntrance(style: self, duration: 0.34, intensity: 0.68)
    case .focus: return SwitchEntrance(style: self, duration: 0.26, intensity: 0.58)
    case .fade: return SwitchEntrance(style: self, duration: 0.24, intensity: 0.84)
    case .glow: return SwitchEntrance(style: self, duration: 0.30, intensity: 0.62)
    case .particles:
      return SwitchEntrance(
        style: self, duration: 0.44, intensity: 0.78, density: 0.70, scatter: 0.66)
    case .none: return SwitchEntrance(style: self)
    }
  }

  var detail: String {
    switch self {
    case .glassFocus:
      return studioText(
        "Свет скользит по окну, фон ненадолго темнеет.",
        "Light sweeps across the window as the background briefly dims.")
    case .glass:
      return studioText(
        "Мягкий блик проходит по стеклу слева направо.",
        "A soft highlight moves across the glass from left to right.")
    case .card:
      return studioText(
        "Миниатюра раскрывается до размера окна.", "The thumbnail expands to fill the window.")
    case .spring:
      return studioText(
        "Окно слегка увеличивается и плавно встаёт на место.",
        "The window grows slightly, then gently settles in place.")
    case .focus:
      return studioText(
        "Окружение темнеет, затем возвращается к обычной яркости.",
        "The background dims, then returns to its usual brightness.")
    case .fade:
      return studioText(
        "Окно постепенно становится непрозрачным.", "The window gradually fades into view.")
    case .glow:
      return studioText(
        "По краям окна появляется мягкий рассеянный свет.",
        "A soft glow appears around the edges of the window.")
    case .particles:
      return studioText(
        "Светящиеся частицы собираются в окно слева направо.",
        "Glowing particles form the window from left to right.")
    case .none:
      return studioText(
        "Окно сразу выходит на передний план.", "The window comes to the front immediately.")
    }
  }
}

struct SwitchEntrance: Equatable, Codable {
  var style = SwitchEntranceStyle.glassFocus
  var duration = 0.18
  var intensity = 0.72
  var colorHex: String?
  var density = 0.62
  var scatter = 0.6

  var safe: Self {
    var copy = self
    for (key, range) in [
      (\Self.duration, 0.08...0.50), (\.intensity, 0.1...1), (\.density, 0...1),
      (\.scatter, 0.1...1),
    ] {
      let n = self[keyPath: key]
      copy[keyPath: key] =
        n.isFinite ? min(range.upperBound, max(range.lowerBound, n)) : Self()[keyPath: key]
    }
    if let colorHex, !SwitchColors.valid(colorHex) { copy.colorHex = nil }
    return copy
  }

  func resolved(reduceMotion: Bool, hasImage: Bool) -> Self {
    var copy = safe
    if reduceMotion {
      copy.style = .none
    } else if style.needsImage && !hasImage {
      copy.style = .focus
    }
    return copy
  }
}
enum SwitchTheme: String, CaseIterable, Codable {
  case system = "Системная"
  case light = "Светлая"
  case dark = "Тёмная"
  var scheme: ColorScheme? { self == .system ? nil : self == .dark ? .dark : .light }
}
enum SwitchMaterial: String, CaseIterable, Codable {
  case liquid = "Liquid Glass"
  case clear = "Прозрачное стекло"
  case solid = "Сплошной цвет"
}
enum SwitchPosition: String, CaseIterable, Codable {
  case top = "Сверху"
  case middle = "По центру"
  case bottom = "Снизу"
}
struct SwitchColors: Codable, Equatable {
  var outlineHex: String?
  var tintHex: String?
  var width = 2.5

  var outline: Color { outlineHex.map { Color(hex: $0) } ?? .accentColor }
  var tint: Color { tintHex.map { Color(hex: $0) } ?? .accentColor }

  static func valid(_ value: String) -> Bool {
    value.count == 6 && value.allSatisfy { $0.isASCII && $0.isHexDigit }
  }
  var safe: Self {
    Self(
      outlineHex: outlineHex.flatMap { Self.valid($0) ? $0 : nil },
      tintHex: tintHex.flatMap { Self.valid($0) ? $0 : nil },
      width: width.isFinite ? min(6, max(0, width)) : Self().width)
  }
}
struct SwitchOptions: Codable, Equatable {
  var enabled = true
  var key = SwitchKey.optionTab
  var includeMinimized = true, includeHidden = true, includeFullscreen = true
  var currentSpace = false, currentApp = false, groupByApp = false
  var excluded = [String]()
  var sort = SwitchSort.recent
  var layout = SwitchLayout.windows
  var theme = SwitchTheme.system
  var material = SwitchMaterial.liquid
  var motion = SwitchMotion.spring
  var position = SwitchPosition.middle
  var cursorScreen = true
  var duration = 0.26, delay = 0.075, lift = 1.0
  var scale = 1.0, radius = 30.0, columns = 5, gap = 10.0
  var fontSize = 13.0
  var accent = "4285FF", systemAccent = true
  private var colors: SwitchColors?
  private var selectedScale: Double?
  private var savedEntrance: SwitchEntrance?
  private var otherEntrances: [String: SwitchEntrance]?
  private var dockClick: Bool?
  var minimizeFromDock: Bool {
    get { dockClick ?? true }
    set { dockClick = newValue }
  }
  var entrance: SwitchEntrance {
    get { savedEntrance ?? SwitchEntrance() }
    set {
      if let previous = savedEntrance, previous.style != newValue.style {
        var others = otherEntrances ?? [:]
        others[previous.style.rawValue] = previous
        others.removeValue(forKey: newValue.style.rawValue)
        otherEntrances = others.isEmpty ? nil : others
      }
      savedEntrance = newValue.safe
    }
  }
  func effect(_ style: SwitchEntranceStyle) -> SwitchEntrance {
    if entrance.style == style { return entrance }
    if let stored = otherEntrances?[style.rawValue], stored.style == style { return stored.safe }
    return style.preset
  }
  mutating func chooseEntrance(_ style: SwitchEntranceStyle) {
    entrance = effect(style)
  }
  mutating func resetEntrances() {
    savedEntrance = nil
    otherEntrances = nil
  }
  var popScale: Double {
    get { selectedScale ?? 1.16 }
    set { selectedScale = newValue.isFinite ? min(1.35, max(1, newValue)) : nil }
  }
  var tint = 0.09, opacity = 0.44
  var showTitles = true, showStatus = true, showBar = true, hover = false
  var release = true, wrap = true
  // A saved 4.4.1 profile used the same accent for both colors until the first edit.
  var palette: SwitchColors {
    get {
      if let colors { return colors }
      let old = systemAccent ? nil : accent
      return SwitchColors(outlineHex: old, tintHex: old)
    }
    set { colors = newValue }
  }
  var animation: Animation? {
    guard motion != .none, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
      return nil
    }
    return motion == .spring
      ? .spring(duration: duration, bounce: 0.34) : .easeOut(duration: duration)
  }
  var safe: Self {
    var copy = self
    for (key, range) in [
      (\Self.duration, 0.10...0.75), (\.delay, 0...0.35), (\.lift, 0.2...1.6),
      (\.scale, 0.7...1.45), (\.radius, 0...50), (\.gap, 3...24), (\.fontSize, 10...19),
      (\.tint, 0...0.6), (\.opacity, 0.1...1.0),
    ] {
      let x = self[keyPath: key]
      copy[keyPath: key] =
        x.isFinite ? min(max(x, range.lowerBound), range.upperBound) : Self()[keyPath: key]
    }
    copy.columns = min(9, max(1, columns))
    if !SwitchColors.valid(accent) { copy.accent = Self().accent }
    copy.colors = colors?.safe
    if let selectedScale { copy.popScale = selectedScale }
    if let savedEntrance { copy.entrance = savedEntrance }
    return copy
  }
}

struct SwitchGeometry {
  let tile: CGSize
  let columns: Int
  let rows: Int
  let frame: CGSize
  let header: Double
  let footer: Double
  let padding: Double
  var capacity: Int { columns * rows }
  init(_ options: SwitchOptions, count: Int, available: CGSize, searching: Bool = false) {
    let o = options.safe
    let width = max(180, available.width)
    let height = max(140, available.height)
    let pad = max(12, round(o.radius * 0.55))
    padding = pad
    let usable = width - 2 * pad
    let label = o.showTitles ? o.fontSize + 17 : 0
    let w: CGFloat
    let h: CGFloat
    switch o.layout {
    case .windows:
      w = min(usable, round(202 * o.scale))
      h = round((w - 18) * 0.64) + label + 19
    case .icons:
      w = min(usable, round(110 * o.scale))
      h = w * 0.78 + label + 12
    case .list:
      w = min(usable, round(440 * o.scale))
      h = round(48 * o.scale) + 12
    }
    let number = max(1, count)
    let fit = max(1, Int((usable + o.gap) / (w + o.gap)))
    columns = o.layout == .list ? 1 : min(number, fit, o.columns)
    header = searching ? 35 : 0
    let maxRowCount = o.layout == .list ? 10 : 4
    let desired = (number + columns - 1) / columns
    let room = max(1, Int((height - 2 * pad - header - 36 + o.gap) / (h + o.gap)))
    rows = min(desired, room, maxRowCount)
    footer = o.showBar || desired > rows ? 36 : 0
    let th = min(h, (height - 2 * pad - header - footer - Double(rows - 1) * o.gap) / Double(rows))
    tile = CGSize(width: w, height: th)
    frame = CGSize(
      width: min(width, max(296, Double(columns) * (w + o.gap) - o.gap + 2 * pad)),
      height: Double(rows) * (th + o.gap) - o.gap + 2 * pad + header + footer)
  }
}

struct SwitchSelection {
  // Remember the column even when a short final row temporarily clips it.
  static func row(_ current: Int, delta: Int, count: Int, columns: Int, preferred: Int, wrap: Bool)
    -> Int
  {
    guard count > 1, columns > 0 else { return 0 }
    let rows = (count + columns - 1) / columns
    if rows == 1 { return next(current, delta: delta, count: count, wrap: wrap) }
    let row = next(current / columns, delta: delta, count: rows, wrap: wrap)
    return min(count - 1, row * columns + min(columns - 1, max(0, preferred)))
  }
  static func matching(_ items: [SwitchItem], _ query: String) -> [SwitchItem] {
    let parts = query.split(whereSeparator: { $0.isWhitespace })
    if parts.isEmpty { return items }
    return items.filter { item in
      let line = item.appName + " " + item.title
      return parts.allSatisfy { line.localizedStandardContains(String($0)) }
    }
  }
  static func next(_ current: Int, delta: Int, count: Int, wrap: Bool) -> Int {
    guard count > 0 else { return 0 }
    let n = current + delta
    return wrap ? (n % count + count) % count : max(0, min(count - 1, n))
  }
  static func page(_ current: Int, delta: Int, count: Int, capacity: Int, wrap: Bool) -> Int {
    guard count > 0, capacity > 0 else { return 0 }
    let total = (count + capacity - 1) / capacity
    let target = next(current / capacity, delta: delta, count: total, wrap: wrap)
    return min(count - 1, target * capacity + current % capacity)
  }
  static func initial(_ items: [SwitchItem], steps: Int, wrap: Bool) -> Int {
    guard !items.isEmpty else { return 0 }
    let current = items.firstIndex(where: { $0.isCurrent })
    if let current {
      return next(current, delta: steps, count: items.count, wrap: wrap)
    }
    return next(0, delta: steps > 0 ? steps - 1 : steps, count: items.count, wrap: wrap)
  }
}

extension SwitchKey {
  var localizedLabel: String {
    switch self {
    case .commandTab: rawValue
    case .optionTab: rawValue
    case .controlTab: rawValue
    case .controlOptionTab: rawValue
    case .controlOptionSpace: studioText(rawValue, "⌃ ⌥ Space")
    case .optionSpace: studioText(rawValue, "⌥ Space")
    case .optionBacktick: rawValue
    case .commandShiftSpace: studioText(rawValue, "⌘ ⇧ Space")
    }
  }
}

extension SwitchSort {
  var localizedLabel: String {
    switch self {
    case .recent: studioText(rawValue, "Recents")
    case .alphabetical: studioText(rawValue, "By Title")
    case .application: studioText(rawValue, "By App")
    }
  }
}

extension SwitchLayout {
  var localizedLabel: String {
    switch self {
    case .windows: studioText(rawValue, "Windows")
    case .icons: studioText(rawValue, "Icons")
    case .list: studioText(rawValue, "List")
    }
  }
}

extension SwitchMotion {
  var localizedLabel: String {
    switch self {
    case .zoom: studioText(rawValue, "Scale")
    case .spring: studioText(rawValue, "Spring")
    case .slide: studioText(rawValue, "From Below")
    case .glide: studioText(rawValue, "From Side")
    case .fade: studioText(rawValue, "Fade")
    case .none: studioText(rawValue, "None")
    }
  }
}

extension SwitchEntranceStyle {
  var localizedLabel: String {
    switch self {
    case .glassFocus: studioText(rawValue, "Liquid Glass + Focus")
    case .glass: rawValue
    case .card: studioText(rawValue, "From Card")
    case .spring: studioText(rawValue, "Spring")
    case .focus: studioText(rawValue, "Focus")
    case .fade: studioText(rawValue, "Fade In")
    case .glow: studioText(rawValue, "Glow")
    case .particles: studioText(rawValue, "Particles")
    case .none: studioText(rawValue, "None")
    }
  }
}

extension SwitchTheme {
  var localizedLabel: String {
    switch self {
    case .system: studioText(rawValue, "System")
    case .light: studioText(rawValue, "Light")
    case .dark: studioText(rawValue, "Dark")
    }
  }
}

extension SwitchMaterial {
  var localizedLabel: String {
    switch self {
    case .liquid: rawValue
    case .clear: studioText(rawValue, "Clear Glass")
    case .solid: studioText(rawValue, "Solid Color")
    }
  }
}

extension SwitchPosition {
  var localizedLabel: String {
    switch self {
    case .top: studioText(rawValue, "Top")
    case .middle: studioText(rawValue, "Center")
    case .bottom: studioText(rawValue, "From Below")
    }
  }
}
