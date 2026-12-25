import SwiftUI

enum LauncherBinding: String, Codable, CaseIterable {
  case system = "⌘ Пробел → ⌘1"
  case option = "⌥ Пробел"
  case controlOption = "⌃ ⌥ Пробел"
  case commandShift = "⌘ ⇧ Пробел"
  case none = "Без сочетания"

  var switchKey: SwitchKey? {
    switch self {
    case .option: .optionSpace
    case .controlOption: .controlOptionSpace
    case .commandShift: .commandShiftSpace
    default: nil
    }
  }
}

struct LauncherOptions: Codable, Equatable {
  var key = LauncherBinding.system
  var columns = 7
  var iconSize = 74.0
  var labels = true
  var categories = true
  var recents = true
  var theme = SwitchTheme.system
  var material = SwitchMaterial.liquid
  var color = "5479B2"
  var tint = 0.08
  var radius = 26.0
  var pins = [String]()
  var hidden = Set<String>()

  var safe: Self {
    var result = self
    result.columns = min(10, max(4, columns))
    result.iconSize = min(96, max(44, iconSize))
    result.radius = min(42, max(6, radius))
    result.tint = min(0.55, max(0, tint))
    var ids = Set<String>()
    result.pins = pins.filter { !hidden.contains($0) && ids.insert($0).inserted }
    return result
  }

  var size: CGSize {
    CGSize(
      width: max(675, min(1110, CGFloat(columns) * (iconSize + 42) + 36)),
      height: 65 + (categories ? 44 : 0) + (iconSize + (labels ? 37 : 14)) * 4.65)
  }
}

struct LauncherResults {
  let featured: [LauncherItem]
  let rest: [LauncherItem]
  var items: [LauncherItem] { featured + rest }

  init(
    items: [LauncherItem], recent: [LauncherItem], options: LauncherOptions,
    query: String, category: String?
  ) {
    let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let filter = options.categories ? category : nil
    let available = items.filter {
      !options.hidden.contains($0.id) && (filter == nil || $0.category == filter)
        && (search.isEmpty || $0.matches(search))
    }
    if !search.isEmpty || filter != nil {
      featured = []
      if search.isEmpty {
        rest = available
      } else {
        func rank(_ app: LauncherItem) -> Int {
          if app.title.localizedCaseInsensitiveCompare(search) == .orderedSame { return 0 }
          if app.title.range(
            of: search, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
          {
            return 1
          }
          return 2
        }
        rest = available.sorted { rank($0) < rank($1) }
      }
      return
    }
    let ids = options.pins + (options.recents ? recent.map(\.id) : [])
    var seen = Set<String>()
    let top = ids.compactMap { id -> LauncherItem? in
      guard seen.insert(id).inserted else { return nil }
      return available.first { $0.id == id }
    }
    featured = top
    rest = available.filter { !seen.contains($0.id) }
  }

  func moving(_ current: Int?, key: UInt16, columns: Int) -> Int? {
    let count = featured.count + rest.count
    guard count > 0 else { return nil }
    guard let i = current, i >= 0, i < count else { return 0 }
    if key == 123 { return max(0, i - 1) }
    if key == 124 { return min(count - 1, i + 1) }
    let split = featured.count
    let base = i < split ? 0 : split
    let end = i < split ? split : count
    let column = (i - base) % columns
    if key == 125 {
      let next = i - column + columns
      if next < end { return min(end - 1, next + column) }
      if end < count { return min(count - 1, end + column) }
    }
    if key == 126 {
      if i - columns >= base { return i - columns }
      if base > 0 { return min(base - 1, ((base - 1) / columns) * columns + column) }
    }
    return i
  }
}

@MainActor final class LaunchSelection: ObservableObject {
  @Published var query = "" { didSet { index = query.isEmpty ? nil : 0 } }
  @Published var category: String? { didSet { index = nil } }
  @Published var index: Int?
  @Published var error = ""
}

private final class ApplicationsPanel: NSPanel {
  var input: ((NSEvent) -> Bool)?
  var closePanel: (() -> Void)?
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, input?(event) == true { return }
    super.sendEvent(event)
  }
  override func resignKey() {
    super.resignKey()
    closePanel?()
  }
}

