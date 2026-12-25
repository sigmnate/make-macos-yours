import SwiftUI
import UniformTypeIdentifiers

struct TrackpadStudio: View {
  @ObservedObject var gestures: SwitchGestures = WindowSwitcher.shared.gestures
  @EditorState private var editor: EditGesture?
  @EditorState private var removing: SavedGesture?
  @EditorState private var query = ""
  private var p: TrackpadPreferences { gestures.preferences }
  private var prefs: Binding<TrackpadPreferences> {
    Binding(get: { gestures.preferences }, set: gestures.update)
  }
  private struct EditGesture: Identifiable {
    let id = UUID()
    var item: SavedGesture?
  }
  private var matches: [SavedGesture] {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return p.custom.filter {
      term.isEmpty || $0.name.localizedStandardContains(term)
        || $0.title.localizedStandardContains(term)
    }
  }
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          Text(studioText("Свои жесты", "Custom Gestures")).font(.system(size: 25, weight: .bold))
          if !p.custom.isEmpty {
            Text(String(p.custom.count)).font(.title2).monospacedDigit().foregroundStyle(.secondary)
          }
          Spacer()
          if !p.custom.isEmpty { add }
        }.padding(.horizontal, 26).padding(.top, 24).padding(.bottom, 18)
        if !p.enabled {
          Label(
            studioText(
              "Жесты выключены. Записи и назначения сохранены.",
              "Gestures are off. Your recordings and actions are saved."),
            systemImage: "pause.circle"
          )
          .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 26).padding(
            .bottom, 12)
        }
        if p.custom.isEmpty {
          VStack(spacing: 16) {
            Spacer(minLength: 0)
            GestureExample()
            Text(studioText("Запишите первый жест", "Record Your First Gesture")).font(
              .title2.weight(.semibold))
            Text(
              studioText(
                "Запишите движение трёх, четырёх или пяти пальцев. Выберите, какое приложение открыть или какую команду выполнить.",
                "Move three, four, or five fingers on the trackpad. Then choose an app to open or a command to run."
              )
            )
            .multilineTextAlignment(.center).foregroundStyle(.secondary)
            .frame(maxWidth: 390).fixedSize(horizontal: false, vertical: true)
            add
            Spacer(minLength: 24)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 18)
        } else {
          if p.custom.count >= 6 || !query.isEmpty {
            HStack {
              Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
              TextField(
                studioText("Найти жест или действие", "Search gestures or actions"), text: $query
              )
              .textFieldStyle(.plain)
              if !query.isEmpty {
                Button {
                  query = ""
                } label: {
                  Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).help(
                  studioText("Очистить поиск", "Clear Search"))
              }
            }.padding(.horizontal, 10).frame(height: 32)
              .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
              .padding(.horizontal, 24).padding(.bottom, 12)
          }
          let results = matches
          if results.isEmpty {
            ContentUnavailableView.search(text: query)
          } else {
            ScrollView {
              LazyVStack(spacing: 0) {
                ForEach(results) { item in
                  if results.first?.id != item.id { Divider().padding(.leading, 94) }
                  row(item)
                }
              }
              .background(
                Color(nsColor: .controlBackgroundColor).opacity(0.55),
                in: RoundedRectangle(cornerRadius: 16)
              )
              .padding(.horizontal, 24).padding(.bottom, 20)
            }
          }
        }
      }
      Divider()
      VStack(spacing: 0) {
        HStack {
          Text(studioText("Жесты трекпада", "Trackpad Gestures")).font(.headline)
          Spacer()
          Toggle(studioText("Жесты трекпада", "Trackpad Gestures"), isOn: prefs.enabled)
            .labelsHidden().toggleStyle(.switch)
            .accessibilityIdentifier("trackpad.enable")
        }.padding(.horizontal, 20).frame(height: 62)
        Divider()
        Form {
          SwitchGestureSettings(gestures: gestures, enabled: WindowSwitcher.shared.options.enabled)
        }.formStyle(.grouped)
      }.frame(width: 368).background(Color(nsColor: .controlBackgroundColor).opacity(0.28))
    }
    .sheet(item: $editor) { edit in
      GestureRecorder(gestures: gestures, editing: edit.item)
    }
    .alert(
      studioText("Удалить жест «", "Delete gesture “") + (removing?.name ?? "")
        + studioText("»?", "”?"),
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      presenting: removing
    ) { item in
      Button(studioText("Удалить", "Delete"), role: .destructive) {
        var next = p
        next.custom.removeAll { $0.id == item.id }
        gestures.update(next)
      }
      Button(studioText("Отмена", "Cancel"), role: .cancel) {}
    }
  }
  private var add: some View {
    Button {
      query = ""
      editor = EditGesture()
    } label: {
      Label(studioText("Записать жест…", "Record Gesture…"), systemImage: "plus")
    }.buttonStyle(.borderedProminent).controlSize(.large)
      .accessibilityIdentifier("switch.gesture.record")
  }
  private func row(_ item: SavedGesture) -> some View {
    HStack(spacing: 14) {
      Button {
        editor = EditGesture(item: item)
      } label: {
        HStack(spacing: 14) {
          GesturePlot(points: item.trace.points, normalized: true)
            .frame(width: 60, height: 42).padding(4)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
          VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: item.name).font(.headline).lineLimit(3)
              .fixedSize(horizontal: false, vertical: true)
            Text(fingerDescription(item.trace.fingers)).font(.callout).foregroundStyle(.secondary)
          }
          Spacer(minLength: 0)
          HStack(spacing: 7) {
            if item.target == .application, let path = item.appPath {
              Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().scaledToFit()
                .frame(width: 22, height: 22)
            } else {
              Image(systemName: item.target.symbol).foregroundStyle(.secondary)
            }
            Text(
              verbatim: item.target == .panel
                ? studioText("Панель окон", "Window Switcher") : item.title
            )
            .lineLimit(2).truncationMode(.middle)
          }.frame(maxWidth: 172, alignment: .leading)
          Image(systemName: "pencil").foregroundStyle(.secondary)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
        .help(studioText("Изменить жест «", "Edit gesture “") + item.name + studioText("»", "”"))
        .accessibilityLabel(
          studioText("Изменить жест «", "Edit gesture “") + item.name + studioText("»", "”")
        )
        .accessibilityValue(item.title)
        .opacity(item.enabled ? 1 : 0.6)
      Toggle(
        studioText("Включить «", "Enable “") + item.name + studioText("»", "”"),
        isOn: Binding(
          get: { item.enabled },
          set: { enabled in
            var next = p
            guard let index = next.custom.firstIndex(where: { $0.id == item.id }) else { return }
            next.custom[index].enabled = enabled
            gestures.update(next)
          })
      ).toggleStyle(.switch).labelsHidden().controlSize(.small)
      Button {
        removing = item
      } label: {
        Image(systemName: "trash").frame(width: 24, height: 24).contentShape(Rectangle())
      }.buttonStyle(.borderless).foregroundStyle(.secondary)
        .help(studioText("Удалить жест", "Delete Gesture")).accessibilityLabel(
          studioText("Удалить жест «", "Delete gesture “") + item.name + studioText("»", "”"))
    }.padding(.horizontal, 16).padding(.vertical, 14)
  }
}

