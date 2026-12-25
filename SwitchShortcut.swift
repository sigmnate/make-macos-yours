import AppKit
import Carbon.HIToolbox

// Dock sends horizontal Spaces swipes separately from NSEvent.gesture.
// These private fields are deliberately limited to DockSwipe, horizontal axis.
struct SwitchSpaceFilter {
  static let dockControl = CGEventType(rawValue: 30)!
  private static let hidType = CGEventField(rawValue: 110)!
  private static let axis = CGEventField(rawValue: 123)!
  private static let phase = CGEventField(rawValue: 132)!
  private static let movement = [124, 129, 130].map { CGEventField(rawValue: UInt32($0))! }
  private static let modifiers: CGEventFlags = [
    .maskCommand, .maskControl, .maskAlternate, .maskShift,
  ]

  private var tracking = false
  private var pressed = Set<UInt16>()
  private var shortcuts: [GestureActions.Binding] = []
  private var activation: CGEventFlags = []
  private(set) var open = false
  private var navigate = false
  var pending: Bool { tracking || !pressed.isEmpty }
  func arrowStep(_ event: CGEvent) -> Int? {
    guard open, !activation.isEmpty,
      event.flags.intersection(Self.modifiers) == activation
    else { return nil }
    switch Int(event.getIntegerValueField(.keyboardEventKeycode)) {
    case kVK_LeftArrow: return -1
    case kVK_RightArrow: return 1
    default: return nil
    }
  }

  mutating func begin(navigate: Bool, activation: CGEventFlags, shortcuts: [GestureActions.Binding])
  {
    open = true
    self.navigate = navigate
    self.activation = activation
    self.shortcuts = shortcuts
  }

  mutating func end() {
    open = false
    shortcuts.removeAll()
  }

  mutating func consumes(_ type: CGEventType, event: CGEvent, primed: Bool) -> Bool {
    if type == Self.dockControl {
      guard event.getIntegerValueField(Self.hidType) == 23,
        event.getIntegerValueField(Self.axis) == 1
      else { return false }
      let phase = event.getIntegerValueField(Self.phase)
      if phase == 1 || phase == 128 { tracking = false }
      guard open || primed || tracking else { return false }
      if phase == 4 || phase == 8 {
        tracking = false
        // Dock on macOS 27 needs to finish the real sequence even when its
        // movement was consumed. Pass the end with zero progress and velocity.
        if #available(macOS 27, *) {
          for field in Self.movement { event.setDoubleValueField(field, value: 0) }
          return false
        }
        return true
      }
      tracking = true
      return true
    }
    if type == .keyDown || type == .keyUp {
      guard let key = UInt16(exactly: event.getIntegerValueField(.keyboardEventKeycode)) else {
        return false
      }
      if type == .keyUp { return pressed.remove(key) != nil }
      if event.getIntegerValueField(.keyboardEventAutorepeat) != 0, pressed.contains(key) {
        return true
      }
      pressed.remove(key)
      guard open else { return false }
      let flags = event.flags.intersection(Self.modifiers)
      let extra = flags.subtracting(activation)
      guard
        shortcuts.contains(where: {
          guard $0.code == key else { return false }
          let target = $0.flags.intersection(Self.modifiers)
          return flags == target
            || (flags.contains(activation) && !extra.isEmpty && extra == target)
        })
      else { return false }
      pressed.insert(key)
      return true
    }
    if tracking && type.rawValue == NSEvent.EventType.gesture.rawValue { return true }
    return open && navigate && SwitchScrollGuard.consumes(type, event: event)
  }
}

@MainActor final class SwitchScrollGuard {
  private var port: CFMachPort?
  private var source: CFRunLoopSource?
  private var filter = SwitchSpaceFilter()
  private var primedUntil = ContinuousClock.Instant.now
  private var expiresAt = ContinuousClock.Instant.now
  private var expiry: Task<Void, Never>?
  var step: ((Int) -> Void)?

