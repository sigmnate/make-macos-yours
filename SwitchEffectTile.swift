import SwiftUI

struct SwitchEffectTile: View {
  let settings: SwitchEntrance
  let selected: Bool
  let compact: Bool
  let hover: (Bool) -> Void
  let choose: () -> Void
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EditorState private var pointed = false

  private var style: SwitchEntranceStyle { settings.style }
  private var tint: Color { settings.colorHex.map { Color(hex: $0) } ?? .accentColor }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: compact ? 12 : 14, style: .continuous)
    Button(action: choose) {
      HStack(spacing: compact ? 8 : 10) {
        miniature.frame(width: compact ? 54 : 70, height: compact ? 38 : 48)
          .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
          .accessibilityHidden(true)
        ViewThatFits(in: .horizontal) {
          VStack(alignment: .leading, spacing: 3) {
            Text(style.localizedLabel).fixedSize(horizontal: true, vertical: false)
            if style != .none {
              Text(
                studioText(
                  "\(Int((settings.duration * 1000).rounded())) мс",
                  "\(Int((settings.duration * 1000).rounded())) ms")
              )
              .monospacedDigit().foregroundStyle(.secondary).font(.system(size: 11))
            }
          }
          Text(style.localizedLabel).lineLimit(2).minimumScaleFactor(0.90)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: compact ? 12 : 13, weight: .medium))
        Spacer(minLength: 0)
        if selected {
          Image(systemName: "checkmark.circle.fill")
            .symbolRenderingMode(.palette).foregroundStyle(.white, Color.accentColor)
            .font(.system(size: compact ? 13 : 16, weight: .medium))
        }
      }
      .padding(.leading, compact ? 7 : 8).padding(.trailing, compact ? 8 : 12)
      .frame(maxWidth: .infinity).frame(height: compact ? 52 : 64)
      .background {
        shape.fill(
          selected
            ? Color.accentColor.opacity(scheme == .dark ? 0.21 : 0.12)
            : Color.primary.opacity(pointed ? 0.092 : 0.045))
      }
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(style.localizedLabel).accessibilityHint(style.detail)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("switch.effect.\(style.symbol)")
    .onHover { inside in
      pointed = inside
      if !reduceMotion { hover(inside) }
    }
  }

  // A miniature still from the same Photos sample illustrates each motion.
  private var miniature: some View {
    GeometryReader { geo in
      let w = geo.size.width
      let h = geo.size.height
      let target = style == .card ? 0.54 : (style == .spring ? 0.80 : 0.71)
      let width = w * target
      let height = width * 0.65
      let glow = style == .glow
      let glass = style == .glass || style == .glassFocus
      let focus = style == .glassFocus || style == .focus
      let photo = sample("ex2", width: width, height: height)
      ZStack {
        LinearGradient(
          colors: [Color(hex: "263957"), Color(hex: "675993"), Color(hex: "DD947C")],
          startPoint: .topLeading, endPoint: .bottomTrailing)
        if focus || style == .none {
          sample("ex1", width: w * 0.52, height: w * 0.34).offset(x: -w * 0.19, y: -h * 0.15)
        }
        if focus { Color.black.opacity(0.61) }
        if style == .card || style == .spring {
          photo.opacity(0.25).scaleEffect(style == .card ? 0.54 : 0.72)
            .offset(x: style == .card ? -w * 0.25 : 0, y: h * 0.16)
          photo.opacity(0.5).scaleEffect(style == .card ? 0.8 : 0.88)
            .offset(x: style == .card ? -w * 0.12 : 0, y: 0)
        }
        photo
          .overlay {
            if glass {
              LinearGradient(
                stops: [
                  .init(color: .clear, location: 0.14),
                  .init(color: .white.opacity(0.34), location: 0.38),
                  .init(color: .white.opacity(0.89), location: 0.48),
                  .init(color: tint.opacity(0.18), location: 0.56),
                  .init(color: .clear, location: 0.82),
                ], startPoint: .topLeading, endPoint: .bottomTrailing
              )
              .clipShape(RoundedRectangle(cornerRadius: 3))
            }
          }
          .mask {
            if style == .particles || style == .fade {
              LinearGradient(
                colors: [.white, .white, .clear],
                startPoint: .leading,
                endPoint: style == .particles ? UnitPoint(x: 0.76, y: 0.5) : .trailing
              )
              .opacity(style == .fade ? 0.80 : 1)
            } else {
              Color.white
            }
          }
          .shadow(color: glow ? tint : .black.opacity(0.34), radius: glow ? 4 : 2, y: glow ? 0 : 1)
          .shadow(color: glow ? tint.opacity(0.95) : .clear, radius: 8)
          .offset(
            x: (style == .card || focus || style == .none) ? w * 0.07 : 0,
            y: style == .spring || style == .card
              ? -h * 0.10 : focus || style == .none ? h * 0.095 : 0)
        if style == .particles {
          Canvas { context, size in
            let colors: [Color] = [
              .white, settings.colorHex == nil ? .cyan : tint, Color(hex: "F8CA89"),
              .white.opacity(0.65),
            ]
            for i in 0..<Int(30 + 68 * settings.density) {
              let x = (Double(i) * 0.75487766).truncatingRemainder(dividingBy: 1)
              let y = (Double(i) * 0.56984029).truncatingRemainder(dividingBy: 1)
              let side = 0.7 + Double(i % 4) * 0.34
              let box = CGRect(
                x: (0.47 + sin(y * 6.28) * 0.06 + (0.2 + 0.26 * settings.scatter) * x * x)
                  * size.width,
                y: (0.49 + (y - 0.5) * (0.55 + x * 0.30)) * size.height, width: side, height: side)
              context.fill(Path(ellipseIn: box), with: .color(colors[i % 4]))
            }
          }
        }
      }
      .frame(width: w, height: h)
    }
  }

  private func sample(_ id: String, width: CGFloat, height: CGFloat) -> some View {
    Image(nsImage: SwitchExamples.images[id] ?? NSImage())
      .resizable().interpolation(.high).frame(width: width, height: height)
      .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
  }
}
