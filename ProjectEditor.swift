import SwiftUI

struct ProjectEditor: View {
  @ObservedObject var m: Composer
  @ObservedObject var battery: Studio
  @EditorState private var weather: Forecast?
  @EditorState private var loading = false
  @EditorState private var attempt = 0
  var body: some View {
    HStack(spacing: 0) {
      LayerStack(m: m).frame(width: 207).background(
        Color(nsColor: .controlBackgroundColor).opacity(0.46))
      Divider()
      VStack(spacing: 0) {
        sizeControl
        workbench
        footer
        if m.dirty, let issue = m.draftIssue {
          HStack(spacing: 9) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            Text(studioText("«", "“") + issue.size.label + studioText("». ", "”. ") + issue.message)
              .font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            if issue.size != m.size {
              Button(studioText("Перейти", "Go")) { m.reveal(issue) }
            } else if issue.action == .add && m.canResetLayout {
              Button(studioText("Вернуть макет", "Restore Layout")) { m.resetLayout() }
            } else {
              let title =
                switch issue.action {
                case .show: studioText("Показать", "Show")
                case .link: studioText("К ссылке", "Go to Link")
                case .add: studioText("Добавить слой", "Add Layer")
                case .select: studioText("К слою", "Go to Layer")
                }
              Button(title) { m.fix(issue) }
            }
          }.padding(.horizontal, 18).padding(.bottom, 10)
        }
        Divider()
        starterStrip
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      Divider()
      Properties(m: m).frame(width: 326).background(
        Color(nsColor: .controlBackgroundColor).opacity(0.68))
    }.task(id: ForecastKey(place: m.board.place, now: m.now, attempt: attempt)) {
      if weather?.place != m.board.place { weather = nil }
      loading = false
      if let city = m.board.place {
        loading = true
        let result = await Forecast.load(city)
        guard !Task.isCancelled else { return }
        weather = result
        loading = false
      }
    }
  }
  var sizeControl: some View {
    HStack(spacing: 10) {
      Picker(
        studioText("Размер макета", "Layout Size"),
        selection: Binding(get: { m.size }, set: m.switchSize)
      ) {
        ForEach(CardSize.allCases) { s in Text(s.label).tag(s) }
      }.pickerStyle(.segmented).labelsHidden()
      if m.board.place != nil {
        if loading {
          ProgressView().controlSize(.small).frame(width: 24)
        } else {
          Button {
            attempt += 1
          } label: {
            Image(systemName: "arrow.clockwise")
          }
          .buttonStyle(.borderless).frame(width: 24)
          .accessibilityLabel(studioText("Обновить прогноз", "Refresh Forecast")).help(
            studioText("Обновить прогноз", "Refresh Forecast"))
        }
      }
    }.frame(height: 56).padding(.horizontal, 17)
  }
  var workbench: some View {
    GeometryReader { geo in
      let d = m.size.dimensions
      let fit = min((geo.size.width - 60) / d.width, (geo.size.height - 50) / d.height)
      let scale = max(0.1, min(fit, 2.18) * m.zoom)
      ZStack {
        StudioView(model: battery).canvas.contentShape(Rectangle()).onTapGesture {
          m.selected = nil
        }
        EditingSurface(
          m: m,
          data: CardContent(
            date: m.now, power: battery.items, weather: weather, loadingWeather: loading)
        )
        .frame(width: d.width * scale, height: d.height * scale)
        .shadow(color: .black.opacity(0.26), radius: 14, y: 7)
      }.frame(width: geo.size.width, height: geo.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }.padding(.horizontal, 16)
  }
  var footer: some View {
    HStack(spacing: 8) {
      Menu {
        Picker(studioText("Холст", "Canvas"), selection: $battery.canvas) {
          Text(studioText("Обои macOS", "macOS Wallpaper")).tag(0)
          Text(studioText("Графит", "Graphite")).tag(1)
          Text(studioText("Светлый", "Light")).tag(2)
          Text(studioText("Сетка", "Grid")).tag(3)
        }
      } label: {
        Label(studioText("Холст", "Canvas"), systemImage: "photo")
      }.fixedSize()
      Toggle(isOn: $m.grid) { Image(systemName: "grid") }.toggleStyle(.button).help(
        studioText("Привязка к центру и сетке 5%", "Snap to center and 5% grid"))
      Toggle(isOn: $m.previewOnly) { Image(systemName: m.previewOnly ? "eye.fill" : "eye") }
        .toggleStyle(.button).help(
          studioText("Предпросмотр без выделения", "Preview without selection"))
      Spacer(minLength: 2)
      Text("\(Int(m.size.dimensions.width)) × \(Int(m.size.dimensions.height))").foregroundStyle(
        .secondary
      ).font(.caption.monospacedDigit())
      ControlGroup {
        Button {
          m.zoom = max(0.5, m.zoom - 0.1)
        } label: {
          Image(systemName: "minus.magnifyingglass")
        }.disabled(m.zoom <= 0.5)
        Button {
          m.zoom = 1
        } label: {
          Image(systemName: "arrow.up.left.and.arrow.down.right")
        }.help(studioText("Вписать в окно", "Fit to Window"))
        Button {
          m.zoom = min(1.1, m.zoom + 0.1)
        } label: {
          Image(systemName: "plus.magnifyingglass")
        }.disabled(m.zoom >= 1.1)
      }.fixedSize()
    }.padding(.horizontal, 17).frame(height: 48)
  }
  private static let presets: [DesignFile] = ["Prism", "Quartz"].compactMap { name in
    guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
      NSLog("Studio: missing preset %@", name)
      return nil
    }
    do {
      var preset = try DesignFile.read(url)
      preset.name = studioText(preset.name, name)
      return preset
    } catch {
      NSLog("Studio: unable to read %@ (%@)", name, error.localizedDescription)
      return nil
    }
  }
  var starterStrip: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(
          m.board.layers.isEmpty
            ? studioText("Начать с шаблона", "Start from Template")
            : studioText("Шаблоны", "Templates")
        ).font(
          .system(size: 14, weight: .semibold))
        Spacer()
        Button {
          m.saveCopy()
        } label: {
          Label(studioText("В коллекцию", "Save Copy"), systemImage: "square.and.arrow.down")
        }.buttonStyle(.borderless).disabled(!m.canPlace).help(
          studioText(
            "Сохранить копию в коллекции шаблонов", "Save a copy to the template collection"))
      }.padding(.horizontal, 18)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(alignment: .top, spacing: 10) {
          ForEach(Self.presets, id: \.name) { preset in
            Button {
              m.usePreset(preset)
            } label: {
              VStack(spacing: 5) {
                PreviewTile(
                  board: preset.board(.custom1, .small), side: 67,
                  data: CardContent(date: m.now, power: battery.items))
                Text(preset.name).font(.system(size: 10.5)).frame(width: 80)
              }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(preset.name).help(
              studioText(
                "Часы и заряд с Liquid Glass. Отменить замену можно по ⌘Z.",
                "Clock and battery with Liquid Glass. Press ⌘Z to undo."))
          }
          ForEach(Slot.allCases.filter { !$0.custom }) { s in
            Button {
              m.useTemplate(s)
            } label: {
              VStack(spacing: 5) {
                PreviewTile(
                  board: Board.template(s, .small), side: 67,
                  data: CardContent(date: m.now, power: battery.items))
                Text(s.name).font(.system(size: 10.5)).frame(width: 80).lineLimit(1)
                  .minimumScaleFactor(0.8)
              }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(
              studioText(
                "Заменить макет. Можно отменить с помощью ⌘Z", "Replace layout. Press ⌘Z to undo."))
          }
        }.padding(.horizontal, 13)
      }
    }.padding(.vertical, 12).frame(height: 141)
  }
}