  nonisolated static func consumes(_ type: CGEventType, event: CGEvent) -> Bool {
    type.rawValue == NSEvent.EventType.gesture.rawValue
      || (type == .scrollWheel && event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0)
  }

  // The Dock can recognise a swipe before the switcher's movement threshold.
  // Reserve only a matching finger count. Outside the panel no keys or scroll
  // events are consumed by this reservation.
  func prime(_ matching: Bool) {
    guard !filter.open else { return }
    if matching {
      let fresh = primedUntil <= .now
      primedUntil = .now.advanced(by: .milliseconds(320))
      if fresh { install() }
      scheduleExpiry()
    } else if primedUntil > .now {
      end()
    }
  }

  func begin(navigate: Bool, activation: CGEventFlags) {
    expiry?.cancel()
    expiry = nil
    primedUntil = .now
    let keys = GestureActions.spaceBindings(profile: GestureActions.systemHotKeys())
    filter.begin(navigate: navigate, activation: activation, shortcuts: keys)
    install()
  }

  private func install() {
    guard port == nil, AXIsProcessTrusted() else { return }
    let events =
      NSEvent.EventTypeMask.gesture.rawValue | NSEvent.EventTypeMask.scrollWheel.rawValue
      | NSEvent.EventTypeMask.keyDown.rawValue | NSEvent.EventTypeMask.keyUp.rawValue
      | (1 << SwitchSpaceFilter.dockControl.rawValue)
    let callback: CGEventTapCallBack = { _, type, event, context in
      guard let context else { return Unmanaged.passUnretained(event) }
      let owner = Unmanaged<SwitchScrollGuard>.fromOpaque(context).takeUnretainedValue()
      let consume = MainActor.assumeIsolated { owner.handle(type, event) }
      return consume ? nil : Unmanaged.passUnretained(event)
    }
    for location: CGEventTapLocation in [.cgSessionEventTap, .cghidEventTap] {
      guard
        let tap = CGEvent.tapCreate(
          tap: location, place: .headInsertEventTap, options: .defaultTap,
          eventsOfInterest: events, callback: callback,
          userInfo: Unmanaged.passUnretained(self).toOpaque())
      else { continue }
      guard let loopSource = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
        CFMachPortInvalidate(tap)
        continue
      }
      port = tap
      source = loopSource
      CFRunLoopAddSource(CFRunLoopGetMain(), loopSource, .commonModes)
      return
    }
    NSLog("Make macOS Yours: could not isolate desktop input during window switching")
  }

  private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let port, CFMachPortIsValid(port) { CGEvent.tapEnable(tap: port, enable: true) }
      return false
    }
    let consume = filter.consumes(type, event: event, primed: primedUntil > .now)
    if consume, type == .keyDown, let direction = filter.arrowStep(event) {
      step?(direction)
    }
    if !filter.open, primedUntil <= .now {
      if !filter.pending {
        stop()
      } else if consume && (type == .keyDown || type == SwitchSpaceFilter.dockControl) {
        scheduleExpiry()
      }
    }
    return consume
  }

  func end() {
    filter.end()
    primedUntil = .now
    if filter.pending { scheduleExpiry() } else { stop() }
  }

  // A late lift belongs to the old gesture. A fresh gesture bypasses this
  // grace period immediately, and a lost lift cannot leave a tap installed.
  private func scheduleExpiry() {
    expiresAt = .now.advanced(by: .milliseconds(450))
    guard expiry == nil else { return }
    expiry = Task { [weak self] in
      while let deadline = self?.expiresAt {
        do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
        guard let self, !self.filter.open else { return }
        if self.expiresAt <= .now {
          self.stop()
          return
        }
      }
    }
  }
  func stop() {
    expiry?.cancel()
    expiry = nil
    primedUntil = .now
    filter = SwitchSpaceFilter()
    if let port { CFMachPortInvalidate(port) }
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    port = nil
    source = nil
  }
  isolated deinit { stop() }
}

