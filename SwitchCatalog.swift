import AppKit
import ApplicationServices
import ScreenCaptureKit

struct SwitchItem: Identifiable {
  let id: String
  let pid: pid_t
  let title: String
  let appName: String
  let icon: NSImage
  let minimized: Bool
  let hidden: Bool
  let fullscreen: Bool
  let windowID: CGWindowID?
  let isCurrent: Bool
  fileprivate var application: NSRunningApplication?
  fileprivate var element: AXUIElement?
  fileprivate var local = false
  var isApplication: Bool { element == nil && !local }
  var canManage: Bool { !isApplication }

  init(
    id: String, pid: pid_t, title: String, appName: String, icon: NSImage,
    minimized: Bool = false, hidden: Bool = false, fullscreen: Bool = false,
    windowID: CGWindowID? = nil, isCurrent: Bool = false
  ) {
    self.id = id
    self.pid = pid
    self.title = title
    self.appName = appName
    self.icon = icon
    self.minimized = minimized
    self.hidden = hidden
    self.fullscreen = fullscreen
    self.windowID = windowID
    self.isCurrent = isCurrent
  }
}

// Cross-process AX calls have a finite timeout and run away from AppKit's main loop.
private enum WindowAccess {
  private typealias GetNumber =
    @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

  // AX doesn't publish a window number attribute. If this optional bridge is
  // missing, keep the AX target and omit its picture rather than guessing by title.
  private static let getNumber: GetNumber? = {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow")
    else { return nil }
    return unsafeBitCast(symbol, to: GetNumber.self)
  }()

  static func number(_ element: AXUIElement) -> CGWindowID? {
    var result: CGWindowID = 0
    guard getNumber?(element, &result) == .success, result != 0 else { return nil }
    return result
  }

  struct Surface {
    let pid: pid_t
    let order: Int
    let level: Int
    let visible: Bool
    let substantial: Bool
  }

  static func surfaces() -> [CGWindowID: Surface] {
    let rows =
      CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    var result = [CGWindowID: Surface]()
    for (order, row) in rows.enumerated() {
      guard let pid = row[kCGWindowOwnerPID as String] as? pid_t,
        let number = row[kCGWindowNumber as String] as? CGWindowID,
        let level = row[kCGWindowLayer as String] as? Int,
        let bounds = row[kCGWindowBounds as String] as? NSDictionary,
        let frame = CGRect(dictionaryRepresentation: bounds)
      else { continue }
      let visible =
        row[kCGWindowIsOnscreen as String] as? Bool == true
        && (row[kCGWindowAlpha as String] as? CGFloat ?? 1) > 0
      result[number] = Surface(
        pid: pid, order: order, level: level, visible: visible,
        substantial: frame.width >= 90 && frame.height >= 60)
    }
    return result
  }

  static func visibleWindow(_ pid: pid_t, in surfaces: [CGWindowID: Surface]) -> CGWindowID? {
    surfaces.lazy.filter { _, row in
      row.pid == pid && row.level == 0 && row.visible && row.substantial
    }.min { $0.value.order < $1.value.order }?.key
  }

  struct Record {
    let element: AXUIElement
    let number: CGWindowID?
    let title: String
    let minimized: Bool
    let fullscreen: Bool
    let main: Bool
  }

