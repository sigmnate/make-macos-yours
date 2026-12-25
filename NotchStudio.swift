import SwiftUI

@MainActor final class NotchHistory: ObservableObject {
  static let shared = NotchHistory(model: NotchSettings.island)
  let model: NotchController
  @Published private var past: [NotchPreferences] = []
  @Published private var future: [NotchPreferences] = []
  private var lastChange: TimeInterval = 0
  private var lastGroup = ""
  var canUndo: Bool { !past.isEmpty }
  var canRedo: Bool { !future.isEmpty }

  init(model: NotchController) { self.model = model }

  func edit(_ next: NotchPreferences, group: String = "") {
    let old = model.preferences
    guard next != old else { return }
    let now = ProcessInfo.processInfo.systemUptime
    if group.isEmpty || group != lastGroup || now - lastChange > 0.45 {
      if past.count == 100 { past.removeFirst() }
      past.append(old)
    }
    lastGroup = group
    lastChange = now
    future.removeAll()
    model.preferences = next
  }
  func undo() {
    guard let prior = past.popLast() else { return }
    lastGroup = ""
    future.append(model.preferences)
    model.preferences = prior
  }
  func redo() {
    guard let next = future.popLast() else { return }
    lastGroup = ""
    past.append(model.preferences)
    model.preferences = next
  }
  var binding: Binding<NotchPreferences> {
    Binding(get: { self.model.preferences }, set: { self.edit($0) })
  }
  func designChange(_ block: (inout NotchDesign) -> Void, group: String = "") {
    var next = model.preferences
    var design = next.design
    block(&design)
    next.design = design
    edit(next, group: group)
  }
  func choose(_ module: NotchModule, left: Bool) {
    designChange { d in
      if left {
        if d.right == module { d.right = d.left }
        d.left = module
      } else {
        if d.left == module { d.left = d.right }
        d.right = module
      }
    }
  }
}

struct NotchTools: View {
  @ObservedObject private var model = NotchSettings.island
  @ObservedObject private var history = NotchHistory.shared
  @EditorState private var confirm = false
  var body: some View {
    HStack(spacing: 14) {
      Button(
        studioText("Отменить", "Undo"), systemImage: "arrow.uturn.backward", action: history.undo
      )
      .disabled(!history.canUndo).help(studioText("Отменить  ⌘Z", "Undo  ⌘Z"))
      Button(
        studioText("Повторить", "Redo"), systemImage: "arrow.uturn.forward", action: history.redo
      )
      .disabled(!history.canRedo).help(studioText("Повторить  ⇧⌘Z", "Redo  ⇧⌘Z"))
      Divider().frame(height: 18)
      Toggle(
        studioText("Включить", "Enable"),
        isOn: Binding(
          get: { model.preferences.enabled && (model.available || model.preferences.virtual) },
          set: { value in
            if !value && model.timer.active {
              confirm = true
              return
            }
            var p = model.preferences
            p.enabled = value
            if value && !model.available { p.virtual = true }
            history.edit(p)
          })
      ).toggleStyle(.switch).labelStyle(.titleOnly)
        .accessibilityIdentifier("notch.enable")
    }.buttonStyle(.borderless).labelStyle(.iconOnly)
      .alert(
        studioText(
          "Остановить таймер и выключить чёлку?", "Stop the timer and turn off the notch?"),
        isPresented: $confirm
      ) {
        Button(studioText("Выключить", "Turn Off"), role: .destructive) {
          history.binding.enabled.wrappedValue = false
        }
        Button(studioText("Отмена", "Cancel"), role: .cancel) {}
      }
  }
}

enum NotchPane: Int, CaseIterable {
  case layout, appearance, interaction, timer, alerts
  var name: String {
    switch self {
    case .layout: studioText("Состав", "Layout")
    case .appearance: studioText("Стиль", "Style")
    case .interaction: studioText("Отклик", "Motion")
    case .timer: studioText("Таймер", "Timer")
    case .alerts: studioText("Сигналы", "Alerts")
    }
  }
}

