import SwiftUI
import WidgetKit

extension Color {
  init(hex: String) {
    let n =
      UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0xC7C7C7
    self.init(
      .sRGB, red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255,
      blue: Double(n & 255) / 255, opacity: 1)
  }
}

enum FaceLayout: String, Codable, CaseIterable, Sendable { case rings, bars, focus, digits }

struct Style: Codable, Equatable, Sendable {
  var glass: GlassSettings?
  var cornerRadius: Double?
  var layout = FaceLayout.rings
  var background = "303030", background2 = "121823", ring = "C7C7C7", ink = "F7F7F7"
  var track = "404040", iconColor = "A5A5A5", lowColor = "FF6961", chargeColor = "64DC88"
  var fontName = "SF Pro"
  var digitFont: String?
  var digitWeight: Int?
  var gradient = false
  var angle = 125.0, stroke = 6.0, iconScale = 1.0, textScale = 1.0, contentScale = 1.0
  var fontWeight = 500, lowThreshold = 20
  var gap = 11.0
  var showPercent = false, showNames = false, showIcons = true, showEmpty = true
  var showCharging = true, lowEnabled = false, chargingColor = false, rounded = true,
    striped = false
  var perDevice = [String: String](), names = [String: String]()
  var order = [String](), hidden = [String]()
  var showOffline = true

  // Optional for compatibility with saved presets. Most recently edited matching rule wins.
  private var colorPriority: [String]?
  private var pausedDeviceColors: [String]?

  var usesDeviceColors: Bool {
    perDevice.keys.contains { !((pausedDeviceColors ?? []).contains($0)) }
  }
  var uniformColor: Bool { !chargingColor && !lowEnabled && !usesDeviceColors }

  private mutating func prioritize(_ rule: String) {
    colorPriority = [rule] + (colorPriority ?? []).filter { $0 != rule }
  }

  mutating func useCommonColor(_ hex: String) {
    ring = hex
    lowEnabled = false
    chargingColor = false
    pausedDeviceColors = perDevice.isEmpty ? nil : perDevice.keys.sorted()
    colorPriority = nil
  }

  mutating func enableDeviceColors(_ enabled: Bool) {
    pausedDeviceColors = enabled ? nil : perDevice.keys.sorted()
    if enabled {
      for id in perDevice.keys.sorted() { prioritize("device." + id) }
    }
  }

  mutating func useDeviceColor(_ hex: String?, for id: String) {
    perDevice[id] = hex
    let key = "device." + id
    pausedDeviceColors?.removeAll { $0 == id }
    if hex != nil {
      prioritize(key)
    } else {
      colorPriority?.removeAll { $0 == key }
    }
  }

  mutating func enableChargeColor(_ enabled: Bool) {
    chargingColor = enabled
    if enabled { prioritize("charge") }
  }

  mutating func enableLowColor(_ enabled: Bool) {
    lowEnabled = enabled
    if enabled { prioritize("low") }
  }

  func indicatorHex(_ item: PowerItem) -> String {
    let device = "device." + item.icon
    let custom = (pausedDeviceColors ?? []).contains(item.icon) ? nil : perDevice[item.icon]
    let charge = chargingColor && item.plugged
    let low = lowEnabled && item.value <= lowThreshold
    for rule in colorPriority ?? [] {
      if rule == "charge", charge { return chargeColor }
      if rule == "low", low { return lowColor }
      if rule == device, let custom { return custom }
    }
    if charge { return chargeColor }
    if low { return lowColor }
    return custom ?? ring
  }

  func arranged(_ input: [PowerItem]) -> [PowerItem] {
    let list = input.filter { !hidden.contains($0.icon) && (showOffline || !$0.offline) }
    return Array(
      list.sorted {
        (order.firstIndex(of: $0.icon) ?? 100) < (order.firstIndex(of: $1.icon) ?? 100)
      }.prefix(4))
  }
}

enum CardSize: String, CaseIterable, Codable, Identifiable {
  case small, medium, large, wide, tall
  var id: String { rawValue }
  var label: String {
    switch self {
    case .small: return studioText("Малый", "Small")
    case .medium: return studioText("Средний", "Medium")
    case .large: return studioText("Большой", "Large")
    case .wide: return studioText("Широкий", "Wide")
    case .tall: return studioText("Высокий", "Tall")
    }
  }
  var dimensions: CGSize {
    switch self {
    case .small: return CGSize(width: 164, height: 164)
    case .medium: return CGSize(width: 344, height: 164)
    case .large: return CGSize(width: 344, height: 344)
    case .wide: return CGSize(width: 704, height: 344)
    case .tall: return CGSize(width: 344, height: 704)
    }
  }
  static func forFamily(_ family: WidgetFamily) -> Self {
    if #available(macOS 27, *), family == .systemExtraLargePortrait { return .tall }
    switch family {
    case .systemMedium: return .medium
    case .systemLarge: return .large
    case .systemExtraLarge: return .wide
    default: return .small
    }
  }
}

struct Settings: Codable, Equatable {
  var styles = [String: Style]()
  #if STUDIO_TESTS
    static let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      "StudioTests-" + UUID().uuidString, isDirectory: true
    ).appendingPathComponent("style.json")
  #else
    static let url = URL(fileURLWithPath: String(cString: getpwuid(getuid()).pointee.pw_dir))
      .appendingPathComponent("Library/Application Support/local.uebersicht.Power/style.json")
  #endif
  static func load() -> Settings {
    guard let data = try? Data(contentsOf: url) else { return Settings() }
    return (try? JSONDecoder().decode(Self.self, from: data)) ?? Settings()
  }
  subscript(_ size: CardSize) -> Style {
    get {
      if let saved = styles[size.rawValue] { return saved }
      var s = Style()
      if size != .small {
        s.showPercent = true
        s.showEmpty = false
        s.showNames = true
        if size == .medium || size == .wide { s.layout = .bars }
      }
      return s
    }
    set { styles[size.rawValue] = newValue }
  }
}
