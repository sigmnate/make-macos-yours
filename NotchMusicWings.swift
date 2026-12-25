import AppKit
import SwiftUI

struct NotchMiniCover: View {
  let artwork: NSImage?
  let tint: Color
  let side: CGFloat

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: side * 0.23, style: .continuous)
    ZStack {
      Color(white: 0.09)
      if let artwork, artwork.size.width > 0, artwork.size.height > 0 {
        Image(nsImage: artwork).resizable().interpolation(.high).scaledToFill()
      } else {
        LinearGradient(
          colors: [tint.opacity(0.40), tint.opacity(0.08)],
          startPoint: .topLeading, endPoint: .bottomTrailing)
        Image(systemName: "music.note")
          .font(.system(size: side * 0.53, weight: .semibold))
          .foregroundStyle(.white.opacity(0.93))
      }
    }
    .frame(width: side, height: side)
    .clipShape(shape)
    .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

// Only the user's color choices belong in a profile. The extracted palette
// lives with the currently displayed artwork and is never serialized.
struct MeterColors: Equatable, Codable {
  enum Source: String, Codable, CaseIterable {
    case artwork, accent, custom
    var title: String {
      switch self {
      case .artwork: studioText("Обложка", "Artwork")
      case .accent: studioText("Цвет чёлки", "Notch tint")
      case .custom: studioText("Свой", "Custom")
      }
    }
  }

  var source = Source.artwork
  var gradient = false
  var first = "75DFFF"
  var second = "C999FF"

  func resolved(cover: ArtworkPalette?, accent: String) -> ArtworkPalette {
    let fallback = ArtworkPalette(primary: accent, secondary: accent)
    let result: ArtworkPalette
    switch source {
    case .artwork: result = cover ?? fallback
    case .accent: return fallback
    case .custom: result = ArtworkPalette(primary: first, secondary: second)
    }
    return gradient ? result : ArtworkPalette(primary: result.primary, secondary: result.primary)
  }
}

extension MeterColors {
  init(from decoder: Decoder) throws {
    self.init()
    guard let fields = try? decoder.container(keyedBy: CodingKeys.self) else { return }
    source = (try? fields.decode(Source.self, forKey: .source)) ?? source
    gradient = (try? fields.decode(Bool.self, forKey: .gradient)) ?? gradient
    func hex(_ key: CodingKeys) -> String? {
      guard let text = try? fields.decode(String.self, forKey: key) else { return nil }
      return StudioColorCode.normalized(text)
    }
    first = hex(.first) ?? first
    second = hex(.second) ?? second
  }
}

struct NotchMiniMeter: View {
  @ObservedObject var audio: NotchAudio
  let palette: ArtworkPalette
  let height: CGFloat

  var body: some View {
    MeterPattern(palette: palette, bands: audio.available ? audio.levels : [], height: height)
  }
}

struct MeterPattern: View {
  let palette: ArtworkPalette
  let bands: [CGFloat]
  let height: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    LinearGradient(
      colors: [Color(hex: palette.primary), Color(hex: palette.secondary)],
      startPoint: .leading, endPoint: .trailing
    )
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: palette)
    .frame(width: 23, height: height)
    .mask {
      if bands.count == 5, bands.allSatisfy(\.isFinite) {
        HStack(spacing: 2) {
          ForEach(0..<5, id: \.self) { index in
            let level = min(1, max(0, bands[index]))
            let length = reduceMotion ? height : 3 + max(0, height - 3) * level
            let minimum = reduceMotion ? 0.23 : 0.60
            Capsule()
              .frame(width: 3, height: min(height, length))
              .opacity(minimum + (1 - minimum) * Double(level))
          }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.075), value: bands)
      } else {
        Image(systemName: "waveform")
          .font(.system(size: height * 0.86, weight: .medium))
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