extension GestureTarget {
  fileprivate var symbol: String {
    switch self {
    case .panel: return "macwindow.on.rectangle"
    case .next: return "arrow.right"
    case .previous: return "arrow.left"
    case .launcher: return "square.grid.3x3.fill"
    case .spotlight: return "magnifyingglass"
    case .missionControl: return "rectangle.3.group"
    case .desktop: return "desktopcomputer"
    case .appWindows: return "macwindow"
    case .spaceLeft: return "arrow.left.to.line"
    case .spaceRight: return "arrow.right.to.line"
    case .application: return "app"
    case .shortcut: return "keyboard"
    }
  }
}

private struct GestureExample: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EditorState private var example = 0
  @EditorState private var progress = 1.0
  private var path: [CGPoint] {
    (0...64).map { n in
      let t = Double(n) / 64
      let y: Double
      switch example {
      case 1: y = t < 0.32 ? 0.55 - t : 0.23 + (t - 0.32) * 0.85
      case 2: y = 0.5 + 0.26 * sin(2 * .pi * t)
      default: y = 0.28 + 0.46 * sin(.pi * t)
      }
      return CGPoint(x: 0.16 + 0.68 * t, y: y)
    }
  }
  var body: some View {
    VStack(spacing: 14) {
      ZStack {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
          .fill(Color(nsColor: .controlBackgroundColor).gradient)
          .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.separator)
          }
          .shadow(color: .black.opacity(0.07), radius: 8, y: 5)
        GesturePlot(points: path, normalized: false, progress: progress)
      }.aspectRatio(1.58, contentMode: .fit).frame(maxWidth: 334, maxHeight: 208)
      Picker(studioText("Пример", "Preview"), selection: $example) {
        Text(studioText("Дуга", "Arc")).tag(0)
        Text(studioText("Галочка", "Checkmark")).tag(1)
        Text(studioText("Волна", "Wave")).tag(2)
      }.pickerStyle(.segmented).labelsHidden().frame(width: 248)
    }
    .task(id: example) {
      guard !reduceMotion else {
        progress = 1
        return
      }
      progress = 0.03
      try? await Task.sleep(for: .milliseconds(30))
      if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.85)) { progress = 1 } }
    }
  }
}