@MainActor final class AppLauncher: ObservableObject {
  static let shared = AppLauncher()
  private let storage = "studio.launcher.v1"
  private let defaults: UserDefaults
  private var panel: ApplicationsPanel?
  private let shortcut = SwitchShortcut()
  private let spotlight = SpotlightShortcut()
  private var started = false
  @Published private(set) var options: LauncherOptions
  @Published private(set) var registered = false
  @Published private(set) var warning = ""

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    if let data = defaults.data(forKey: storage),
      let saved = try? JSONDecoder().decode(LauncherOptions.self, from: data)
    {
      options = saved.safe
    } else {
      options = LauncherOptions()
    }
  }
  func start() {
    guard !started else { return }
    started = true
    _ = AppCatalog.shared
    bindShortcut()
  }
  func stop() {
    dismiss()
    shortcut.unregister()
    spotlight.stop()
    registered = false
    started = false
  }
  func bindShortcut() {
    guard started else { return }
    shortcut.unregister()
    spotlight.stop()
    registered = false
    warning = ""
    if options.key == .system {
      registered = spotlight.start { [weak self] in self?.toggle() }
      if !registered {
        warning = studioText(
          "Разрешите «Универсальный доступ» в разделе «Окна» или выберите другое сочетание.",
          "Allow Accessibility in Windows or choose another shortcut.")
      }
    } else if let key = options.key.switchKey {
      registered = shortcut.register(
        key, single: true, onStep: { [weak self] _ in self?.toggle() }, onRelease: {})
      if !registered {
        warning = studioText(
          "Сочетание занято. Выберите другое.", "This shortcut is in use. Choose another.")
      }
    }
  }
  func set(_ value: LauncherOptions) {
    let next = value.safe
    guard next != options else { return }
    let rebind = next.key != options.key
    do {
      let data = try JSONEncoder().encode(next)
      defaults.set(data, forKey: storage)
      options = next
      if rebind { bindShortcut() }
    } catch {
      warning = studioText(
        "Не удалось сохранить настройки панели.", "Could not save panel settings.")
    }
  }
  func dismiss() {
    guard let old = panel else { return }
    panel = nil
    old.closePanel = nil
    old.orderOut(nil)
    old.contentView = nil
  }
  func toggle() {
    if panel != nil {
      dismiss()
      return
    }
    guard NSApp.modalWindow == nil, NSApp.keyWindow?.sheetParent == nil,
      !WindowSwitcher.shared.gestures.recording
    else { return }
    WindowSwitcher.shared.dismiss()
    guard
      let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
        ?? NSScreen.main
    else { return }
    let available = screen.visibleFrame.insetBy(dx: 18, dy: 24)
    let size = CGSize(
      width: min(options.size.width, available.width),
      height: min(options.size.height, available.height))
    let rect = NSRect(
      x: round(available.midX - size.width / 2), y: round(available.midY - size.height / 2),
      width: size.width, height: size.height)
    let p = ApplicationsPanel(
      contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    p.title = studioText("Приложения Make macOS Yours", "Make macOS Yours Apps")
    p.level = .popUpMenu
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    p.backgroundColor = .clear
    p.isOpaque = false
    p.hasShadow = true
    p.hidesOnDeactivate = false
    p.isReleasedWhenClosed = false
    let state = LaunchSelection()
    AppCatalog.shared.refresh()
    p.closePanel = { [weak self] in self?.dismiss() }
    p.input = { [weak self] event in self?.handle(event, state) ?? false }
    let host = NSHostingView(
      rootView: LauncherSurface(launcher: self, state: state, preview: false))
    host.sizingOptions = []
    p.contentView = host
    panel = p
    p.makeKeyAndOrderFront(nil)
    p.orderFrontRegardless()
  }
  private func handle(_ event: NSEvent, _ state: LaunchSelection) -> Bool {
    let code = event.keyCode
    if code == 53 {
      dismiss()
      return true
    }
    if event.modifierFlags.contains(.command), code == 18 {
      state.query = ""
      state.category = nil
      return true
    }
    guard [123, 124, 125, 126, 36, 76].contains(code),
      (panel?.firstResponder as? NSTextView)?.hasMarkedText() != true
    else { return false }
    let catalog = AppCatalog.shared
    let results = LauncherResults(
      items: catalog.items, recent: catalog.recent, options: options, query: state.query,
      category: state.category)
    if code == 36 || code == 76 {
      let index = state.index ?? 0
      if results.items.indices.contains(index) { open(results.items[index], state: state) }
    } else {
      state.index = results.moving(state.index, key: code, columns: options.columns)
    }
    return true
  }
  func open(_ item: LauncherItem, state: LaunchSelection) {
    guard item.url.isFileURL, item.url.pathExtension.lowercased() == "app",
      NSWorkspace.shared.open(item.url)
    else {
      state.error = studioText(
        "Не удалось открыть «\(item.title)».", "Could not open “\(item.title)”.")
      AppCatalog.shared.refresh()
      return
    }
    dismiss()
  }
}

extension LauncherBinding {
  var localizedLabel: String {
    switch self {
    case .system: studioText(rawValue, "⌘ Space → ⌘1")
    case .option: studioText(rawValue, "⌥ Space")
    case .controlOption: studioText(rawValue, "⌃ ⌥ Space")
    case .commandShift: studioText(rawValue, "⌘ ⇧ Space")
    case .none: studioText(rawValue, "No Shortcut")
    }
  }
}