struct LayerStack: View {
  @ObservedObject var m: Composer
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 10) {
        Menu {
          Button(studioText("Создать свой виджет", "Create a Widget")) { m.create() }
          Section(studioText("Мои виджеты", "My Widgets")) {
            ForEach(m.projects) { s in
              Button(m.label(s)) { m.open(s, m.displaySize(s)) }
            }
          }
          Section(studioText("Галерея", "Gallery")) {
            ForEach(Slot.allCases.filter { !$0.custom }) { s in Button(s.name) { m.open(s, m.size) }
            }
          }
        } label: {
          Label(
            m.slot.personal ? studioText("Мои виджеты", "My Widgets") : m.slot.name,
            systemImage: m.slot.symbol)
        }.frame(maxWidth: .infinity)
        TextField(
          studioText("Название", "Name"),
          text: Binding(
            get: { m.doc.name },
            set: { name in
              var doc = m.doc
              doc.name = String(name.prefix(48))
              m.change(doc, key: "name")
            })
        )
        .textFieldStyle(.roundedBorder).help(
          studioText(
            "Название в галерее и списке на рабочем столе.",
            "Name in Gallery and the desktop widget list."))
        Toggle(
          studioText("Один макет для всех", "Share Layout Across Sizes"),
          isOn: Binding(
            get: { m.hasAll }, set: m.linkSizes)
        )
        .font(.system(size: 12)).help(
          studioText(
            "Если выключено, каждый размер можно настроить отдельно.",
            "Turn off to customize each size separately."))
      }.padding(14)
      Divider()
      HStack {
        Text(studioText("Слои", "Layers")).font(.system(size: 15, weight: .semibold))
        Spacer()
        Button {
          m.panelVisible.toggle()
        } label: {
          Image(systemName: "plus.circle.fill").font(.system(size: 18))
        }.buttonStyle(.borderless).help(studioText("Добавить слой  ⌘F", "Add Layer  ⌘F"))
          .accessibilityLabel(
            studioText("Добавить слой", "Add Layer")
          )
          .popover(isPresented: $m.panelVisible, arrowEdge: .trailing) { LayerPalette(m: m) }
      }.padding(.horizontal, 15).padding(.vertical, 12)
      ScrollView {
        VStack(spacing: 4) {
          ForEach(m.board.layers.reversed().map { $0 }) { p in row(p) }
          Button {
            m.selected = nil
            m.previewOnly = false
          } label: {
            HStack {
              RoundedRectangle(cornerRadius: 4).fill(Color(hex: m.board.base)).frame(
                width: 16, height: 16
              ).overlay {
                RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.5), lineWidth: 0.7)
              }
              Text(studioText("Фон", "Background"))
              Spacer()
            }.padding(.horizontal, 9).frame(height: 32).background(
              m.selected == nil ? Color.accentColor.opacity(0.15) : .clear,
              in: RoundedRectangle(cornerRadius: 8)
            ).contentShape(Rectangle())
          }.buttonStyle(.plain)
        }.padding(.horizontal, 8)
      }
      Divider()
      HStack(spacing: 14) {
        Button {
          if let p = m.layer { m.reorder(p.id, by: 1) }
        } label: {
          Image(systemName: "arrow.up")
        }.help(studioText("На слой выше", "Bring Forward")).disabled(
          m.layer == nil || m.selected == m.board.layers.last?.id)
        Button {
          if let p = m.layer { m.reorder(p.id, by: -1) }
        } label: {
          Image(systemName: "arrow.down")
        }.help(studioText("На слой ниже", "Send Backward")).disabled(
          m.layer == nil || m.selected == m.board.layers.first?.id)
        Spacer()
        Button {
          if let p = m.layer { m.copyLayer(p) }
        } label: {
          Image(systemName: "plus.square.on.square")
        }.help(studioText("Дублировать слой", "Duplicate Layer")).disabled(
          m.layer == nil || m.layer?.kind == .weather || m.board.layers.count >= 32)
        Button {
          if let p = m.layer { m.remove(p.id) }
        } label: {
          Image(systemName: "trash")
        }.help(studioText("Удалить слой", "Delete Layer")).disabled(
          m.layer == nil || m.layer?.locked == true)
      }.buttonStyle(.borderless).padding(14)
      Divider()
      VStack(alignment: .leading, spacing: 10) {
        DesktopListButton(m: m)
        if m.count(m.slot) > 0 {
          RemoveFromDesktop(m: m, slot: m.slot)
          if m.board.visible.isEmpty {
            Text(
              studioText(
                "Очистка холста меняет только макет. Чтобы снять виджет со стола, нажмите «Убрать со стола».",
                "Clearing the canvas only changes the layout. Click Remove from Desktop to take the widget off the desktop."
              )
            )
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
        } else {
          Text(
            studioText(
              "«На стол» сохранит макет и добавит его в свободное место.",
              "Add to Desktop saves the layout and places it in an open spot.")
          ).font(.caption)
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Button(studioText("Как это работает", "How It Works")) { m.showHelp = true }.buttonStyle(
          .link)
      }.padding(15)
    }
  }
  func row(_ p: Piece) -> some View {
    HStack(spacing: 6) {
      Button {
        m.selected = p.id
        m.previewOnly = false
      } label: {
        HStack(spacing: 8) {
          Image(systemName: p.kind.icon).frame(width: 16)
          Text(p.kind == .text && !p.text.isEmpty ? p.text : p.kind.label).font(
            .system(size: 12, weight: .medium)
          ).lineLimit(1)
          Spacer(minLength: 0)
        }.foregroundStyle(p.hidden ? Color.secondary : Color.primary).frame(height: 32)
          .contentShape(Rectangle())
      }.buttonStyle(.plain)
      Button {
        m.update(p.id) { $0.locked.toggle() }
      } label: {
        Image(systemName: p.locked ? "lock.fill" : "lock.open")
      }.help(
        p.locked
          ? studioText("Разблокировать", "Unlock")
          : studioText("Закрепить на холсте", "Lock on Canvas"))
      Button {
        m.update(p.id) { $0.hidden.toggle() }
      } label: {
        Image(systemName: p.hidden ? "eye.slash" : "eye")
      }.help(studioText("Показать или скрыть", "Show or Hide"))
    }.buttonStyle(.plain).padding(.horizontal, 9).frame(height: 34).background(
      m.selected == p.id ? Color.accentColor.opacity(0.15) : .clear,
      in: RoundedRectangle(cornerRadius: 8)
    )
    .contextMenu {
      Button(studioText("Дублировать", "Duplicate")) { m.copyLayer(p) }.disabled(p.kind == .weather)
      Button(p.locked ? studioText("Разблокировать", "Unlock") : studioText("Закрепить", "Pin")) {
        m.update(p.id) { $0.locked.toggle() }
      }
      Button(studioText("Удалить слой", "Delete Layer"), role: .destructive) { m.remove(p.id) }
        .disabled(
          p.locked)
    }
  }
}

