import SwiftUI

struct WorkspaceView: View {
  @ObservedObject var composer: Composer
  @ObservedObject var battery: Studio

  var body: some View {
    VStack(spacing: 0) {
      GeometryReader { size in
        HStack(spacing: 10) {
          navigation(width: size.size.width)
          Spacer(minLength: 5)
          if composer.page == .creator {
            ProjectActions(m: composer)
          } else if composer.page == .battery {
            StudioView(model: battery).toolbar
            PlaceButton(m: composer)
          } else if composer.page == .switcher {
            SwitchTools()
          } else if composer.page == .applications {
            LauncherTools()
          } else if composer.page == .notch {
            NotchTools()
          } else if composer.page == .trackpad {
            Button(
              studioText("Настройки трекпада", "Trackpad Settings"),
              systemImage: "arrow.up.forward.square"
            ) {
              if let url = URL(
                string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension")
              {
                NSWorkspace.shared.open(url)
              }
            }.buttonStyle(.borderless)
          } else {
            DesktopListButton(m: composer)
            Button {
              composer.showHelp = true
            } label: {
              Label(studioText("Помощь", "Help"), systemImage: "questionmark.circle")
            }
            .buttonStyle(.borderless).help(studioText("Как добавить на стол", "How to add widgets"))
          }
          #if !SPARKLE
            UpdateTools(gallery: composer.page == .library)
          #endif
        }.frame(height: 56)
      }.frame(height: 56).padding(.horizontal, 18)
      Divider()
      ZStack(alignment: .bottom) {
        switch composer.page {
        case .switcher: SwitchStudio()
        case .applications: LauncherStudio()
        case .trackpad: TrackpadStudio()
        case .notch: NotchStudio(back: composer.backFromNotch)
        case .library: Gallery(m: composer, battery: battery)
        case .battery: StudioView(model: battery)
        case .creator: ProjectEditor(m: composer, battery: battery)
        }
        if composer.removedCopy != nil {
          RemovalNotice(m: composer)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 9, y: 2)
            .frame(maxWidth: 470).padding(.bottom, 15)
        } else if !(composer.page == .battery ? battery.note : composer.toast).isEmpty {
          Text(composer.page == .battery ? battery.note : composer.toast).font(
            .callout.weight(.medium)
          ).padding(.horizontal, 17).padding(
            .vertical, 10
          )
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17)).shadow(
            color: .black.opacity(0.12), radius: 9, y: 2
          )
          .frame(maxWidth: 540).padding(.bottom, 18).allowsHitTesting(false)
        }
      }
    }
    .sheet(isPresented: $composer.showDesktopManager) { DesktopList(m: composer) }
    .sheet(isPresented: $composer.showHelp) { DesktopGuide(m: composer) }
    .onReceive(NotificationCenter.default.publisher(for: Notification.Name("ScheduleUpdated"))) {
      _ in composer.now = Date()
    }
  }
  private func navigation(width: CGFloat) -> some View {
    // Reserve the same space for editor actions on every page, including a dirty draft.
    let compact = width < 1070
    return HStack(spacing: compact ? 2 : 4) {
      tab(studioText("Галерея", "Gallery"), "square.grid.2x2", composer.page == .library) {
        composer.libraryPage()
      }
      tab(
        studioText("Окна", "Windows"), "macwindow.on.rectangle", composer.page == .switcher,
        help: studioText("Переключатель окон  ⌘3", "Window Switcher  ⌘3")
      ) {
        composer.switcherPage()
      }
      tab(
        studioText("Приложения", "Apps"), "square.grid.3x3", composer.page == .applications,
        help: studioText("Панель приложений  ⌘4", "App Launcher  ⌘4")
      ) {
        composer.applicationsPage()
      }
      tab(
        studioText("Трекпад", "Trackpad"), "hand.draw", composer.page == .trackpad,
        help: studioText("Жесты трекпада  ⌘5", "Trackpad Gestures  ⌘5")
      ) {
        composer.trackpadPage()
      }
      tab(
        studioText("Чёлка", "Notch"), "macbook.gen2", composer.page == .notch,
        help: studioText("Динамическая чёлка  ⌘6", "Dynamic Notch  ⌘6"), action: composer.notchPage)
      tab(
        width < 1160
          ? studioText("Создать", "Create") : studioText("Создать свой виджет", "Create a Widget"),
        "plus.square",
        composer.page == .creator && composer.slot.personal
          && composer.catalog[composer.slot] == nil
      ) {
        composer.create()
      }
    }.labelStyle(StudioTabLabel(compact: compact)).fixedSize()
  }
  private func tab(
    _ text: String, _ icon: String, _ active: Bool, help: String? = nil,
    action: @escaping () -> Void
  )
    -> some View
  {
    Button(action: action) {
      Label(text, systemImage: icon).font(.system(size: 13, weight: .medium)).lineLimit(1)
        .frame(height: 32)
        .foregroundStyle(active ? Color.accentColor : Color.primary)
        .background(
          active ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 10)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain).fixedSize().help(help ?? text).accessibilityLabel(text)
      .accessibilityAddTraits(active ? .isSelected : [])
  }
}
private struct StudioTabLabel: LabelStyle {
  let compact: Bool
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: compact ? 4 : 6) {
      configuration.icon
      configuration.title
    }.padding(.horizontal, compact ? 5 : 11)
  }
}

