import SwiftUI

struct LauncherTools: View {
  var body: some View {
    Button(
      studioText("Настройки Spotlight", "Spotlight Settings"),
      systemImage: "arrow.up.forward.square"
    ) {
      if let url = URL(string: "x-apple.systempreferences:com.apple.Spotlight-Settings.extension") {
        NSWorkspace.shared.open(url)
      }
    }.buttonStyle(.borderless)
  }
}

struct LauncherStudio: View {
  @ObservedObject private var launcher = AppLauncher.shared
  @ObservedObject private var catalog = AppCatalog.shared
  @StateObject private var state = LaunchSelection()
  @EditorState private var reset = false
  private var o: LauncherOptions { launcher.options }
  private var prefs: Binding<LauncherOptions> {
    Binding(get: { launcher.options }, set: launcher.set)
  }

  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          VStack(alignment: .leading, spacing: 5) {
            Text(studioText("Панель приложений", "App Launcher")).font(
              .system(size: 25, weight: .bold))
            Text(
              o.key.localizedLabel + "   ·   " + studioText("Всего приложений: ", "Apps: ")
                + String(catalog.items.count)
            )
            .foregroundStyle(.secondary)
          }
          Spacer()
          Button(studioText("Открыть панель", "Open Launcher"), systemImage: "play.fill") {
            launcher.toggle()
          }
          .buttonStyle(.borderedProminent).controlSize(.large)
        }
        GeometryReader { g in
          let size = o.size
          let fit = min(1, (g.size.width - 42) / size.width, (g.size.height - 44) / size.height)
          ZStack {
            if let image = SwitchStudio.wallpapers.first {
              Image(nsImage: image).resizable().scaledToFill()
                .frame(width: g.size.width, height: g.size.height).clipped().allowsHitTesting(false)
            } else {
              Color(nsColor: .underPageBackgroundColor)
            }
            LauncherSurface(launcher: launcher, state: state, preview: true)
              .frame(width: size.width, height: size.height)
              .shadow(color: .black.opacity(0.32), radius: 18, y: 9)
              .scaleEffect(fit).frame(width: size.width * fit, height: size.height * fit)
          }.frame(width: g.size.width, height: g.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)).contentShape(
              Rectangle())
        }
        Label(
          studioText(
            "Нажмите значок правой кнопкой, чтобы закрепить или скрыть приложение.",
            "Right-click an icon to pin or hide the app."),
          systemImage: "cursorarrow.click.2"
        )
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }.padding(24)
      Divider()
      VStack(spacing: 0) {
        Form {
          Section(studioText("Открытие", "Launch")) {
            Picker(studioText("Сочетание", "Shortcut"), selection: prefs.key) {
              ForEach(LauncherBinding.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
            }
            if !launcher.warning.isEmpty {
              Text(launcher.warning).foregroundStyle(.orange)
              Button(studioText("Проверить снова", "Check Again")) { launcher.bindShortcut() }
            } else if o.key == .system {
              Text(
                studioText(
                  "Откройте Spotlight и нажмите ⌘1. В других приложениях ⌘1 работает как обычно.",
                  "Open Spotlight and press ⌘1. In other apps, ⌘1 works as usual.")
              )
              .foregroundStyle(.secondary).font(.callout).fixedSize(
                horizontal: false, vertical: true)
            }
          }
          Section(studioText("Сетка", "Grid")) {
            Stepper(
              studioText("В ряду  \(o.columns)", "Per row  \(o.columns)"), value: prefs.columns,
              in: 4...10)
            valueSlider(
              studioText("Размер значков", "Icon Size"), prefs.iconSize, 44...96, 1,
              studioText(" пт", " pt"))
            Toggle(studioText("Названия приложений", "App Names"), isOn: prefs.labels)
            Toggle(studioText("Категории", "Categories"), isOn: prefs.categories)
            Toggle(studioText("Недавние", "Recents"), isOn: prefs.recents)
          }
          Section(studioText("Оформление", "Appearance")) {
            Picker(studioText("Тема", "Theme"), selection: prefs.theme) {
              ForEach(SwitchTheme.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
            }
            Picker(studioText("Материал", "Material"), selection: prefs.material) {
              ForEach(SwitchMaterial.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
            }
            TintRow(label: studioText("Тонировка", "Tint"), hex: prefs.color)
            valueSlider(studioText("Интенсивность", "Intensity"), prefs.tint, 0...0.55, 0.01, "%")
            valueSlider(
              studioText("Скругление", "Rounding"), prefs.radius, 6...42, 1,
              studioText(" пт", " pt"))
          }
          if !o.pins.isEmpty {
            Section(studioText("Закреплённые", "Pinned")) {
              ForEach(o.pins, id: \.self) { id in
                appRow(id, action: studioText("Открепить", "Unpin")) {
                  var next = o
                  next.pins.removeAll { $0 == id }
                  launcher.set(next)
                }
              }
            }
          }
          if !o.hidden.isEmpty {
            Section(studioText("Скрытые", "Hidden")) {
              ForEach(o.hidden.sorted(), id: \.self) { id in
                appRow(id, action: studioText("Показать", "Show")) {
                  var next = o
                  next.hidden.remove(id)
                  launcher.set(next)
                }
              }
            }
          }
        }.formStyle(.grouped)
        Divider()
        HStack {
          Button(studioText("Сбросить…", "Reset…")) { reset = true }
          Spacer()
          Label(studioText("Автосохранение", "Auto Save"), systemImage: "checkmark")
            .foregroundStyle(
              .secondary
            ).font(
              .callout)
        }.padding(.horizontal, 20).frame(height: 54)
          .alert(
            studioText("Вернуть стандартный вид панели?", "Restore default appearance?"),
            isPresented: $reset
          ) {
            Button(studioText("Сбросить", "Reset")) {
              var next = LauncherOptions()
              next.key = o.key
              next.pins = o.pins
              next.hidden = o.hidden
              launcher.set(next)
            }
            Button(studioText("Отмена", "Cancel"), role: .cancel) {}
          } message: {
            Text(
              studioText(
                "Сочетание клавиш, закреплённые и скрытые приложения сохранятся.",
                "Your shortcut, pinned apps and hidden apps will stay the same."))
          }
      }.frame(width: 374).background(Color(nsColor: .controlBackgroundColor).opacity(0.28))
    }.onAppear { catalog.refresh() }
  }

  private func valueSlider(
    _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double,
    _ unit: String
  ) -> some View {
    HStack {
      Slider(value: value, in: range, step: step) { Text(title) }
      Text("\(Int((value.wrappedValue * (unit == "%" ? 100 : 1)).rounded()))" + unit)
        .foregroundStyle(.secondary).monospacedDigit().frame(width: 46, alignment: .trailing)
    }
  }
  private func appRow(_ id: String, action: String, handler: @escaping () -> Void) -> some View {
    HStack {
      if let item = catalog.items.first(where: { $0.id == id }) {
        Image(nsImage: item.icon).resizable().frame(width: 24, height: 24)
        Text(item.title).lineLimit(1)
      } else {
        Text(id).lineLimit(1).truncationMode(.middle)
      }
      Spacer()
      Button(action, action: handler).buttonStyle(.link)
    }
  }
}