// Dock owns both shortcuts. Intercept only these two chords while Studio is enabled.
// The system registration stays in place even if this process is force quit.
struct CommandTabFilter {
  enum Action: Equatable { case pass, forward, reverse, consume }
  private var ownsTab = false

  mutating func action(code: Int64, down: Bool, flags: CGEventFlags) -> Action {
    guard code == kVK_Tab else { return .pass }
    if !down {
      defer { ownsTab = false }
      return ownsTab ? .consume : .pass
    }
    let chord = flags.intersection([
      .maskCommand, .maskShift, .maskAlternate, .maskControl, .maskSecondaryFn,
    ])
    ownsTab = chord == .maskCommand || chord == [.maskCommand, .maskShift]
    guard ownsTab else { return .pass }
    return chord.contains(.maskShift) ? .reverse : .forward
  }
}

// The port never changes after setup. Only its own run loop touches the filter.
private final class CommandTabTap: @unchecked Sendable {
  private var port: CFMachPort?
  private var filter = CommandTabFilter()
  private let notify: @MainActor @Sendable (Bool) -> Void

  init?(_ notify: @escaping @MainActor @Sendable (Bool) -> Void) {
    self.notify = notify
    guard AXIsProcessTrusted() else { return nil }
    let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
    let callback: CGEventTapCallBack = { _, type, event, context in
      guard let context else { return Unmanaged.passUnretained(event) }
      let tap = Unmanaged<CommandTabTap>.fromOpaque(context).takeUnretainedValue()
      if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let port = tap.port, CFMachPortIsValid(port) {
          CGEvent.tapEnable(tap: port, enable: true)
        }
        return Unmanaged.passUnretained(event)
      }
      let action = tap.filter.action(
        code: event.getIntegerValueField(.keyboardEventKeycode), down: type == .keyDown,
        flags: event.flags)
      switch action {
      case .pass: return Unmanaged.passUnretained(event)
      case .consume: return nil
      case .forward, .reverse:
        DispatchQueue.main.async { tap.notify(action == .reverse) }
        return nil
      }
    }
    guard
      let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: CGEventMask(mask), callback: callback,
        userInfo: Unmanaged.passUnretained(self).toOpaque())
    else { return nil }
    self.port = port
    // Keep the event callback independent of window enumeration and UI rendering.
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
    worker.name = "Studio.CommandTab"
    worker.qualityOfService = .userInteractive
    worker.start()
  }
  func stop() {
    if let port { CFMachPortInvalidate(port) }
  }
}

@MainActor
final class SwitchShortcut {
  private static let signature: OSType = 0x5354_574E  // STWN
  private static var nextID: UInt32 = 0
  private var firstID: UInt32 = 0
  private var hotKeys: [EventHotKeyRef] = []
  private var handler: EventHandlerRef?
  private var commandTab: CommandTabTap?
  private var required: CGEventFlags = []
  private var timer: DispatchSourceTimer?
  private var step: ((Bool) -> Void)?
  private var release: (() -> Void)?

  var activationFlags: CGEventFlags { required }

  private static func chord(_ key: SwitchKey) -> (Int, Int, CGEventFlags) {
    switch key {
    case .commandTab: return (kVK_Tab, cmdKey, .maskCommand)
    case .optionTab: return (kVK_Tab, optionKey, .maskAlternate)
    case .controlTab: return (kVK_Tab, controlKey, .maskControl)
    case .controlOptionTab:
      return (kVK_Tab, controlKey | optionKey, [.maskControl, .maskAlternate])
    case .controlOptionSpace:
      return (kVK_Space, controlKey | optionKey, [.maskControl, .maskAlternate])
    case .optionSpace: return (kVK_Space, optionKey, .maskAlternate)
    case .optionBacktick: return (kVK_ANSI_Grave, optionKey, .maskAlternate)
    case .commandShiftSpace: return (kVK_Space, cmdKey | shiftKey, [.maskCommand, .maskShift])
    }
  }

