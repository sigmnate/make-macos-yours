import SwiftUI

struct NotchInspector: View {
  @ObservedObject var model: NotchController
  @ObservedObject var history: NotchHistory
  @Binding var pane: NotchPane
  @Binding var mode: NotchMode
  let replay: () -> Void
  let reset: () -> Void
  @EditorState private var fonts = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var prefs: Binding<NotchPreferences> { history.binding }
  private var design: Binding<NotchDesign> { prefs.design }
  private var d: NotchDesign { model.preferences.design }
  private var live: Bool {
    model.preferences.enabled && (model.available || model.preferences.virtual)
  }
  var body: some View {
    VStack(spacing: 0) {
      Picker(studioText("Настройки чёлки", "Notch settings"), selection: $pane) {
        ForEach(NotchPane.allCases, id: \.self) { part in Text(part.name).tag(part) }
      }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 16).padding(.top, 18).padding(
        .bottom, 5)
      Form {
        switch pane {
        case .layout: layout
        case .appearance: style
        case .interaction: interaction
        case .timer: timer
        case .alerts: alerts
        }
      }.formStyle(.grouped).id(pane)
      Divider()
      HStack {
        Label(studioText("Автосохранение", "Auto-save"), systemImage: "checkmark.circle")
          .font(.callout).foregroundStyle(.secondary)
        Spacer()
        Button(studioText("Сбросить всё…", "Reset All…"), action: reset).buttonStyle(.borderless)
      }.padding(.horizontal, 20).frame(height: 44)
    }.background(Color(nsColor: .controlBackgroundColor).opacity(0.26))
  }

  @ViewBuilder private var layout: some View {
    if model.available {
      Section {
        Toggle(studioText("Только при наведении", "Only on hover"), isOn: prefs.hoverOnly)
          .accessibilityIdentifier("notch.hoverOnly")
          .onChange(of: model.preferences.hoverOnly) { _, _ in mode = .closed }
        if model.hoverOnly {
          Text(
            studioText(
              "В покое виден только вырез камеры. Оповещения не раскрывают панель.",
              "Only the camera cutout stays visible when idle. Alerts won’t open the panel."
            )
          )
          .font(.callout).foregroundStyle(.secondary)
        }
      }
    }
    Section(studioText("Музыка", "Music")) {
      Toggle(studioText("Показывать текущий трек", "Show Now Playing"), isOn: prefs.showPlayer)
        .accessibilityIdentifier("notch.nowPlaying")
      if model.preferences.showPlayer {
        Toggle(
          studioText("Музыка без наведения", "Music without hovering"), isOn: prefs.compactMusic
        )
        .accessibilityIdentifier("notch.compactMusic")
        .onChange(of: model.preferences.compactMusic) { _, _ in mode = .closed }
        if model.preferences.compactMusic {
          MeterInspector(player: model.playback, preferences: model.preferences, history: history)
            .onChange(of: model.preferences.meterColors) { _, _ in
              if model.musicPresent { mode = .closed }
            }
          Text(
            studioText(
              "Во время воспроизведения слева видна обложка, справа — эквалайзер. Звук плеера обрабатывается на Mac без сохранения.",
              "While playing, the cover appears on the left and audio levels on the right. Player audio is processed locally and never saved."
            )
          ).font(.callout).foregroundStyle(.secondary)
          if !CGPreflightScreenCaptureAccess() {
            Button(
              studioText(
                "Разрешить системный звук для эквалайзера…", "Allow System Audio for Levels…")
            ) {
              WindowSwitcher.shared.openAccess(screen: true)
            }
          }
        } else {
          Text(
            studioText(
              "Плеер появится при раскрытии чёлки.", "Now Playing appears when the notch opens.")
          )
          .font(.callout).foregroundStyle(.secondary)
        }
      }
    }
    Section(studioText("В раскрытой чёлке", "Expanded notch")) {
      module(left: true)
      module(left: false)
      Button {
        history.designChange { v in
          let first = v.left
          v.left = v.right
          v.right = first
        }
        mode = .open
      } label: {
        Label(studioText("Поменять местами", "Swap sides"), systemImage: "arrow.left.arrow.right")
      }.buttonStyle(.borderless).accessibilityIdentifier("notch.swap")
      if (d.left == .media || d.right == .media) && !AXIsProcessTrusted() {
        Button(studioText("Разрешить управление плеером…", "Allow playback controls…")) {
          WindowSwitcher.shared.openAccess(screen: false)
        }
      }
    }
    if d.left == .shortcuts || d.right == .shortcuts {
      Section(studioText("Быстрый запуск", "Quick launch")) {
        NotchAppPicker(model: model)
      }
    }
    Section(studioText("Индикаторы", "Indicators")) {
      if model.available && !model.hoverOnly {
        Toggle(studioText("По бокам камеры", "Beside the camera"), isOn: prefs.indicators)
          .onChange(of: model.preferences.indicators) { _, _ in mode = .closed }
      }
      Toggle(studioText("Дата", "Date"), isOn: design.showDate)
      Toggle(studioText("Уровень заряда", "Battery level"), isOn: design.showBattery)
      Picker(studioText("Формат времени", "Time format"), selection: design.time24) {
        Text(studioText("Системный", "System")).tag(false)
        Text(studioText("24 часа", "24 hours")).tag(true)
      }
    }
    Section(studioText("Экран", "Display")) {
      if model.available {
        Label(studioText("Камера MacBook", "MacBook camera"), systemImage: "macbook.gen2")
      }
      Toggle(
        studioText("Виртуальная чёлка без выреза", "Virtual notch without a cutout"),
        isOn: prefs.virtual)
      Text(
        studioText(
          "Если нет экрана с вырезом, панель появится на основном мониторе.",
          "When a display with a cutout is unavailable, the notch appears on your main screen.")
      )
      .font(.callout).foregroundStyle(.secondary)
    }
  }
  private func module(left: Bool) -> some View {
    Picker(
      left ? studioText("Слева", "Left") : studioText("Справа", "Right"),
      selection: Binding(
        get: { left ? d.left : d.right },
        set: {
          history.choose($0, left: left)
          mode = .open
        })
    ) {
      ForEach(NotchModule.allCases, id: \.self) { kind in
        Label(kind.title, systemImage: kind.symbol).tag(kind)
      }
    }.accessibilityIdentifier(left ? "notch.left" : "notch.right")
  }

  private var accent: Binding<String> {
    Binding(
      get: { model.preferences.accentHex },
      set: { value in history.designChange({ $0.accentHex = value }, group: "color") })
  }
  private func value(_ path: WritableKeyPath<NotchDesign, Double>, _ group: String) -> Binding<
    Double
  > {
    Binding(
      get: { d[keyPath: path] },
      set: { next in history.designChange({ $0[keyPath: path] = next }, group: group) })
  }
  private func slider(
    _ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double,
    _ display: String, preview: Bool = false
  ) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(label)
        Spacer()
        Text(display).monospacedDigit().foregroundStyle(.secondary)
      }
      Slider(
        value: Binding(
          get: { value.wrappedValue },
          set: { n in
            let snapped = range.lowerBound + ((n - range.lowerBound) / step).rounded() * step
            let clipped = min(range.upperBound, max(range.lowerBound, snapped))
            if value.wrappedValue != clipped { value.wrappedValue = clipped }
          }), in: range,
        onEditingChanged: { editing in
          if !editing && preview { replay() }
        }
      ).labelsHidden().accessibilityLabel(label).accessibilityValue(display)
    }.padding(.vertical, 3)
  }

  @ViewBuilder private var style: some View {
    Section(studioText("Форма", "Shape")) {
      slider(
        studioText("Ширина", "Width"), value(\.width, "width"), 440...590, 2,
        "\(Int(d.width)) " + studioText("пт", "pt"))
      slider(
        studioText("Скругление", "Radius"), value(\.radius, "radius"), 10...34, 1,
        "\(Int(d.radius)) " + studioText("пт", "pt"))
    }
    Section(studioText("Цвет", "Color")) {
      HStack(spacing: 10) {
        ForEach(["78CAFF", "96E8BF", "FFB55E", "FF8BAF", "D1B5FF", "FFF3DF", "F2FF74"], id: \.self)
        { hex in
          Button {
            accent.wrappedValue = hex
          } label: {
            Circle().fill(Color(hex: hex)).frame(width: 25, height: 25)
              .overlay(Circle().strokeBorder(.black.opacity(0.13), lineWidth: 0.8))
              .overlay {
                if accent.wrappedValue == hex {
                  Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.black)
                }
              }
          }.buttonStyle(.plain).help("#" + hex).accessibilityLabel("#" + hex)
        }
      }.padding(.vertical, 3)
      TintRow(label: studioText("Свой цвет", "Custom color"), hex: accent)
    }
    Section(studioText("Цифры", "Numbers")) {
      Picker(
        studioText("Шрифт", "Typeface"),
        selection: Binding(
          get: { d.typeface },
          set: { face in
            if face == .custom {
              fonts = true
            } else {
              history.designChange {
                $0.typeface = face
                $0.fontName = ""
              }
            }
          })
      ) {
        ForEach(NotchTypeface.allCases, id: \.self) { face in
          Text(face == .custom && d.typeface == .custom ? d.fontName : face.title).tag(face)
        }
      }
      Button {
        fonts = true
      } label: {
        HStack {
          Text(studioText("Все шрифты…", "All fonts…"))
          Spacer()
          Text("12:48").font(d.font(size: 22, weight: .semibold)).lineLimit(1).foregroundStyle(
            .primary)
        }.contentShape(Rectangle())
      }.buttonStyle(.borderless)
        .popover(isPresented: $fonts) {
          DigitFontBrowser(
            selected: d.typeface == .custom ? d.fontName : nil, weight: 600, sample: .time
          ) { name in
            history.designChange {
              $0.typeface = .custom
              $0.fontName = name
            }
          } done: {
            fonts = false
          }
        }
    }
  }
  private func ms(_ seconds: Double) -> String {
    "\(Int(round(seconds*1000))) " + studioText("мс", "ms")
  }
  @ViewBuilder private var interaction: some View {
    Section(studioText("Движение", "Motion")) {
      Picker(studioText("Анимация", "Animation"), selection: design.motion) {
        ForEach(NotchMotion.allCases, id: \.self) { motion in
          Label(motion.title, systemImage: motion.symbol).tag(motion)
        }
      }.onChange(of: d.motion) { _, _ in replay() }
      if reduceMotion {
        Text(
          studioText("В macOS включено уменьшение движения.", "Reduce Motion is enabled in macOS.")
        ).font(.callout).foregroundStyle(.secondary)
      } else if d.motion != .instant {
        slider(
          studioText("Скорость", "Speed"), value(\.speed, "speed"), 0.6...1.8, 0.1,
          String(format: "%.1f×", d.speed), preview: true)
      }
    }
    Section(studioText("Указатель", "Pointer")) {
      if !model.hoverOnly {
        Toggle(studioText("Открывать при наведении", "Open on hover"), isOn: prefs.hover)
      }
      if model.hoverOnly || model.preferences.hover {
        slider(
          studioText("До открытия", "Open delay"),
          Binding(
            get: { model.preferences.delay },
            set: { n in
              var p = model.preferences
              p.delay = n
              history.edit(p, group: "hover")
            }), 0.1...0.8, 0.05, ms(model.preferences.delay))
      }
      slider(
        studioText("До сворачивания", "Close delay"), value(\.exitDelay, "exit"), 0.1...1.5, 0.05,
        ms(d.exitDelay))
      if !model.hoverOnly {
        Toggle(studioText("Закреплять по клику", "Pin when clicked"), isOn: prefs.pinOnClick)
        Text(
          studioText(
            "Закреплённая панель остаётся открытой, пока не нажмёшь на булавку.",
            "A pinned panel stays open until you click the pin.")
        ).font(.callout).foregroundStyle(.secondary)
      }
    }
  }
  @ViewBuilder private var timer: some View {
    Section(studioText("Обратный отсчёт", "Countdown")) {
      VStack(spacing: 14) {
        if model.timer.end != nil {
          TimelineView(.periodic(from: Date(), by: 1)) { context in
            timerTitle(context.date)
          }
        } else {
          timerTitle(Date())
        }
        HStack(spacing: 12) {
          Button {
            model.toggleTimer()
          } label: {
            Label(
              model.timer.end == nil
                ? (model.timer.active
                  ? studioText("Продолжить", "Resume") : studioText("Старт", "Start"))
                : studioText("Пауза", "Pause"),
              systemImage: model.timer.end == nil ? "play.fill" : "pause.fill")
          }.buttonStyle(.borderedProminent).disabled(!live && !model.timer.active)
          Button(studioText("Сбросить", "Reset")) { model.reset() }.disabled(!model.timer.active)
        }.controlSize(.large)
      }.frame(maxWidth: .infinity).padding(.vertical, 12)
      if !live {
        Text(
          studioText(
            "Включи чёлку, чтобы запустить таймер.", "Turn on the notch to start the timer.")
        ).font(.callout).foregroundStyle(.secondary)
      }
    }
    Section(studioText("Длительность", "Duration")) {
      HStack(spacing: 6) {
        ForEach([5, 10, 15, 25, 45, 60], id: \.self) { n in
          Button {
            prefs.minutes.wrappedValue = n
          } label: {
            Text(String(n)).frame(maxWidth: .infinity, minHeight: 26).monospacedDigit()
              .background(
                model.preferences.minutes == n ? Color.accentColor : Color.primary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 7)
              )
              .foregroundStyle(model.preferences.minutes == n ? Color.white : Color.primary)
          }.buttonStyle(.plain)
        }
      }
      Stepper(
        "\(model.preferences.minutes) " + studioText("мин", "min"), value: prefs.minutes, in: 1...99
      )
    }.disabled(model.timer.active)
    Section {
      Toggle(studioText("Звук по окончании", "Play a sound when done"), isOn: prefs.sound)
      if d.left != .timer && d.right != .timer {
        Button(studioText("Добавить таймер слева", "Add timer on the left")) {
          history.choose(.timer, left: true)
        }
      }
    }
  }
  private func timerTitle(_ date: Date) -> some View {
    Text(model.timer.text(at: date, defaultMinutes: model.preferences.minutes))
      .font(d.font(size: 49, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(
        0.65)
  }
  @ViewBuilder private var alerts: some View {
    Section(studioText("Питание", "Power")) {
      Toggle(studioText("Уведомления в чёлке", "Show alerts in the notch"), isOn: prefs.alerts)
      if model.preferences.alerts {
        Toggle(
          studioText("Смена источника питания", "Power source changes"), isOn: design.powerAlerts)
        Toggle(studioText("Низкий заряд", "Low battery"), isOn: design.lowAlerts)
        if d.lowAlerts {
          Stepper(
            studioText("Порог", "Threshold") + "   \(d.lowThreshold)%", value: design.lowThreshold,
            in: 5...40, step: 1)
        }
      }
    }
    Section(studioText("Показ", "Display")) {
      slider(
        studioText("Длительность", "Duration"), value(\.alertDuration, "duration"), 1...8, 0.5,
        String(format: "%.1f ", d.alertDuration) + studioText("с", "s"))
      if model.hoverOnly {
        Text(
          studioText(
            "В режиме «Только при наведении» уведомления видны на открытой панели. Звук таймера работает как обычно.",
            "In hover-only mode, alerts appear inside the open notch. Timer sounds are unaffected.")
        )
        .font(.callout).foregroundStyle(.secondary)
      } else {
        Button {
          model.testAlert()
        } label: {
          Label(studioText("Проверить на экране", "Test on screen"), systemImage: "bell.badge")
        }.buttonStyle(.borderless).disabled(!live).accessibilityIdentifier("notch.test")
        Text(
          studioText(
            "Тест покажет пример у камеры. Настройки питания Mac останутся прежними.",
            "Shows a sample in the notch without changing your Mac’s power settings.")
        )
        .font(.callout).foregroundStyle(.secondary)
      }
    }
  }
}

private struct MeterInspector: View {
  @ObservedObject var player: NotchPlayback
  let preferences: NotchPreferences
  let history: NotchHistory
  private var colors: MeterColors { preferences.meterColors }
  private var palette: ArtworkPalette { preferences.meterPalette(cover: player.palette) }

  // Use the latest preferences for color well updates, even while the
  // system panel is open and other controls or Undo have changed the model.
  private func setting<Value>(_ path: WritableKeyPath<MeterColors, Value>, group: String = "")
    -> Binding<Value>
  {
    Binding(
      get: { history.model.preferences.meterColors[keyPath: path] },
      set: { value in
        var next = history.model.preferences
        next.meterColors[keyPath: path] = value
        history.edit(next, group: group)
      })
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(studioText("Цвет эквалайзера", "Equalizer color"))
        Spacer()
        HStack(spacing: 10) {
          if colors.source == .artwork, let image = player.artwork {
            NotchMiniCover(artwork: image, tint: preferences.tint, side: 21)
          }
          MeterPattern(palette: palette, bands: [0.25, 0.78, 1, 0.48, 0.72], height: 18)
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(.black, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(studioText("Образец цвета", "Color preview"))
        .accessibilityValue(
          palette.primary == palette.secondary
            ? "#" + palette.primary : "#" + palette.primary + " — #" + palette.secondary)
      }
      Picker(studioText("Цвет эквалайзера", "Equalizer color"), selection: setting(\.source)) {
        ForEach(MeterColors.Source.allCases, id: \.self) { source in
          Text(source.title).tag(source)
        }
      }.labelsHidden().pickerStyle(.segmented).accessibilityIdentifier("notch.meter.source")
      if colors.source != .accent {
        Toggle(studioText("Градиент", "Gradient"), isOn: setting(\.gradient))
          .accessibilityIdentifier("notch.meter.gradient")
      }
      if colors.source == .custom {
        TintRow(
          label: colors.gradient
            ? studioText("Слева", "Left") : studioText("Цвет полос", "Bar color"),
          hex: setting(\.first, group: "meter.first"))
        if colors.gradient {
          TintRow(
            label: studioText("Справа", "Right"), hex: setting(\.second, group: "meter.second"))
        }
        if let palette = player.palette {
          Button {
            var next = history.model.preferences
            next.meterColors.first = palette.primary
            next.meterColors.second = palette.secondary
            history.edit(next)
          } label: {
            Label(
              studioText("Взять цвета обложки", "Use artwork colors"), systemImage: "eyedropper")
          }.buttonStyle(.borderless).accessibilityIdentifier("notch.meter.sample")
        }
      }
    }
    .padding(.vertical, 2)
  }
}