struct SwitchGestureSettings: View {
  @ObservedObject var gestures: SwitchGestures
  let enabled: Bool
  private var p: TrackpadPreferences { gestures.preferences }
  private var prefs: Binding<TrackpadPreferences> {
    Binding(get: { gestures.preferences }, set: gestures.update)
  }

  var body: some View {
    Section(studioText("Переключатель окон", "Window Switcher")) {
      if !enabled {
        hint(
          studioText(
            "Вызов по клавишам выключен. Жесты работают независимо.",
            "The keyboard shortcut is off. Gestures work independently."))
      }
      Group {
        Picker(studioText("Жест", "Gesture"), selection: prefs.trigger) {
          ForEach(SwitchGestureTrigger.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
        }
        if p.trigger != .custom {
          Picker(studioText("Пальцев", "Fingers"), selection: prefs.fingers) {
            ForEach(3...5, id: \.self) { Text(String($0)).tag($0) }
          }.pickerStyle(.segmented)
        }
        if p.trigger == .tap {
          hint(
            studioText(
              "Коротко коснитесь трекпада без нажатия. Повторное касание открывает выбранное окно.",
              "Tap the trackpad lightly without clicking. Tap again to open the selected window."))
        } else if p.trigger == .swipe {
          Toggle(
            studioText("Выбирать при отрыве пальцев", "Select on Lift"), isOn: prefs.selectOnLift)
          hint(
            p.custom.contains { $0.enabled && $0.trace.fingers == p.fingers }
              ? studioText(
                "Когда совпадает число пальцев, при отрыве сначала проверяются ваши жесты.",
                "If your custom gestures use the same number of fingers, they’re checked first when you lift your fingers."
              )
              : studioText(
                "Чтобы открыть панель, проведите влево или вправо.",
                "Swipe left or right to open the switcher."))
        } else if p.custom.isEmpty {
          hint(
            studioText(
              "Запишите свой жест и выберите «Панель окон».",
              "Record a gesture and choose Window Switcher."))
        }
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text(studioText("Чувствительность переходов", "Swipe Sensitivity"))
            Spacer()
            Text("\(Int((p.transitionGain * 100).rounded()))%")
              .monospacedDigit().foregroundStyle(.secondary)
          }
          Slider(value: prefs.transitionGain, in: 0.3...1.6, step: 0.05)
            .accessibilityLabel(studioText("Чувствительность переходов", "Swipe Sensitivity"))
            .accessibilityValue("\(Int((p.transitionGain * 100).rounded()))%")
            .help(
              studioText(
                "100% соответствует прежнему шагу между окнами.",
                "100% keeps the original distance between windows."))
          Text(
            studioText(
              "Чем выше значение, тем короче движение по вертикали и горизонтали.",
              "Higher values require less travel in both directions.")
          )
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if !gestures.error.isEmpty {
          Text(gestures.error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
          if gestures.needsConnection {
            Button(studioText("Подключить снова", "Reconnect")) { gestures.reconnect() }
          }
        } else {
          hint(
            studioText(
              "Ведите двумя пальцами вправо, чтобы перейти с конца ряда в начало следующего. Влево — с начала ряда в конец предыдущего.",
              "Swipe right with two fingers to move from the end of a row to the start of the next. Swipe left to move to the end of the previous row."
            )
          )
        }
      }
    }
    Section(studioText("Тактильный отклик", "Haptic Feedback")) {
      Toggle(studioText("Вибрация трекпада", "Trackpad Haptics"), isOn: prefs.haptics)
      if p.haptics {
        Picker(studioText("Отклик", "Feedback"), selection: prefs.pulse) {
          ForEach(TrackpadPulse.allCases, id: \.self) { Text($0.localizedLabel).tag($0) }
        }
        Toggle(studioText("При открытии панели", "When Opening the Switcher"), isOn: prefs.onOpen)
        Toggle(studioText("При смене карточки", "When Moving Between Cards"), isOn: prefs.onMove)
        Toggle(studioText("При выборе окна", "When Selecting a Window"), isOn: prefs.onSelect)
        Button(studioText("Проверить отклик", "Test Feedback")) { gestures.pulse(.sample) }
        hint(
          studioText(
            "Нажмите на кнопку с трекпада Force Touch. Отклик зависит от настроек macOS.",
            "Click the button with a Force Touch trackpad. Feedback depends on your macOS settings."
          ))
      }
    }
  }
  private func hint(_ message: String) -> some View {
    Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(
      horizontal: false, vertical: true)
  }
}

private func fingerDescription(_ n: Int) -> String {
  String(n) + (n == 5 ? studioText(" пальцев", " fingers") : studioText(" пальца", " fingers"))
}

struct GestureRecorder: View {
  @ObservedObject var gestures: SwitchGestures
  let editing: SavedGesture?
  @Environment(\.dismiss) private var dismiss
  @EditorState private var name: String
  @EditorState private var target: GestureTarget
  @EditorState private var appPath: String?
  @EditorState private var shortcut: GestureShortcut?
  @EditorState private var replacing = false
  @EditorState private var listener: Any?
  @EditorState private var saveFailed = false
  init(gestures: SwitchGestures, editing: SavedGesture? = nil) {
    self.gestures = gestures
    self.editing = editing
    _name = EditorState(initialValue: editing?.name ?? "")
    _target = EditorState(initialValue: editing?.target ?? .panel)
    _appPath = EditorState(initialValue: editing?.appPath)
    _shortcut = EditorState(initialValue: editing?.shortcut)
  }
  private var existing: GestureTrace? { replacing ? nil : editing?.trace }
  private var done: Bool { existing != nil || gestures.draft != nil }
  private var canSave: Bool {
    done && listener == nil && (target != .application || appPath != nil)
      && (target != .shortcut || shortcut?.valid == true)
  }
  private var suggestedName: String {
    if target == .application, let appPath {
      return URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent
    }
    if target == .shortcut, let shortcut { return shortcut.title }
    return target == .panel ? studioText("Панель окон", "Window Switcher") : target.localizedLabel
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(
        editing == nil
          ? studioText("Новый жест", "New Gesture") : studioText("Изменить жест", "Edit Gesture")
      )
      .font(.title2.bold())
      if existing == nil {
        Text(
          studioText(
            "Ведите тремя, четырьмя или пятью пальцами одновременно. Чтобы завершить запись, поднимите пальцы.",
            "Move three, four, or five fingers together. Lift your fingers to finish recording.")
        )
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      trace.frame(height: 180)
      HStack {
        if (existing == nil || saveFailed) && !gestures.guidance.isEmpty {
          Text(gestures.guidance).foregroundStyle(.orange).fixedSize(
            horizontal: false, vertical: true)
        } else if let ready = existing ?? gestures.draft {
          Label(
            studioText("Жест записан, ", "Gesture recorded, ") + fingerDescription(ready.fingers),
            systemImage: "checkmark.circle.fill"
          ).foregroundStyle(.green)
        } else if gestures.detected >= 3 {
          Label(
            studioText("Запись, ", "Recording, ") + fingerDescription(gestures.detected),
            systemImage: "record.circle")
        } else {
          Text(
            studioText(
              "Сохранится только форма жеста и число пальцев.",
              "Only the gesture shape and finger count are saved.")
          ).foregroundStyle(.secondary)
        }
        Spacer()
        Button(
          done ? studioText("Перезаписать", "Record Again") : studioText("Ещё раз", "Try Again")
        ) {
          stopListening()
          replacing = true
          saveFailed = false
          gestures.beginRecording()
        }.disabled(existing == nil && gestures.samples.isEmpty && gestures.guidance.isEmpty)
      }.font(.callout)
      Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 12) {
        GridRow {
          Text(studioText("Название", "Name"))
          TextField(
            studioText("Название жеста", "Gesture Name"), text: $name, prompt: Text(suggestedName)
          )
          .textFieldStyle(.roundedBorder).labelsHidden().disabled(listener != nil)
          .onChange(of: name) { _, value in
            if value.count > 42 { name = String(value.prefix(42)) }
          }
        }
        GridRow {
          Text(studioText("Действие", "Action"))
          Picker(studioText("Действие", "Action"), selection: $target) {
            Section("Make macOS Yours") {
              actions([.panel, .next, .previous, .launcher])
            }
            Section("macOS") {
              actions([.spotlight, .missionControl, .desktop, .appWindows, .spaceLeft, .spaceRight])
            }
            Section(studioText("Своя команда", "Custom Command")) {
              actions([.application, .shortcut])
            }
          }.labelsHidden().pickerStyle(.menu).disabled(listener != nil)
            .onChange(of: target) { _, _ in stopListening() }
        }
        if target == .application {
          GridRow {
            Text(studioText("Программа", "App"))
            HStack {
              if let path = appPath {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(
                  width: 23, height: 23)
                Text(verbatim: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)
                  .lineLimit(1).truncationMode(.middle).help(path)
              }
              Spacer()
              Button(studioText("Выбрать…", "Choose…")) { openApplicationPicker() }
            }
          }
        } else if target == .shortcut {
          GridRow {
            Text(studioText("Клавиши", "Keys"))
            HStack {
              if listener != nil {
                Text(
                  studioText("Нажмите клавишу вместе с ⌘, ⌥ или ⌃", "Press a key with ⌘, ⌥, or ⌃")
                ).font(
                  .callout)
              } else if let shortcut {
                Text(shortcut.title).font(.body.monospaced().weight(.medium))
              }
              Spacer()
              Button(
                listener != nil
                  ? studioText("Отменить", "Cancel")
                  : studioText("Записать сочетание…", "Record Shortcut…")
              ) {
                if listener == nil { startListening() } else { stopListening() }
              }
            }
          }
        }
      }.controlSize(.large)
      Divider()
      HStack {
        if !gestures.preferences.enabled && editing == nil {
          Text(
            studioText(
              "Чтобы использовать запись, включите жесты.",
              "Turn on gestures to use this recording.")
          ).font(.callout).foregroundStyle(
            .secondary)
        }
        Spacer()
        Button(studioText("Отмена", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(studioText("Сохранить", "Save")) { save() }.keyboardShortcut(.defaultAction)
          .buttonStyle(
            .borderedProminent
          ).disabled(!canSave)
      }
    }.padding(24).frame(width: 560)
      .onAppear { if existing == nil { gestures.beginRecording() } }
      .onDisappear {
        stopListening()
        gestures.endRecording()
      }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
      ) { _ in
        stopListening()
        if !done { gestures.endRecording() }
      }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      ) { _ in
        if !done && !gestures.recording { gestures.beginRecording() }
      }
  }
  private var trace: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .fill(Color(nsColor: .controlBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.separator))
      if let existing {
        GesturePlot(points: existing.points, normalized: true).padding(14)
      } else if !gestures.error.isEmpty {
        VStack(spacing: 12) {
          Text(gestures.error).multilineTextAlignment(.center)
          Button(studioText("Подключить снова", "Reconnect")) { gestures.reconnect() }
        }.padding(24)
      } else if gestures.samples.isEmpty {
        VStack(spacing: 12) {
          Image(systemName: "hand.draw").font(.system(size: 40, weight: .light))
          Text(studioText("Начните движение", "Start moving your fingers")).font(.headline)
        }.foregroundStyle(.secondary)
      } else {
        GesturePlot(points: gestures.samples, normalized: false)
      }
    }
  }
  private func actions(_ items: [GestureTarget]) -> some View {
    ForEach(items, id: \.self) { action in
      Label(
        action == .panel ? studioText("Панель окон", "Window Switcher") : action.localizedLabel,
        systemImage: action.symbol
      ).tag(
        action)
    }
  }
  private func openApplicationPicker() {
    let panel = NSOpenPanel()
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.allowedContentTypes = [.applicationBundle]
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.prompt = studioText("Выбрать", "Choose")
    guard let parent = NSApp.keyWindow else { return }
    panel.beginSheetModal(for: parent) { response in
      if response == .OK, let url = panel.url { appPath = url.path }
    }
  }
  private func save() {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? suggestedName : name
    let path = target == .application ? appPath : nil
    let chord = target == .shortcut ? shortcut : nil
    let valid: Bool
    if let editing {
      valid = gestures.assign(
        id: editing.id, name: name, target: target, appPath: path, shortcut: chord,
        replacingTrace: replacing)
    } else {
      valid = gestures.save(name: name, target: target, appPath: path, shortcut: chord)
    }
    if valid { dismiss() } else { saveFailed = true }
  }
  private func startListening() {
    guard let sheet = NSApp.keyWindow, listener == nil else { return }
    gestures.capturingShortcut = true
    listener = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak sheet] event in
      guard let sheet, NSApp.keyWindow === sheet, event.window == nil || event.window === sheet
      else { return event }
      if event.keyCode == 53 {
        stopListening()
      } else if let chord = GestureShortcut(event: event) {
        shortcut = chord
        stopListening()
      }
      return nil
    }
    if listener == nil { gestures.capturingShortcut = false }
  }
  private func stopListening() {
    if let listener { NSEvent.removeMonitor(listener) }
    listener = nil
    gestures.capturingShortcut = false
  }
}

