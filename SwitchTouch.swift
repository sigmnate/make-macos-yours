import AppKit
import IOKit

struct TouchFrame: Sendable {
  let device: Int
  let time: Double
  let count: Int
  let x: Double
  let y: Double
  var aspect = 1.625
  var resumed = false

  // MultitouchSupport's arm64 contact records are 96 bytes. States 3 and 4 are
  // contact and motion. A lifted finger may remain in the buffer for a few frames.
  fileprivate static func read(
    device: Int, time: Double, contacts: UnsafeRawPointer?, total: Int32
  ) -> TouchFrame? {
    guard time.isFinite, (0...32).contains(total), total == 0 || contacts != nil else { return nil }
    var count = 0
    var x = 0.0
    var y = 0.0
    if let contacts {
      for index in 0..<Int(total) {
        let sample = contacts.advanced(by: index * 96)
        let state = sample.loadUnaligned(fromByteOffset: 20, as: Int32.self)
        guard (0...7).contains(state) else { return nil }
        guard state == 3 || state == 4 else { continue }
        let u = sample.loadUnaligned(fromByteOffset: 32, as: Float.self)
        let v = sample.loadUnaligned(fromByteOffset: 36, as: Float.self)
        guard u.isFinite, v.isFinite, (-0.1...1.1).contains(u), (-0.1...1.1).contains(v)
        else { return nil }
        x += Double(max(0, min(u, 1)))
        y += Double(max(0, min(v, 1)))
        count += 1
      }
    }
    let divisor = Double(max(1, count))
    return TouchFrame(device: device, time: time, count: count, x: x / divisor, y: y / divisor)
  }
}

private typealias TouchCallback =
  @convention(c) (UnsafeRawPointer?, UnsafeRawPointer?, Int32, Double, Int32, UnsafeRawPointer?) ->
  Void

// The callback runs on a driver thread. Copy only a count and centroid before
// returning. A registration number rather than a pointer keeps late callbacks safe.
private let receiveTouchFrame: TouchCallback = { _, samples, total, time, _, context in
  guard let context,
    let frame = TouchFrame.read(
      device: Int(bitPattern: context), time: time, contacts: samples, total: total)
  else { return }
  DispatchQueue.main.async { SwitchTouch.deliver(frame) }
}

private struct TouchLibrary {
  typealias Device = UnsafeRawPointer
  let list: @convention(c) () -> Unmanaged<CFArray>?
  let dimensions:
    @convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
  let running: @convention(c) (Device) -> Bool
  let subscribe: @convention(c) (Device, TouchCallback, UnsafeRawPointer) -> Void
  let unsubscribe: @convention(c) (Device, TouchCallback) -> Void
  let start: @convention(c) (Device, Int32) -> Int32
  let stop: @convention(c) (Device) -> Int32

  // Resolve the optional framework just once. Never unload code under a callback.
  static let shared: Self? = {
    let binary = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    guard let library = dlopen(binary, RTLD_LOCAL | RTLD_LAZY),
      let list = dlsym(library, "MTDeviceCreateList"),
      let dimensions = dlsym(library, "MTDeviceGetSensorSurfaceDimensions"),
      let running = dlsym(library, "MTDeviceIsRunning"),
      let subscribe = dlsym(library, "MTRegisterContactFrameCallbackWithRefcon"),
      let unsubscribe = dlsym(library, "MTUnregisterContactFrameCallback"),
      let start = dlsym(library, "MTDeviceStart"),
      let stop = dlsym(library, "MTDeviceStop")
    else { return nil }
    return Self(
      list: unsafeBitCast(list, to: (@convention(c) () -> Unmanaged<CFArray>?).self),
      dimensions: unsafeBitCast(
        dimensions,
        to: (@convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) ->
          Int32).self),
      running: unsafeBitCast(running, to: (@convention(c) (Device) -> Bool).self),
      subscribe: unsafeBitCast(
        subscribe, to: (@convention(c) (Device, TouchCallback, UnsafeRawPointer) -> Void).self),
      unsubscribe: unsafeBitCast(
        unsubscribe, to: (@convention(c) (Device, TouchCallback) -> Void).self),
      start: unsafeBitCast(start, to: (@convention(c) (Device, Int32) -> Int32).self),
      stop: unsafeBitCast(stop, to: (@convention(c) (Device) -> Int32).self))
  }()

  func trackpadAspect(_ device: Device) -> Double? {
    // Dimensions are in hundredths of a millimetre. Ignore mice and Touch Bars.
    var width: Int32 = 0
    var height: Int32 = 0
    guard dimensions(device, &width, &height) == 0 && width >= 7000 && height >= 4000
    else { return nil }
    return min(2, max(1, Double(width) / Double(height)))
  }
}

// A momentary gap in a moving contact should not commit the selected window.
// Use the driver time as well as a timer so queued frames retain their order.
@MainActor final class TouchContinuity {
  private var pending: TouchFrame?
  private var finish: Task<Void, Never>?
  private let emit: (TouchFrame) -> Void
  private var multiTouch = false
  init(_ emit: @escaping (TouchFrame) -> Void) { self.emit = emit }

