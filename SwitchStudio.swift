import SwiftUI
import UniformTypeIdentifiers

private enum SwitchSection: String, CaseIterable {
  case appearance = "Панель"
  case effects = "Эффекты"
  case keyboard = "Управление"
  case windows = "Окна"
}

struct SwitchTools: View {
  @ObservedObject private var controller = WindowSwitcher.shared
  @EditorState private var access = false
  var body: some View {
    HStack(spacing: 16) {
      Button {
        controller.checkAccess()
        access = true
      } label: {
        Label(
          controller.accessibility && controller.recording
            ? studioText("Доступ", "Access") : studioText("Настроить доступ", "Manage Access"),
          systemImage: controller.accessibility && controller.recording
            ? "checkmark.shield" : "lock.open")
      }.buttonStyle(.borderless).sheet(isPresented: $access) {
        SwitchAccess(controller: controller)
      }
      Toggle(
        isOn: Binding(
          get: { controller.options.enabled },
          set: { enabled in
            var next = controller.options
            next.enabled = enabled
            controller.set(next)
          })
      ) { Text(studioText("Включить", "Enable")).fontWeight(.medium) }.toggleStyle(.switch)
        .accessibilityIdentifier("switch.enable")
    }.onAppear { controller.checkAccess() }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      ) { _ in controller.checkAccess() }
  }
}

private struct SwitchAccess: View {
  @ObservedObject var controller: WindowSwitcher
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(studioText("Доступ к окнам", "Window Access")).font(.title2.bold())
      Text(
        studioText(
          "Без разрешений можно переключаться между приложениями по значкам. Для отдельных окон и миниатюр macOS запрашивает два разрешения.",
          "You can switch apps by icon without granting access. For individual windows and previews, macOS requires two permissions."
        )
      ).fixedSize(horizontal: false, vertical: true)
      Divider()
      permission(
        studioText("Универсальный доступ", "Accessibility"),
        studioText(
          "Вызов по ⌘ Tab, выбор отдельных окон и управление ими.",
          "Use ⌘ Tab to select and control individual windows."),
        "accessibility", controller.accessibility, false)
      permission(
        studioText("Запись экрана", "Screen Recording"),
        studioText(
          "Снимки для миниатюр и эффектов остаются только в памяти.",
          "Snapshots for thumbnails and effects are kept only in memory."),
        "rectangle.dashed.badge.record", controller.recording, true)
      Divider()
      Text(
        studioText(
          "В системных настройках выберите Make macOS Yours. Доступ проверяется автоматически.",
          "Select Make macOS Yours in System Settings. Access is checked automatically.")
      ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Button(studioText("Проверить снова", "Check Again")) { controller.checkAccess() }
        Spacer()
        Button(studioText("Готово", "Done")) { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(26).frame(width: 520)
      .task {
        // A grant in System Settings may arrive while Studio is still in the background.
        while !Task.isCancelled && (!controller.accessibility || !controller.recording) {
          do { try await Task.sleep(for: .seconds(2)) } catch { return }
          controller.checkAccess()
        }
      }
  }
  private func permission(
    _ title: String, _ text: String, _ icon: String, _ allowed: Bool, _ screen: Bool
  ) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon).font(.system(size: 23)).foregroundStyle(Color.accentColor).frame(
        width: 34)
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.headline)
        Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
      if allowed {
        Label(studioText("Разрешено", "Allowed"), systemImage: "checkmark.circle.fill")
          .foregroundStyle(
            .green)
      } else {
        Button(studioText("Открыть…", "Open…")) { controller.openAccess(screen: screen) }
          .accessibilityLabel(
            studioText("Открыть ", "Open ") + title)
      }
    }
  }
}

private struct EntranceColor: View {
  @Binding var hex: String?
  let repeatDemo: () -> Void
  @EditorState private var update = 0
  @Environment(\.self) private var environment
  private var systemHex: String {
    let color = Color.accentColor.resolve(in: environment)
    return [color.red, color.green, color.blue].map {
      String(format: "%02X", Int(round(min(1, max(0, $0)) * 255)))
    }.joined()
  }
  var body: some View {
    HStack(spacing: 9) {
      TintRow(
        label: studioText("Цвет", "Color"),
        hex: Binding(get: { hex ?? systemHex }, set: { set($0) }))
      Button(studioText("Авто", "Auto")) { set(nil) }
        .buttonStyle(.link).disabled(hex == nil)
        .help(studioText("Вернуть системный цвет", "Use System Color"))
    }
    .task(id: update) {
      guard update != 0 else { return }
      do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
      repeatDemo()
    }
  }
  private func set(_ color: String?) {
    guard color != hex else { return }
    hex = color
    update += 1
  }
}