struct NotchStudio: View {
  let back: () -> Void
  @ObservedObject private var model = NotchSettings.island
  @ObservedObject private var history = NotchHistory.shared
  @StateObject private var profiles = NotchProfiles()
  @EditorState private var pane = NotchPane.layout
  @EditorState private var mode = NotchMode.open
  @EditorState private var wallpaper = 0
  @EditorState private var profileName = ""
  @EditorState private var savePanel = false
  @EditorState private var editingProfile: NotchProfile?
  @EditorState private var replaceSettings = false
  @EditorState private var remove: NotchProfile?
  @EditorState private var reset = false
  @EditorState private var failure = ""
  @EditorState private var replayTask: Task<Void, Never>?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var prefs: NotchPreferences { model.preferences }

  var body: some View {
    GeometryReader { proxy in
      let compact = proxy.size.height < 675
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: compact ? 12 : 18) {
          title
          canvas
          controls
          NotchCollection(
            model: model, profiles: profiles, save: save, load: apply,
            edit: { item, replace in
              editingProfile = item
              replaceSettings = replace
              profileName = item.name
              savePanel = true
            }, remove: { remove = $0 }, perform: perform, compact: compact)
        }
        .padding(.horizontal, compact ? 22 : 28).padding(.vertical, compact ? 15 : 23)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        Divider()
        NotchInspector(
          model: model, history: history, pane: $pane, mode: $mode, replay: replay,
          reset: { reset = true }
        )
        .frame(width: min(445, max(384, proxy.size.width * 0.36)))
      }
    }
    .alert(
      editingProfile == nil
        ? studioText("Сохранить профиль", "Save Profile")
        : (replaceSettings
          ? studioText("Обновить профиль", "Update Profile")
          : studioText("Переименовать профиль", "Rename Profile")), isPresented: $savePanel
    ) {
      TextField(studioText("Название", "Name"), text: $profileName)
      Button(studioText("Сохранить", "Save")) {
        perform {
          if let item = editingProfile {
            try profiles.update(
              item, name: profileName, preferences: replaceSettings ? prefs : item.preferences)
          } else {
            try profiles.save(name: profileName, preferences: prefs)
          }
        }
      }
      .disabled(profileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      Button(studioText("Отмена", "Cancel"), role: .cancel) {}
    } message: {
      if editingProfile == nil {
        Text(
          studioText(
            "Сохранятся внешний вид, действия и параметры таймера.",
            "Saves your layout, behavior and timer settings."))
      } else if replaceSettings {
        Text(
          studioText(
            "Текущие настройки заменят сохранённые в этом профиле.",
            "Replace the settings stored in this profile with the current ones."))
      }
    }
    .alert(
      studioText("Удалить профиль?", "Delete Profile?"),
      isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }),
      presenting: remove
    ) { item in
      Button(studioText("Удалить", "Delete"), role: .destructive) {
        perform { try profiles.remove(item) }
      }
      Button(studioText("Отмена", "Cancel"), role: .cancel) {}
    } message: { item in
      Text(item.name)
    }
    .alert(
      studioText("Восстановить настройки чёлки?", "Restore notch defaults?"), isPresented: $reset
    ) {
      Button(studioText("Восстановить", "Restore")) {
        var p = NotchPreferences()
        p.enabled = prefs.enabled
        p.virtual = prefs.virtual
        apply(p)
      }
      Button(studioText("Отмена", "Cancel"), role: .cancel) {}
    } message: {
      Text(
        studioText(
          "Твои профили останутся в библиотеке.", "Your saved profiles will stay in the library."))
    }
    .alert(
      studioText("Профили", "Profiles"),
      isPresented: Binding(get: { !failure.isEmpty }, set: { if !$0 { failure = "" } })
    ) {
      Button("OK") { failure = "" }
    } message: {
      Text(failure)
    }
    .onChange(of: pane) { _, next in
      replayTask?.cancel()
      mode = next == .alerts ? .toast : .open
    }
    .onDisappear { replayTask?.cancel() }
  }
  private func save() {
    editingProfile = nil
    replaceSettings = false
    profileName = ""
    savePanel = true
  }
  private func perform(_ action: () throws -> Void) {
    do { try action() } catch { failure = error.localizedDescription }
  }
  private func apply(_ value: NotchPreferences) {
    // A layout is portable across machines. Never move or disable the active panel on import.
    var next = value
    next.enabled = prefs.enabled
    next.virtual = prefs.virtual
    next.hoverOnly = prefs.hoverOnly
    history.edit(next)
    replayTask?.cancel()
    mode = .open
  }
  private var title: some View {
    HStack(spacing: 12) {
      Button(action: back) {
        Image(systemName: "chevron.backward").font(.headline).frame(width: 22, height: 26)
      }
      .buttonStyle(.borderless).help(studioText("Вернуться", "Go back")).accessibilityLabel(
        studioText("Назад", "Back"))
      VStack(alignment: .leading, spacing: 3) {
        Text(studioText("Динамическая чёлка", "Dynamic Notch")).font(
          .system(size: 23, weight: .bold)
        ).lineLimit(1)
        Text(
          !prefs.enabled || (!model.available && !prefs.virtual)
            ? studioText(
              "Выключена. Можно настроить в примере.", "Off. You can still edit the preview.")
            : (model.available
              ? studioText("Встроенный экран", "Built-in display")
              : studioText("Виртуальная панель", "Virtual panel"))
        )
        .font(.callout).foregroundStyle(.secondary)
      }
      Spacer()
      Button(action: save) {
        Label(studioText("Сохранить профиль", "Save Profile"), systemImage: "plus")
      }
      .controlSize(.large).help(
        studioText("Создать профиль из текущих настроек", "Create a profile from these settings")
      )
      .accessibilityIdentifier("notch.save")
    }
  }

  private func replay() {
    replayTask?.cancel()
    let target: NotchMode = mode == .closed ? .open : mode
    guard !reduceMotion else {
      mode = target
      return
    }
    mode = .closed
    replayTask = Task { @MainActor in
      do { try await Task.sleep(for: .seconds(prefs.design.duration + 0.13)) } catch { return }
      mode = target
    }
  }
  private var canvas: some View {
    GeometryReader { g in
      let shape =
        NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }).map {
          NotchGeometry($0, showIndicators: prefs.idleIndicators, design: prefs.design)
        }
        ?? NotchGeometry(
          frame: CGRect(x: 0, y: 0, width: 1512, height: 982), inset: 0, leftWidth: 0,
          rightWidth: 0, design: prefs.design)
      let scale = min(
        1.25, (g.size.width - 24) / 590, (g.size.height - 52) / shape.open.height)
      ZStack(alignment: .top) {
        StudioWaves(index: wallpaper)
        Rectangle().fill(Color.black.opacity(0.12)).frame(height: scale * shape.closed.height)
        NotchFace(model: model, geometry: shape, preview: true, previewMode: mode)
          .frame(width: shape.open.width, height: shape.open.height, alignment: .top)
          .animation(reduceMotion ? nil : prefs.design.animation, value: mode)
          .scaleEffect(scale, anchor: .top)
          .allowsHitTesting(false).accessibilityHidden(true)
          .frame(width: g.size.width, height: g.size.height, alignment: .top)
      }
      .overlay(alignment: .bottom) {
        HStack(spacing: 9) {
          ForEach(0..<4, id: \.self) { i in
            Button {
              wallpaper = i
            } label: {
              StudioWaves(index: i).frame(width: 35, height: 23).clipShape(
                RoundedRectangle(cornerRadius: 6)
              )
              .overlay(
                RoundedRectangle(cornerRadius: 7).inset(by: -2).stroke(
                  .white.opacity(i == wallpaper ? 1 : 0.3), lineWidth: i == wallpaper ? 2 : 1))
            }.buttonStyle(.plain).accessibilityLabel(
              studioText("Фон примера ", "Preview background ") + String(i + 1))
          }
        }.padding(.bottom, 16)
      }.frame(width: g.size.width, height: g.size.height)
      .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }.frame(minHeight: 205)
  }
  private var controls: some View {
    HStack {
      Picker(
        studioText("Пример", "Preview"),
        selection: Binding(
          get: { mode },
          set: {
            replayTask?.cancel()
            mode = $0
          })
      ) {
        Text(studioText("Свёрнута", "Closed")).tag(NotchMode.closed)
        Text(studioText("Открыта", "Open")).tag(NotchMode.open)
        Text(studioText("Уведомление", "Alert")).tag(NotchMode.toast)
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 355)
      Spacer()
      Button(action: replay) {
        Label(studioText("Повторить", "Replay"), systemImage: "arrow.clockwise")
      }
      .buttonStyle(.borderless).disabled(reduceMotion || prefs.design.duration == 0)
      .accessibilityIdentifier("notch.replay")
    }
  }
}