struct LayerPalette: View {
  @ObservedObject var m: Composer
  @EditorState private var query = ""
  @FocusState private var focused: Bool
  private static let sections: [(String, [PieceKind])] = [
    (studioText("Основное", "Basics"), [.text, .photo, .time, .date, .symbol, .shape]),
    (studioText("Данные", "Data"), [.weather, .battery, .memory, .disk, .progress, .link]),
    (studioText("Время", "Time"), [.dial, .world, .timer, .countdown, .year, .calendar]),
    (studioText("Планы", "Agenda"), [.checklist, .agenda, .reminders]),
  ]
  private func pick(_ kind: PieceKind) {
    let slot = m.slot
    m.panelVisible = false
    DispatchQueue.main.async {
      if m.slot == slot && m.page == .creator { m.add(kind) }
    }
  }
  var body: some View {
    let search = WidgetSearch(query)
    let matches = Self.sections.flatMap { $0.1 }.filter { search.matches($0) }
    VStack(alignment: .leading, spacing: 12) {
      Text(studioText("Добавить слой", "Add Layer")).font(.title3.weight(.semibold))
      TextField(studioText("Найти слой", "Search Layers"), text: $query)
        .textFieldStyle(.roundedBorder).focused($focused)
        .onSubmit { if let first = matches.first, !search.isEmpty { pick(first) } }
        .onExitCommand {
          if query.isEmpty { m.panelVisible = false } else { query = "" }
        }
      if matches.isEmpty {
        ContentUnavailableView {
          Label(studioText("Слой не найден", "No layer found"), systemImage: "magnifyingglass")
        } actions: {
          Button(studioText("Показать все", "Show All")) {
            query = ""
            focused = true
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
            ForEach(Self.sections.indices, id: \.self) { index in
              let section = Self.sections[index]
              let list = section.1.filter { matches.contains($0) }
              if !list.isEmpty {
                Section {
                  ForEach(list) { k in
                    Button {
                      pick(k)
                    } label: {
                      HStack(spacing: 8) {
                        Image(systemName: k.icon).frame(width: 18).foregroundStyle(
                          Color.accentColor)
                        Text(k.label).lineLimit(1).minimumScaleFactor(0.83)
                        Spacer(minLength: 0)
                      }.padding(.horizontal, 8).frame(height: 32).background(
                        Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7)
                      ).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                  }
                } header: {
                  Text(section.0).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                }
              }
            }
          }.padding(.trailing, 5)
        }.id(query)
      }
    }.padding(16).frame(width: 394, height: 478).onAppear { focused = true }
  }
}

