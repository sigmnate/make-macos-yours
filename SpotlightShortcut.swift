import AppKit

/// Redirect only Spotlight's own Applications shortcut. Space is always handled by macOS.
@MainActor final class SpotlightShortcut {
  private var tap: Tap?
  private var action: (() -> Void)?
  private var pending: Task<Void, Never>?

  func start(_ open: @escaping () -> Void) -> Bool {
    action = open
    if tap != nil { return true }
    guard AXIsProcessTrusted() else { return false }
    tap = Tap { [weak self] source, panel in
      guard let self, self.tap === source else { return }
      self.dismiss(panel)
    }
    return tap != nil
  }

  func stop() {
    tap?.stop()
    tap = nil
    pending?.cancel()
    pending = nil
    action = nil
  }

  isolated deinit { stop() }

  private func dismiss(_ panel: Panel) {
    guard pending == nil else { return }
    pending = Task { [weak self] in
      // Escape may clear a query first. Never send it to whichever app happens
      // to have focus, or to a new Spotlight session with a different window.
      for _ in 0..<2 {
        guard !Task.isCancelled else { return }
        guard Panel.visible() == panel else { break }
        for down in [true, false] {
          let escape = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)
          escape?.flags = []
          escape?.postToPid(panel.pid)
        }
        do { try await Task.sleep(for: .milliseconds(75)) } catch { return }
      }
      guard !Task.isCancelled, let self else { return }
      self.pending = nil
      self.action?()
    }
  }

  struct Panel: Equatable, Sendable {
    let pid: pid_t
    let number: CGWindowID

    static func visible() -> Panel? {
      guard
        let windows = CGWindowListCopyWindowInfo(
          [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
      else { return nil }
      return find(
        windows,
        screen: { point in
          var display: CGDirectDisplayID = 0
          var count: UInt32 = 0
          guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count == 1
          else { return nil }
          return CGDisplayBounds(display)
        },
        identifier: { pid in
          guard let app = NSRunningApplication(processIdentifier: pid),
            !app.isTerminated, let url = app.bundleURL, url.path.hasPrefix("/System/")
          else { return nil }
          return app.bundleIdentifier
        })
    }

    static func find(
      _ windows: [[String: Any]], screen: (CGPoint) -> CGRect?, identifier: (pid_t) -> String?
    ) -> Panel? {
      for row in windows {
        guard row[kCGWindowLayer as String] as? Int == 23,
          row[kCGWindowIsOnscreen as String] as? Bool == true,
          let alpha = row[kCGWindowAlpha as String] as? Double, alpha > 0.5,
          let bounds = row[kCGWindowBounds as String] as? NSDictionary,
          let rect = CGRect(dictionaryRepresentation: bounds),
          rect.width >= 300, rect.height >= 40, rect.midX.isFinite, rect.midY.isFinite,
          let pid = row[kCGWindowOwnerPID as String] as? pid_t, pid > 0,
          let number = row[kCGWindowNumber as String] as? CGWindowID, number != 0,
          let id = identifier(pid), id == "com.apple.campo" || id == "com.apple.Spotlight",
          let display = screen(CGPoint(x: rect.midX, y: rect.midY)), !display.isEmpty,
          rect.width < display.width * 0.9 || rect.height < display.height * 0.9
        else { continue }
        return Panel(pid: pid, number: number)
      }
      return nil
    }
  }

  struct Filter {
    enum Result: Equatable {
      case pass, consume
      case show(Panel)
    }
    private var claimed = false

    mutating func handle(_ event: CGEvent, down: Bool, panel: () -> Panel?) -> Result {
      guard event.getIntegerValueField(.keyboardEventKeycode) == 18 else { return .pass }
      if !down {
        defer { claimed = false }
        return claimed ? .consume : .pass
      }
      if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
        return claimed ? .consume : .pass
      }
      claimed = false
      let mask: CGEventFlags = [
        .maskCommand, .maskShift, .maskAlternate, .maskControl, .maskSecondaryFn,
      ]
      guard event.flags.intersection(mask) == .maskCommand, let match = panel() else {
        return .pass
      }
      claimed = true
      return .show(match)
    }
  }

  // Filter state belongs to the tap thread. Keep the WindowServer independent
  // of the main run loop, and query window geometry only for a fresh Cmd-1.
  private final class Tap: @unchecked Sendable {
    private var port: CFMachPort?
    private var filter = Filter()
    private let notify: @MainActor @Sendable (Tap, Panel) -> Void

    init?(_ notify: @escaping @MainActor @Sendable (Tap, Panel) -> Void) {
      self.notify = notify
      let callback: CGEventTapCallBack = { _, type, event, context in
        guard let context else { return Unmanaged.passUnretained(event) }
        let tap = Unmanaged<Tap>.fromOpaque(context).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
          if let port = tap.port, CFMachPortIsValid(port) {
            CGEvent.tapEnable(tap: port, enable: true)
          }
          return Unmanaged.passUnretained(event)
        }
        switch tap.filter.handle(event, down: type == .keyDown, panel: Panel.visible) {
        case .pass: return Unmanaged.passUnretained(event)
        case .consume: return nil
        case .show(let panel):
          DispatchQueue.main.async { tap.notify(tap, panel) }
          return nil
        }
      }
      let mask = NSEvent.EventTypeMask.keyDown.rawValue | NSEvent.EventTypeMask.keyUp.rawValue
      guard
        let port = CGEvent.tapCreate(
          tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
          eventsOfInterest: mask, callback: callback,
          userInfo: Unmanaged.passUnretained(self).toOpaque())
      else { return nil }
      self.port = port
      let worker = Thread { [self] in
        guard let port = self.port, CFMachPortIsValid(port),
          let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        else { return }
        withExtendedLifetime(self) {
          CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
          while CFMachPortIsValid(port) {
            if CFRunLoopRunInMode(.defaultMode, 60, false) == .finished { break }
          }
          CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .defaultMode)
        }
      }
      worker.name = "Studio.Spotlight"
      worker.qualityOfService = .userInteractive
      worker.start()
    }
    func stop() {
      if let port { CFMachPortInvalidate(port) }
    }
  }
}
