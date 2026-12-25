import AppKit
import SwiftUI
import WidgetKit

#if SPARKLE
  import Sparkle
#endif

@main @MainActor
struct Host {
  static func main() {
    let args = CommandLine.arguments.dropFirst()
    #if !SPARKLE
      if args.first == UpdateStage.handoffFlag {
        exit(UpdateStage.complete(Array(args)) ? EXIT_SUCCESS : EXIT_FAILURE)
      }
    #endif
    if args.count == 1, let flag = args.first,
      ["--studio-enable-login", "--studio-disable-login"].contains(flag)
    {
      let login = SwitchLogin.shared
      let enable = flag == "--studio-enable-login"
      login.set(enable)
      guard login.error.isEmpty, login.enabled == enable else {
        FileHandle.standardError.write(Data((login.error + "\n").utf8))
        exit(EXIT_FAILURE)
      }
      print(
        enable
          ? studioText("Автозапуск Make macOS Yours включён", "Make macOS Yours will open at login")
          : studioText(
            "Автозапуск Make macOS Yours выключен", "Make macOS Yours will no longer open at login")
      )
      return
    }
    let background = args.contains(StudioLoginAgent.backgroundFlag)
    if background, let id = Bundle.main.bundleIdentifier,
      NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
        $0.processIdentifier != getpid() && !$0.isTerminated
          && $0.bundleURL == Bundle.main.bundleURL
      })
    {
      return
    }
    let app = NSApplication.shared
    app.setActivationPolicy(background ? .accessory : .regular)
    let delegate = PowerDelegate()
    delegate.backgroundLaunch = background
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
}

