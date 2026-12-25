import SwiftUI

struct SwitchPalette: View {
  @Binding var options: SwitchOptions
  @Environment(\.self) private var environment

  var body: some View {
    color(studioText("Обводка", "Border"), \.outlineHex) {
      Slider(value: $options.palette.width, in: 0...6, step: 0.5) {
        Text(studioText("Толщина", "Width")).foregroundStyle(.secondary)
      }
      .accessibilityLabel(studioText("Толщина обводки", "Border Width"))
      Text(
        options.palette.width.formatted(.number.precision(.fractionLength(0...1)))
          + studioText(" пт", " pt")
      )
      .monospacedDigit().foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
    }
    color(studioText("Тонировка", "Tint"), \.tintHex) {
      Slider(
        value: Binding(get: { options.tint }, set: { options.tint = ($0 * 100).rounded() / 100 }),
        in: 0...0.6
      ) {
        Text(studioText("Интенсивность", "Intensity")).foregroundStyle(.secondary)
      }
      .accessibilityLabel(studioText("Сила тонировки", "Tint Intensity"))
      Text(String(Int((options.tint * 100).rounded())) + "%")
        .monospacedDigit().foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
    }
  }

  private func color<Controls: View>(
    _ name: String, _ path: WritableKeyPath<SwitchColors, String?>,
    @ViewBuilder controls: () -> Controls
  ) -> some View {
    let custom = options.palette[keyPath: path] != nil
    let hex = Binding(
      get: { options.palette[keyPath: path] ?? systemHex },
      set: { options.palette[keyPath: path] = $0 })
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 10) {
        TintRow(label: name, hex: hex)
        if custom {
          Button(studioText("Авто", "Auto")) { options.palette[keyPath: path] = nil }
            .buttonStyle(.link)
            .help(studioText("Вернуть системный цвет", "Use System Color"))
            .accessibilityLabel(
              studioText("Системный цвет для «", "System color for “") + name + studioText("»", "”")
            )
        } else {
          Text(studioText("Авто", "Auto")).foregroundStyle(.secondary).help(
            studioText("Системный цвет", "System Color"))
        }
      }
      HStack(spacing: 6) { controls() }
    }
  }

  private var systemHex: String {
    var values = environment
    if let scheme = options.theme.scheme { values.colorScheme = scheme }
    let color = Color.accentColor.resolve(in: values)
    return [color.red, color.green, color.blue].map {
      String(format: "%02X", Int(round(min(1, max(0, $0)) * 255)))
    }.joined()
  }
}
