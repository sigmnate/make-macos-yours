import SwiftUI
import WidgetKit

struct RenderedCard: View {
  var items: [PowerItem]
  var style: Style
  var dimensions: CGSize
  var scale: CGFloat = 1
  var body: some View {
    let radius = CardCorners.radius(style.cornerRadius, in: dimensions)
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    BatteryFace(items: items, style: style)
      .frame(width: dimensions.width, height: dimensions.height)
      .background(BatteryBackground(style: style, cornerRadius: radius))
      .clipShape(shape)
      .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.7) }
      .scaleEffect(scale)
      .frame(width: dimensions.width * scale, height: dimensions.height * scale)
  }
}

struct StatusView: View {
  @ObservedObject var model: Studio
  var body: some View {
    VStack(spacing: 20) {
      HStack(spacing: 22) {
        RenderedCard(
          items: model.live, style: model.style, dimensions: model.size.dimensions,
          scale: 145 / max(model.size.dimensions.width, model.size.dimensions.height)
        )
        .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Text(studioText("Батареи", "Batteries")).font(.title2.bold())
            Spacer()
            Button {
              model.refresh()
              WidgetCenter.shared.reloadTimelines(ofKind: "UbersichtCharge")
              model.message(studioText("Данные обновлены", "Data updated"))
            } label: {
              Image(systemName: "arrow.clockwise")
            }.buttonStyle(.borderless).help(studioText("Обновить", "Refresh"))
          }
          ForEach(Array(model.items.prefix(4).enumerated()), id: \.offset) { _, d in
            HStack(spacing: 7) {
              Image(systemName: d.icon).frame(width: 20)
              Text(model.style.names[d.icon] ?? d.title).lineLimit(1)
              Spacer()
              if d.plugged { Image(systemName: "bolt.fill").foregroundStyle(.secondary) }
              if d.offline {
                Image(systemName: "clock").foregroundStyle(.secondary).help(
                  studioText("Последнее известное значение", "Last Known Value"))
              }
              Text("\(d.value)%").monospacedDigit().fontWeight(.medium)
            }
          }
          if model.items.isEmpty {
            Text(studioText("Нет данных об устройствах", "No Device Data")).foregroundStyle(
              .secondary)
          }
          if !model.note.isEmpty { Text(model.note).font(.caption).foregroundStyle(.secondary) }
        }.frame(width: 228, alignment: .leading)
      }
      Divider()
      HStack(spacing: 12) {
        Text(
          model.linked
            ? studioText(
              "Чтобы изменить размер, нажмите виджет правой кнопкой мыши.",
              "Right-click a widget to resize it.")
            : studioText(
              "Найдите Make macOS Yours в меню «Изменить виджеты».",
              "Find Make macOS Yours in Edit Widgets.")
        )
        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer()
        Button {
          model.onSwitch?(true)
        } label: {
          Label(studioText("Кастомизировать", "Customize"), systemImage: "slider.horizontal.3")
        }
        .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
      }
    }.padding(.horizontal, 23).padding(.vertical, 22)
  }
}