  static func windows(_ pid: pid_t) -> [Record]? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.075)
    var raw: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &raw) == .success,
      let windows = raw as? [AXUIElement]
    else { return nil }
    let names =
      [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXMinimizedAttribute,
        "AXFullScreen", kAXMainAttribute,
      ] as CFArray
    var result = [Record]()
    for window in windows {
      if Task.isCancelled { break }
      AXUIElementSetMessagingTimeout(window, 0.075)
      var data: CFArray?
      let status = AXUIElementCopyMultipleAttributeValues(window, names, [], &data)
      if status == .cannotComplete { return result.isEmpty ? nil : result }
      guard status == .success, let fields = data as? [Any], fields.count == 6,
        fields[0] as? String == kAXWindowRole
      else { continue }
      let role = fields[1] as? String
      let title = fields[2] as? String ?? ""
      let main = fields[5] as? Bool == true
      guard
        role == kAXStandardWindowSubrole || role == kAXDialogSubrole
          || ((role == nil || role == kAXUnknownSubrole) && (main || !title.isEmpty))
      else { continue }
      result.append(
        Record(
          element: window, number: number(window), title: title,
          minimized: fields[3] as? Bool == true, fullscreen: fields[4] as? Bool == true, main: main)
      )
    }
    return result
  }

  static func inventory(_ pids: [pid_t]) async -> ([CGWindowID: Surface], [pid_t: [Record]]) {
    async let all = surfaces()
    var inventory = [pid_t: [Record]]()
    await withTaskGroup(of: (pid_t, [Record]?).self) { group in
      for pid in pids { group.addTask { (pid, windows(pid)) } }
      for await (pid, rows) in group { inventory[pid] = rows }
    }
    return await (all, inventory)
  }

  enum Action { case focus, minimize, close }

  private static func focused(_ app: AXUIElement, target: AXUIElement, id: CGWindowID?) -> Bool {
    var value: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
      let value, CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return false }
    let active = value as! AXUIElement
    guard let id else { return CFEqual(active, target) }
    guard number(active) == id else { return false }
    // Some applications change their key window before updating the stacking order.
    let windows = surfaces()
    guard let row = windows[id], row.level == 0 else { return true }
    return row.visible && visibleWindow(row.pid, in: windows) == id
  }

  static func focus(
    target: AXUIElement?, id: CGWindowID?, pid: pid_t, origin: pid_t?, started: TimeInterval
  ) async {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.12)
    // Activation and restoration are asynchronous. A client may restore its
    // previous key window just after the first raise. Only repair a mismatch.
    for delay in [0, 85, 155] {
      if delay > 0 {
        do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
      }
      guard !Task.isCancelled, AXIsProcessTrusted() else { return }
      let front = await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier }
      guard front == pid || front == origin || front == nil else { return }
      if delay > 0, front == pid {
        guard let target, !focused(app, target: target, id: id) else { return }
      }
      // Stop if the user has since clicked or started a different shortcut.
      let age = ProcessInfo.processInfo.systemUptime - started
      guard !Task.isCancelled, age < 1.6,
        ![CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown].contains(where: {
          CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < age
        })
      else { return }
      if front != pid {
        AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
      }
      if let target {
        perform(.focus, target: target, number: id, pid: pid)
      }
    }
  }

  static func perform(_ action: Action, target: AXUIElement, number id: CGWindowID?, pid: pid_t) {
    var owner: pid_t = 0
    guard !Task.isCancelled, AXIsProcessTrusted(), AXUIElementGetPid(target, &owner) == .success,
      owner == pid,
      id == nil || number(target) == id
    else { return }
    // Restoring a window can take the entire system animation. Never retry a toggle.
    AXUIElementSetMessagingTimeout(target, 1.25)
    var value: CFTypeRef?
    let status: AXError
    switch action {
    case .focus:
      if AXUIElementCopyAttributeValue(target, kAXMinimizedAttribute as CFString, &value)
        == .success,
        value as? Bool == true, !Task.isCancelled
      {
        AXUIElementSetAttributeValue(target, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
      }
      guard !Task.isCancelled else { return }
      AXUIElementSetAttributeValue(target, kAXMainAttribute as CFString, kCFBooleanTrue)
      guard !Task.isCancelled else { return }
      status = AXUIElementPerformAction(target, kAXRaiseAction as CFString)
    case .minimize:
      guard
        AXUIElementCopyAttributeValue(target, kAXMinimizedAttribute as CFString, &value)
          == .success,
        let minimized = value as? Bool
      else { return }
      status = AXUIElementSetAttributeValue(
        target, kAXMinimizedAttribute as CFString,
        minimized ? kCFBooleanFalse : kCFBooleanTrue)
    case .close:
      guard
        AXUIElementCopyAttributeValue(target, kAXCloseButtonAttribute as CFString, &value)
          == .success,
        let button = value, CFGetTypeID(button) == AXUIElementGetTypeID()
      else { return }
      status = AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
    }
    if status != .success { NSLog("Studio: window action failed (%d)", status.rawValue) }
  }
}

