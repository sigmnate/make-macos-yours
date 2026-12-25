import AppKit
import SwiftUI

enum NotchModule: String, Codable, Equatable, CaseIterable {
  case timer, media, clock, battery, shortcuts

  var title: String {
    switch self {
    case .timer: studioText("Таймер", "Timer")
    case .media: studioText("Плеер", "Media")
    case .clock: studioText("Часы", "Clock")
    case .battery: studioText("Заряд", "Battery")
    case .shortcuts: studioText("Команды", "Shortcuts")
    }
  }

  var symbol: String {
    switch self {
    case .timer: "timer"
    case .media: "playpause.fill"
    case .clock: "clock"
    case .battery: "battery.75percent"
    case .shortcuts: "square.grid.2x2"
    }
  }
}

enum NotchMotion: String, Codable, Equatable, CaseIterable {
  case spring, smooth, instant

  var title: String {
    switch self {
    case .spring: studioText("Пружина", "Spring")
    case .smooth: studioText("Плавно", "Smooth")
    case .instant: studioText("Мгновенно", "Instant")
    }
  }

  var symbol: String {
    switch self {
    case .spring: "waveform.path"
    case .smooth: "wind"
    case .instant: "bolt.fill"
    }
  }
}

enum NotchTypeface: String, Codable, Equatable, CaseIterable {
  case rounded, regular, mono, serif, digital, custom

  var title: String {
    switch self {
    case .rounded: studioText("Скруглённый", "Rounded")
    case .regular: studioText("Системный", "System")
    case .mono: studioText("Моно", "Mono")
    case .serif: studioText("С засечками", "Serif")
    case .digital: studioText("Цифровой", "Digital")
    case .custom: studioText("Свой шрифт", "Custom")
    }
  }

  var symbol: String {
    switch self {
    case .rounded: "a.circle"
    case .regular: "textformat"
    case .mono: "chevron.left.forwardslash.chevron.right"
    case .serif: "text.book.closed"
    case .digital: "number.square"
    case .custom: "textformat.size"
    }
  }

  func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
    switch self {
    case .rounded: .system(size: size, weight: weight, design: .rounded)
    case .regular, .custom: .system(size: size, weight: weight)
    case .mono: .system(size: size, weight: weight, design: .monospaced)
    case .serif: .system(size: size, weight: weight, design: .serif)
    case .digital: Self.studioFont("Oxanium", size: size, weight: weight).monospacedDigit()
    }
  }

  fileprivate static func studioFont(_ family: String, size: CGFloat, weight: Font.Weight) -> Font {
    let weights: [Font.Weight] = [
      .ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black,
    ]
    let value = ((weights.firstIndex(of: weight) ?? 3) + 1) * 100
    return StudioFonts.font(family, size: size, weight: value)
  }
}

struct NotchDesign: Codable, Equatable {
  var left: NotchModule = .timer
  var right: NotchModule = .media
  var width = 454.0
  var radius = 23.0
  var accentHex: String?
  var typeface: NotchTypeface = .rounded
  var fontName = ""
  var showDate = true
  var showBattery = true
  var time24 = false
  var motion: NotchMotion = .spring
  var speed = 1.0
  var exitDelay = 0.32
  var lowThreshold = 15
  var alertDuration = 3.0
  var lowAlerts = true
  var powerAlerts = true

  private var normalizedHex: String? {
    guard var hex = accentHex?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
    if hex.first == "#" { hex.removeFirst() }
    guard hex.utf8.count == 6, hex.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
    return hex.uppercased()
  }

  var customTint: Color? {
    guard let hex = normalizedHex, let value = UInt32(hex, radix: 16) else { return nil }
    return Color(
      .sRGB, red: Double(value >> 16) / 255, green: Double((value >> 8) & 255) / 255,
      blue: Double(value & 255) / 255)
  }