struct DesktopGuide: View {
  @ObservedObject var m: Composer
  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      Image(systemName: "macwindow.on.rectangle").font(.system(size: 32)).foregroundStyle(
        Color.accentColor)
      Text(studioText("Виджеты на рабочем столе", "Desktop Widgets")).font(.title2.bold())
      row(
        1,
        studioText(
          "Откройте макет и нажмите «На стол». Make macOS Yours сохранит его и найдёт свободное место. В галерее нажмите «+». Галочка открывает управление. Ещё одну копию можно добавить через меню «На столе».",
          "Open a layout and click Add to Desktop. Make macOS Yours saves it and finds an open spot. In Gallery, click + to add a widget or the checkmark to manage it. Use the On Desktop menu to add another copy."
        )
      )
      row(
        2,
        studioText(
          "Светлые метки по краям виджета показывают, когда он выровнен по центру рабочего стола или соседнего виджета. Рамка показывает место на сетке. Для свободного перемещения удерживайте ⌥. Правой кнопкой можно изменить размер или закрепить виджет.",
          "Light marks along the edges show when a widget aligns with the center of the desktop or another widget. The outline shows the grid position. Hold ⌥ to move freely. Right-click to resize or lock a widget."
        )
      )
      row(
        3,
        studioText(
          "Нажмите ⌘2, чтобы изменить размер, закрепить или убрать копию. Если убрали её случайно, нажмите «Вернуть». После ⌘Q виджеты Make macOS Yours скроются до следующего запуска.",
          "Press ⌘2 to resize, lock or remove a copy. Click Undo to restore a removed widget. Quitting Make macOS Yours with ⌘Q hides its widgets until the next launch."
        )
      )
      Divider()
      Text(studioText("Системные виджеты", "System Widgets")).font(.headline)
      Text(
        studioText(
          "Готовые виджеты WidgetKit можно по-прежнему добавить через меню macOS «Изменить виджеты». Они работают и после выхода из Make macOS Yours. Для живого эффекта Liquid Glass добавляйте виджеты кнопкой «На стол».",
          "Add WidgetKit widgets with Edit Widgets in macOS. They keep working after you quit Make macOS Yours. For live Liquid Glass, use Add to Desktop in the app."
        )
      ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button(studioText("Понятно", "Got It")) { m.showHelp = false }.keyboardShortcut(
          .defaultAction)
      }
    }.frame(width: 390).padding(28)
  }
  func row(_ i: Int, _ value: String) -> some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: String(i) + ".circle.fill").font(.system(size: 18)).foregroundStyle(
        .secondary)
      Text(value).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct ProjectActions: View {
  @ObservedObject var m: Composer
  var body: some View {
    HStack(spacing: 10) {
      if m.dirty {
        Text(studioText("Не сохранено", "Unsaved")).foregroundStyle(.secondary).lineLimit(1).font(
          .footnote)
      }
      ControlGroup {
        Button {
          m.undo()
        } label: {
          Image(systemName: "arrow.uturn.backward")
        }.disabled(m.history.isEmpty).help(studioText("Отменить  ⌘Z", "Undo  ⌘Z"))
        Button {
          m.redo()
        } label: {
          Image(systemName: "arrow.uturn.forward")
        }.disabled(m.future.isEmpty).help(studioText("Повторить  ⇧⌘Z", "Redo  ⇧⌘Z"))
      }.fixedSize()
      Menu {
        Button(studioText("Сохранить копию в коллекцию…", "Save Copy to Collection…")) {
          m.saveCopy()
        }
        .disabled(!m.canPlace)
        Button(studioText("Импортировать виджет…", "Import Widget…")) { m.importFile() }
        Button(studioText("Экспортировать виджет…", "Export Widget…")) { m.exportFile() }.disabled(
          !m.canPlace)
        Divider()
        Button(studioText("Очистить холст", "Clear Canvas")) {
          m.edit { $0.layers = [] }
          m.selected = nil
        }
        Button(studioText("Вернуть сохранённый виджет", "Revert to Saved Widget")) {
          m.revertDocument()
        }
        .disabled(
          !m.dirty || m.catalog[m.slot] == nil)
        if !m.slot.custom {
          Button(studioText("Вернуть исходный шаблон", "Restore Original Template")) {
            m.useTemplate(m.slot)
          }
        }
        Divider()
        RemoveFromDesktop(m: m, slot: m.slot)
        Button(studioText("Как добавить на стол", "How to add widgets")) { m.showHelp = true }
        Button(studioText("Показать виджеты на столе", "Show Desktop Widgets")) {
          m.showDesktopManager = true
        }
      } label: {
        Image(systemName: "ellipsis.circle")
      }.menuIndicator(.hidden).fixedSize().help(studioText("Действия с виджетом", "Widget Actions"))
      if m.currentCopies.isEmpty {
        Button(studioText("Сохранить", "Save")) { m.apply() }.controlSize(.large)
          .disabled(!m.canApply).help(studioText("Сохранить в галерее  ⌘S", "Save to Gallery  ⌘S"))
      } else {
        Button(studioText("Применить", "Apply")) { m.apply() }.controlSize(.large)
          .buttonStyle(.borderedProminent)
          .disabled(!m.canApply).help(
            studioText(
              "Обновить все размещённые копии макета  ⌘S",
              "Update all desktop copies of this layout  ⌘S"))
      }
      PlaceButton(m: m)
    }
  }
}