struct StudioView: View {
  @ObservedObject var model: Studio
  private static let wallpaper = NSImage(
    contentsOfFile: "/System/Library/CoreServices/DefaultDesktop.heic")
  private let canvases = [
    studioText("Обои macOS", "macOS Wallpaper"), studioText("Графит", "Graphite"),
    studioText("Светлый", "Light"),
    studioText("Сетка", "Grid"),
  ]
  @Environment(\.accessibilityReduceMotion) private var reduced
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        VStack(spacing: 0) {
          sizeBar
          artboard.allowsHitTesting(false)
          previewControls
          Divider()
          styles
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        Divider()
        Inspector(model: model).frame(width: 343)
          .background(Color(nsColor: .controlBackgroundColor).opacity(0.64))
      }
    }
  }

  var toolbar: some View {
    HStack(spacing: 12) {
      if model.dirty {
        Text(studioText("Не сохранено", "Unsaved")).font(.footnote).foregroundStyle(.secondary)
          .lineLimit(1)
      }
      ControlGroup {
        Button {
          model.undo()
        } label: {
          Image(systemName: "arrow.uturn.backward")
        }.disabled(model.history.isEmpty).help(studioText("Отменить  ⌘Z", "Undo  ⌘Z"))
        Button {
          model.redo()
        } label: {
          Image(systemName: "arrow.uturn.forward")
        }.disabled(model.future.isEmpty).help(studioText("Вернуть  ⇧⌘Z", "Redo  ⇧⌘Z"))
      }.fixedSize()
      Menu {
        Button(studioText("Скопировать стиль во все размеры", "Copy Style to All Sizes")) {
          model.allSizes()
        }
        Button(studioText("Вернуть исходный вид", "Restore Original")) {
          model.edit { $0 = Settings()[model.size] }
        }
        Divider()
        Button(studioText("Сохранить стиль…", "Save Style…")) { model.saveTheme() }
        Button(studioText("Импортировать стиль…", "Import Style…")) { model.importStyle() }
        Button(studioText("Экспортировать стиль…", "Export Style…")) { model.exportStyle() }
      } label: {
        Image(systemName: "ellipsis.circle")
      }.menuIndicator(.hidden).fixedSize().help(studioText("Действия со стилем", "Style Actions"))
      Button(studioText("Применить", "Apply")) { model.apply() }
        .keyboardShortcut("s").buttonStyle(.borderedProminent).controlSize(.large).disabled(
          !model.dirty)
    }.frame(height: 56)
  }

  var sizeBar: some View {
    HStack(spacing: 14) {
      Text(studioText("Предпросмотр", "Preview")).fontWeight(.medium)
      Picker(studioText("Размер предпросмотра", "Preview Size"), selection: $model.size) {
        ForEach(CardSize.allCases) { size in Text(size.label).tag(size) }
      }.labelsHidden().pickerStyle(.segmented).help(
        studioText(
          "Здесь настраивается оформление каждого размера. Для смены размера на столе используйте меню «На столе» или нажмите виджет правой кнопкой.",
          "Customize each size here. To resize a widget on your desktop, use the On Desktop menu or right-click the widget."
        )
      ).onChange(of: model.size) { _, _ in
        model.zoom = 1
        model.note = ""
      }
      Button {
        model.allSizes()
      } label: {
        Image(systemName: "square.on.square")
      }
      .help(studioText("Скопировать этот стиль во все размеры", "Apply This Style to All Sizes"))
    }.padding(.horizontal, 21).frame(height: 54)
  }

  var artboard: some View {
    GeometryReader { geo in
      let d = model.size.dimensions
      let fit = min((geo.size.width - 62) / d.width, (geo.size.height - 64) / d.height)
      let k =
        min(fit / 1.2, model.size == .small ? 1.7 : model.size == .medium ? 1.45 : 1.1) * model.zoom
      ZStack {
        canvas
        RenderedCard(items: model.preview, style: model.style, dimensions: d, scale: max(0.1, k))
          .shadow(color: .black.opacity(0.32), radius: 14, y: 8)
          .animation(reduced ? nil : .easeInOut(duration: 0.2), value: model.size)
      }.frame(width: geo.size.width, height: geo.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }.padding(.horizontal, 20)
  }

  @ViewBuilder var canvas: some View {
    switch model.canvas {
    case 0:
      if let image = Self.wallpaper {
        GeometryReader { g in
          Image(nsImage: image).resizable().scaledToFill().frame(
            width: g.size.width, height: g.size.height
          ).clipped()
        }
      } else {
        Color(hex: "50545E")
      }
    case 1: Color(hex: "454547")
    case 2: Color(hex: "E5E5EA")
    default:
      Canvas { ctx, size in
        for y in stride(from: 7.0, to: size.height, by: 16) {
          for x in stride(from: 7.0, to: size.width, by: 16) {
            ctx.fill(
              Path(ellipseIn: CGRect(x: x, y: y, width: 1.7, height: 1.7)),
              with: .color(.white.opacity(0.23)))
          }
        }
      }.background(Color(hex: "202226"))
    }
  }

  var previewControls: some View {
    HStack(spacing: 12) {
      Picker(studioText("Данные", "Data"), selection: $model.sample) {
        Text(studioText("Мои устройства", "My Devices")).tag(false)
        Text(studioText("Пример", "Preview")).tag(true)
      }.pickerStyle(.segmented).labelsHidden().frame(width: 207)
        .help(
          studioText(
            "В режиме «Пример» показаны тестовые значения. На столе всегда видны данные устройств.",
            "The sample uses demo values. Your desktop always shows data from your devices."))
      Spacer()
      Menu {
        Picker(studioText("Фон холста", "Canvas Background"), selection: $model.canvas) {
          ForEach(canvases.indices, id: \.self) { i in Text(canvases[i]).tag(i) }
        }
      } label: {
        Label(studioText("Холст", "Canvas"), systemImage: "photo")
      }.fixedSize()
      ControlGroup {
        Button {
          model.zoom = max(0.5, model.zoom - 0.1)
        } label: {
          Image(systemName: "minus.magnifyingglass")
        }.disabled(model.zoom <= 0.5)
        Button {
          model.zoom = 1
        } label: {
          Image(systemName: "arrow.up.left.and.arrow.down.right")
        }.help(studioText("По размеру окна", "Fit to Window"))
        Button {
          model.zoom = min(1.2, model.zoom + 0.1)
        } label: {
          Image(systemName: "plus.magnifyingglass")
        }.disabled(model.zoom >= 1.2)
      }.fixedSize()
    }.padding(.horizontal, 20).frame(height: 50)
  }

  var styles: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(studioText("Стили", "Styles")).font(.system(size: 15, weight: .semibold))
        Spacer()
        Button {
          model.saveTheme()
        } label: {
          Label(studioText("Сохранить свой", "Save as New"), systemImage: "plus")
        }.buttonStyle(.borderless)
      }.padding(.horizontal, 22)
      ScrollView(.horizontal) {
        HStack(alignment: .top, spacing: 13) {
          ForEach(model.custom + Theme.builtIn) { theme in
            Button {
              model.choose(theme)
            } label: {
              VStack(spacing: 8) {
                RenderedCard(
                  items: theme.style.arranged(PowerItem.sample), style: theme.style,
                  dimensions: CardSize.small.dimensions, scale: 0.49
                )
                .overlay {
                  if model.style == theme.style {
                    let radius = CardCorners.radius(
                      theme.style.cornerRadius, in: CardSize.small.dimensions)
                    RoundedRectangle(cornerRadius: radius * 0.49 + 3, style: .continuous).stroke(
                      Color.accentColor, lineWidth: 2.5
                    ).padding(-3)
                  }
                }
                Text(theme.title).font(.system(size: 11.5, weight: .medium)).frame(width: 84)
                  .lineLimit(1)
              }.padding(.vertical, 5).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(theme.title).contextMenu {
              Button(studioText("Выбрать стиль", "Choose a Style")) { model.choose(theme) }
              if model.custom.contains(where: { $0.id == theme.id }) {
                Button(studioText("Удалить…", "Delete…"), role: .destructive) {
                  model.remove(theme)
                }
              }
            }
          }
        }.padding(.horizontal, 22).padding(.bottom, 7)
      }
    }.padding(.top, 14).frame(height: 170)
  }
}