  func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
    guard typeface == .custom, !fontName.isEmpty else {
      return typeface.font(size: size, weight: weight)
    }
    if StudioFonts.digitNames.contains(fontName) {
      return NotchTypeface.studioFont(fontName, size: size, weight: weight)
    }
    // Keep an unavailable PostScript name when moving a profile between Macs.
    guard NSFont(name: fontName, size: size) != nil else {
      return NotchTypeface.regular.font(size: size, weight: weight)
    }
    return .custom(fontName, fixedSize: size).weight(weight)
  }

  var duration: Double {
    let rate = speed.isFinite ? min(1.8, max(0.6, speed)) : 1
    switch motion {
    case .spring: return 0.27 / rate
    case .smooth: return 0.24 / rate
    case .instant: return 0
    }
  }

  var animation: Animation? {
    switch motion {
    case .spring: .spring(duration: duration, bounce: 0.11)
    case .smooth: .timingCurve(0.25, 0, 0.25, 1, duration: duration)
    case .instant: nil
    }
  }

  func validated() -> Self {
    var result = self
    let defaults = Self()
    func bounded(_ key: WritableKeyPath<Self, Double>, _ range: ClosedRange<Double>) {
      let value = self[keyPath: key]
      result[keyPath: key] =
        value.isFinite
        ? min(range.upperBound, max(range.lowerBound, value)) : defaults[keyPath: key]
    }
    if left == right { result.right = left == .timer ? .media : .timer }
    bounded(\.width, 440...590)
    bounded(\.radius, 10...34)
    bounded(\.speed, 0.6...1.8)
    bounded(\.exitDelay, 0.1...1.5)
    bounded(\.alertDuration, 1...8)
    result.lowThreshold = min(40, max(5, lowThreshold))
    result.accentHex = normalizedHex
    let name = fontName.trimmingCharacters(in: .whitespacesAndNewlines)
    result.fontName =
      name.utf8.count <= 128 && name.rangeOfCharacter(from: .controlCharacters) == nil
      ? name : ""
    return result
  }

  var safe: Self { validated() }

  static let presets: [(name: String, symbol: String, design: NotchDesign)] = [
    (studioText("Классика", "Classic"), "rectangle.roundedtop", NotchDesign()),
    (
      studioText("Фокус", "Focus"), "scope",
      NotchDesign(
        right: .clock, width: 480, radius: 28, accentHex: "C7B5FF", typeface: .regular,
        motion: .smooth, speed: 0.9, exitDelay: 0.5)
    ),
    (
      studioText("Музыка", "Music"), "music.note",
      NotchDesign(
        left: .media, right: .shortcuts, width: 524, radius: 32, accentHex: "FFA6C8",
        showDate: false, speed: 1.1, exitDelay: 0.6)
    ),
    (
      studioText("Пульс", "Pulse"), "waveform.path.ecg",
      NotchDesign(
        left: .clock, right: .battery, width: 472, radius: 14, accentHex: "86F0D1",
        typeface: .digital, showBattery: false, time24: true, motion: .smooth, speed: 1.25)
    ),
    (
      studioText("Быстрый доступ", "Quick Access"), "command",
      NotchDesign(
        left: .shortcuts, right: .timer, width: 500, radius: 18, accentHex: "91CCFF",
        typeface: .mono, time24: true, motion: .instant, exitDelay: 0.2)
    ),
    (
      studioText("Минимализм", "Minimal"), "moon",
      NotchDesign(
        left: .clock, width: 440, radius: 22, accentHex: "FFD29A", typeface: .serif,
        showDate: false, showBattery: false, motion: .smooth, speed: 0.8)
    ),
  ]
}

extension NotchDesign {
  // A malformed field or a module from a newer version should not discard the rest of a profile.
  init(from decoder: Decoder) throws {
    self.init()
    guard let fields = try? decoder.container(keyedBy: CodingKeys.self) else { return }
    func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
      (try? fields.decode(T.self, forKey: key)) ?? fallback
    }
    left = read(.left, left)
    right = read(.right, right)
    width = read(.width, width)
    radius = read(.radius, radius)
    accentHex = try? fields.decode(String.self, forKey: .accentHex)
    typeface = read(.typeface, typeface)
    fontName = read(.fontName, fontName)
    showDate = read(.showDate, showDate)
    showBattery = read(.showBattery, showBattery)
    time24 = read(.time24, time24)
    motion = read(.motion, motion)
    speed = read(.speed, speed)
    exitDelay = read(.exitDelay, exitDelay)
    lowThreshold = read(.lowThreshold, lowThreshold)
    alertDuration = read(.alertDuration, alertDuration)
    lowAlerts = read(.lowAlerts, lowAlerts)
    powerAlerts = read(.powerAlerts, powerAlerts)
    self = validated()
  }
}