@MainActor
final class PowerDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
  let studio = Studio()
  lazy var composer = Composer(battery: studio)
  var pending: URL?
  var window: NSWindow?
  var lastSize = NSSize(width: 1240, height: 800)
  var timer: Timer?
  private var accessoryUpdates: [CFRunLoopSource] = []
  var backgroundLaunch = false
  private var launched = false
  private var statusItem: NSStatusItem?

  #if SPARKLE
    private lazy var updates = SPUStandardUpdaterController(
      startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
  #endif
  func applicationDidFinishLaunching(_ notification: Notification) {
    StudioFonts.registerFonts()
    let defaults = UserDefaults.standard
    let welcome =
      !defaults.bool(forKey: "studio.welcomeSeen")
      && defaults.object(forKey: "studio.windowSwitcher.v1") == nil
    configureMenus()
    NativeCharge.refresh { [weak self] in
      self?.studio.observePower()
      self?.studio.refreshPower()
    }
    NotchSettings.onOpen = { [weak self] in
      self?.presentStudio()
      self?.composer.notchPage()
    }
    NotchSettings.start()
    WindowSwitcher.shared.start()
    AppLauncher.shared.start()
    studio.onSwitch = { [weak self] edit in
      if edit { self?.composer.batteries() }
      self?.show(edit)
    }
    composer.desktop.activate = { [weak self] in self?.presentStudio() }
    studio.onApplied = { [weak self] in self?.composer.desktop.refresh(nil) }
    studio.onPowerChange = { [weak self] needsTimeline in
      self?.composer.desktop.refresh(nil)
      if needsTimeline && self?.studio.linked == true {
        WidgetCenter.shared.reloadTimelines(ofKind: "UbersichtCharge")
      }
    }
    accessoryUpdates = AccessoryPower.observe { _ in
      Task { @MainActor in
        (NSApp.delegate as? PowerDelegate)?.studio.refreshPower()
      }
    }
    composer.desktop.restore()
    NotificationCenter.default.addObserver(
      self, selector: #selector(schedulesChanged), name: Notification.Name("ScheduleUpdated"),
      object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(recheck), name: NSWorkspace.didWakeNotification, object: nil)
    launched = true
    if let pending {
      route(pending)
      self.pending = nil
    } else if backgroundLaunch {
      enterBackground()
      Task { await WindowSwitcher.shared.verifyLogin() }
    } else {
      show(true)
      if welcome { showWelcome() }
    }
    if !backgroundLaunch { defaults.set(true, forKey: "studio.welcomeSeen") }
    #if !SPARKLE
      StudioUpdates.shared.start()
    #endif
    ScheduleSync.refresh()
    WidgetCenter.shared.reloadTimelines(ofKind: "UbersichtCharge")
    scheduleRefresh()
  }
  func applicationWillTerminate(_ notification: Notification) {
    removeStatusItem()
    NotchSettings.onOpen = nil
    NotchSettings.stop()
    AppLauncher.shared.stop()
    WindowSwitcher.shared.stop()
    for source in accessoryUpdates { CFRunLoopSourceInvalidate(source) }
  }
  private func enterBackground() {
    guard backgroundLaunch, statusItem == nil, window?.isVisible != true else { return }
    if NSApp.activationPolicy() != .accessory { NSApp.setActivationPolicy(.accessory) }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let title = "Make macOS Yours"
    item.button?.image = NSImage(
      systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: title)
    item.button?.toolTip = title
    let menu = NSMenu()
    menu.autoenablesItems = false
    menu.addItem(
      withTitle: studioText("Открыть Make macOS Yours", "Open Make macOS Yours"),
      action: #selector(presentStudio), keyEquivalent: ""
    )
    .target = self
    menu.addItem(
      withTitle: studioText("Переключатель окон…", "Window Switcher…"),
      action: #selector(windowSwitching),
      keyEquivalent: ""
    )
    .target = self
    menu.addItem(
      withTitle: studioText("Показать приложения", "Show Applications"),
      action: #selector(openApplications),
      keyEquivalent: ""
    ).target = self
    menu.addItem(
      withTitle: studioText("Жесты трекпада…", "Trackpad Gestures…"), action: #selector(trackpad),
      keyEquivalent: ""
    )
    .target = self
    menu.addItem(
      withTitle: studioText("Настройки чёлки…", "Notch Settings…"), action: #selector(notch),
      keyEquivalent: ""
    )
    .target = self
    #if !SPARKLE
      menu.addItem(
        withTitle: studioText("Обновления…", "Updates…"), action: #selector(showUpdates),
        keyEquivalent: ""
      ).target = self
    #endif
    menu.addItem(.separator())
    menu.addItem(
      withTitle: studioText("Завершить Make macOS Yours", "Quit Make macOS Yours"),
      action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: ""
    ).target = NSApp
    item.menu = menu
    statusItem = item
  }
  private func removeStatusItem() {
    if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
    statusItem = nil
  }
  private func enterForeground() {
    if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    removeStatusItem()
  }
  private func scheduleRefresh() {
    timer?.invalidate()
    let interval = 60 - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60) + 0.12
    timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
      Task { @MainActor in
        self?.update()
        self?.scheduleRefresh()
      }
    }
  }
  private func update() {
    NativeCharge.refresh()
    studio.refresh()
    composer.now = Date()
    composer.desktop.checkAvailableSpace()
    composer.desktop.tick()
    ScheduleSync.refresh()
  }
  @objc func schedulesChanged() { composer.desktop.tick() }
  @objc func recheck() {
    WindowSwitcher.shared.checkDevices()
    update()
    composer.desktop.reconcile()
    scheduleRefresh()
  }
  func applicationDidChangeScreenParameters(_ notification: Notification) {
    WindowSwitcher.shared.dismiss()
    composer.desktop.reconcile()
  }
  @objc private func presentStudio() {
    enterForeground()
    if let window, studio.editor {
      if window.isMiniaturized { window.deminiaturize(nil) }
      window.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
    } else {
      show(true)
    }
  }
  func applicationDidResignActive(_ notification: Notification) {
    composer.desktop.cancelDrag()
  }
  func applicationDidBecomeActive(_ notification: Notification) {
    WindowSwitcher.shared.checkDevices()
    if AppLauncher.shared.options.key == .system && !AppLauncher.shared.registered {
      AppLauncher.shared.bindShortcut()
    }
    studio.refresh()
    composer.now = Date()
    composer.desktop.checkAvailableSpace()
  }
  func application(_ application: NSApplication, open urls: [URL]) {
    guard let url = urls.first, url.scheme == "ubcharge", ["edit", "open"].contains(url.host ?? "")
    else { return }
    if launched { route(url) } else { pending = url }
  }
  func route(_ url: URL) {
    enterForeground()
    let family = CardSize(rawValue: url.lastPathComponent) ?? .small
    if url.host == "edit", url.pathComponents.count == 3,
      let s = Slot(rawValue: url.pathComponents[1])
    {
      if window == nil || !studio.editor { show(true) }
      composer.open(s, family)
    } else if !studio.editor {
      studio.size = family
      show(false)
    } else {
      composer.batteries(family)
    }
    if window == nil { show(true) }
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    presentStudio()
    return true
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    !NotchSettings.enabled && composer.placements.isEmpty && !WindowSwitcher.shared.registered
      && !WindowSwitcher.shared.dockMonitoring
      && !WindowSwitcher.shared.gestures.preferences.enabled && !AppLauncher.shared.registered
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    #if SPARKLE
      return composer.exit() ? .terminateNow : .terminateCancel
    #else
      let updating = StudioUpdates.shared.status == .restarting
      let sheetOpen = window?.attachedSheet != nil || NSApp.modalWindow != nil
      let approved = !(updating && sheetOpen) && composer.exit()
      let background = NSApp.activationPolicy() == .accessory
      return StudioUpdates.shared.allowTermination(approved: approved, background: background)
        ? .terminateNow : .terminateCancel
    #endif
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool { composer.exit() }
  func windowWillClose(_ notification: Notification) {
    guard backgroundLaunch, notification.object as? NSWindow === window else { return }
    DispatchQueue.main.async { [weak self] in self?.enterBackground() }
  }

  func show(_ editor: Bool) {
    enterForeground()
    let w: NSWindow
    if let old = window {
      w = old
      if studio.editor { lastSize = w.contentLayoutRect.size }
    } else {
      w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 456, height: 245),
        styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
      w.title = "Make macOS Yours"
      w.titlebarAppearsTransparent = true
      w.isReleasedWhenClosed = false
      w.delegate = self
      w.tabbingMode = .disallowed
      window = w
    }
    studio.editor = editor
    studio.note = ""
    studio.fontPicker = false
    studio.refresh()
    w.contentView = nil
    w.contentMinSize = NSSize(width: 400, height: 180)
    w.contentMaxSize = NSSize(width: 3200, height: 2200)
    let screen = w.screen ?? NSScreen.main
    let area = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 850)
    if editor {
      w.styleMask.insert(.resizable)
      w.contentMinSize = NSSize(width: 1000, height: 635)
      w.setContentSize(
        NSSize(
          width: min(area.width - 38, lastSize.width),
          height: min(area.height - 56, lastSize.height)))
      let host = NSHostingView(rootView: WorkspaceView(composer: composer, battery: studio))
      host.sizingOptions = []
      w.contentView = host
    } else {
      w.styleMask.remove(.resizable)
      w.setContentSize(NSSize(width: 456, height: 248))
      let host = NSHostingView(rootView: StatusView(model: studio))
      host.sizingOptions = []
      w.contentView = host
    }
    w.setFrameOrigin(
      NSPoint(x: round(area.midX - w.frame.width / 2), y: round(area.midY - w.frame.height / 2)))
    w.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  @objc func placeCurrent() {
    guard studio.editor && (composer.page == .battery || composer.page == .creator) else { return }
    if composer.currentCopies.isEmpty { composer.placeCurrent() } else { desktopList() }
  }
  @objc func desktopList() {
    presentStudio()
    composer.showDesktopManager = true
  }
  @objc func apply() { composer.apply() }
  private var fieldUndo: UndoManager? {
    (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager
  }
  @objc func undoChange() {
    if let manager = fieldUndo, manager.canUndo {
      manager.undo()
    } else if composer.page == .notch {
      NotchHistory.shared.undo()
    } else {
      composer.undo()
    }
  }
  @objc func redoChange() {
    if let manager = fieldUndo, manager.canRedo {
      manager.redo()
    } else if composer.page == .notch {
      NotchHistory.shared.redo()
    } else {
      composer.redo()
    }
  }
  @objc func customize() {
    presentStudio()
    composer.batteries()
  }
  @objc func findInStudio() {
    switch composer.page {
    case .library: NotificationCenter.default.post(name: .studioFind, object: nil)
    case .creator: composer.panelVisible = true
    case .battery, .switcher, .applications, .trackpad, .notch: break
    }
  }
  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    let editor = studio.editor && window?.isKeyWindow == true
    let project = editor && composer.page == .creator
    let power = editor && composer.page == .battery
    if item.action == #selector(undoChange), fieldUndo?.canUndo == true { return true }
    if item.action == #selector(redoChange), fieldUndo?.canRedo == true { return true }
    guard window?.attachedSheet == nil, NSApp.modalWindow == nil,
      !composer.showHelp, !composer.showDesktopManager
    else { return false }
    switch item.action {
    case #selector(undoChange):
      if editor && composer.page == .notch { return NotchHistory.shared.canUndo }
      return (project && !composer.history.isEmpty) || (power && !studio.history.isEmpty)
    case #selector(redoChange):
      if editor && composer.page == .notch { return NotchHistory.shared.canRedo }
      return (project && !composer.future.isEmpty) || (power && !studio.future.isEmpty)
    case #selector(findInStudio):
      item.title =
        project
        ? studioText("Найти и добавить слой…", "Find and Add Layer…")
        : studioText("Поиск виджетов", "Find Widgets")
      return project || (editor && composer.page == .library)
    case #selector(placeCurrent):
      let added = !composer.currentCopies.isEmpty
      item.title =
        added && (project || power)
        ? studioText("Управлять на столе…", "Manage on Desktop…")
        : studioText("Добавить на рабочий стол", "Add to Desktop")
      return (project || power) && (added || composer.canPlace)
    case #selector(apply):
      item.title =
        project && composer.currentCopies.isEmpty
        ? studioText("Сохранить", "Save") : studioText("Применить", "Apply")
      return (project && composer.canApply) || (power && studio.dirty)
    default: return NSApp.keyWindow == nil || window?.isKeyWindow == true
    }
  }
  @objc func newCard() {
    presentStudio()
    composer.create()
  }
  @objc func windowSwitching() {
    presentStudio()
    composer.switcherPage()
  }
  @objc func openApplications() { AppLauncher.shared.toggle() }
  @objc func applicationSettings() {
    presentStudio()
    composer.applicationsPage()
  }
  @objc func trackpad() {
    presentStudio()
    composer.trackpadPage()
  }
  @objc func notch() { NotchSettings.open() }
  #if !SPARKLE
    @objc private func showUpdates() {
      presentStudio()
      StudioUpdates.shared.open()
    }
  #endif
  @objc func gallery() {
    presentStudio()
    composer.libraryPage()
  }
  @objc private func showWelcome() {
    presentStudio()
    guard let window, window.attachedSheet == nil else { return }
    let sheet = NSPanel(
      contentViewController: NSHostingController(
        rootView: Welcome { [weak window] in
          if let window, let child = window.attachedSheet { window.endSheet(child) }
        }))
    sheet.styleMask = [.titled, .fullSizeContentView]
    sheet.titlebarAppearsTransparent = true
    sheet.titleVisibility = .hidden
    window.beginSheet(sheet)
  }
  private func configureMenus() {
    let root = NSMenu()
    let app = NSMenu()
    root.addItem(withTitle: "Make macOS Yours", action: nil, keyEquivalent: "").submenu = app
    app.addItem(
      withTitle: studioText("Начало работы…", "Getting Started…"), action: #selector(showWelcome),
      keyEquivalent: ""
    ).target = self
    #if SPARKLE
      app.addItem(
        withTitle: studioText("Проверить обновления…", "Check for Updates…"),
        action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: ""
      ).target = updates
    #else
      app.addItem(
        withTitle: studioText("Обновления…", "Updates…"), action: #selector(showUpdates),
        keyEquivalent: ""
      ).target = self
    #endif
    app.addItem(.separator())
    app.addItem(
      withTitle: studioText("Скрыть Make macOS Yours", "Hide Make macOS Yours"),
      action: #selector(NSApplication.hide(_:)),
      keyEquivalent: "h")
    app.addItem(
      withTitle: studioText("Завершить Make macOS Yours", "Quit Make macOS Yours"),
      action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    let file = NSMenu(title: studioText("Виджет", "Widget"))
    root.addItem(withTitle: file.title, action: nil, keyEquivalent: "").submenu = file
    file.addItem(
      withTitle: studioText("Создать свой виджет", "Create a Widget"), action: #selector(newCard),
      keyEquivalent: "n"
    )
    .target = self
    file.addItem(
      withTitle: studioText("Галерея", "Gallery"), action: #selector(gallery), keyEquivalent: "1"
    )
    .target = self
    file.addItem(
      withTitle: studioText("Настроить батареи…", "Customize Batteries…"),
      action: #selector(customize),
      keyEquivalent: ","
    )
    .target = self
    file.addItem(
      withTitle: studioText("Добавить на рабочий стол", "Add to Desktop"),
      action: #selector(placeCurrent),
      keyEquivalent: "D"
    ).target = self
    file.addItem(
      withTitle: studioText("Виджеты на столе", "Desktop Widgets"), action: #selector(desktopList),
      keyEquivalent: "2"
    )
    .target = self
    file.addItem(
      withTitle: studioText("Переключатель окон", "Window Switcher"),
      action: #selector(windowSwitching),
      keyEquivalent: "3"
    ).target = self
    file.addItem(
      withTitle: studioText("Панель приложений", "App Launcher"),
      action: #selector(applicationSettings),
      keyEquivalent: "4"
    ).target = self
    file.addItem(
      withTitle: studioText("Трекпад", "Trackpad"), action: #selector(trackpad), keyEquivalent: "5"
    ).target =
      self
    file.addItem(
      withTitle: studioText("Настройки чёлки…", "Notch Settings…"), action: #selector(notch),
      keyEquivalent: "6"
    )
    .target = self
    file.addItem(
      withTitle: studioText("Применить", "Apply"), action: #selector(apply), keyEquivalent: "s"
    )
    .target = self
    file.addItem(
      withTitle: studioText("Закрыть окно", "Close Window"),
      action: #selector(NSWindow.performClose(_:)),
      keyEquivalent: "w")
    let edit = NSMenu(title: studioText("Правка", "Edit"))
    root.addItem(withTitle: edit.title, action: nil, keyEquivalent: "").submenu = edit
    edit.addItem(
      withTitle: studioText("Отменить", "Undo"), action: #selector(undoChange), keyEquivalent: "z"
    ).target =
      self
    edit.addItem(
      withTitle: studioText("Повторить", "Redo"), action: #selector(redoChange), keyEquivalent: "Z"
    ).target =
      self
    edit.addItem(.separator())
    edit.addItem(
      withTitle: studioText("Вырезать", "Cut"), action: #selector(NSText.cut(_:)),
      keyEquivalent: "x")
    edit.addItem(
      withTitle: studioText("Копировать", "Copy"), action: #selector(NSText.copy(_:)),
      keyEquivalent: "c")
    edit.addItem(
      withTitle: studioText("Вставить", "Paste"), action: #selector(NSText.paste(_:)),
      keyEquivalent: "v")
    edit.addItem(
      withTitle: studioText("Выбрать всё", "Select All"), action: #selector(NSText.selectAll(_:)),
      keyEquivalent: "a")
    edit.addItem(.separator())
    edit.addItem(
      withTitle: studioText("Поиск виджетов", "Find Widgets"), action: #selector(findInStudio),
      keyEquivalent: "f"
    )
    .target = self
    NSApp.mainMenu = root
  }
}