private struct EntranceFeedback: View {
  @ObservedObject var gestures: SwitchGestures
  private var prefs: Binding<TrackpadPreferences> {
    Binding(get: { gestures.preferences }, set: gestures.update)
  }
  var body: some View {
    Section(studioText("Тактильный отклик", "Haptic Feedback")) {
      Toggle(studioText("Вибрация трекпада", "Trackpad Haptics"), isOn: prefs.haptics)
      if gestures.preferences.haptics {
        Toggle(studioText("При выборе окна", "When Selecting a Window"), isOn: prefs.onSelect)
        if gestures.preferences.onSelect {
          Picker(studioText("Отклик", "Feedback"), selection: prefs.pulse) {
            ForEach(TrackpadPulse.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
          }
          Button(studioText("Проверить отклик", "Test Feedback")) { gestures.pulse(.sample) }
        }
      }
      Text(
        studioText(
          "Настройки общие с разделом «Трекпад».", "These settings are shared with Trackpad.")
      )
      .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct SwitchStudio: View {
  @ObservedObject private var controller = WindowSwitcher.shared
  @ObservedObject private var login = SwitchLogin.shared
  @EditorState private var section = SwitchSection.appearance
  @EditorState private var replay = 0
  @EditorState private var entranceReplay = 0
  @EditorState private var previewStyle: SwitchEntranceStyle?
  @EditorState private var slowPreview = false
  @EditorState private var hoveredStyle: SwitchEntranceStyle?
  private var demonstration: SwitchEntrance {
    var value = previewStyle.map(o.effect) ?? o.entrance
    if slowPreview { value.duration *= 3 }
    return value
  }
  @EditorState private var example = 1
  @EditorState private var confirmReset = false
  @EditorState private var background = 0
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var o: SwitchOptions { controller.options }
  private var prefs: Binding<SwitchOptions> {
    Binding(get: { controller.options }, set: controller.set)
  }
  private var effects: Bool { section == .effects }
  private var canReplay: Bool {
    effects ? !reduceMotion && o.entrance.style != .none : o.animation != nil
  }
  private func repeatDemo() {
    if effects { entranceReplay += 1 } else { replay += 1 }
  }
  static let wallpapers: [NSImage] = ["Sonoma", "Radial Sky Blue", "Mac Purple"].compactMap {
    name in
    let url = URL(fileURLWithPath: "/System/Library/Desktop Pictures/" + name + ".heic")
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: 1700,
        ] as CFDictionary)
    else { return nil }
    return NSImage(cgImage: image, size: .zero)
  }
  var body: some View {
    HStack(spacing: 0) {
      GeometryReader { geo in
        let tight = geo.size.height < 645
        VStack(alignment: .leading, spacing: tight ? 13 : 20) {
          HStack {
            VStack(alignment: .leading, spacing: 5) {
              Text(studioText("Переключатель окон", "Window Switcher")).font(
                .system(size: tight ? 21 : 25, weight: .bold))
              if !controller.warning.isEmpty {
                Text(controller.warning).font(.callout).foregroundStyle(.orange).fixedSize(
                  horizontal: false, vertical: true)
              } else {
                Text(summary).font(.callout).foregroundStyle(.secondary)
              }
            }
            Spacer()
            Button {
              controller.test()
            } label: {
              Label(studioText("Попробовать", "Try It"), systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .help(
              studioText(
                "Показать переключатель. Для выхода нажмите Esc.",
                "Show the switcher. Press Esc to exit.")
            )
            .accessibilityIdentifier("switch.try")
          }
          stage
          if effects {
            entrancePicker(tight || geo.size.width < 740)
          } else {
            animationPicker(tight)
          }
        }.padding(tight ? 18 : 26)
      }
      Divider()
      VStack(spacing: 0) {
        Picker(studioText("Раздел", "Section"), selection: $section) {
          ForEach(SwitchSection.allCases, id: \.self) { part in Text(part.localizedLabel).tag(part)
          }
        }.pickerStyle(.segmented).controlSize(.small).labelsHidden()
          .padding(.horizontal, 14).padding(.vertical, 16)
        Form {
          switch section {
          case .appearance: appearance
          case .effects: entranceSettings
          case .keyboard: keyboard
          case .windows: windows
          }
        }.formStyle(.grouped).id(section)
        Divider()
        HStack {
          Button(
            effects
              ? studioText("Сбросить эффекты…", "Reset Effects…")
              : studioText("Сбросить…", "Reset…")
          ) {
            confirmReset = true
          }
          Spacer()
          Label(studioText("Автосохранение", "Auto Save"), systemImage: "checkmark")
            .foregroundStyle(
              .secondary
            ).font(
              .callout)
        }.padding(.horizontal, 20).frame(height: 54)
          .alert(
            effects
              ? studioText("Сбросить эффекты окна?", "Reset Window Effects?")
              : studioText("Сбросить настройки переключателя?", "Reset Switcher Settings?"),
            isPresented: $confirmReset
          ) {
            Button(studioText("Сбросить", "Reset"), role: .destructive) {
              if effects {
                var next = o
                next.resetEntrances()
                controller.set(next)
                previewStyle = nil
                repeatDemo()
                return
              }
              var reset = SwitchOptions()
              reset.enabled = o.enabled
              reset.key = o.key
              controller.set(reset)
              example = 1
              replay += 1
            }
            Button(studioText("Отмена", "Cancel"), role: .cancel) {}
          } message: {
            Text(
              effects
                ? studioText(
                  "Все стили вернутся к исходным настройкам. Будет выбран Liquid Glass + Фокус. Настройки панели и трекпада сохранятся.",
                  "All effects will return to their defaults and Liquid Glass + Focus will be selected. Your panel and trackpad settings will stay the same."
                )
                : studioText(
                  "Сочетание клавиш, автозапуск, настройки трекпада и виджеты сохранятся.",
                  "Your keyboard shortcut, login settings, trackpad preferences, and widgets will stay the same."
                ))
          }
      }.frame(width: 374).background(Color(nsColor: .controlBackgroundColor).opacity(0.28))
    }
  }
  private var summary: String {
    if !o.enabled { return studioText("Глобальное сочетание выключено", "Global shortcut off") }
    if !controller.registered {
      return studioText("Выберите свободное сочетание", "Choose an available shortcut")
    }
    let mode =
      !controller.accessibility || (o.groupByApp && !o.currentApp)
      ? studioText("По приложениям", "By App") : studioText("По окнам", "By Window")
    return o.key.localizedLabel + "   ·   " + mode + "   ·   "
      + (o.release
        ? studioText("Выбор при отпускании", "Select on Release")
        : studioText("Выбор по Return", "Select with Return"))
  }
  private var stage: some View {
    GeometryReader { geo in
      let g = SwitchGeometry(
        o, count: 3, available: CGSize(width: 3 * (202 * o.scale + o.gap) + 120, height: 950))
      let fit = min(
        1, (geo.size.width - 40) / g.frame.width, (geo.size.height - 66) / g.frame.height)
      let gap = max(0, (geo.size.height - 54 - g.frame.height * fit) / 2)
      ZStack {
        if Self.wallpapers.indices.contains(background) {
          // A square wallpaper can extend over the toolbar even when visually clipped.
          Image(nsImage: Self.wallpapers[background]).resizable().scaledToFill()
            .frame(width: geo.size.width, height: geo.size.height).clipped().allowsHitTesting(false)
        } else {
          LinearGradient(
            colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        if effects {
          SwitchEntranceDemo(settings: demonstration, replay: entranceReplay)
            .padding(.bottom, 45).allowsHitTesting(false)
        } else {
          SwitchSurface(
            options: o, geometry: g, items: SwitchExamples.items, selected: example,
            images: SwitchExamples.images, replay: replay, demo: true, hover: { example = $0 },
            choose: { example = $0 },
            move: { d in
              example = SwitchSelection.page(
                example, delta: d, count: 3, capacity: g.capacity, wrap: true)
            }
          )
          .environment(\.colorScheme, o.theme.scheme ?? scheme)
          .shadow(color: .black.opacity(0.31), radius: 18, y: 9)
          .scaleEffect(fit).frame(width: g.frame.width * fit, height: g.frame.height * fit)
          .offset(y: (o.position == .middle ? 0 : o.position == .top ? -gap : gap) - 8)
        }
        VStack {
          Spacer()
          HStack(spacing: 7) {
            ForEach(Self.wallpapers.indices, id: \.self) { i in
              Button {
                background = i
              } label: {
                Image(nsImage: Self.wallpapers[i]).resizable().scaledToFill().frame(
                  width: 27, height: 20
                ).clipShape(RoundedRectangle(cornerRadius: 6)).overlay {
                  RoundedRectangle(cornerRadius: 6).strokeBorder(
                    .white.opacity(i == background ? 1 : 0.38), lineWidth: i == background ? 2 : 1)
                }
              }.buttonStyle(.plain).help(
                studioText("Фон примера \(i+1)", "Preview background \(i+1)")
              )
              .accessibilityLabel(
                studioText("Фон примера \(i+1)", "Preview background \(i+1)"))
            }
            Spacer()
            if effects && !reduceMotion {
              Button {
                slowPreview.toggle()
                repeatDemo()
              } label: {
                Label(
                  slowPreview
                    ? studioText("В 3 раза медленнее", "3× Slower")
                    : studioText("Замедлить", "Slow Down"),
                  systemImage: "slowmo"
                )
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 11).frame(height: 27)
                .background(
                  slowPreview ? Color.white.opacity(0.94) : .black.opacity(0.53), in: Capsule()
                )
                .foregroundStyle(slowPreview ? Color.black : Color.white)
              }.buttonStyle(.plain)
                .help(
                  slowPreview
                    ? studioText("Вернуть обычную скорость примера", "Restore normal preview speed")
                    : studioText(
                      "Замедлить только демонстрацию в три раза",
                      "Play only the preview at one-third speed")
                )
                .accessibilityAddTraits(slowPreview ? .isSelected : [])
            }
            Button(action: repeatDemo) {
              Label(studioText("Повторить", "Replay"), systemImage: "arrow.clockwise").font(
                .system(size: 12, weight: .medium)
              ).padding(.horizontal, 11).frame(height: 27)
                .background(.black.opacity(0.53), in: Capsule()).foregroundStyle(.white)
            }.buttonStyle(.plain).disabled(!canReplay).accessibilityIdentifier(
              "switch.replay")
          }.padding(14)
        }
      }.frame(width: geo.size.width, height: geo.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
    }
  }
  private func animationPicker(_ tight: Bool) -> some View {
    VStack(alignment: .leading, spacing: tight ? 10 : 14) {
      Text(studioText("Появление панели", "Panel Animation")).font(.headline)
      HStack(spacing: 7) {
        ForEach(SwitchMotion.allCases, id: \.self) { m in
          let active = m == o.motion
          Button {
            prefs.motion.wrappedValue = m
            replay += 1
          } label: {
            VStack(spacing: 7) {
              Image(systemName: m.symbol).font(.system(size: 19, weight: .medium)).frame(height: 22)
              Text(m.localizedLabel).font(.system(size: 12, weight: .medium)).lineLimit(1)
                .minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity).frame(height: tight ? 60 : 74)
              .foregroundStyle(active ? Color.accentColor : .primary)
              .background(
                (active ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.045)),
                in: RoundedRectangle(cornerRadius: 13)
              )
              .overlay {
                if active {
                  RoundedRectangle(cornerRadius: 13).strokeBorder(Color.accentColor, lineWidth: 1.5)
                }
              }
          }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        }
      }
      if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        Text(
          studioText(
            "В macOS включено уменьшение движения. Анимации приостановлены.",
            "Reduce Motion is enabled in macOS. Animations are paused.")
        ).font(.callout)
          .foregroundStyle(.secondary)
      } else {
        HStack(spacing: 22) {
          slider(
            studioText("Длительность", "Duration"), prefs.duration, 0.10...0.75, ms: true,
            replay: true)
          slider(studioText("Размах", "Amplitude"), prefs.lift, 0.2...1.6, replay: true).disabled(
            o.motion == .fade)
        }.disabled(o.motion == .none)
      }
    }
  }
  private func entrancePicker(_ tight: Bool) -> some View {
    let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
    return VStack(alignment: .leading, spacing: tight ? 9 : 12) {
      HStack {
        Text(studioText("Появление окна", "Window Animation")).font(.headline)
        Spacer()
        if !reduceMotion {
          Text(
            previewStyle?.localizedLabel ?? studioText("Наведите для просмотра", "Hover to preview")
          )
          .font(.callout).foregroundStyle(.secondary)
        }
      }
      LazyVGrid(columns: columns, spacing: 8) {
        ForEach(SwitchEntranceStyle.allCases, id: \.self) { style in
          SwitchEffectTile(
            settings: o.effect(style), selected: style == o.entrance.style,
            compact: tight,
            hover: { inside in
              if inside {
                hoveredStyle = style
              } else if hoveredStyle == style {
                hoveredStyle = nil
              }
            },
            choose: {
              // A hover already playing this style becomes the selection in place.
              let alreadyPlaying = previewStyle == style
              var next = o
              next.chooseEntrance(style)
              if next != o { controller.set(next) }
              hoveredStyle = nil
              previewStyle = nil
              if !alreadyPlaying { repeatDemo() }
            })
        }
      }
    }
    .task(id: hoveredStyle) {
      guard let hoveredStyle, !reduceMotion else {
        previewStyle = nil
        return
      }
      do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
      guard !Task.isCancelled, self.hoveredStyle == hoveredStyle else { return }
      previewStyle = hoveredStyle
      repeatDemo()
    }
    .onDisappear {
      hoveredStyle = nil
      previewStyle = nil
    }
  }
  @ViewBuilder private var entranceSettings: some View {
    let style = o.entrance.style
    Section(style.localizedLabel) {
      Text(style.detail).font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if style != .none {
        if reduceMotion {
          Text(
            studioText(
              "Анимации приостановлены. В macOS включено уменьшение движения.",
              "Animations are paused because Reduce Motion is enabled in macOS.")
          )
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if style.needsImage && !controller.recording {
          VStack(alignment: .leading, spacing: 6) {
            Text(
              studioText(
                "Для этого эффекта нужен снимок окна. Без доступа к записи экрана сработает «Фокус».",
                "This effect needs a window snapshot. Without Screen Recording access, Focus will be used."
              )
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(
              horizontal: false, vertical: true)
            Button(studioText("Разрешить запись экрана…", "Allow Screen Recording…")) {
              controller.openAccess(screen: true)
            }
            .buttonStyle(.link)
          }
        }
        slider(
          studioText("Длительность", "Duration"), prefs.entrance.duration, 0.08...0.50, ms: true,
          replay: true)
        slider(
          studioText("Интенсивность", "Intensity"), prefs.entrance.intensity, 0.1...1, replay: true)
        if [.glassFocus, .glass, .glow, .particles].contains(style) {
          EntranceColor(hex: prefs.entrance.colorHex, repeatDemo: repeatDemo)
        }
      }
    }
    if style == .particles {
      Section(studioText("Сборка окна", "Window Assembly")) {
        slider(
          studioText("Плотность частиц", "Particle Density"), prefs.entrance.density, 0...1,
          replay: true)
        slider(
          studioText("Разлёт частиц", "Particle Spread"), prefs.entrance.scatter, 0.1...1,
          replay: true)
      }
    }
    if style != .none && o.entrance != style.preset {
      Button(studioText("Вернуть настройки этого стиля", "Reset This Effect")) {
        prefs.entrance.wrappedValue = style.preset
        repeatDemo()
      }
    }
    EntranceFeedback(gestures: controller.gestures)
  }
  private func slider(
    _ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, ms: Bool = false,
    unit: Bool = false, replay: Bool = false
  ) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack {
        Text(label)
        Spacer()
        Text(
          String(Int((value.wrappedValue * (ms ? 1000 : unit ? 1 : 100)).rounded()))
            + (ms ? studioText(" мс", " ms") : unit ? studioText(" пт", " pt") : "%")
        ).monospacedDigit().foregroundStyle(.secondary)
      }
      let control = Slider(
        value: value, in: range, step: ms ? 0.005 : unit ? 1 : 0.01,
        onEditingChanged: { editing in if !editing && replay { repeatDemo() } }
      )
      .accessibilityLabel(label)
      if effects { control.labelsHidden() } else { control }
    }
  }
  @ViewBuilder private var appearance: some View {
    Section(studioText("Карточки", "Cards")) {
      Picker(studioText("Вид", "Appearance"), selection: prefs.layout) {
        ForEach(SwitchLayout.allCases, id: \.self) { layout in
          Label(layout.localizedLabel, systemImage: layout.symbol).tag(layout)
        }
      }.pickerStyle(.segmented).labelsHidden()
      slider(studioText("Размер", "Size"), prefs.scale, 0.7...1.45)
      slider(studioText("Выбранная карточка", "Selected Card"), prefs.popScale, 1...1.35)
      if o.layout != .list {
        Stepper(
          studioText("В ряду до \(o.columns)", "Up to \(o.columns) per row"), value: prefs.columns,
          in: 1...9
        )
      }
      slider(studioText("Интервал", "Spacing"), prefs.gap, 3...24, unit: true)
    }
    Section(studioText("Стекло и цвет", "Glass and Color")) {
      Picker(studioText("Материал", "Material"), selection: prefs.material) {
        ForEach(SwitchMaterial.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
      }
      Picker(studioText("Тема", "Theme"), selection: prefs.theme) {
        ForEach(SwitchTheme.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
      }
      SwitchPalette(options: prefs)
      if o.material != .solid {
        slider(studioText("Плотность фона", "Background Opacity"), prefs.opacity, 0.10...1)
      }
      slider(studioText("Скругление", "Rounding"), prefs.radius, 0...50, unit: true)
    }
    Section(studioText("Подписи", "Labels")) {
      Toggle(studioText("Названия", "Names"), isOn: prefs.showTitles)
      if o.showTitles {
        slider(studioText("Кегль", "Font Size"), prefs.fontSize, 10...19, unit: true)
      }
      Toggle(studioText("Состояние окна", "Window Status"), isOn: prefs.showStatus)
      Toggle(studioText("Нижняя панель", "Bottom Bar"), isOn: prefs.showBar)
    }
  }
  @ViewBuilder private var keyboard: some View {
    Section(studioText("При входе в macOS", "At Login")) {
      Toggle(
        studioText("Запускать Make macOS Yours в фоне", "Start Make macOS Yours in the background"),
        isOn: Binding(get: { login.enabled }, set: login.set)
      )
      .onAppear { login.refresh() }
      if !login.error.isEmpty {
        Text(login.error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
      } else if login.enabled {
        Text(
          studioText(
            "Редактор можно открыть из строки меню. Виджеты и включённый переключатель работают в фоне.",
            "Open the editor from the menu bar. Widgets and the switcher run in the background when enabled."
          )
        )
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
    Section("Dock") {
      Toggle(
        studioText("Сворачивать повторным кликом", "Click Again to Minimize"),
        isOn: prefs.minimizeFromDock
      )
      .accessibilityIdentifier("switch.dockMinimize")
      if o.minimizeFromDock {
        if !controller.accessibility {
          Button(studioText("Разрешить универсальный доступ…", "Allow Accessibility Access…")) {
            controller.openAccess(screen: false)
          }
          .buttonStyle(.link)
        } else if !controller.dockMonitoring {
          Button(studioText("Подключить Dock снова", "Reconnect Dock")) { controller.checkAccess() }
            .buttonStyle(.link)
        } else {
          Text(
            studioText(
              "Нажмите значок активного приложения, чтобы свернуть его текущее окно.",
              "Click the active app’s Dock icon to minimize its current window.")
          )
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    Section(studioText("Вызов", "Shortcut")) {
      Picker(studioText("Сочетание", "Shortcut"), selection: prefs.key) {
        ForEach(SwitchKey.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
      }
      if o.key == .commandTab {
        Text(
          studioText(
            "Пока работает Make macOS Yours, ⌘ Tab открывает панель окон. ⌘ ⇧ Tab выбирает предыдущее окно.",
            "While Make macOS Yours is running, ⌘ Tab opens the switcher. ⌘ ⇧ Tab selects the previous window."
          )
        )
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Toggle(studioText("Выбирать при отпускании", "Select on Release"), isOn: prefs.release)
      slider(studioText("Задержка показа", "Show Delay"), prefs.delay, 0...0.35, ms: true)
      Toggle(studioText("Переход по кругу", "Wrap Around"), isOn: prefs.wrap)
      Toggle(studioText("Выбирать при наведении", "Select on Hover"), isOn: prefs.hover)
    }
    Section(studioText("Расположение", "Position")) {
      Picker(studioText("Панель", "Panel"), selection: prefs.position) {
        ForEach(SwitchPosition.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
      }
      Toggle(studioText("Экран под курсором", "Screen Under Pointer"), isOn: prefs.cursorScreen)
    }
    Section(studioText("Когда панель открыта", "While the Switcher Is Open")) {
      LabeledContent(studioText("Следующее окно", "Next Window"), value: "Tab")
      LabeledContent(studioText("Назад", "Previous"), value: "⇧ Tab")
      LabeledContent(studioText("Выбрать", "Choose"), value: "Return")
      LabeledContent(studioText("Отменить", "Cancel"), value: "Esc")
      if !o.key.usesCommand {
        LabeledContent(studioText("Свернуть", "Minimize"), value: "⌘ M")
        LabeledContent(studioText("Закрыть окно", "Close Window"), value: "⌘ W")
      } else {
        Text(
          studioText(
            "Пока удерживаете ⌘, буквы вводятся в поиск. Свернуть или закрыть окно можно кнопками внизу панели.",
            "While you hold ⌘, typing searches windows. Use the buttons at the bottom of the panel to minimize or close a window."
          )
        )
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Text(
        studioText(
          "Для поиска начните вводить название окна или приложения.",
          "Start typing a window or app name to search.")
      ).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
  @ViewBuilder private var windows: some View {
    Section(studioText("Порядок", "Order")) {
      Picker(studioText("Сортировать", "Sort"), selection: prefs.sort) {
        ForEach(SwitchSort.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
      }
      Toggle(studioText("Одно окно на приложение", "One Window per App"), isOn: prefs.groupByApp)
        .disabled(
          !controller.accessibility || o.currentApp)
    }
    Section(studioText("Фильтры", "Filters")) {
      Toggle(studioText("Текущее приложение", "Current App"), isOn: prefs.currentApp).disabled(
        !controller.accessibility)
      Toggle(studioText("Только видимые окна", "Visible Windows Only"), isOn: prefs.currentSpace)
      Toggle(studioText("Включать свёрнутые", "Include Minimized"), isOn: prefs.includeMinimized)
        .disabled(
          o.currentSpace || !controller.accessibility)
      Toggle(studioText("Включать скрытые", "Include Hidden"), isOn: prefs.includeHidden).disabled(
        o.currentSpace)
      Toggle(
        studioText("Включать полноэкранные", "Include Full Screen"), isOn: prefs.includeFullscreen
      )
      .disabled(
        !controller.accessibility)
    }
    Section(studioText("Исключения", "Exclusions")) {
      ForEach(o.excluded, id: \.self) { id in
        HStack {
          if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(
              width: 22, height: 22)
            Text(url.deletingPathExtension().lastPathComponent).lineLimit(1)
          } else {
            Text(id).lineLimit(1)
          }
          Spacer()
          Button {
            prefs.excluded.wrappedValue.removeAll { $0 == id }
          } label: {
            Image(systemName: "minus.circle")
          }.buttonStyle(.borderless).help(studioText("Убрать исключение", "Remove Exclusion"))
        }
      }
      Button {
        addException()
      } label: {
        Label(studioText("Исключить приложение…", "Exclude App…"), systemImage: "plus")
      }
    }
  }
  private func addException() {
    let dialog = NSOpenPanel()
    dialog.directoryURL = URL(fileURLWithPath: "/Applications")
    dialog.allowedContentTypes = [.applicationBundle]
    dialog.allowsMultipleSelection = true
    guard dialog.runModal() == .OK else { return }
    var result = o.excluded
    for url in dialog.urls {
      if let id = Bundle(url: url)?.bundleIdentifier, !result.contains(id) { result.append(id) }
    }
    prefs.excluded.wrappedValue = result
  }
}

extension SwitchSection {
  var localizedLabel: String {
    switch self {
    case .appearance: studioText(rawValue, "Panel")
    case .effects: studioText(rawValue, "Effects")
    case .keyboard: studioText(rawValue, "Controls")
    case .windows: studioText(rawValue, "Windows")
    }
  }
}