private struct StudioWaves: View {
  var index: Int
  private static let colors = [
    ["0C359A", "258CFE", "85E9FC", "BFF6ED", "2CC2CA", "063E67", "051A50"],
    ["342078", "6537D5", "BC8BFF", "CAE4FF", "617EFB", "1A3992", "13194E"],
    ["AD365D", "FF8463", "FFBB87", "FFF3CF", "85DCCE", "177991", "112955"],
    ["101119", "303542", "666A73", "ADA8AA", "737589", "242737", "080915"],
  ]
  var body: some View {
    Canvas { ctx, s in
      let palette = Self.colors[index].map { Color(hex: $0) }
      func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s.width, y: y * s.height) }
      func shade(_ colors: [Int], _ from: CGPoint, _ to: CGPoint) -> GraphicsContext.Shading {
        .linearGradient(
          Gradient(colors: colors.map { palette[$0] }), startPoint: from, endPoint: to)
      }
      ctx.fill(
        Path(CGRect(origin: .zero, size: s)), with: shade([0, 1, 2, 3], p(0, 0), p(0.9, 0.55)))
      func wave(
        _ y: CGFloat, _ a: CGPoint, _ b: CGPoint, _ end: CGFloat, _ colors: [Int], _ start: CGPoint,
        _ stop: CGPoint
      ) {
        var path = Path()
        path.move(to: p(0, y))
        path.addCurve(to: p(1, end), control1: a, control2: b)
        path.addLine(to: p(1, 1))
        path.addLine(to: p(0, 1))
        path.closeSubpath()
        ctx.fill(path, with: shade(colors, start, stop))
      }
      wave(0.26, p(0.46, 0.45), p(0.45, -0.36), 1.42, [0, 1, 2, 3], p(0.2, 0.28), p(0.55, 0.92))
      wave(0.31, p(0.38, 0.74), p(0.73, -0.45), 1.02, [1, 2, 3, 4], p(0.36, 0.18), p(0.62, 0.72))
      wave(0.73, p(0.21, 0.03), p(0.66, 1.23), 0.07, [3, 4, 5], p(0.48, 0.5), p(0.68, 0.88))
      wave(0.49, p(0.36, 0.64), p(0.46, 1.77), 0.42, [4, 5, 6], p(0.14, 0.57), p(0.46, 1.25))
    }
  }
}