struct EditingSurface: View {
  @ObservedObject var m: Composer
  let data: CardContent
  @EditorState private var initial: Piece?
  @EditorState private var dragID = UUID()
  var body: some View {
    GeometryReader { geo in
      let size = geo.size
      let d = m.size.dimensions
      let zoom = size.width / d.width
      let scale = min(d.width, d.height) / 164
      let radius = CardCorners.radius(m.board.cornerRadius, in: d) * zoom
      let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
      ZStack {
        BoardBackground(board: m.board, cornerRadius: radius)
          .contentShape(Rectangle()).onTapGesture { m.selected = nil }
        if m.previewOnly {
          BoardFace(board: m.board, data: data).frame(width: d.width, height: d.height).scaleEffect(
            zoom
          ).frame(width: size.width, height: size.height)
        } else {
          if m.board.layers.isEmpty { starter(scale * zoom) }
          ForEach(m.board.visible) { p in
            LayerContent(piece: p, scale: scale, data: data).frame(
              width: d.width * p.w / 100, height: d.height * p.h / 100
            ).scaleEffect(zoom)
              .frame(width: size.width * p.w / 100, height: size.height * p.h / 100)
              .contentShape(Rectangle())
              .gesture(move(p, size, false), including: p.locked ? .none : .all)
              .onTapGesture { m.selected = p.id }
              .rotationEffect(.degrees(p.angle))
              .position(x: size.width * p.x / 100, y: size.height * p.y / 100)
          }
          if let p = m.layer, !p.hidden {
            if initial != nil && m.grid {
              if p.x == 50 { Rectangle().fill(.cyan).frame(width: 1).allowsHitTesting(false) }
              if p.y == 50 { Rectangle().fill(.cyan).frame(height: 1).allowsHitTesting(false) }
            }
            Rectangle().stroke(.white, lineWidth: 2.5)
              .overlay { Rectangle().stroke(Color.blue, lineWidth: 1.25) }
              .frame(width: size.width * p.w / 100, height: size.height * p.h / 100)
              .allowsHitTesting(false)
              .overlay(alignment: .bottomTrailing) {
                if !p.locked {
                  Circle().fill(.white).frame(width: 13, height: 13)
                    .overlay { Circle().stroke(.blue, lineWidth: 2) }
                    .padding(4).contentShape(Rectangle()).offset(x: 8, y: 8)
                    .gesture(move(p, size, true))
                }
              }
              .rotationEffect(.degrees(p.angle))
              .position(x: size.width * p.x / 100, y: size.height * p.y / 100)
          }
        }
      }.frame(width: size.width, height: size.height).clipShape(shape)
        .overlay {
          shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.7).allowsHitTesting(false)
        }
        .coordinateSpace(name: "workspaceCanvas")
    }
  }
  func starter(_ scale: CGFloat) -> some View {
    VStack(spacing: max(7, 10 * scale)) {
      Button {
        m.panelVisible = true
      } label: {
        VStack(spacing: 9) {
          Image(systemName: "plus.circle").font(.system(size: min(46, 26 * scale), weight: .light))
          Text(studioText("Добавить слой", "Add Layer")).font(
            .system(size: min(22, 13 * scale), weight: .medium))
        }.foregroundStyle(.white)
      }.buttonStyle(.plain)
      if scale > 1 {
        HStack(spacing: 10) {
          ForEach([PieceKind.text, .photo, .time, .symbol]) { k in
            Button {
              m.add(k)
            } label: {
              Image(systemName: k.icon).font(.system(size: 16)).frame(width: 30, height: 30)
                .foregroundStyle(.white)
            }.buttonStyle(.plain).help(k.label)
          }
        }
      }
    }
  }
  func move(_ p: Piece, _ size: CGSize, _ resize: Bool) -> some Gesture {
    DragGesture(minimumDistance: 2, coordinateSpace: .named("workspaceCanvas"))
      .onChanged { event in
        guard !p.locked else { return }
        if initial == nil {
          initial = p
          dragID = UUID()
          m.selected = p.id
        }
        let start = initial ?? p
        let translation = event.translation
        let step = m.grid && !NSEvent.modifierFlags.contains(.option) ? 5.0 : 0.1
        func snap(_ v: Double) -> Double { (v / step).rounded() * step }
        m.update(p.id, key: dragID.uuidString) { v in
          if resize {
            let angle = start.angle * .pi / 180
            let dx = translation.width * cos(angle) + translation.height * sin(angle)
            let dy = translation.height * cos(angle) - translation.width * sin(angle)
            v.w = min(140, max(2, snap(start.w + 200 * dx / size.width)))
            v.h = min(140, max(2, snap(start.h + 200 * dy / size.height)))
          } else {
            v.x = max(0, min(100, snap(start.x + 100 * translation.width / size.width)))
            v.y = max(0, min(100, snap(start.y + 100 * translation.height / size.height)))
          }
        }
      }.onEnded { _ in initial = nil }
  }
}