struct LauncherSurface: View {
  @ObservedObject var launcher: AppLauncher
  @ObservedObject var state: LaunchSelection
  let preview: Bool
  @ObservedObject private var catalog = AppCatalog.shared
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceTransparency) private var reduce
  @FocusState private var focused: Bool
  private var o: LauncherOptions { launcher.options }
  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: o.radius, style: .continuous)
  }
  private var effective: ColorScheme { o.theme.scheme ?? scheme }

  var body: some View {
    let result = LauncherResults(
      items: catalog.items, recent: catalog.recent, options: o, query: state.query,
      category: state.category)
    VStack(spacing: 0) {
      search
      Divider().padding(.horizontal, 20)
      if o.categories { filters }
      if !state.error.isEmpty { Text(state.error).foregroundStyle(.red).padding(6) }
      if result.items.isEmpty {
        ContentUnavailableView(
          catalog.items.isEmpty
            ? studioText("Загрузка приложений", "Loading Apps")
            : studioText("Ничего не найдено", "No results"),
          systemImage: "magnifyingglass",
          description: Text(
            studioText("Измените запрос или категорию.", "Try a different search or category.")))
      } else {
        ScrollViewReader { proxy in
          ScrollView {
            VStack(spacing: 10) {
              if !result.featured.isEmpty {
                grid(result.featured, offset: 0)
                if !result.rest.isEmpty { Divider().padding(.horizontal, 4) }
              }
              grid(result.rest, offset: result.featured.count)
            }.padding(.horizontal, 16).padding(.vertical, 12)
          }.onChange(of: state.index) { _, i in
            if let i, result.items.indices.contains(i) { proxy.scrollTo(result.items[i].id) }
          }.onChange(of: result.items.first?.id) { _, first in
            if let first { proxy.scrollTo(first, anchor: .top) }
          }
        }
      }
    }.background { material }
      .clipShape(shape)
      .overlay { shape.strokeBorder(.primary.opacity(0.13), lineWidth: 1).allowsHitTesting(false) }
      .environment(\.colorScheme, effective)
      .onAppear { if !preview { focused = true } }
      .onChange(of: o.categories) { _, shown in if !shown { state.category = nil } }
      .onChange(of: state.query) { _, _ in state.error = "" }
  }

  @ViewBuilder private var material: some View {
    let base: Color = effective == .dark ? Color(hex: "1D1E21") : Color(hex: "F4F5F8")
    ZStack {
      if reduce || o.material == .solid {
        shape.fill(base)
      } else if #available(macOS 26, *) {
        Color.clear.glassEffect(o.material == .clear ? .clear : .regular, in: shape)
        shape.fill(base.opacity(o.material == .clear ? 0.24 : 0.43))
      } else {
        shape.fill(.regularMaterial)
      }
      shape.fill(Color(hex: o.color).opacity(o.tint))
    }.allowsHitTesting(false)
  }
  private var search: some View {
    HStack(spacing: 13) {
      Image(systemName: "square.grid.3x3").font(.system(size: 23, weight: .medium))
        .foregroundStyle(.secondary)
      TextField(studioText("Поиск приложений", "Search Apps"), text: $state.query).textFieldStyle(
        .plain
      )
      .font(.system(size: 25, weight: .regular)).focused($focused)
      .accessibilityIdentifier("launcher.search")
      if !state.query.isEmpty {
        Button {
          state.query = ""
          focused = true
        } label: {
          Image(systemName: "xmark.circle.fill").font(.title3)
        }
        .buttonStyle(.plain).accessibilityLabel(studioText("Очистить поиск", "Clear Search"))
      }
      Menu {
        Toggle(
          studioText("Категории", "Categories"),
          isOn: Binding(
            get: { o.categories },
            set: {
              var next = o
              next.categories = $0
              launcher.set(next)
            }))
        Toggle(
          studioText("Недавние", "Recents"),
          isOn: Binding(
            get: { o.recents },
            set: {
              var next = o
              next.recents = $0
              launcher.set(next)
            }))
        Toggle(
          studioText("Названия", "Names"),
          isOn: Binding(
            get: { o.labels },
            set: {
              var next = o
              next.labels = $0
              launcher.set(next)
            }))
        Divider()
        Button(studioText("Обновить список", "Refresh List")) { catalog.refresh() }
      } label: {
        Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).frame(
          width: 26, height: 32)
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(
        studioText("Вид панели", "Appearance"))
    }.padding(.horizontal, 21).frame(height: 60)
  }
  private var filters: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 7) {
        ForEach(AppCatalog.categories, id: \.self) { cat in
          let selected = state.category == cat
          Button {
            state.category = selected ? nil : cat
            focused = true
          } label: {
            Text(cat).lineLimit(1).font(.system(size: 13, weight: .medium))
              .padding(.horizontal, 9).frame(height: 27)
              .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.86))
              .background(
                selected ? Color.accentColor : Color.primary.opacity(0.09),
                in: RoundedRectangle(cornerRadius: 9)
              )
              .contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        }
      }.padding(.horizontal, 20)
    }.frame(height: 43)
  }

  private func grid(_ apps: [LauncherItem], offset: Int) -> some View {
    LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(minimum: 1), spacing: 4), count: o.columns),
      spacing: 8
    ) {
      ForEach(Array(apps.enumerated()), id: \.element.id) { entry in
        let item = entry.element
        let i = offset + entry.offset
        let active = state.index == i
        let pinned = o.pins.contains(item.id)
        Button {
          if preview { state.index = i } else { launcher.open(item, state: state) }
        } label: {
          VStack(spacing: 1) {
            Image(nsImage: item.icon).resizable().scaledToFit().frame(
              maxWidth: o.iconSize, maxHeight: o.iconSize
            )
            .frame(height: o.iconSize)
            .overlay(alignment: .topTrailing) {
              if pinned {
                Image(systemName: "pin.fill").font(.system(size: 11)).foregroundStyle(.white)
                  .padding(5).background(Color.accentColor, in: Circle())
              }
            }
            if o.labels {
              Text(verbatim: item.title).lineLimit(1).font(.system(size: 13, weight: .medium))
                .truncationMode(.tail)
            }
          }.padding(.vertical, 6).padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .background(
              active ? Color.accentColor.opacity(0.27) : .clear,
              in: RoundedRectangle(cornerRadius: 13)
            )
            .contentShape(Rectangle())
        }.id(item.id).buttonStyle(.plain).focusable(false)
          .help(item.title).accessibilityLabel(item.title).accessibilityAddTraits(
            active ? .isSelected : []
          )
          .contextMenu {
            Button(
              pinned ? studioText("Открепить", "Unpin") : studioText("Закрепить", "Pin"),
              systemImage: pinned ? "pin.slash" : "pin"
            ) {
              var next = o
              if pinned { next.pins.removeAll { $0 == item.id } } else { next.pins.append(item.id) }
              launcher.set(next)
              state.index = nil
            }
            Button(studioText("Показать в Finder", "Show in Finder"), systemImage: "folder") {
              if !preview { launcher.dismiss() }
              NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
            Button(studioText("Скрыть с панели", "Hide from Launcher"), systemImage: "eye.slash") {
              var next = o
              next.hidden.insert(item.id)
              launcher.set(next)
              state.index = nil
            }
          }
      }
    }
  }
}
