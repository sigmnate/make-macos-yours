import SwiftUI

struct CornerControls: View {
  @Binding var radius: Double?
  var size: CGSize = CardSize.small.dimensions

  private func preset(_ title: String, _ value: Double?) -> some View {
    Toggle(
      isOn: Binding(get: { radius == value }, set: { if $0 { radius = value } })
    ) {
      Text(title).frame(maxWidth: .infinity)
    }.toggleStyle(.button)
  }

  var body: some View {
    let points = Binding<Double>(
      get: { CardCorners.radius(radius, in: size) }, set: { radius = $0.rounded() })
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        Text(studioText("Скругление углов", "Corner Rounding")).font(.headline)
        Spacer()
        Text(
          radius == nil
            ? studioText("Авто", "Auto")
            : studioText(
              "\(Int(points.wrappedValue.rounded())) пт", "\(Int(points.wrappedValue.rounded())) pt"
            )
        )
        .foregroundStyle(.secondary).monospacedDigit()
      }
      Slider(value: points, in: CardCorners.range)
        .controlSize(.small).accessibilityLabel(
          studioText("Радиус углов в пунктах", "Corner radius in points"))
      HStack(spacing: 6) {
        preset(studioText("Прямые", "Square"), 0)
        preset(studioText("8 пт", "8 pt"), 8)
        preset(studioText("Авто", "Auto"), nil)
      }
      Text(
        studioText(
          "У виджетов из галереи macOS скругление задаёт система.",
          "macOS controls corner rounding for widgets added from its gallery.")
      )
      .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct GlassControls: View {
  @Binding var settings: GlassSettings?
  @Environment(\.accessibilityReduceTransparency) private var solid
  private var values: GlassSettings {
    guard let settings, settings.valid else { return GlassSettings() }
    return settings
  }

  private func bind<T>(_ key: WritableKeyPath<GlassSettings, T>) -> Binding<T> {
    Binding(
      get: { values[keyPath: key] },
      set: { next in
        var copy = values
        copy[keyPath: key] = next
        settings = copy
      })
  }

  private func slider(_ label: String, _ key: WritableKeyPath<GlassSettings, Double>) -> some View {
    let value = bind(key)
    return VStack(spacing: 4) {
      HStack {
        Text(label)
        Spacer()
        Text("\(Int((value.wrappedValue * 100).rounded()))%")
          .foregroundStyle(.secondary).monospacedDigit()
      }
      Slider(
        value: Binding(
          get: { value.wrappedValue },
          set: { value.wrappedValue = ($0 * 100).rounded() / 100 }), in: 0...1
      )
      .controlSize(.small).accessibilityLabel(label)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Liquid Glass").font(.headline)
        Spacer()
        Toggle("Liquid Glass", isOn: bind(\.enabled)).labelsHidden().toggleStyle(.switch)
          .controlSize(.small)
      }
      if values.enabled {
        if solid {
          Text(
            studioText(
              "В macOS включено уменьшение прозрачности. Фон останется непрозрачным.",
              "Reduce Transparency is on in macOS. The background will stay opaque.")
          )
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Picker(studioText("Стекло", "Glass"), selection: bind(\.clear)) {
          Text(studioText("Обычное", "Regular")).tag(false)
          Text(studioText("Прозрачное", "Clear")).tag(true)
        }.labelsHidden().pickerStyle(.segmented).disabled(solid)
        slider(studioText("Прозрачность фона", "Background Opacity"), \.transparency).disabled(
          solid)
        HStack {
          Text(studioText("Тонировка", "Tint"))
          Spacer()
          Toggle(studioText("Тонировка", "Tint"), isOn: bind(\.colored)).labelsHidden().toggleStyle(
            .switch
          )
          .controlSize(.small)
        }
        if values.colored {
          TintRow(label: studioText("Оттенок", "Hue"), hex: bind(\.tint))
          slider(studioText("Насыщенность", "Saturation"), \.strength)
        }
        slider(studioText("Кромка", "Edge"), \.edge)
        slider(studioText("Блик", "Highlight"), \.light).disabled(solid)
        slider(studioText("Контраст текста", "Text Contrast"), \.contrast)
        Text(
          studioText(
            "Стекло реагирует на фон в Make macOS Yours и на карточках, добавленных из приложения. У виджетов из галереи macOS эффект статичный.",
            "Glass responds to the background inside Make macOS Yours and on widgets added from the app. Widgets in the macOS gallery use a static effect."
          )
        )
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Button(studioText("Сбросить настройки стекла", "Reset Glass")) {
          var original = GlassSettings()
          original.enabled = true
          settings = original
        }
        .buttonStyle(.link).disabled(values == GlassSettings(enabled: true))
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
