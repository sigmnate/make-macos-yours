import SwiftUI

extension FaceLayout {
  var title: String {
    switch self {
    case .rings: return studioText("Кольца", "Rings")
    case .bars: return studioText("Полосы", "Bars")
    case .focus: return studioText("Фокус", "Focus")
    case .digits: return studioText("Цифры", "Numbers")
    }
  }
  var symbol: String {
    switch self {
    case .rings: return "circle.grid.2x2"
    case .bars: return "chart.bar.xaxis"
    case .focus: return "circle.dotted.circle"
    case .digits: return "percent"
    }
  }
}

private func colorBinding(_ hex: Binding<String>) -> Binding<Color> {
  Binding(
    get: { Color(hex: hex.wrappedValue) },
    set: { value in
      guard let c = NSColor(value).usingColorSpace(.sRGB) else { return }
      let channels = [c.redComponent, c.greenComponent, c.blueComponent]
      guard channels.allSatisfy(\.isFinite) else { return }
      hex.wrappedValue = channels.map {
        String(format: "%02X", Int(round(min(1, max(0, $0)) * 255)))
      }.joined()
    })
}

struct TintRow: View {
  let label: String
  let hex: Binding<String>
  @EditorState private var editing = false
  @EditorState private var code = ""
  @FocusState private var focused: Bool
  var body: some View {
    HStack {
      Text(label)
      Spacer()
      Button {
        code = "#" + hex.wrappedValue
        editing = true
      } label: {
        Text("#" + hex.wrappedValue).font(.system(size: 11, design: .monospaced))
          .foregroundStyle(.secondary)
          .padding(.horizontal, 5).frame(height: 22)
          .contentShape(Rectangle())
      }.buttonStyle(.plain)
        .accessibilityLabel(
          studioText("Код цвета «", "Color code for “") + label + studioText("»", "”")
        )
        .accessibilityValue(hex.wrappedValue)
        .help(studioText("Скопировать или изменить HEX-код", "Copy or edit the hex color"))
        .popover(isPresented: $editing) { editor }
      ColorPicker(label, selection: colorBinding(hex), supportsOpacity: false)
        .labelsHidden().frame(width: 39)
    }.frame(minHeight: 24)
  }
  private func commit() {
    guard let value = StudioColorCode.normalized(code) else {
      DispatchQueue.main.async { focused = true }
      return
    }
    editing = false
    if hex.wrappedValue != value { hex.wrappedValue = value }
  }
  private var editor: some View {
    let value = StudioColorCode.normalized(code)
    return VStack(alignment: .leading, spacing: 12) {
      Text(label).font(.headline)
      HStack(spacing: 9) {
        RoundedRectangle(cornerRadius: 7).fill(Color(hex: value ?? hex.wrappedValue))
          .frame(width: 28, height: 28)
          .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.14)) }
        TextField("HEX", text: $code)
          .textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
          .focused($focused).onSubmit { commit() }
          .onExitCommand { editing = false }
          .accessibilityLabel(studioText("Код HEX", "Hex Code"))
      }
      if value == nil {
        Text(
          studioText(
            "Введите 3 или 6 знаков, например #04F или #0044FF.",
            "Enter 3 or 6 digits, such as #04F or #0044FF.")
        )
        .font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        Button(studioText("Скопировать", "Copy")) {
          guard let value else { return }
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString("#" + value, forType: .string)
          editing = false
        }.buttonStyle(.link).disabled(value == nil)
        Spacer()
        Button(studioText("Готово", "Done")) { commit() }.buttonStyle(.borderedProminent)
          .disabled(value == nil)
      }
    }.padding(16).frame(width: 236).onAppear { focused = true }
  }

}