private struct GesturePlot: View, Animatable {
  let points: [CGPoint]
  let normalized: Bool
  var progress = 1.0
  var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }
  var body: some View {
    Canvas { context, size in
      let inset: CGFloat = normalized ? 6 : 13
      let scale = min(size.width, size.height) - 2 * inset
      let samples = points.map { pt in
        if normalized {
          return CGPoint(x: size.width / 2 + pt.x * scale, y: size.height / 2 - pt.y * scale)
        }
        return CGPoint(
          x: inset + pt.x * (size.width - 2 * inset),
          y: inset + (1 - pt.y) * (size.height - 2 * inset))
      }
      guard let first = samples.first, !samples.isEmpty else { return }
      let trail = Array(samples.prefix(max(1, Int(Double(samples.count) * progress))))
      guard let last = trail.last else { return }
      var line = Path()
      line.addLines(trail)
      let accent = Color.accentColor
      context.stroke(
        line, with: .color(accent),
        style: StrokeStyle(lineWidth: normalized ? 2 : 4, lineCap: .round, lineJoin: .round))
      let radius: CGFloat = normalized ? 3 : 7
      func dot(_ p: CGPoint) -> Path {
        Path(
          ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius)
        )
      }
      context.fill(dot(first), with: .color(.primary))
      context.fill(dot(last), with: .color(accent))
    }
    .accessibilityLabel(studioText("Траектория жеста", "Gesture Path"))
  }
}