  func push(_ frame: TouchFrame) {
    var next = frame
    if let pending {
      guard frame.count > 0 else { return }
      finish?.cancel()
      finish = nil
      self.pending = nil
      if frame.time - pending.time > 0.025 {
        multiTouch = false
        emit(pending)
      } else {
        next.resumed = true
      }
    }
    if frame.count >= 2 { multiTouch = true }
    if frame.count == 0 && multiTouch {
      pending = frame
      finish = Task { [weak self] in
        do { try await Task.sleep(for: .milliseconds(25)) } catch { return }
        guard let self, !Task.isCancelled, let end = self.pending else { return }
        self.pending = nil
        self.multiTouch = false
        self.finish = nil
        self.emit(end)
      }
    } else {
      emit(next)
    }
  }
  isolated deinit { finish?.cancel() }
}

@MainActor final class SwitchTouch {
  private static var nextID = 0
  private static var sinks = [Int: @MainActor (TouchFrame) -> Void]()
  private var devices: CFArray?
  private var attached = [Int: UnsafeRawPointer]()
  private var callback: (@MainActor (TouchFrame) -> Void)?
  private var contacts = Set<Int>()
  private var notifications: IONotificationPortRef?
  private var iterators = [io_iterator_t]()
  private var wake: NSObjectProtocol?
  private var update: Task<Void, Never>?

  fileprivate static func deliver(_ frame: TouchFrame) { sinks[frame.device]?(frame) }

  @discardableResult
  func start(_ callback: @escaping @MainActor (TouchFrame) -> Void) -> Bool {
    self.callback = callback
    if !attached.isEmpty { return true }
    connect()
    guard !attached.isEmpty else {
      self.callback = nil
      return false
    }
    watchDevices()
    return true
  }

  private func connect() {
    guard let api = TouchLibrary.shared, let devices = api.list()?.takeRetainedValue() else {
      return
    }
    self.devices = devices
    for i in 0..<CFArrayGetCount(devices) {
      guard let device = CFArrayGetValueAtIndex(devices, i),
        let aspect = api.trackpadAspect(device), !api.running(device)
      else { continue }
      Self.nextID += 1
      let id = Self.nextID
      guard let context = UnsafeRawPointer(bitPattern: id) else { continue }
      api.subscribe(device, receiveTouchFrame, context)
      guard api.start(device, 0) == 0 else {
        api.unsubscribe(device, receiveTouchFrame)
        continue
      }
      attached[id] = device
      let continuity = TouchContinuity { [weak self] frame in
        guard let self else { return }
        if frame.count > 0 {
          self.contacts.insert(id)
        } else if self.contacts.remove(id) == nil {
          return
        }
        self.callback?(frame)
      }
      Self.sinks[id] = { frame in
        var adjusted = frame
        adjusted.aspect = aspect
        continuity.push(adjusted)
      }
    }
    if attached.isEmpty { self.devices = nil }
  }

  private func disconnect() {
    if let api = TouchLibrary.shared {
      for (id, device) in attached {
        Self.sinks[id] = nil
        // Stop only our own client, then detach the callback after the stream ends.
        _ = api.stop(device)
        api.unsubscribe(device, receiveTouchFrame)
      }
    }
    attached.removeAll()
    contacts.removeAll()
    devices = nil
  }

  private func refreshDevices() {
    update?.cancel()
    update = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(350))
      guard !Task.isCancelled, let self, let callback = self.callback else { return }
      let active = self.contacts
      self.disconnect()
      self.connect()
      for device in active {
        callback(
          TouchFrame(
            device: device, time: ProcessInfo.processInfo.systemUptime, count: 0, x: 0, y: 0))
      }
    }
  }

  private func watchDevices() {
    guard wake == nil else { return }
    wake = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.refreshDevices() }
    }
    guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
    notifications = port
    IONotificationPortSetDispatchQueue(port, .main)
    for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
      var iterator: io_iterator_t = 0
      let changed: IOServiceMatchingCallback = { _, iterator in
        MainActor.assumeIsolated {
          SwitchTouch.drain(iterator)
          SwitchTouch.observers[iterator]?()
        }
      }
      if IOServiceAddMatchingNotification(
        port, kind, IOServiceMatching("AppleMultitouchDevice"), changed, nil, &iterator
      ) == KERN_SUCCESS {
        Self.observers[iterator] = { [weak self] in self?.refreshDevices() }
        iterators.append(iterator)
        Self.drain(iterator)
      }
    }
  }

  private static var observers = [io_iterator_t: @MainActor () -> Void]()
  private static func drain(_ iterator: io_iterator_t) {
    while case let device = IOIteratorNext(iterator), device != 0 { IOObjectRelease(device) }
  }

  func stop() {
    callback = nil
    update?.cancel()
    update = nil
    if let wake {
      NSWorkspace.shared.notificationCenter.removeObserver(wake)
      self.wake = nil
    }
    for iterator in iterators {
      Self.observers[iterator] = nil
      IOObjectRelease(iterator)
    }
    iterators.removeAll()
    if let notifications {
      IONotificationPortDestroy(notifications)
      self.notifications = nil
    }
    disconnect()
  }

  isolated deinit { stop() }
}