struct Inspector: View {
  @ObservedObject var model: Studio
  var s: Style { model.style }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 3) {
        ForEach(Panel.allCases) { p in
          Button {
            model.panel = p
          } label: {
            VStack(spacing: 5) {
              Image(systemName: p.icon).font(.system(size: 17, weight: .medium)).frame(height: 20)
              Text(p.localizedLabel).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                .minimumScaleFactor(0.85)
            }.frame(maxWidth: .infinity).padding(.vertical, 9)
              .foregroundStyle(model.panel == p ? Color.accentColor : Color.secondary)
              .background(
                model.panel == p ? Color.accentColor.opacity(0.13) : .clear,
                in: RoundedRectangle(cornerRadius: 10)
              )
              .contentShape(Rectangle())
          }.buttonStyle(.plain).help(p.localizedLabel)
        }
      }.padding(10)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 19) {
          switch model.panel {
          case .layout: layout
          case .colors: colors
          case .fonts: typography
          case .devices: devices
          case .alerts: alerts
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
      }.id(model.panel)
    }
  }

  func label(_ text: String) -> some View { Text(text).font(.system(size: 14, weight: .semibold)) }
  func hint(_ text: String) -> some View {
    Text(text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(
      horizontal: false, vertical: true
    ).lineSpacing(2)
  }
  func toggle(_ title: String, _ key: WritableKeyPath<Style, Bool>) -> some View {
    HStack {
      Text(title)
      Spacer()
      Toggle(title, isOn: model.bind(key)).labelsHidden().toggleStyle(.switch).controlSize(.small)
    }.font(.system(size: 13)).frame(minHeight: 22)
  }
  func slider(
    _ title: String, _ key: WritableKeyPath<Style, Double>, _ range: ClosedRange<Double>,
    by step: Double = 1, unit: String = ""
  ) -> some View {
    let value = s[keyPath: key]
    let number = Int((unit == "%" ? value * 100 : value).rounded())
    return VStack(spacing: 4) {
      HStack {
        Text(title)
        Spacer()
        Text("\(number)\(unit)").monospacedDigit().foregroundStyle(.secondary)
      }
      Slider(
        value: Binding(
          get: { model.style[keyPath: key] },
          set: { v in
            model.edit(String(describing: key)) { t in
              t[keyPath: key] = (v / step).rounded() * step
              if key == \.textScale { model.textVisible(&t) }
            }
          }), in: range
      )
      .controlSize(.small).accessibilityLabel(title)
    }
  }

  @ViewBuilder var layout: some View {
    VStack(alignment: .leading, spacing: 12) {
      label(studioText("Вид индикаторов", "Indicator Style"))
      HStack(spacing: 6) {
        ForEach(FaceLayout.allCases, id: \.self) { mode in
          Button {
            model.edit {
              $0.layout = mode
              if mode == .focus { $0.showPercent = true }
            }
          } label: {
            VStack(spacing: 8) {
              Image(systemName: mode.symbol).font(.system(size: 21, weight: .medium)).frame(
                height: 24)
              Text(mode.title).font(.system(size: 11, weight: .medium))
            }.frame(maxWidth: .infinity).padding(.vertical, 11)
              .background(
                s.layout == mode ? Color.accentColor : Color.primary.opacity(0.055),
                in: RoundedRectangle(cornerRadius: 11)
              )
              .foregroundStyle(s.layout == mode ? Color.white : Color.primary)
              .contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
      }
      if s.layout == .focus {
        hint(
          studioText(
            "В фокусе первое устройство из списка.", "Focus shows the first device in the list."))
      }
    }
    VStack(alignment: .leading, spacing: 12) {
      label(studioText("Содержимое", "Content"))
      toggle(studioText("Значки устройств", "Device Icons"), \.showIcons)
      if s.layout == .rings || s.layout == .focus {
        toggle(studioText("Заряд в процентах", "Battery Percentage"), \.showPercent)
      }
      toggle(studioText("Названия", "Names"), \.showNames)
      if s.layout != .focus { toggle(studioText("Пустые места", "Empty Slots"), \.showEmpty) }
    }
    Divider()
    VStack(alignment: .leading, spacing: 11) {
      CornerControls(
        radius: model.bind(\.cornerRadius, continuous: true), size: model.size.dimensions)
      Divider()
      label(studioText("Геометрия", "Layout"))
      slider(
        studioText("Масштаб содержимого", "Content Scale"), \.contentScale, 0.75...1, by: 0.01,
        unit: "%")
      if s.layout != .focus {
        slider(studioText("Интервал", "Spacing"), \.gap, 4...18, unit: studioText(" пт", " pt"))
      }
      if s.showIcons {
        slider(
          studioText("Размер значков", "Icon Size"), \.iconScale, 0.75...1.25, by: 0.01, unit: "%")
      }
      if s.layout != .digits {
        slider(
          studioText("Толщина линии", "Line Width"), \.stroke, 2...10,
          unit: studioText(" пт", " pt"))
        toggle(studioText("Круглые окончания", "Rounded Ends"), \.rounded)
        toggle(studioText("Пунктир", "Dashed"), \.striped)
      }
    }
  }

  func tint(_ title: String, _ key: WritableKeyPath<Style, String>) -> some View {
    TintRow(label: title, hex: model.bind(key, continuous: true))
  }

  func colorSwitch(_ title: String, _ value: Bool, _ update: @escaping (inout Style, Bool) -> Void)
    -> some View
  {
    HStack {
      Text(title)
      Spacer()
      Toggle(
        title,
        isOn: Binding(
          get: { value },
          set: { next in
            model.edit { update(&$0, next) }
          })
      ).labelsHidden().toggleStyle(.switch).controlSize(.small)
    }.font(.system(size: 13)).frame(minHeight: 22)
  }

  var desktopColorHint: some View {
    VStack(alignment: .leading, spacing: 5) {
      hint(
        studioText(
          "Если на рабочем столе всё серое, выберите «Никогда» в меню «Затемнять виджеты на Рабочем столе». Это правило macOS для всех виджетов.",
          "If all widgets look gray, choose Never under Dim Widgets on Desktop. macOS applies this preference to all widgets."
        )
      )
      Button(studioText("Открыть «Рабочий стол и Dock»", "Open Desktop & Dock")) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
          NSWorkspace.shared.open(url)
        }
      }.buttonStyle(.link)
    }
  }

  @ViewBuilder var colors: some View {
    GlassControls(settings: model.bind(\.glass, continuous: true))
    Divider()
    VStack(alignment: .leading, spacing: 12) {
      label(studioText("Фон", "Background"))
      Picker(studioText("Фон", "Background"), selection: model.bind(\.gradient)) {
        Text(studioText("Однотонный", "Solid")).tag(false)
        Text(studioText("Градиент", "Gradient")).tag(true)
      }.labelsHidden().pickerStyle(.segmented)
      tint(
        s.gradient ? studioText("Начало", "Start") : studioText("Цвет фона", "Background Color"),
        \.background)
      if s.gradient {
        tint(studioText("Конец", "End"), \.background2)
        slider(studioText("Угол", "Angle"), \.angle, 0...360, unit: "°")
        Button(studioText("Поменять цвета местами", "Swap Colors")) {
          model.edit { v in
            let first = v.background
            v.background = v.background2
            v.background2 = first
          }
        }
      }
    }
    Divider()
    VStack(alignment: .leading, spacing: 12) {
      label(studioText("Общий цвет индикаторов", "Shared Indicator Color"))
      if !s.uniformColor {
        hint(
          studioText(
            "Выбор общего цвета отключит особые цвета. Ваши оттенки сохранятся.",
            "A shared color disables custom colors. Your choices are saved."))
      }
      HStack {
        ForEach(
          [
            "F2F2F7", "67D7F2", "549DFF", "B7A6FF", "F78EBE", "FF6961", "FFAE46", "FFE060",
            "77DB94",
          ], id: \.self
        ) { hex in
          Button {
            model.edit { $0.useCommonColor(hex) }
          } label: {
            Circle().fill(Color(hex: hex)).frame(width: 22, height: 22)
              .overlay {
                if s.uniformColor && s.ring == hex {
                  Image(systemName: "checkmark").foregroundStyle(.black).font(
                    .system(size: 11, weight: .bold))
                }
              }
          }.buttonStyle(.plain).help(studioText("Индикатор #", "Indicator #") + hex)
          if hex != "77DB94" { Spacer(minLength: 1) }
        }
      }
      TintRow(
        label: studioText("Все индикаторы", "All Indicators"),
        hex: Binding(
          get: { model.style.ring },
          set: { value in model.edit("ring") { $0.useCommonColor(value) } }))
      if !s.perDevice.isEmpty {
        colorSwitch(studioText("Цвета устройств", "Device Colors"), s.usesDeviceColors) {
          $0.enableDeviceColors($1)
        }
      }
      Button(studioText("Цвета при зарядке и разрядке", "Charging and Low Battery Colors")) {
        model.panel = .alerts
      }.buttonStyle(.link)
      tint(studioText("Шкала", "Gauge"), \.track)
      tint(studioText("Значки", "Icons"), \.iconColor)
      tint(studioText("Текст", "Text"), \.ink)
    }
    desktopColorHint
  }

  var fontList: some View {
    VStack(spacing: 10) {
      TextField(studioText("Поиск шрифта", "Search fonts"), text: $model.query).textFieldStyle(
        .roundedBorder
      ).padding(
        [.horizontal, .top], 10)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 3) {
          let choices = StudioFonts.names.filter {
            model.query.isEmpty || $0.localizedCaseInsensitiveContains(model.query)
          }
          if choices.isEmpty {
            Text(studioText("Нет совпадений", "No matches")).foregroundStyle(.secondary).padding()
          }
          ForEach(choices, id: \.self) { name in
            Button {
              model.edit { v in
                v.fontName = name
                let r = StudioFonts.weightRange(name)
                v.fontWeight = max(r.lowerBound, min(r.upperBound, v.fontWeight))
                model.textVisible(&v)
              }
              model.fontPicker = false
            } label: {
              HStack {
                Text(name).font(StudioFonts.font(name, size: 16, weight: 500))
                Spacer()
                Text("86%").font(StudioFonts.font(name, size: 17, weight: 600))
              }.padding(9).contentShape(Rectangle())
                .background(
                  s.fontName == name ? Color.accentColor.opacity(0.18) : .clear,
                  in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain)
          }
        }.padding(.horizontal, 9).padding(.bottom, 9)
      }
    }.frame(width: 310, height: 370)
  }

  @ViewBuilder var typography: some View {
    let limits = StudioFonts.weightRange(s.fontName)
    VStack(alignment: .leading, spacing: 12) {
      DigitFontControl(
        textFont: s.fontName, textWeight: s.fontWeight, fontName: s.digitFont,
        weight: s.digitWeight, sample: .battery
      ) { family, weight in
        model.edit(family == s.digitFont ? "digitWeight" : "") { style in
          style.digitFont = family
          style.digitWeight = weight
          if family != nil && (style.layout == .rings || style.layout == .focus) {
            style.showPercent = true
          }
        }
      }
      label(studioText("Шрифт текста", "Text Font"))
      Button {
        model.query = ""
        model.fontPicker.toggle()
      } label: {
        HStack {
          Text(s.fontName).font(StudioFonts.font(s.fontName, size: 17, weight: 500))
          Spacer()
          Image(systemName: "chevron.up.chevron.down").font(.caption)
        }.padding(.horizontal, 12).frame(height: 40)
          .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
      }.buttonStyle(.plain).popover(isPresented: $model.fontPicker) { fontList }
      StudioFonts.text(
        studioText("Батарея  86%", "Battery  86%"), base: s.fontName, digits: s.digitFont,
        size: 30 * s.textScale,
        weight: s.fontWeight, digitWeight: s.digitWeight
      )
      .lineLimit(1).minimumScaleFactor(0.55).frame(maxWidth: .infinity, minHeight: 76)
      .foregroundStyle(Color(hex: s.ink)).background(BatteryBackground(style: s, cornerRadius: 13))
      .clipShape(
        RoundedRectangle(cornerRadius: 13))
      hint(
        studioText(
          "Для цифр доступно \(StudioFonts.digitNames.count) шрифтов. Названия устройств сохранят шрифт текста.",
          "Choose from \(StudioFonts.digitNames.count) number fonts. Device names keep the text font."
        )
      )
    }
    VStack(spacing: 14) {
      HStack {
        Text(studioText("Насыщенность текста", "Text Weight"))
        Spacer()
        Text("\(s.fontWeight)").monospacedDigit().foregroundStyle(.secondary)
      }
      Slider(
        value: Binding(
          get: { Double(s.fontWeight) },
          set: { value in
            model.edit("weight") {
              $0.fontWeight = Int(value)
              model.textVisible(&$0)
            }
          }), in: Double(limits.lowerBound)...Double(limits.upperBound), step: 100
      ).controlSize(.small)
      slider(
        studioText("Размер текста", "Text Size"), \.textScale, 0.75...1.25, by: 0.01, unit: "%")
      tint(studioText("Текст", "Text"), \.ink)
    }
    Divider()
    VStack(alignment: .leading, spacing: 12) {
      if s.layout == .rings || s.layout == .focus {
        toggle(studioText("Заряд в процентах", "Battery Percentage"), \.showPercent)
      }
      toggle(studioText("Названия устройств", "Device Names"), \.showNames)
      if !s.showNames && !s.showPercent && (s.layout == .rings || s.layout == .focus) {
        hint(
          studioText(
            "Выберите шрифт, чтобы включить проценты на виджете.",
            "Choose a font to show battery percentages."))
      }
    }
  }

  func orderButton(_ i: Int, _ by: Int) -> some View {
    Button {
      var ids = model.devices.map(\.icon)
      guard ids.indices.contains(i + by) else { return }
      ids.swapAt(i, i + by)
      model.edit { $0.order = ids }
    } label: {
      Image(systemName: by < 0 ? "chevron.up" : "chevron.down").frame(width: 16, height: 20)
    }
    .buttonStyle(.borderless).disabled(!model.devices.indices.contains(i + by)).help(
      by < 0 ? studioText("Выше", "Move Up") : studioText("Ниже", "Move Down"))
  }
  func device(_ device: PowerItem, index: Int) -> some View {
    let id = device.icon
    let visible = Binding<Bool>(
      get: { !model.style.hidden.contains(id) },
      set: { show in
        model.edit { v in
          v.hidden.removeAll { $0 == id }
          if !show { v.hidden.append(id) }
        }
      })
    let name = Binding<String>(
      get: { model.style.names[id] ?? "" },
      set: { text in
        model.edit("label" + id) { v in
          v.names[id] = text.isEmpty ? nil : String(text.prefix(28))
          if !text.isEmpty { v.showNames = true }
        }
      })
    let hue = Binding<String>(
      get: { model.style.indicatorHex(device) },
      set: { value in model.edit("hue" + id) { $0.useDeviceColor(value, for: id) } })
    return VStack(spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: id).frame(width: 23)
        Text(device.title).fontWeight(.medium).lineLimit(1)
        Spacer(minLength: 1)
        orderButton(index, -1)
        orderButton(index, 1)
        Toggle(studioText("Показывать ", "Show ") + device.title, isOn: visible).labelsHidden()
          .toggleStyle(
            .switch
          )
          .controlSize(.mini)
      }
      if visible.wrappedValue {
        HStack {
          TextField(device.title, text: name).textFieldStyle(.roundedBorder)
          if s.perDevice[id] != nil {
            Button {
              model.edit { $0.useDeviceColor(nil, for: id) }
            } label: {
              Image(systemName: "arrow.uturn.backward")
            }.buttonStyle(.borderless).help(
              studioText("Убрать свой цвет устройства", "Remove custom device color"))
          }
          ColorPicker(
            studioText("Цвет", "Color"), selection: colorBinding(hue), supportsOpacity: false
          )
          .labelsHidden()
        }
      }
    }
  }
  @ViewBuilder var devices: some View {
    VStack(alignment: .leading, spacing: 9) {
      label(studioText("Порядок устройств", "Device Order"))
      hint(
        studioText(
          "Виджет показывает первые четыре доступных устройства. В режиме «Фокус» видно только первое.",
          "The widget shows the first four available devices. Focus shows only the first.")
      )
      hint(
        studioText(
          "Свой цвет устройства заменяет цвет зарядки. Если изменить оба цвета, действует последний выбранный.",
          "A device color overrides the charging color. If you change both, the most recent choice wins."
        )
      )
      toggle(studioText("Показывать отключённые", "Show Disconnected"), \.showOffline)
      toggle(studioText("Показывать названия", "Show Names"), \.showNames)
    }
    ForEach(Array(model.devices.enumerated()), id: \.element.icon) { index, item in
      Divider()
      device(item, index: index)
    }
    Button(studioText("Восстановить порядок и подписи", "Restore Order and Labels")) {
      model.edit {
        $0.order = []
        $0.names = [:]
        $0.hidden = []
      }
    }
  }
  @ViewBuilder var alerts: some View {
    VStack(alignment: .leading, spacing: 13) {
      label(studioText("Низкий заряд", "Low Battery"))
      colorSwitch(studioText("Выделять цветом", "Highlight"), s.lowEnabled) {
        $0.enableLowColor($1)
      }
      if s.lowEnabled {
        HStack {
          Text(studioText("Порог", "Threshold"))
          Spacer()
          Text("\(s.lowThreshold)%").monospacedDigit()
        }
        Slider(
          value: Binding(
            get: { Double(s.lowThreshold) },
            set: { v in
              model.edit("threshold") {
                $0.lowThreshold = Int(v)
                $0.enableLowColor(true)
              }
            }), in: 1...100
        ).controlSize(.small)
      }
      TintRow(
        label: studioText("Цвет при низком заряде", "Low Battery Color"),
        hex: Binding(
          get: { model.style.lowColor },
          set: { value in
            model.edit("lowColor") {
              $0.lowColor = value
              $0.enableLowColor(true)
            }
          }))
    }
    Divider()
    VStack(alignment: .leading, spacing: 13) {
      label(studioText("Зарядка", "Charging"))
      toggle(studioText("Значок молнии", "Lightning Icon"), \.showCharging)
      colorSwitch(studioText("Особый цвет", "Custom Color"), s.chargingColor) {
        $0.enableChargeColor($1)
      }
      TintRow(
        label: studioText("Цвет зарядки", "Charging Color"),
        hex: Binding(
          get: { model.style.chargeColor },
          set: { value in
            model.edit("chargeColor") {
              $0.chargeColor = value
              $0.enableChargeColor(true)
            }
          }))
      hint(
        studioText(
          "Выбор цвета включает его автоматически. Если совпало несколько правил, действует последнее изменённое.",
          "Choosing a color enables it automatically. If several rules apply, the last one edited takes priority."
        )
      )
      hint(
        studioText(
          "У AirPods молния показывает зарядку каждого наушника и футляра отдельно. У MacBook она означает питание от сети. Часы отмечают сохранённые показания.",
          "The lightning icon shows charging for each AirPod and the case. On a MacBook it means external power. A clock marks saved readings."
        )
      )
    }
    desktopColorHint
  }
}
