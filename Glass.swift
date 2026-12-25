import SwiftUI

enum CardCorners {
  static let range = 0.0...40.0

  static func radius(_ custom: Double?, in size: CGSize) -> CGFloat {
    let side = min(size.width, size.height)
    let automatic = min(32, side * 0.18)
    guard let custom, range.contains(custom) else { return automatic }
    return min(custom, side / 2)
  }
}

struct GlassSettings: Codable, Equatable, Sendable {
  var enabled = false
  var clear = false
  var transparency = 0.72
  var colored = false
  var tint = "609DFF"
  var strength = 0.32
  var edge = 0.38
  var light = 0.22
  var contrast = 0.25

  var valid: Bool {
    let values = [transparency, strength, edge, light, contrast]
    return values.allSatisfy { (0...1).contains($0) }
      && tint.utf8.count == 6
      && tint.utf8.allSatisfy {
        (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
      }
  }
}

struct GlassSurface: View {
  let settings: GlassSettings
  let base: String
  let second: String
  let gradient: Bool
  let angle: Double
  var widget: Bool = false
  var cornerRadius: CGFloat?
  @Environment(\.accessibilityReduceTransparency) private var solid
  @Environment(\.colorSchemeContrast) private var systemContrast

  private var tint: Color? {
    if settings.colored && settings.strength > 0 {
      return Color(hex: settings.tint).opacity(settings.strength)
    }
    return nil
  }

  private var foundation: LinearGradient {
    let a = angle * .pi / 180
    let x = cos(a) / 2
    let y = sin(a) / 2
    return LinearGradient(
      colors: [Color(hex: base), Color(hex: gradient ? second : base)],
      startPoint: UnitPoint(x: 0.5 - x, y: 0.5 - y),
      endPoint: UnitPoint(x: 0.5 + x, y: 0.5 + y))
  }

  // Follow the original palette so dark lettering on a light card keeps its contrast.
  private var backing: Color {
    func brightness(_ hex: String) -> Double {
      let n = UInt32(hex, radix: 16) ?? 0
      let r = Double((n >> 16) & 255)
      let g = Double((n >> 8) & 255)
      let b = Double(n & 255)
      return 0.213 * r + 0.715 * g + 0.072 * b
    }
    let luma = gradient ? (brightness(base) + brightness(second)) / 2 : brightness(base)
    return luma > 147 ? .white : .black
  }

  var body: some View {
    if settings.enabled && settings.valid {
      GeometryReader { geo in
        let radius = cornerRadius ?? CardCorners.radius(nil, in: geo.size)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let contrast =
          systemContrast == .increased ? max(0.56, settings.contrast) : settings.contrast
        ZStack {
          substrate(shape)
          if settings.light > 0 && !solid {
            shape.fill(
              LinearGradient(
                stops: [
                  .init(color: .white.opacity(settings.light * 0.48), location: 0),
                  .init(color: .white.opacity(settings.light * 0.08), location: 0.34),
                  .init(color: .clear, location: 0.63),
                  .init(color: .white.opacity(settings.light * 0.11), location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
          }
          if contrast > 0 {
            shape.fill(backing.opacity(contrast * 0.76))
          }
          if settings.edge > 0 {
            shape.strokeBorder(
              LinearGradient(
                colors: [.white, .white.opacity(0.24), .white.opacity(0.14), .white.opacity(0.68)],
                startPoint: .topLeading, endPoint: .bottomTrailing
              ), lineWidth: 0.55 + settings.edge * 1.5
            ).opacity(settings.edge)
          }
        }.frame(width: geo.size.width, height: geo.size.height)
      }
    } else {
      foundation
    }
  }

  @ViewBuilder private func substrate(_ shape: RoundedRectangle) -> some View {
    if solid {
      shape.fill(foundation)
      if let tint { shape.fill(tint) }
    } else if widget {
      // WidgetKit snapshots cannot sample the desktop behind their container.
      // Keep the original background for contrast, then blend in the glass tint.
      shape.fill(foundation)
      shape.fill(backing.opacity(settings.transparency * (settings.clear ? 0.11 : 0.24)))
      if let tint { shape.fill(tint) }
    } else if #available(macOS 26.0, *) {
      let effect: Glass = settings.clear ? .clear : .regular
      // An isolated desktop panel has no in-window backdrop. Attenuate the
      // material itself so it cannot hide the desktop under an opaque sample.
      Color.clear.glassEffect(effect.tint(tint), in: shape)
        .opacity(1 - settings.transparency * (settings.clear ? 0.94 : 0.63))
        .background { shape.fill(foundation).opacity(1 - settings.transparency) }
      if let tint {
        // Retain a little of the chosen hue even on very transparent glass.
        shape.fill(tint).opacity(settings.transparency * (settings.clear ? 0.36 : 0.18))
      }
    } else {
      shape.fill(settings.clear ? Material.ultraThin : .regular)
        .opacity(1 - settings.transparency * (settings.clear ? 0.94 : 0.63))
      shape.fill(foundation).opacity(1 - settings.transparency)
      if let tint { shape.fill(tint) }
    }
  }
}
