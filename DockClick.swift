import AppKit
import ApplicationServices

struct DockPress {
  let point: CGPoint
  let time: CGEventTimestamp

  static func plain(_ flags: CGEventFlags) -> Bool {
    flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn])
      .isEmpty
  }

  func accepts(_ point: CGPoint, at end: CGEventTimestamp, flags: CGEventFlags) -> Bool {
    Self.plain(flags) && end >= time && end - time < 450_000_000
      && hypot(point.x - self.point.x, point.y - self.point.y) <= 5
  }

  static func isCandidate(target: Int64, dock: pid_t, point: CGPoint, displays: [CGRect]) -> Bool {
    if target == dock { return true }
    guard target <= 0 else { return false }
    // Some clicks reach the annotated tap before macOS has filled in a PID.
    // Only try a hit test near the three edges where Dock can be positioned.
    return displays.contains {
      $0.contains(point) && min(point.x - $0.minX, $0.maxX - point.x, $0.maxY - point.y) <= 200
    }
  }

  static func sameApplication(
    icon: URL, running: URL, iconID: String?, appID: String?, unique: Bool
  ) -> Bool {
    guard icon.isFileURL, running.isFileURL else { return false }
    if icon.standardizedFileURL.resolvingSymlinksInPath()
      == running.standardizedFileURL.resolvingSymlinksInPath()
    {
      return true
    }
    return unique && appID != nil && appID == iconID
  }
}

// Only ever set AXMinimized to true on the original, still-focused window.
// Native Dock handling is responsible for opening apps and restoring windows.
private enum DockTarget {
  case local(Int)
  case external(AXUIElement, AXUIElement)

  private static func read(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success else {
      return nil
    }
    return value
  }

  private static func focused(_ app: AXUIElement) -> AXUIElement? {
    guard let raw = read(app, kAXFocusedWindowAttribute) ?? read(app, kAXMainWindowAttribute),
      CFGetTypeID(raw) == AXUIElementGetTypeID()
    else { return nil }
    let window = raw as! AXUIElement
    AXUIElementSetMessagingTimeout(window, 0.10)
    return window
  }

  static func find(
    dockPID: pid_t, point: CGPoint, pid: pid_t, url: URL, bundleID: String?, unique: Bool,
    localNumber: Int?
  ) -> Self? {
    guard !Task.isCancelled, AXIsProcessTrusted() else { return nil }
    let dock = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(dock, 0.10)
    var hit: AXUIElement?
    guard AXUIElementCopyElementAtPosition(dock, Float(point.x), Float(point.y), &hit) == .success,
      let hit
    else { return nil }
    AXUIElementSetMessagingTimeout(hit, 0.10)
    var owner: pid_t = 0
    guard AXUIElementGetPid(hit, &owner) == .success, owner == dockPID,
      read(hit, kAXRoleAttribute) as? String == kAXDockItemRole,
      read(hit, kAXSubroleAttribute) as? String == kAXApplicationDockItemSubrole,
      read(hit, "AXIsApplicationRunning") as? Bool != false,
      let icon = read(hit, kAXURLAttribute) as? URL,
      DockPress.sameApplication(
        icon: icon, running: url, iconID: Bundle(url: icon)?.bundleIdentifier,
        appID: bundleID, unique: unique), !Task.isCancelled
    else { return nil }

    if pid == getpid() { return localNumber.map(Self.local) }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.10)
    guard let window = focused(app),
      AXUIElementGetPid(window, &owner) == .success, owner == pid,
      read(window, kAXRoleAttribute) as? String == kAXWindowRole,
      read(window, kAXModalAttribute) as? Bool != true,
      read(window, "AXFullScreen") as? Bool != true,
      read(window, kAXMinimizedAttribute) as? Bool == false,
      SwitchCatalog.visibleOnDesktop(window, pid: pid)
    else { return nil }
    return .external(app, window)
  }

  private static func stillFocused(_ app: AXUIElement, _ window: AXUIElement) -> Bool {
    guard !Task.isCancelled, AXIsProcessTrusted(),
      Self.read(app, kAXFrontmostAttribute) as? Bool == true,
      let current = Self.focused(app), SwitchCatalog.sameWindow(current, window),
      Self.read(current, kAXMinimizedAttribute) as? Bool == false,
      Self.read(current, "AXFullScreen") as? Bool != true,
      Self.read(current, kAXModalAttribute) as? Bool != true
    else { return false }
    return true
  }

  func minimize(after release: TimeInterval) async {
    @Sendable func uninterrupted() -> Bool {
      let elapsed = ProcessInfo.processInfo.systemUptime - release
      return !Task.isCancelled && elapsed < 0.55
        && ![CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown].contains {
          CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < elapsed
        }
    }
    switch self {
    case .local(let number):
      await MainActor.run {
        guard uninterrupted(), NSApp.isActive, let window = NSApp.mainWindow,
          window.windowNumber == number, window.isVisible, !window.isMiniaturized,
          window.styleMask.contains(.miniaturizable), !window.styleMask.contains(.fullScreen),
          window.attachedSheet == nil, NSApp.modalWindow == nil
        else { return }
        window.miniaturize(nil)
      }
    case .external(let app, let window):
      guard Self.stillFocused(app, window), uninterrupted() else { return }
      AXUIElementSetMessagingTimeout(window, 0.30)
      AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
      // Some apps only implement the yellow window button. Never press it on a
      // different window, after a new interaction, or after successful minimization.
      do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
      guard uninterrupted(), Self.stillFocused(app, window),
        let button = Self.read(window, kAXMinimizeButtonAttribute),
        CFGetTypeID(button) == AXUIElementGetTypeID(), uninterrupted()
      else { return }
      AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
    }
  }
}