private struct NotchCollection: View {
  @ObservedObject var model: NotchController
  @ObservedObject var profiles: NotchProfiles
  let save: () -> Void
  let load: (NotchPreferences) -> Void
  let edit: (NotchProfile, Bool) -> Void
  let remove: (NotchProfile) -> Void
  let perform: (() throws -> Void) -> Void
  let compact: Bool
  @EditorState private var personal = false
  var body: some View {
    VStack(alignment: .leading, spacing: compact ? 8 : 12) {
      HStack(spacing: 14) {
        Button(studioText("Готовые стили", "Presets")) { personal = false }
          .foregroundStyle(personal ? Color.secondary : Color.primary)
        Button(
          studioText("Мои профили", "My Profiles")
            + (profiles.items.isEmpty ? "" : "  \(profiles.items.count)")
        ) { personal = true }
        .foregroundStyle(personal ? Color.primary : Color.secondary)
        Spacer()
        Button {
          perform { try profiles.importProfile() }
        } label: {
          Label(studioText("Импорт", "Import"), systemImage: "square.and.arrow.down")
        }.font(.callout).foregroundStyle(Color.accentColor)
      }.font(.headline).buttonStyle(.plain)
      if personal {
        if let issue = profiles.loadIssue {
          Text(issue).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if profiles.items.isEmpty {
          VStack(spacing: 10) {
            Text(
              studioText(
                "Сохрани текущий вариант, чтобы вернуться к нему позже.",
                "Save your current setup to use it again later.")
            )
            .foregroundStyle(.secondary)
            Button(studioText("Сохранить профиль", "Save Profile"), action: save)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ScrollView {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
              ForEach(profiles.items) { item in
                HStack(spacing: 6) {
                  Button {
                    load(item.preferences)
                  } label: {
                    HStack {
                      Image(systemName: item.preferences.design.left.symbol)
                        .foregroundStyle(item.preferences.tint).frame(width: 32, height: 32)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 10))
                      VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).fontWeight(.medium).lineLimit(1)
                        Text(
                          item.preferences.design.left.title + " + "
                            + item.preferences.design.right.title
                        )
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                      }
                      Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                  }.buttonStyle(.plain).help(item.name)
                  Menu {
                    Button(
                      studioText("Обновить из текущих настроек…", "Update from Current Settings…"),
                      systemImage: "arrow.triangle.2.circlepath"
                    ) { edit(item, true) }
                    Button(studioText("Переименовать…", "Rename…"), systemImage: "pencil") {
                      edit(item, false)
                    }
                    Divider()
                    Button(
                      studioText("Экспортировать…", "Export…"), systemImage: "square.and.arrow.up"
                    ) {
                      perform { try profiles.export(item) }
                    }
                    Button(
                      studioText("Удалить…", "Delete…"), systemImage: "trash", role: .destructive
                    ) { remove(item) }
                  } label: {
                    Image(systemName: "ellipsis.circle")
                  }
                  .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                  .accessibilityLabel(
                    studioText("Действия с профилем ", "Actions for ") + item.name)
                }.padding(10).frame(height: compact ? 54 : 62).background(
                  .quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 13))
              }
            }
          }
        }
      } else {
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 3), spacing: 9
        ) {
          ForEach(NotchDesign.presets.indices, id: \.self) { index in
            tile(index)
          }
        }
      }
    }.frame(height: compact ? 150 : 181, alignment: .top)
      .onChange(of: profiles.items.count) { previous, new in if new > previous { personal = true } }
  }
  private func tile(_ index: Int) -> some View {
    let p = NotchDesign.presets[index]
    let selected =
      model.preferences.design == p.design && (index != 0 || model.preferences.accent == 0)
    let color = p.design.customTint ?? Color(hex: "78CAFF")
    return Button {
      var copy = model.preferences
      copy.design = p.design
      copy.accent = 0
      load(copy)
    } label: {
      HStack(spacing: 9) {
        Image(systemName: p.symbol).font(.system(size: 16, weight: .semibold))
          .foregroundStyle(color).frame(width: 32, height: 32)
          .background(.black, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        VStack(alignment: .leading, spacing: 3) {
          Text(p.name).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.79)
          Text(p.design.left.title + " + " + p.design.right.title).lineLimit(1)
            .font(.caption).foregroundStyle(.secondary).minimumScaleFactor(0.83)
        }
        Spacer(minLength: 0)
      }.padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: compact ? 54 : 65)
        .background(
          selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05),
          in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(
            Color.accentColor.opacity(selected ? 0.85 : 0), lineWidth: 1.4)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier("notch.style.\(index)")
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