  func register(
    _ key: SwitchKey, single: Bool = false, onStep: @escaping (Bool) -> Void,
    onRelease: @escaping () -> Void
  ) -> Bool {
    unregister()
    let (code, modifiers, flags) = Self.chord(key)
    let target = GetApplicationEventTarget()
    // Fresh IDs make queued presses from a previous registration harmless.
    firstID = Self.nextID
    Self.nextID &+= 2
    if key == .commandTab {
      let generation = firstID
      commandTab = CommandTabTap { [weak self] reverse in
        guard let self, self.commandTab != nil, self.firstID == generation else { return }
        self.trigger(reverse)
      }
      guard commandTab != nil else { return false }
      step = onStep
      release = onRelease
      required = flags
      return true
    }
    let variants =
      !single && modifiers & shiftKey == 0 ? [modifiers, modifiers | shiftKey] : [modifiers]
    for (index, mask) in variants.enumerated() {
      let id = EventHotKeyID(signature: Self.signature, id: firstID + UInt32(index))
      var ref: EventHotKeyRef?
      let status = RegisterEventHotKey(
        UInt32(code), UInt32(mask), id, target, OptionBits(kEventHotKeyExclusive), &ref)
      guard status == noErr, let ref else {
        NSLog("Studio: could not register switcher shortcut (%d)", status)
        unregister()
        return false
      }
      hotKeys.append(ref)
    }

    var type = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let status = InstallEventHandler(
      target,
      { _, event, context in
        guard let event, let context else { return OSStatus(eventNotHandledErr) }
        var key = EventHotKeyID()
        let result = GetEventParameter(
          event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
          nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
        guard result == noErr else { return OSStatus(eventNotHandledErr) }
        let shortcut = Unmanaged<SwitchShortcut>.fromOpaque(context).takeUnretainedValue()
        return MainActor.assumeIsolated { shortcut.press(key) }
      }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    guard status == noErr else {
      NSLog("Studio: could not install switcher handler (%d)", status)
      unregister()
      return false
    }
    step = onStep
    release = onRelease
    required = flags
    return true
  }

  private func press(_ key: EventHotKeyID) -> OSStatus {
    let index = Int(key.id &- firstID)
    guard key.signature == Self.signature, hotKeys.indices.contains(index) else {
      return OSStatus(eventNotHandledErr)
    }
    trigger(index == 1)
    return noErr
  }

  private func trigger(_ reverse: Bool) {
    // Carbon's release refers to the trigger key, not the modifier. Only
    // sample modifiers while switching, even if a quick tap has already ended.
    if timer == nil {
      let poll = DispatchSource.makeTimerSource(queue: .main)
      poll.schedule(deadline: .now() + .milliseconds(12), repeating: .milliseconds(12))
      poll.setEventHandler { [weak self] in
        guard let self, self.timer != nil,
          !CGEventSource.flagsState(.combinedSessionState).contains(self.required)
        else { return }
        self.cancelHold()
        self.release?()
      }
      timer = poll
      poll.resume()
    }
    step?(reverse)
  }

  func cancelHold() {
    timer?.cancel()
    timer = nil
  }

  func unregister() {
    cancelHold()
    commandTab?.stop()
    commandTab = nil
    for ref in hotKeys {
      let status = UnregisterEventHotKey(ref)
      if status != noErr { NSLog("Studio: could not unregister switcher shortcut (%d)", status) }
    }
    hotKeys.removeAll()
    if let handler {
      let status = RemoveEventHandler(handler)
      if status != noErr { NSLog("Studio: could not remove switcher handler (%d)", status) }
      self.handler = nil
    }
    step = nil
    release = nil
  }

  isolated deinit { unregister() }
}