struct Properties: View {
  @ObservedObject var m: Composer
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Image(systemName: m.layer?.kind.icon ?? "paintpalette").foregroundStyle(Color.accentColor)
        Text(m.layer?.kind.label ?? studioText("Оформление", "Appearance")).font(
          .system(size: 15, weight: .semibold))
        Spacer()
        if m.layer != nil {
          Button(studioText("Фон", "Background")) { m.selected = nil }.buttonStyle(.borderless)
        }
      }.frame(height: 55).padding(.horizontal, 18)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if let p = m.layer {
            let binding = m.bind(p)
            if p.opacity == 0 {
              Button(studioText("Вернуть непрозрачность", "Restore Opacity")) {
                m.update(p.id) { $0.opacity = 1 }
              }
            }
            if p.hidden {
              Button(studioText("Показать скрытый слой", "Show Hidden Layer")) {
                m.update(p.id) { $0.hidden = false }
              }
            }
            DisclosureGroup(studioText("Положение и размер", "Position & Size")) {
              metrics(binding).padding(.top, 8)
            }.fontWeight(.medium)
            Divider()
            LayerInspector(
              p: binding,
              choosePhoto: {
                if let bytes = m.pickImage() { m.update(p.id) { $0.image = bytes } }
              }
            ).id(p.id)
            Divider()
            Text(studioText("Эффекты", "Effects")).font(.headline)
            slider(studioText("Непрозрачность", "Opacity"), binding.opacity, 0...1, 0.01, 100, "%")
            slider(studioText("Поворот", "Rotation"), binding.angle, -180...180, 1, 1, "°")
            Toggle(studioText("Тень", "Shadow"), isOn: binding.shadow)
          } else {
            paper
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
      }.id(m.selected)
    }
  }
  func metrics(_ p: Binding<Piece>) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(studioText("Закрепить на холсте", "Lock on Canvas")).font(.callout)
        Spacer()
        Button {
          p.locked.wrappedValue.toggle()
        } label: {
          Image(systemName: p.wrappedValue.locked ? "lock.fill" : "lock.open")
        }.buttonStyle(.borderless).help(studioText("Закрепить на холсте", "Lock on Canvas"))
      }
      Grid(horizontalSpacing: 12, verticalSpacing: 8) {
        GridRow {
          value("X", p.x, 0...100)
          value("Y", p.y, 0...100)
        }
        GridRow {
          value(studioText("Ш", "W"), p.w, 1...140)
          value(studioText("В", "H"), p.h, 1...140)
        }
      }.disabled(p.wrappedValue.locked)
      HStack {
        ControlGroup {
          ForEach(0..<3, id: \.self) { i in
            Button {
              p.x.wrappedValue =
                i == 0
                ? min(p.w.wrappedValue / 2, 50) : i == 1 ? 50 : max(100 - p.w.wrappedValue / 2, 50)
            } label: {
              Image(
                systemName: [
                  "align.horizontal.left", "align.horizontal.center", "align.horizontal.right",
                ][i])
            }
          }
        }
        ControlGroup {
          ForEach(0..<3, id: \.self) { i in
            Button {
              p.y.wrappedValue =
                i == 0
                ? min(p.h.wrappedValue / 2, 50) : i == 1 ? 50 : max(100 - p.h.wrappedValue / 2, 50)
            } label: {
              Image(
                systemName: [
                  "align.vertical.top", "align.vertical.center", "align.vertical.bottom",
                ][i])
            }
          }
        }
      }.disabled(p.wrappedValue.locked)
      Text(
        p.wrappedValue.locked
          ? studioText(
            "Положение закреплено. Нажмите на замок, чтобы перемещать слой.",
            "Position locked. Click the lock to move this layer.")
          : studioText(
            "Размер и центр слоя в процентах. Зажмите ⌥ для перемещения без привязки.",
            "Size and center in percentages. Hold ⌥ to move without snapping.")
      ).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
  func value(_ title: String, _ v: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
    let safe = Binding<Double>(
      get: { v.wrappedValue },
      set: { if $0.isFinite { v.wrappedValue = min(range.upperBound, max(range.lowerBound, $0)) } })
    return HStack(spacing: 4) {
      Text(title).font(.caption.weight(.medium)).frame(width: 14)
      TextField(title, value: safe, format: .number.precision(.fractionLength(0...1)))
        .labelsHidden().multilineTextAlignment(.trailing).textFieldStyle(.roundedBorder)
      Text("%").font(.caption).foregroundStyle(.secondary)
      Stepper(title, value: safe, in: range, step: 1).labelsHidden().controlSize(.small)
    }
  }
  func slider(
    _ title: String, _ v: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double,
    _ factor: Double, _ unit: String
  ) -> some View {
    VStack(spacing: 4) {
      HStack {
        Text(title)
        Spacer()
        Text(String(Int(round(v.wrappedValue * factor))) + unit).foregroundStyle(.secondary)
          .monospacedDigit()
      }
      Slider(value: v, in: range, step: step)
    }
  }
  var paper: some View {
    VStack(alignment: .leading, spacing: 16) {
      CornerControls(radius: m.bind(\.cornerRadius), size: m.size.dimensions)
      Divider()
      GlassControls(settings: m.bind(\.glass))
      Divider()
      HStack {
        Text(studioText("Фон виджета", "Widget Background")).font(.headline)
        Spacer(minLength: 4)
        Button {
          if let image = m.pickImage() { m.setPhotoBackground(image) }
        } label: {
          Label(
            m.photoBackground == nil
              ? studioText("Выбрать фото…", "Choose Photo…")
              : studioText("Заменить фото…", "Replace Photo…"),
            systemImage: "photo")
        }.buttonStyle(.borderless)
      }
      let d = m.size.dimensions
      let radius = CardCorners.radius(m.board.cornerRadius, in: d) * 92 / min(d.width, d.height)
      BoardBackground(board: m.board, cornerRadius: radius)
        .overlay {
          if let photo = m.photoBackground, !photo.hidden {
            LayerContent(piece: photo, scale: 1, data: CardContent()).allowsHitTesting(false)
          }
        }.frame(height: 92).clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
      if let photo = m.photoBackground {
        HStack {
          Button(
            photo.hidden
              ? studioText("Показать фото", "Show Photo") : studioText("Скрыть фото", "Hide Photo")
          ) {
            m.update(photo.id) {
              $0.hidden.toggle()
              if !$0.hidden && $0.opacity == 0 { $0.opacity = 1 }
            }
          }
          Spacer()
          Button(studioText("Убрать фото", "Remove Photo")) { m.remove(photo.id) }
            .help(
              studioText(
                "Удалить фоновое фото. Можно отменить с помощью ⌘Z.",
                "Remove background photo. Press ⌘Z to undo."))
        }.buttonStyle(.link)
        if !photo.hidden {
          slider(
            studioText("Непрозрачность фото", "Photo Opacity"), m.bind(photo).opacity, 0...1, 0.01,
            100, "%"
          )
          .help(
            studioText(
              "Уменьшите непрозрачность, чтобы проявить заливку под фото.",
              "Reduce opacity to reveal the fill beneath the photo."))
        }
      }
      Picker(studioText("Заливка", "Fill"), selection: m.bind(\.gradient)) {
        Text(studioText("Однотонный", "Solid")).tag(false)
        Text(studioText("Градиент", "Gradient")).tag(true)
      }.labelsHidden().pickerStyle(.segmented)
      TintRow(label: studioText("Основной цвет", "Primary Color"), hex: m.bind(\.base))
      if m.board.gradient {
        TintRow(label: studioText("Второй цвет", "Secondary Color"), hex: m.bind(\.second))
        slider(studioText("Направление", "Direction"), m.bind(\.angle), 0...360, 1, 1, "°")
      }
      Divider()
      Text(studioText("Палитра", "Palette")).font(.headline)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 49))], spacing: 12) {
        ForEach(
          [
            "212127222226", "EEF1F9FFFFFF", "112B30206A68", "1D3C854486EA", "47264A8B5092",
            "803B39F48B6A", "362B1F986035", "1D1D28191723", "BEC9D795ABB9", "222721415D36",
          ], id: \.self
        ) { hex in
          let a = String(hex.prefix(6))
          let b = String(hex.suffix(6))
          Button {
            m.edit {
              $0.base = a
              $0.second = b
              $0.gradient = true
            }
          } label: {
            RoundedRectangle(cornerRadius: 9).fill(
              LinearGradient(
                colors: [Color(hex: a), Color(hex: b)], startPoint: .topLeading,
                endPoint: .bottomTrailing)
            ).frame(height: 40)
          }.buttonStyle(.plain).help("#" + a + " → #" + b)
        }
      }
      Divider()
      Button(studioText("Добавить слой", "Add Layer")) { m.panelVisible = true }
    }
  }
}