struct PreviewTile: View {
  let board: Board
  var size: CardSize = .small
  var side: CGFloat = 146
  var data = CardContent()
  @EditorState private var forecast: Forecast?
  @EditorState private var loadingWeather = false
  var body: some View {
    let dimensions = size.dimensions
    let radius = CardCorners.radius(board.cornerRadius, in: dimensions)
    BoardFace(
      board: board,
      data: CardContent(
        date: data.date, power: data.power, weather: forecast, loadingWeather: loadingWeather)
    )
    .task(id: ForecastKey(place: board.place, now: data.date)) {
      guard let city = board.place else {
        forecast = nil
        loadingWeather = false
        return
      }
      loadingWeather = true
      let result = await Forecast.load(city)
      guard !Task.isCancelled else { return }
      forecast = result
      loadingWeather = false
    }
    .frame(width: dimensions.width, height: dimensions.height)
    .background(BoardBackground(board: board, cornerRadius: radius))
    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    .scaleEffect(side / max(dimensions.width, dimensions.height)).frame(width: side, height: side)
  }
}

private struct UnitButton<Content: View>: View {
  let label: String
  var subtitle = ""
  var count = 0
  var pin: (() -> Void)?
  let action: () -> Void
  @ViewBuilder var preview: () -> Content
  @EditorState private var hover = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  var body: some View {
    VStack(spacing: 8) {
      Button(action: action) {
        preview().shadow(
          color: .black.opacity(hover ? 0.22 : 0.11), radius: hover ? 11 : 5, y: hover ? 6 : 2
        )
        .scaleEffect(hover && !reduced ? 1.025 : 1)
        .animation(reduced ? nil : .easeOut(duration: 0.13), value: hover)
        .frame(width: 146, height: 146).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel(label)
      HStack(spacing: 4) {
        Button(action: action) {
          VStack(alignment: pin == nil ? .center : .leading, spacing: 1) {
            Text(label).font(.system(size: 13, weight: .semibold)).lineLimit(1)
              .truncationMode(.tail)
            if !subtitle.isEmpty {
              Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
          }.frame(maxWidth: .infinity, alignment: pin == nil ? .center : .leading)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHidden(true).focusable(false).help(label)
        if let pin {
          Button(action: pin) {
            Image(systemName: count > 0 ? "checkmark.circle.fill" : "plus.circle")
              .font(.system(size: 17, weight: .medium))
              .foregroundStyle(count > 0 || hover ? Color.accentColor : Color.secondary)
              .frame(width: 26, height: 27).contentShape(Rectangle())
          }.buttonStyle(.plain)
            .help(
              count > 0
                ? studioText("Управлять виджетами на столе", "Manage Desktop Widgets")
                : studioText("Добавить на рабочий стол", "Add to Desktop")
            )
            .accessibilityLabel(
              (count > 0
                ? studioText("Управлять на столе, ", "Manage on desktop, ")
                : studioText("На стол, ", "Add to desktop, ")) + label)
        }
      }.frame(width: 146, height: 32)
    }
    .frame(maxWidth: .infinity).onHover { hover = $0 }
  }
}

struct Gallery: View {
  @ObservedObject var m: Composer
  @ObservedObject var battery: Studio
  @FocusState private var searching: Bool
  private let layout = [
    GridItem(.adaptive(minimum: 154, maximum: 204), spacing: 17, alignment: .top)
  ]

  var body: some View {
    let scope = m.galleryCategory
    let query = WidgetSearch(m.galleryQuery)
    let cards = m.galleryCards(in: scope, search: query)
    let batteryVisible = m.galleryBattery(in: scope, search: query)
    let copies = m.galleryCopies(in: scope, search: query)
    let empty = cards.isEmpty && !batteryVisible && copies.isEmpty
    VStack(alignment: .leading, spacing: 0) {
      header
      if empty {
        if scope == .mine && query.isEmpty {
          ContentUnavailableView {
            Label(
              studioText("Здесь будут ваши виджеты", "Your widgets will appear here"),
              systemImage: "square.grid.2x2")
          } description: {
            Text(
              studioText(
                "Начните с шаблона, создайте свой макет или импортируйте файл.",
                "Start with a template, create your own layout or import a file."))
          } actions: {
            Button(studioText("Создать свой виджет", "Create a Widget")) { m.create() }.buttonStyle(
              .borderedProminent)
            Button(studioText("Импортировать…", "Import…")) { m.importFile() }
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ContentUnavailableView {
            Label(studioText("Ничего не найдено", "No results"), systemImage: "magnifyingglass")
          } description: {
            Text(
              studioText(
                "Попробуйте другое название или выберите все категории.",
                "Try a different name or show all categories."))
          } actions: {
            Button(studioText("Показать все виджеты", "Show All Widgets")) {
              m.galleryCategory = .all
              m.galleryQuery = ""
              searching = false
            }
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      } else {
        ScrollViewReader { proxy in
          ScrollView {
            VStack(alignment: .leading, spacing: 20) {
              LazyVGrid(columns: layout, alignment: .leading, spacing: 19) {
                if (scope == .all || scope == .mine) && query.isEmpty {
                  newCard
                }
                if batteryVisible {
                  batteryCard.id("battery")
                }
                ForEach(cards) { slot in
                  item(slot).id(slot.rawValue)
                }
              }
              if !copies.isEmpty {
                Divider().padding(.vertical, 5)
                Text(studioText("Коллекция", "Collection")).font(.title2.weight(.semibold))
                LazyVGrid(columns: layout, spacing: 20) {
                  ForEach(copies, id: \.self) { id in
                    if let file = m.savedTemplates[id] {
                      UnitButton(label: file.name, action: { m.create(from: file) }) {
                        PreviewTile(
                          board: file.board(.custom1, file.preferredSize), size: file.preferredSize,
                          data: CardContent(date: m.now, power: battery.items))
                      }.contextMenu {
                        Button(studioText("Открыть как новый виджет", "Open as New Widget")) {
                          m.create(from: file)
                        }
                        Divider()
                        Button(studioText("Удалить копию…", "Delete Copy…"), role: .destructive) {
                          m.deleteCopy(id)
                        }
                      }
                    }
                  }
                }
              }
            }.padding(.horizontal, 32).padding(.top, 12).padding(.bottom, 32)
          }
          .onAppear {
            if let target = m.galleryReturn {
              proxy.scrollTo(target)
              m.galleryReturn = nil
            }
          }
          .id(m.galleryCategory.rawValue + "|" + m.galleryQuery)
        }
      }
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 13) {
        Text(studioText("Виджеты", "Widgets")).font(.system(size: 29, weight: .bold))
        Spacer()
        Button {
          m.importFile()
        } label: {
          Label(studioText("Импортировать…", "Import…"), systemImage: "square.and.arrow.down")
        }.buttonStyle(.borderless)
        HStack(spacing: 7) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField(studioText("Название или слой", "Name or layer"), text: $m.galleryQuery)
            .textFieldStyle(.plain).focused($searching)
            .onExitCommand {
              if m.galleryQuery.isEmpty { searching = false } else { m.galleryQuery = "" }
            }
          if !m.galleryQuery.isEmpty {
            Button {
              m.galleryQuery = ""
              searching = true
            } label: {
              Image(systemName: "xmark.circle.fill")
            }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(
              studioText("Очистить поиск", "Clear Search"))
          } else if !searching {
            Text("⌘F").font(.caption).foregroundStyle(.secondary)
          }
        }.padding(9).frame(width: 236)
          .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
          .onReceive(NotificationCenter.default.publisher(for: .studioFind)) { _ in searching = true
          }
      }
      Picker(studioText("Категории", "Categories"), selection: $m.galleryCategory) {
        ForEach(GalleryCategory.allCases, id: \.self) { item in
          Text(item.localizedLabel).tag(item)
        }
      }.pickerStyle(.segmented).labelsHidden().fixedSize()
    }.padding(.horizontal, 38).padding(.top, 22).padding(.bottom, 13)
  }

  private var newCard: some View {
    func start() { m.create() }
    return UnitButton(label: studioText("Создать свой виджет", "Create a Widget"), action: start) {
      ZStack {
        RoundedRectangle(cornerRadius: 27, style: .continuous).fill(Color.accentColor.opacity(0.07))
        RoundedRectangle(cornerRadius: 27, style: .continuous).strokeBorder(
          Color.accentColor.opacity(0.48), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
        Image(systemName: "plus").font(.system(size: 38, weight: .light)).foregroundStyle(
          Color.accentColor)
      }.frame(width: 146, height: 146)
    }
  }

  private func caption(_ count: Int, size: CardSize) -> String {
    if count > 1 { return studioText("На столе (\(count))", "On Desktop (\(count))") }
    if count == 1 { return studioText("На столе, ", "On desktop, ") + size.label.lowercased() }
    return size == .small ? "" : size.label
  }

  private func pin(_ slot: Slot?) {
    if m.count(slot) > 0 { m.showDesktopManager = true } else { m.placeSaved(slot) }
  }

  private var batteryCard: some View {
    let count = m.count(nil)
    let size = m.displaySize(nil)
    let d = size.dimensions
    let style = battery.saved[size]
    return UnitButton(
      label: studioText("Батареи", "Batteries"), subtitle: caption(count, size: size), count: count,
      pin: { pin(nil) },
      action: {
        m.galleryReturn = "battery"
        m.batteries(size)
      }
    ) {
      RenderedCard(
        items: style.arranged(battery.items), style: style, dimensions: d,
        scale: 146 / max(d.width, d.height))
    }.contextMenu {
      Button(studioText("Настроить", "Customize")) { m.batteries(size) }
      Button(
        count > 0
          ? studioText("Добавить ещё одну копию", "Add Another Copy")
          : studioText("На рабочий стол", "Add to Desktop")
      ) { m.placeSaved(nil) }
      RemoveFromDesktop(m: m, slot: nil)
    }
  }

  private func item(_ s: Slot) -> some View {
    let project = m.catalog[s]
    let size = m.displaySize(s)
    let count = m.count(s)
    let name = project?.name ?? s.name
    func open() {
      m.galleryReturn = s.rawValue
      m.open(s, size)
    }
    return UnitButton(
      label: name, subtitle: caption(count, size: size), count: count, pin: { pin(s) }, action: open
    ) {
      PreviewTile(
        board: project?.board(s, size) ?? Board.template(s, size), size: size,
        data: CardContent(date: m.now, power: battery.items))
    }.contextMenu {
      Button(studioText("Настроить", "Customize"), action: open)
      Button(
        count > 0
          ? studioText("Добавить ещё одну копию", "Add Another Copy")
          : studioText("На рабочий стол", "Add to Desktop")
      ) { m.placeSaved(s) }
      RemoveFromDesktop(m: m, slot: s)
      Button(studioText("Создать копию", "Duplicate")) { m.duplicate(s) }
      if s.custom {
        Divider()
        Button(studioText("Переместить в Корзину…", "Move to Trash…"), role: .destructive) {
          m.removeProject(s)
        }
      }
    }
  }
}

extension Notification.Name {
  static let studioFind = Notification.Name("StudioFind")
}