@MainActor final class DockClickMonitor {
  private var port: CFMachPort?
  private var source: CFRunLoopSource?
  private var dockPID: pid_t = 0
  private var press: DockPress?
  private var lookup: Task<DockTarget?, Never>?
  private var pending: Task<Void, Never>?

  // A process-specific tap can stop receiving events when Dock is relaunched.
  // Keep the tap read-only, with filtering before any window lookup.
  func connect() -> Bool {
    guard
      let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
        .first,
      AXIsProcessTrusted()
    else {
      stop()
      return false
    }
    if let port, CFMachPortIsValid(port) {
      if dockPID != dock.processIdentifier {
        reset()
        dockPID = dock.processIdentifier
      }
      if !CGEvent.tapIsEnabled(tap: port) { CGEvent.tapEnable(tap: port, enable: true) }
      if CGEvent.tapIsEnabled(tap: port) { return true }
    }
    stop()
    let mask: CGEventMask =
      (1 << CGEventType.leftMouseDown.rawValue)
      | (1 << CGEventType.leftMouseDragged.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
    let callback: CGEventTapCallBack = { _, type, event, context in
      if let context {
        let monitor = Unmanaged<DockClickMonitor>.fromOpaque(context).takeUnretainedValue()
        MainActor.assumeIsolated { monitor.observe(type, event) }
      }
      return Unmanaged.passUnretained(event)
    }
    guard
      let port = CGEvent.tapCreate(
        tap: .cgAnnotatedSessionEventTap, place: .headInsertEventTap,
        options: .listenOnly, eventsOfInterest: mask, callback: callback,
        userInfo: Unmanaged.passUnretained(self).toOpaque())
    else { return false }
    guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
      CFMachPortInvalidate(port)
      return false
    }
    self.port = port
    self.source = source
    dockPID = dock.processIdentifier
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: port, enable: true)
    return CGEvent.tapIsEnabled(tap: port)
  }

  private func observe(_ type: CGEventType, _ event: CGEvent) {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      reset()
      if let port { CGEvent.tapEnable(tap: port, enable: true) }
      return
    }
    if type == .leftMouseDown {
      reset()
      let destination = event.getIntegerValueField(.eventTargetUnixProcessID)
      let point = event.location
      if destination > 0 && destination != dockPID { return }
      let top = NSScreen.screens.first?.frame.maxY ?? 0
      let screens = NSScreen.screens.map {
        CGRect(
          x: $0.frame.minX, y: top - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height)
      }
      guard DockPress.plain(event.flags),
        DockPress.isCandidate(target: destination, dock: dockPID, point: point, displays: screens),
        let app = NSWorkspace.shared.frontmostApplication, app.activationPolicy == .regular,
        !app.isTerminated, !app.isHidden, let url = app.bundleURL
      else { return }
      let pid = app.processIdentifier
      let localNumber = pid == getpid() ? NSApp.mainWindow?.windowNumber : nil
      let id = app.bundleIdentifier
      let unique =
        id.map { NSRunningApplication.runningApplications(withBundleIdentifier: $0).count == 1 }
        ?? false
      press = DockPress(point: point, time: event.timestamp)
      lookup = Task.detached(priority: .userInitiated) { [dockPID] in
        DockTarget.find(
          dockPID: dockPID, point: point, pid: pid, url: url, bundleID: id, unique: unique,
          localNumber: localNumber)
      }
      return
    }
    guard let press, let lookup else { return }
    guard press.accepts(event.location, at: event.timestamp, flags: event.flags) else {
      reset()
      return
    }
    guard type == .leftMouseUp else { return }
    self.press = nil
    self.lookup = nil
    let release = ProcessInfo.processInfo.systemUptime
    // Allow Dock's native reopen/activation handling to finish first.
    pending = Task.detached(priority: .userInitiated) {
      guard let target = await lookup.value, !Task.isCancelled else { return }
      do { try await Task.sleep(for: .milliseconds(70)) } catch { return }
      guard !Task.isCancelled else { return }
      await target.minimize(after: release)
    }
  }

  private func reset() {
    press = nil
    lookup?.cancel()
    lookup = nil
    pending?.cancel()
    pending = nil
  }

  func stop() {
    reset()
    if let port { CFMachPortInvalidate(port) }
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    port = nil
    source = nil
    dockPID = 0
  }
  isolated deinit { stop() }
}
