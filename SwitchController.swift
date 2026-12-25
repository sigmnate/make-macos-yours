import ApplicationServices
import SwiftUI

private final class SwitchPanel: NSPanel {
  var key: ((NSEvent) -> Bool)?
  var usingCommand = false
  var dismiss: (() -> Void)?
  var mouseMovedInPanel: (() -> Void)?
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.type == .keyDown, event.modifierFlags.contains(.command),
      usingCommand || [13, 46].contains(event.keyCode)
    {
      return key?(event) ?? true
    }
    return super.performKeyEquivalent(with: event)
  }
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, key?(event) == true { return }
    if event.type == .mouseMoved { mouseMovedInPanel?() }
    super.sendEvent(event)
  }
  override func resignKey() {
    super.resignKey()
    dismiss?()
  }
}

@MainActor final class WindowSwitcher: ObservableObject {
  static let shared = WindowSwitcher()
  private let storage = "studio.windowSwitcher.v1"
  private let defaults: UserDefaults
  private let shortcut = SwitchShortcut()
  private let dockClicks = DockClickMonitor()
  private var dockObservation: NSKeyValueObservation?
  private var dockHealth: Task<Void, Never>?
  @Published private(set) var dockMonitoring = false
  private let scrollGuard = SwitchScrollGuard()
  private let catalog = SwitchCatalog()
  private let entrancePlayer = SwitchEntrancePlayer()
  private var preparation: Task<Void, Never>?
  private var prepared: (id: String, image: NSImage, background: SwitchCatalog.Backdrop?)?
  let gestures: SwitchGestures
  private var swipeActive = false
  private var preferredColumn: Int?
  private enum PendingMove {
    case step(Int)
    case row(Int)
  }
  private var waitingMoves: [PendingMove] = []
  @Published private(set) var options = SwitchOptions()
  @Published private(set) var warning = ""
  @Published private(set) var accessibility = false
  @Published private(set) var recording = false
  @Published private(set) var registered = false
  @Published private(set) var running = false
  @Published private(set) var selected = 0
  @Published private(set) var choices = [SwitchItem]()
  @Published private(set) var query = ""
  @Published private(set) var images: [String: NSImage] = [:]
  @Published private(set) var geometry = SwitchGeometry(
    SwitchOptions(), count: 1, available: CGSize(width: 800, height: 600))
  private var all = [SwitchItem]()
  private var panel: SwitchPanel?
  private var loading: Task<Void, Never>?
  private var captures: Task<Void, Never>?
  private var opening = false, pendingCommit = false, manual = false, pointerMoved = false
  private var steps = 0
  private var frame = CGRect.zero
  private var watching = false
  private var started = false
  private var token = UUID()

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    gestures = SwitchGestures(defaults: defaults)
    gestures.send = { [weak self] in self?.gesture($0) }
    gestures.reserveSwipe = { [weak self] in self?.scrollGuard.prime($0) }
    scrollGuard.step = { [weak self] direction in
      guard let self, self.running else { return }
      self.step(direction)
    }
    if let data = defaults.data(forKey: storage) {
      do { options = try JSONDecoder().decode(SwitchOptions.self, from: data).safe } catch {
        warning = studioText(
          "Не удалось прочитать настройки. Используются стандартные.",
          "Couldn’t read settings. Using the defaults.")
      }
    }
  }
  func checkAccess() {
    let trusted = AXIsProcessTrusted()
    let capture = CGPreflightScreenCaptureAccess()
    if accessibility != trusted { accessibility = trusted }
    if recording != capture { recording = capture }
    checkDock()
    if started && options.enabled && options.key == .commandTab {
      if !accessibility && registered {
        dismiss()
        shortcut.unregister()
        registered = false
      }
      if !registered { connect() }
    }
  }
  func openAccess(screen: Bool) {
    let granted = screen ? recording : accessibility
    if !granted {
      if screen {
        _ = CGRequestScreenCaptureAccess()
      } else {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
      }
    }
    let section = screen ? "ScreenCapture" : "Accessibility"
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + section)
    {
      NSWorkspace.shared.open(url)
    }
  }
  func start() {
    started = true
    dockHealth?.cancel()
    dockHealth = Task { [weak self] in
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(10)) } catch { return }
        guard let self, self.started else { return }
        if self.options.minimizeFromDock { self.checkDock() }
      }
    }
    dockObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
      Task { @MainActor in self?.checkDock() }
    }
    checkAccess()
    if options.key != .commandTab { connect() }
    gestures.setActive(true)
  }
  private func checkDock() {
    let enabled = started && options.minimizeFromDock && accessibility
    if !enabled { dockClicks.stop() }
    let listening = enabled && dockClicks.connect()
    if dockMonitoring != listening { dockMonitoring = listening }
  }
  func checkDevices() {
    guard started else { return }
    checkAccess()
    if gestures.needsConnection { gestures.reconnect() }
  }
  func verifyLogin() async {
    // During login the keyboard service or trackpad can appear after launchd starts us.
    for delay in [1, 2, 4, 8, 15] {
      guard
        started
          && ((options.enabled && !registered && options.key == .commandTab)
            || gestures.needsConnection)
      else { return }
      do { try await Task.sleep(for: .seconds(delay)) } catch { return }
      checkDevices()
    }
  }
  private var commandHelp: String {
    accessibility
      ? studioText(
        "Не удалось включить ⌘ Tab. Перезапустите Make macOS Yours или выберите другое сочетание.",
        "Couldn’t enable ⌘ Tab. Restart Make macOS Yours or choose a different shortcut.")
      : studioText(
        "Для ⌘ Tab разрешите «Универсальный доступ» в настройках доступа.",
        "To use ⌘ Tab, allow Accessibility access in System Settings.")
  }
  private func connect() {
    if options.enabled && !registered {
      registered = register(options.key)
      if !registered {
        warning =
          options.key == .commandTab
          ? commandHelp
          : studioText(
            "Сочетание \(options.key.localizedLabel) занято. Выберите другое.",
            "\(options.key.localizedLabel) is in use. Choose a different shortcut.")
      } else if options.key == .commandTab {
        warning = ""
      }
    }
    if registered && !watching {
      catalog.start()
      watching = true
    }
  }
  private func register(_ key: SwitchKey) -> Bool {
    shortcut.register(
      key, onStep: { [weak self] back in self?.step(back ? -1 : 1) },
      onRelease: { [weak self] in self?.release() })
  }
  func stop() {
    started = false
    dockHealth?.cancel()
    dockHealth = nil
    dockObservation = nil
    checkDock()
    gestures.setActive(false)
    stopKeyboard()
    scrollGuard.stop()
  }
  private func stopKeyboard() {
    entrancePlayer.cancel()
    dismiss()
    shortcut.unregister()
    registered = false
    if watching {
      catalog.stop()
      watching = false
    }
  }
  func set(_ value: SwitchOptions) {
    var next = value.safe
    if next.enabled != options.enabled || next.key != options.key {
      warning = ""
      dismiss()
      if !next.enabled {
        stopKeyboard()
      } else {
        started = true
        let previous = registered
        registered = register(next.key)
        if !registered && next.key == .commandTab {
          warning = commandHelp
        } else if !registered {
          let conflict = next.key.localizedLabel
          next.key = options.key
          registered = previous && register(options.key)
          next.enabled = registered
          warning =
            registered
            ? studioText(
              "\(conflict) занято. Осталось \(next.key.localizedLabel).",
              "\(conflict) is in use. Keeping \(next.key.localizedLabel).")
            : studioText(
              "\(conflict) занято. Выберите другое сочетание.",
              "\(conflict) is in use. Choose a different shortcut.")
          if !registered { stopKeyboard() }
        } else if !watching {
          catalog.start()
          watching = true
        }
      }
    }
    let changedDock = options.minimizeFromDock != next.minimizeFromDock
    options = next
    if changedDock { checkDock() }
    do { defaults.set(try JSONEncoder().encode(next), forKey: storage) } catch {
      warning = studioText(
        "Не удалось сохранить настройки переключателя.", "Couldn’t save switcher settings.")
    }
  }
  func test() {
    if running { dismiss() }
    begin(0, manual: true)
  }
  private func gesture(_ command: GestureCommand) {
    guard started, gestures.preferences.enabled, !gestures.recording,
      NSApp.modalWindow == nil, NSApp.keyWindow?.sheetParent == nil
    else { return }
    switch command {
    case .invoke(.panel):
      if running { confirmWhenReady() } else { begin(1, manual: true) }
    case .assigned: return
    case .invoke(let target):
      guard target == .next || target == .previous else { return }
      let direction = target == .next ? 1 : -1
      if running {
        step(direction)
      } else {
        begin(direction, manual: true)
        confirmWhenReady()
      }
    case .step(let direction):
      if running {
        if opening { waitingMoves.append(.step(direction)) } else { move(direction) }
      } else {
        begin(direction, manual: true)
        swipeActive = true
      }
    case .row(let direction):
      guard running else { return }
      if opening { waitingMoves.append(.row(direction)) } else { moveRow(direction, touch: true) }
    case .lift:
      if swipeActive && gestures.preferences.selectOnLift && running {
        confirmWhenReady()
      }
      swipeActive = false
    }
  }
  func step(_ direction: Int) {
    guard !gestures.capturingShortcut, !gestures.recording else { return }
    if running {
      if opening {
        pendingCommit = false
        waitingMoves.append(.step(direction))
      } else {
        move(direction)
      }
    } else {
      begin(direction, manual: false)
    }
  }
  private func begin(_ direction: Int, manual: Bool) {
    entrancePlayer.cancel()
    catalog.cancelFocus()
    if !watching {
      catalog.start()
      watching = true
    }
    checkAccess()
    self.manual = manual
    let display =
      options.cursorScreen
      ? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } : nil
    frame = (display ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1000, height: 700)
    steps = direction
    running = true
    opening = true
    gestures.panelOpen = true
    scrollGuard.begin(
      navigate: gestures.canNavigate, activation: manual ? [] : shortcut.activationFlags)
    waitingMoves.removeAll(keepingCapacity: true)
    preferredColumn = nil
    let stamp = UUID()
    token = stamp
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    let start = ContinuousClock.now
    loading = Task { [weak self] in
      guard let self else { return }
      var filters = self.options
      if !self.accessibility {
        filters.currentApp = false
        filters.includeMinimized = true
        filters.includeFullscreen = true
      }
      let entries = await self.catalog.list(filters)
      guard self.token == stamp, !Task.isCancelled else { return }
      guard NSWorkspace.shared.frontmostApplication?.processIdentifier == front else {
        self.dismiss()
        return
      }
      self.opening = false
      self.all = entries
      self.choices = entries
      self.selected = SwitchSelection.initial(
        entries, steps: self.steps, wrap: self.options.wrap)
      if !self.waitingMoves.isEmpty {
        self.layout()
        for change in self.waitingMoves {
          switch change {
          case .step(let delta): self.move(delta)
          case .row(let delta): self.moveRow(delta, touch: true)
          }
        }
        self.waitingMoves.removeAll(keepingCapacity: true)
      }
      if self.pendingCommit {
        self.commit()
        return
      }
      if !manual {
        try? await Task.sleep(
          until: start.advanced(by: .seconds(self.options.delay)), clock: .continuous)
      }
      guard self.token == stamp, !Task.isCancelled else { return }
      guard NSWorkspace.shared.frontmostApplication?.processIdentifier == front else {
        self.dismiss()
        return
      }
      self.present()
      self.fetch()
      self.prepareEntrance()
    }
  }
  func release() {
    if !manual { panel?.usingCommand = false }
    guard running && options.release && !manual else { return }
    confirmWhenReady()
  }
  private func confirmWhenReady() {
    if opening { pendingCommit = true } else { commit() }
  }
  private func layout() {
    let available = CGSize(width: frame.width * 0.91, height: frame.height * 0.82)
    geometry = SwitchGeometry(
      options, count: choices.count, available: available, searching: !query.isEmpty)
    guard let panel else { return }
    let size = CGSize(width: geometry.frame.width + 96, height: geometry.frame.height + 96)
    var y = frame.midY - size.height / 2
    if options.position == .top { y = frame.maxY - size.height - 18 }
    if options.position == .bottom { y = frame.minY + 18 }
    panel.setFrame(
      CGRect(
        x: round(frame.midX - size.width / 2), y: round(y), width: size.width, height: size.height),
      display: true)
  }
  private func present() {
    let panel = SwitchPanel(
      contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered,
      defer: false)
    self.panel = panel
    panel.title = studioText("Переключатель окон", "Window Switcher")
    panel.level = .popUpMenu
    panel.collectionBehavior = [
      .canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle, .transient,
    ]
    panel.animationBehavior = .none
    panel.backgroundColor = .clear
    panel.hidesOnDeactivate = false
    panel.isOpaque = false
    panel.hasShadow = false
    panel.isReleasedWhenClosed = false
    panel.acceptsMouseMovedEvents = true
    panel.usingCommand =
      !manual && options.key.usesCommand
      && CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand)
    panel.key = { [weak self] event in self?.handle(event) ?? false }
    panel.dismiss = { [weak self] in self?.dismiss() }
    panel.mouseMovedInPanel = { [weak self] in self?.pointerMoved = true }
    layout()
    let view = NSHostingView(rootView: SwitchOverlay(controller: self))
    view.sizingOptions = []
    panel.contentView = view
    panel.makeKeyAndOrderFront(nil)
    panel.orderFrontRegardless()
    gestures.pulse(.open)
  }
  func page(_ direction: Int) {
    pointerMoved = false
    highlight(
      SwitchSelection.page(
        selected, delta: direction, count: choices.count, capacity: geometry.capacity,
        wrap: options.wrap))
  }
  func move(_ direction: Int) {
    pointerMoved = false
    let next = SwitchSelection.next(
      selected, delta: direction, count: choices.count, wrap: options.wrap)
    if next != selected { highlight(next) }
  }
  func hover(_ index: Int) {
    if pointerMoved && options.hover { highlight(index) }
  }
  private func moveRow(_ direction: Int, touch: Bool = false) {
    guard !choices.isEmpty else { return }
    pointerMoved = false
    let column = preferredColumn ?? selected % geometry.columns
    let next = SwitchSelection.row(
      selected, delta: direction, count: choices.count,
      columns: geometry.columns, preferred: column, wrap: !touch && options.wrap)
    highlight(next, preferred: column)
  }
  private func highlight(_ index: Int, preferred: Int? = nil) {
    guard choices.indices.contains(index) else { return }
    preferredColumn = preferred
    let old = selected
    selected = index
    if old != index {
      gestures.pulse(.move)
      prepareEntrance()
    }
    if old / geometry.capacity != selected / geometry.capacity { fetch() }
  }
  private func clearEntrance() {
    preparation?.cancel()
    preparation = nil
    prepared = nil
  }
  private func prepareEntrance() {
    clearEntrance()
    guard panel != nil, recording, options.entrance.style.needsImage,
      !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
      choices.indices.contains(selected), choices[selected].windowID != nil
    else { return }
    let item = choices[selected]
    let stamp = token
    // Keep only the selected transition in memory, invisible until confirmation.
    preparation = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(65)) } catch { return }
      guard let self, self.token == stamp,
        let photo = await self.catalog.image(for: item, width: 1600),
        !Task.isCancelled, self.token == stamp, self.choices.indices.contains(self.selected),
        self.choices[self.selected].id == item.id
      else { return }
      self.prepared = (item.id, photo, nil)
      guard let number = self.panel?.windowNumber, number > 0,
        let background = await self.catalog.backdrop(for: item, excluding: CGWindowID(number)),
        !Task.isCancelled, self.token == stamp, self.prepared?.id == item.id
      else { return }
      self.prepared?.background = background
    }
  }
  private func fetch() {
    captures?.cancel()
    guard recording && options.layout == .windows, panel != nil, !choices.isEmpty else { return }
    let stamp = token
    let offset = selected / geometry.capacity * geometry.capacity
    let targets = choices.dropFirst(offset).prefix(geometry.capacity).filter {
      images[$0.id] == nil
    }.sorted { $0.id == choices[selected].id && $1.id != $0.id }
    let width = Int(geometry.tile.width * 2)
    captures = Task { [weak self] in
      guard let self else { return }
      await withTaskGroup(of: Void.self) { group in
        for (index, item) in targets.enumerated() {
          if index >= 3 { await group.next() }
          guard !Task.isCancelled, self.token == stamp else {
            group.cancelAll()
            return
          }
          group.addTask { @MainActor [weak self] in
            guard let self, !Task.isCancelled, self.token == stamp else { return }
            let image = await self.catalog.image(for: item, width: width)
            guard !Task.isCancelled, self.token == stamp else { return }
            if let image { self.images[item.id] = image }
          }
        }
      }
    }
  }
  func commit(_ index: Int? = nil) {
    let target = index ?? selected
    guard choices.indices.contains(target) else {
      dismiss()
      return
    }
    let item = choices[target]
    let settings = options.entrance
    let background = prepared?.id == item.id ? prepared?.background : nil
    let image =
      settings.style.needsImage
      ? (prepared?.id == item.id ? prepared?.image : images[item.id]) : nil
    var card: CGRect?
    if settings.style == .card, let panel {
      card = SwitchSurface(
        options: options, geometry: geometry, items: choices, selected: target, images: [:]
      ).cardFrame(in: panel.frame)
    }
    gestures.pulse(.select)
    dismiss()
    catalog.focus(item)
    entrancePlayer.play(
      item: item, from: card, settings: settings, snapshot: image, background: background)
  }
  func manage(close: Bool) {
    guard choices.indices.contains(selected), choices[selected].canManage else { return }
    let item = choices[selected]
    dismiss()
    if close { catalog.close(item) } else { catalog.minimize(item) }
  }
  func dismiss() {
    guard running else { return }
    token = UUID()
    running = false
    gestures.panelOpen = false
    scrollGuard.end()
    waitingMoves.removeAll(keepingCapacity: true)
    preferredColumn = nil
    shortcut.cancelHold()
    loading?.cancel()
    captures?.cancel()
    clearEntrance()
    loading = nil
    captures = nil
    panel?.dismiss = nil
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
    choices = []
    all = []
    catalog.clearImages()
    images = [:]
    selected = 0
    query = ""
    opening = false
    swipeActive = false
    pendingCommit = false
    manual = false
    pointerMoved = false
    if !registered && watching {
      catalog.stop()
      watching = false
    }
  }
  private func handle(_ e: NSEvent) -> Bool {
    // The held activation modifier is part of a search, even for letters W and M.
    let holdingCommand = panel?.usingCommand == true
    if !holdingCommand && e.modifierFlags.contains(.command) && !e.modifierFlags.contains(.shift) {
      switch e.keyCode {
      case 13:
        if !e.isARepeat { manage(close: true) }
        return true
      case 46:
        if !e.isARepeat { manage(close: false) }
        return true
      default: break
      }
    }
    switch e.keyCode {
    case 53: dismiss()
    case 36, 76: commit()
    case 48: move(e.modifierFlags.contains(.shift) ? -1 : 1)
    case 123: move(-1)
    case 124: move(1)
    case 125: moveRow(1)
    case 126: moveRow(-1)
    case 116: page(-1)
    case 121: page(1)
    default:
      if e.keyCode == 51 {
        if !query.isEmpty { query.removeLast() }
      } else if !e.modifierFlags.contains(.command) || holdingCommand,
        let input = e.charactersIgnoringModifiers,
        !input.isEmpty, query.count < 80,
        input.unicodeScalars.allSatisfy({
          !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value)
        })
      {
        query += input
      } else {
        return false
      }
      pointerMoved = false
      choices = SwitchSelection.matching(all, query)
      selected = 0
      preferredColumn = nil
      layout()
      fetch()
      prepareEntrance()
    }
    return true
  }
}

private struct SwitchOverlay: View {
  @ObservedObject var controller: WindowSwitcher
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    let c = controller
    SwitchSurface(
      options: c.options, geometry: c.geometry, items: c.choices, selected: c.selected,
      images: c.images, query: c.query, hover: c.hover, choose: { c.commit($0) }, move: c.page,
      minimize: { c.manage(close: false) }, close: { c.manage(close: true) }
    )
    .environment(\.colorScheme, c.options.theme.scheme ?? scheme)
    .shadow(color: .black.opacity(0.28), radius: 12, y: 6)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