@MainActor
final class SwitchCatalog {
  nonisolated static func sameWindow(_ first: AXUIElement, _ second: AXUIElement) -> Bool {
    if CFEqual(first, second) { return true }
    guard let id = WindowAccess.number(first) else { return false }
    return WindowAccess.number(second) == id
  }
  nonisolated static func visibleOnDesktop(_ window: AXUIElement, pid: pid_t) -> Bool {
    let surfaces = WindowAccess.surfaces()
    guard let id = WindowAccess.number(window) else {
      return WindowAccess.visibleWindow(pid, in: surfaces) != nil
    }
    guard let row = surfaces[id] else { return false }
    return row.pid == pid && row.visible && row.level == 0
  }

  private var activation: NSObjectProtocol?
  private var history = [String]()
  private var lastActive: pid_t?
  private var activationTask: Task<Void, Never>?
  private var pendingFocus: Task<Void, Never>?
  private var sources: Task<SCShareableContent?, Never>?
  private var captures = 0

  func start() {
    guard activation == nil else { return }
    activation = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification,
      object: nil, queue: .main
    ) { [weak self] note in
      guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
        app.activationPolicy == .regular
      else { return }
      let pid = app.processIdentifier
      MainActor.assumeIsolated { self?.recordActivation(pid) }
    }
    if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
      recordActivation(pid)
    }
  }

  func stop() {
    if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
    activation = nil
    activationTask?.cancel()
    cancelFocus()
    lastActive = nil
    history.removeAll()
    clearImages()
  }

  func clearImages() {
    sources?.cancel()
    sources = nil
  }

  private func mark(_ id: String) {
    history.removeAll { $0 == id }
    history.insert(id, at: 0)
    if history.count > 256 { history.removeLast() }
  }

  private func recordActivation(_ pid: pid_t) {
    activationTask?.cancel()
    let previous = lastActive
    lastActive = pid
    mark("app-\(pid)")
    guard AXIsProcessTrusted() else { return }
    activationTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(45))
      guard !Task.isCancelled else { return }
      // A click can change the main window without changing the active app.
      // Reconcile the previous app's front window as well as the new one.
      let visible = await Task.detached { WindowAccess.surfaces() }.value
      guard !Task.isCancelled else { return }
      for owner in [previous, pid].compactMap({ $0 }) {
        if let id = WindowAccess.visibleWindow(owner, in: visible) { self?.mark("\(owner)-\(id)") }
      }
    }
  }

  func list(_ options: SwitchOptions) async -> [SwitchItem] {
    clearImages()
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    let own = getpid()
    let apps = NSWorkspace.shared.runningApplications.filter {
      $0.activationPolicy == .regular && !$0.isTerminated
        && !options.excluded.contains($0.bundleIdentifier ?? "")
        && (!options.currentApp || $0.processIdentifier == front)
        && (options.includeHidden || !$0.isHidden)
    }
    let pids = AXIsProcessTrusted() ? apps.map(\.processIdentifier).filter { $0 != own } : []
    let (surfaces, inventory) = await WindowAccess.inventory(pids)
    guard !Task.isCancelled else { return [] }
    var result = [SwitchItem]()
    for app in apps where !app.isTerminated {
      let pid = app.processIdentifier
      let name = app.localizedName ?? app.bundleIdentifier ?? studioText("Приложение", "App")
      let icon = app.icon ?? NSWorkspace.shared.icon(for: .application)
      func append(
        _ id: CGWindowID?, title: String = "", minimized: Bool = false,
        fullscreen: Bool = false, main: Bool = false, element: AXUIElement? = nil
      ) {
        let local = pid == own
        let fallback = !local && element == nil
        let surface = id.flatMap { surfaces[$0] }
        guard surface == nil || surface?.pid == pid,
          surface == nil || surface?.level == 0 || fullscreen
            || (main && (surface?.level ?? 0) > 0),
          options.includeMinimized || !minimized, options.includeFullscreen || !fullscreen,
          !options.currentSpace || (surface?.visible == true && !minimized && !app.isHidden)
        else { return }
        let key =
          fallback
          ? "app-\(pid)" : "\(pid)-" + (id.map { String($0) } ?? "ax\(element.map(CFHash) ?? 0)")
        var item = SwitchItem(
          id: key, pid: pid, title: title.isEmpty ? name : title, appName: name,
          icon: icon, minimized: minimized, hidden: app.isHidden, fullscreen: fullscreen,
          windowID: id,
          isCurrent: pid == front && main && !minimized && !app.isHidden)
        item.application = app
        item.element = element
        item.local = local
        result.append(item)
      }
      if pid == own {
        for window in NSApp.windows
        where !(window is NSPanel) && window.canBecomeMain
          && (window.isVisible || window.isMiniaturized || app.isHidden) && window.windowNumber > 0
        {
          append(
            CGWindowID(window.windowNumber), title: window.title, minimized: window.isMiniaturized,
            fullscreen: window.styleMask.contains(.fullScreen), main: window.isMainWindow)
        }
      } else if let windows = inventory[pid] {
        for entry in windows {
          append(
            entry.number, title: entry.title, minimized: entry.minimized,
            fullscreen: entry.fullscreen,
            main: entry.main, element: entry.element)
        }
      } else {
        // No Accessibility grant or an unresponsive app. Only offer activation.
        let visible = WindowAccess.visibleWindow(pid, in: surfaces)
        if visible != nil || options.includeMinimized || app.isHidden {
          append(visible, main: true)
        }
      }
    }
    if let active = result.first(where: \.isCurrent) { mark(active.id) }
    var order = [String: Int]()
    for item in result {
      let z = item.windowID.flatMap { surfaces[$0]?.order } ?? 100_000
      order[item.id] = history.firstIndex(of: item.id) ?? history.count + z
    }
    return Self.sorted(result, options, order)
  }

  static func sorted(_ items: [SwitchItem], _ options: SwitchOptions, _ order: [String: Int])
    -> [SwitchItem]
  {
    var seen = Set<String>()
    var apps = Set<pid_t>()
    var result = items.sorted { a, b in
      if a.isCurrent != b.isCurrent { return a.isCurrent }
      return (order[a.id] ?? Int.max) < (order[b.id] ?? Int.max)
    }.filter {
      seen.insert($0.id).inserted
        && (options.currentApp || !options.groupByApp || apps.insert($0.pid).inserted)
    }
    if options.sort != .recent {
      result.sort { a, b in
        if options.sort == .application {
          let byApp = a.appName.localizedStandardCompare(b.appName)
          if byApp != .orderedSame { return byApp == .orderedAscending }
        }
        return a.title.localizedStandardCompare(b.title) == .orderedAscending
      }
    }
    return result
  }

  func cancelFocus() {
    pendingFocus?.cancel()
    pendingFocus = nil
  }
  func focus(_ item: SwitchItem) { act(.focus, on: item) }
  func close(_ item: SwitchItem) { act(.close, on: item) }
  func minimize(_ item: SwitchItem) { act(.minimize, on: item) }

  private func act(_ action: WindowAccess.Action, on item: SwitchItem) {
    guard let app = item.application, !app.isTerminated, app.processIdentifier == item.pid else {
      return
    }
    cancelFocus()
    if action == .focus { mark(item.id) }
    if item.local {
      guard let id = item.windowID, let window = NSApp.window(withWindowNumber: Int(id)),
        !(window is NSPanel), window.canBecomeMain
      else { return }
      switch action {
      case .focus:
        NSApp.activate()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
      case .close: window.performClose(nil)
      case .minimize:
        if window.isMiniaturized {
          window.deminiaturize(nil)
        } else {
          window.performMiniaturize(nil)
        }
      }
      return
    }
    if action == .focus {
      let origin = NSWorkspace.shared.frontmostApplication?.processIdentifier
      let started = ProcessInfo.processInfo.systemUptime
      if app.isHidden { app.unhide() }
      if NSApp.isActive { NSApp.yieldActivation(to: app) }
      app.activate(options: [])
      pendingFocus = Task.detached(priority: .userInitiated) {
        [pid = item.pid, id = item.windowID, target = item.element] in
        await WindowAccess.focus(target: target, id: id, pid: pid, origin: origin, started: started)
      }
      return
    }
    guard let target = item.element else { return }
    Task.detached(priority: .userInitiated) { [pid = item.pid, id = item.windowID] in
      WindowAccess.perform(action, target: target, number: id, pid: pid)
    }
  }

  func image(for item: SwitchItem, width: Int) async -> NSImage? {
    guard let id = item.windowID, width > 0, !Task.isCancelled, CGPreflightScreenCaptureAccess()
    else { return nil }
    if sources == nil {
      sources = Task {
        do {
          return try await SCShareableContent.excludingDesktopWindows(
            true, onScreenWindowsOnly: false)
        } catch {
          if !Task.isCancelled {
            NSLog("Studio: cannot read window previews (%d)", (error as NSError).code)
          }
          return nil
        }
      }
    }
    guard let session = sources,
      let win = await session.value?.windows.first(where: { $0.windowID == id }),
      win.owningApplication?.processID == item.pid,
      win.frame.width > 0, win.frame.height > 0
    else { return nil }
    while captures >= 3 && !session.isCancelled && !Task.isCancelled {
      try? await Task.sleep(for: .milliseconds(12))
    }
    guard !Task.isCancelled, !session.isCancelled else { return nil }
    captures += 1
    defer { captures -= 1 }
    let config = SCStreamConfiguration()
    let factor = min(Double(min(width, 1600)) / win.frame.width, 1200 / win.frame.height, 2)
    config.width = max(1, Int(round(win.frame.width * factor)))
    config.height = max(1, Int(round(win.frame.height * factor)))
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true
    do {
      let frame = try await SCScreenshotManager.captureImage(
        contentFilter: SCContentFilter(desktopIndependentWindow: win), configuration: config)
      guard !Task.isCancelled, !session.isCancelled else { return nil }
      return NSImage(cgImage: frame, size: .zero)
    } catch {
      if !Task.isCancelled && !session.isCancelled {
        NSLog("Studio: window preview unavailable (%d)", (error as NSError).code)
      }
      return nil
    }
  }

  // Hold just the visible area the chosen window is about to cover. Keep the
  // switcher out of the picture, and discard it if the selection changes.
  struct Backdrop {
    let bounds: CGRect
    let image: CGImage
  }
  func backdrop(for item: SwitchItem, excluding panelID: CGWindowID) async -> Backdrop? {
    guard let id = item.windowID, !item.isCurrent, !item.minimized, !item.hidden, !item.fullscreen,
      let session = sources, let content = await session.value,
      !Task.isCancelled, !session.isCancelled,
      let win = content.windows.first(where: { $0.windowID == id }),
      win.owningApplication?.processID == item.pid, win.isOnScreen,
      let panel = content.windows.first(where: { $0.windowID == panelID }),
      panel.owningApplication?.processID == getpid(),
      let display = content.displays.first(where: { $0.frame.contains(win.frame) })
    else { return nil }
    let bounds = win.frame
    let config = SCStreamConfiguration()
    config.sourceRect = bounds.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    let scale = min(2, 1920 / bounds.width, 1440 / bounds.height)
    config.width = max(1, Int(round(bounds.width * scale)))
    config.height = max(1, Int(round(bounds.height * scale)))
    config.showsCursor = false
    let filter = SCContentFilter(display: display, excludingWindows: [panel])
    guard
      let frame = try? await SCScreenshotManager.captureImage(
        contentFilter: filter, configuration: config),
      !Task.isCancelled, !session.isCancelled
    else { return nil }
    return Backdrop(bounds: bounds, image: frame)
  }
}
