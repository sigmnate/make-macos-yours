import AppKit
import IOKit.hidsystem
import IOKit.ps
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers

struct NotchGeometry: Equatable {
  let closed: CGRect
  let music: CGRect
  let open: CGRect
  let toast: CGRect
  let hasCutout: Bool
  let cutout: CGFloat
  let indicators: Bool

  init(
    frame: CGRect, inset: CGFloat, leftWidth: CGFloat, rightWidth: CGFloat,
    showIndicators: Bool = true, design: NotchDesign = .init()
  ) {
    let gap = frame.width - leftWidth - rightWidth
    let physical =
      inset > 0 && leftWidth > 0 && rightWidth > 0 && gap > 0 && gap < frame.width * 0.6
    hasCutout = physical
    cutout = physical ? ceil(gap) : 116
    let wide = min(frame.width, max(max(440, min(590, design.width.rounded())), cutout + 210))
    // An inset on each side keeps hit-testing strictly within the physical
    // camera cutout, even on displays with fractional auxiliary bounds.
    indicators = !physical || showIndicators
    let compact = indicators ? min(wide, cutout + 158) : max(1, floor(gap) - 2)
    let height = physical ? inset : 30
    let center = physical ? frame.minX + leftWidth + gap / 2 : frame.midX
    func anchored(_ w: CGFloat, _ h: CGFloat) -> CGRect {
      CGRect(
        x: min(frame.maxX - w, max(frame.minX, center - w / 2)), y: frame.maxY - h, width: w,
        height: h)
    }
    let base = anchored(compact, height)
    // Free the area to the right of the camera when the gauge is disabled.
    if physical && indicators && !design.showBattery {
      closed = CGRect(x: base.minX, y: base.minY, width: max(1, base.width - 65), height: height)
    } else {
      closed = base
    }
    // Allow 18 pt for the rounded shoulder, 23 for artwork and 8 beside
    // each edge of the actual camera. Keep the menu bar height unchanged.
    music = anchored(min(wide, cutout + 98), height)
    open = anchored(wide, height + 114)
    toast = anchored(max(compact, min(386, wide)), height + 45)
  }

  func frame(for mode: NotchMode, playing: Bool = false) -> CGRect {
    switch mode {
    case .open: open
    case .closed: playing ? music : closed
    case .toast: toast
    }
  }

  // AppKit's viewport uses a bottom-left origin. Keep the SwiftUI canvas
  // at the same screen coordinates even when the input window is smaller.
  func canvas(in viewport: CGRect) -> CGRect {
    open.offsetBy(dx: -viewport.minX, dy: -viewport.minY)
  }

  // The SwiftUI surface is measured downwards from the top of the display.
  func surface(for mode: NotchMode, playing: Bool = false) -> CGRect {
    let visible = frame(for: mode, playing: playing)
    return CGRect(x: visible.minX - open.minX, y: 0, width: visible.width, height: visible.height)
  }

  @MainActor init(_ screen: NSScreen, showIndicators: Bool = true, design: NotchDesign = .init()) {
    let safe = screen.safeAreaInsets.top
    self.init(
      frame: safe > 0 ? screen.frame : screen.visibleFrame, inset: safe,
      leftWidth: screen.auxiliaryTopLeftArea?.width ?? 0,
      rightWidth: screen.auxiliaryTopRightArea?.width ?? 0, showIndicators: showIndicators,
      design: design)
  }
}

@MainActor enum NotchSettings {
  static var onOpen: (() -> Void)?
  static let island = NotchController()
  static var enabled: Bool {
    island.preferences.enabled && (island.available || island.preferences.virtual)
  }
  static func start() { island.start() }
  static func stop() { island.stop() }
  static func open() { island.settings() }
}

struct NotchPreferences: Codable, Equatable {
  private var savedDesign: NotchDesign?
  var design: NotchDesign {
    get { savedDesign ?? NotchDesign() }
    set { savedDesign = newValue }
  }
  var enabled = true
  var virtual = false
  private var revealOnHoverOnly: Bool?
  var hoverOnly: Bool {
    get { revealOnHoverOnly == true }
    set { revealOnHoverOnly = newValue }
  }
  private var hidePlayer: Bool?
  var showPlayer: Bool {
    get { hidePlayer != true }
    set { hidePlayer = newValue ? nil : true }
  }
  private var hideCompactMusic: Bool?
  var compactMusic: Bool {
    get { hideCompactMusic != true }
    set { hideCompactMusic = newValue ? nil : true }
  }
  private var savedMeter: MeterColors?
  var meterColors: MeterColors {
    get { savedMeter ?? MeterColors() }
    set { savedMeter = newValue == MeterColors() ? nil : newValue }
  }
  var accentHex: String {
    design.accentHex ?? ["78CAFF", "96E8BF", "FFB55E", "D1B5FF"][min(3, max(0, accent))]
  }
  func meterPalette(cover: ArtworkPalette?) -> ArtworkPalette {
    meterColors.resolved(cover: cover, accent: accentHex)
  }
  var showsMusicAtRest: Bool { enabled && showPlayer && compactMusic }
  var idleIndicators: Bool { indicators && !hoverOnly }
  private var hiddenIndicators: Bool?
  var indicators: Bool {
    get { hiddenIndicators != true }
    set { hiddenIndicators = !newValue }
  }
  var hover = true
  var delay = 0.25
  var accent = 0
  var alerts = true
  var sound = true
  var minutes = 25
  var pinOnClick = false
  var tint: Color {
    if let custom = design.customTint { return custom }
    return switch accent {
    case 1: .init(red: 0.59, green: 0.91, blue: 0.75)
    case 2: .init(red: 1, green: 0.71, blue: 0.37)
    case 3: .init(red: 0.82, green: 0.71, blue: 1)
    default: .init(red: 0.47, green: 0.79, blue: 1)
    }
  }
}

struct NotchPower: Equatable {
  var level: Int
  var ac: Bool
  var charging: Bool
  var symbol: String {
    if charging { return "battery.100percent.bolt" }
    let step = Int((Double(level) / 25).rounded()) * 25
    return "battery.\(step)percent"
  }
  func color(lowThreshold: Int) -> Color {
    charging ? .green : level <= lowThreshold && !ac ? .red : .white
  }

  static func read() -> Self? {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
    else { return nil }
    for source in sources {
      guard
        let row = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
          as? [String: Any],
        row[kIOPSTypeKey] as? String == "InternalBattery",
        let value = row[kIOPSCurrentCapacityKey] as? Int,
        (0...100).contains(value)
      else { continue }
      return .init(
        level: value, ac: row[kIOPSPowerSourceStateKey] as? String == "AC Power",
        charging: row[kIOPSIsChargingKey] as? Bool == true)
    }
    return nil
  }
}

private final class NotchPanel: NSPanel {
  var entered: ((Bool) -> Void)?
  var clicked: (() -> Void)?
  var handleSettings: (() -> Void)?
  override var canBecomeMain: Bool { false }
  override var canBecomeKey: Bool { false }
  func fit(_ viewport: CGRect) {
    if frame != viewport { setFrame(viewport, display: false) }
    (contentView as? NotchHost)?.placeCanvas(in: frame)
  }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
  override func sendEvent(_ event: NSEvent) {
    if event.type == .rightMouseDown {
      handleSettings?()
      return
    }
    if event.type == .leftMouseDown, let clicked {
      clicked()
      return
    }
    super.sendEvent(event)
  }
  init(_ rect: CGRect) {
    super.init(
      contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    title = studioText("Динамическая чёлка", "Dynamic notch")
    collectionBehavior = [
      .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle, .transient,
    ]
    hidesOnDeactivate = false
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    isReleasedWhenClosed = false
    isMovable = false
    animationBehavior = .none
    acceptsMouseMovedEvents = true
    isExcludedFromWindowsMenu = true
  }
}

// Move only the outline on the compositor. The two content layouts crossfade
// at their final sizes, independent of how often SwiftUI updates the player.
struct NotchTransition {
  let motion: NotchMotion
  let duration: Double

  init?(_ design: NotchDesign, reduceMotion: Bool, playback: Bool = false) {
    guard !reduceMotion, design.duration > 0 else { return nil }
    motion = playback ? .smooth : design.motion
    duration = playback ? 0.16 : design.duration
  }

  func animation(maximumFPS: Int) -> CABasicAnimation {
    let animation: CABasicAnimation
    if motion == .spring {
      animation = CASpringAnimation(perceptualDuration: duration, bounce: 0.11)
    } else {
      animation = CABasicAnimation()
      animation.duration = duration
      animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0, 0.25, 1)
    }
    animation.keyPath = "path"
    if maximumFPS > 0 {
      let rate = Float(maximumFPS)
      animation.preferredFrameRateRange = .init(
        minimum: min(60, rate), maximum: rate, preferred: rate)
    }
    return animation
  }
}

private final class NotchHost: NSView {
  private let surface = NSView()
  private let outline = CAShapeLayer()
  private let canvas: NSHostingView<NotchFace>
  var rootView: NotchFace {
    get { canvas.rootView }
    set { canvas.rootView = newValue }
  }
  init(rootView: NotchFace) {
    canvas = NSHostingView(rootView: rootView)
    super.init(frame: CGRect(origin: .zero, size: rootView.geometry.closed.size))
    clipsToBounds = true
    autoresizesSubviews = false
    canvas.sizingOptions = []
    surface.wantsLayer = true
    surface.autoresizesSubviews = false
    surface.layer?.mask = outline
    addSubview(surface)
    surface.addSubview(canvas)
    placeCanvas(in: rootView.geometry.closed)
    updateOutline()
  }
  required init?(coder: NSCoder) { nil }
  func placeCanvas(in viewport: CGRect) {
    let target = rootView.geometry.canvas(in: viewport)
    if surface.frame != target { surface.frame = target }
    if canvas.frame != surface.bounds { canvas.frame = surface.bounds }
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    outline.contentsScale = window?.backingScaleFactor ?? 1
  }
  func updateOutline(
    _ transition: NotchTransition? = nil, completion: (@MainActor () -> Void)? = nil
  ) {
    let model = rootView.model
    let rect = rootView.geometry.surface(for: model.mode, playing: model.musicPresent)
    let edge = NotchEdge(surface: rect, corner: model.preferences.design.radius)
    let path = edge.layerPath(in: surface.bounds)
    // A reversal starts at the visible contour, never the old destination.
    let start = outline.presentation()?.path ?? outline.path
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    outline.frame = surface.bounds
    outline.path = path
    outline.opacity = 1
    guard let transition, let start, start != path else {
      outline.removeAnimation(forKey: "path")
      if let completion { completion() } else { finishOutline() }
      return
    }
    let animation = transition.animation(maximumFPS: window?.screen?.maximumFramesPerSecond ?? 0)
    animation.fromValue = start
    animation.toValue = path
    CATransaction.setCompletionBlock { Task { @MainActor in completion?() } }
    outline.add(animation, forKey: "path")
  }
  func finishOutline() {
    // Keep the moving edge opaque right up to the physical cutout.
    let model = rootView.model
    if model.hoverOnly && model.mode == .closed && !model.musicPresent {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      outline.opacity = 0.01
      CATransaction.commit()
    }
  }
  private var region: NSTrackingArea?
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let region { removeTrackingArea(region) }
    let area = NSTrackingArea(
      rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways], owner: self,
      userInfo: nil)
    region = area
    addTrackingArea(area)
  }
  override func mouseEntered(with event: NSEvent) { (window as? NotchPanel)?.entered?(true) }
  override func mouseExited(with event: NSEvent) { (window as? NotchPanel)?.entered?(false) }
}

enum NotchMode: Hashable { case closed, open, toast }
struct NotchNotice {
  static var example: Self {
    .init(
      icon: "powerplug.fill", text: studioText("Питание от сети", "Power connected"), color: .green)
  }
  let icon: String
  let text: String
  let color: Color
}

struct NotchTimer {
  var end: Date?
  var paused: Int?
  var total = 0
  var active: Bool { end != nil || paused != nil }
  func seconds(at date: Date, defaultMinutes: Int) -> Int {
    if let end { return max(0, Int(ceil(end.timeIntervalSince(date)))) }
    return paused ?? defaultMinutes * 60
  }
  func text(at date: Date, defaultMinutes: Int) -> String {
    let n = seconds(at: date, defaultMinutes: defaultMinutes)
    return String(format: "%02d:%02d", n / 60, n % 60)
  }
}

@MainActor final class NotchController: ObservableObject {
  let playback = NotchPlayback()
  fileprivate let audio = NotchAudio()
  @Published private(set) var musicPresent = false
  private var screensAsleep = false
  private var sessionInactive = false
  private let defaults: UserDefaults
  // Local assignments are separate from appearance, history and shareable profiles.
  private static let appsKey = "studio.dynamicNotch.localApps.v1"
  @Published private var appIDs: [String: String]
  fileprivate func application(_ slot: NotchShortcut) -> NotchApp {
    NotchApp.resolve(appIDs[slot.rawValue] ?? slot.rawValue)
  }
  fileprivate func setApplication(_ id: String?, for slot: NotchShortcut) {
    appIDs[slot.rawValue] = id == slot.rawValue ? nil : id
    if appIDs.isEmpty {
      defaults.removeObject(forKey: Self.appsKey)
    } else {
      defaults.set(appIDs, forKey: Self.appsKey)
    }
  }
  private static let key = "studio.dynamicNotch.v1"
  @Published var preferences: NotchPreferences {
    didSet {
      if let data = try? JSONEncoder().encode(preferences) { defaults.set(data, forKey: Self.key) }
      if oldValue.enabled && !preferences.enabled { reset() }
      if preferences.hoverOnly != oldValue.hoverOnly && hoverOnly {
        pinned = false
        if mode == .toast { show(.closed) }
      }
      if preferences.enabled != oldValue.enabled || preferences.virtual != oldValue.virtual
        || preferences.indicators != oldValue.indicators
        || preferences.hoverOnly != oldValue.hoverOnly
        || preferences.design.width != oldValue.design.width
        || preferences.design.radius != oldValue.design.radius
        || preferences.design.showBattery != oldValue.design.showBattery
      {
        refresh(
          forceOutline: preferences.design.radius != oldValue.design.radius
            || preferences.hoverOnly != oldValue.hoverOnly)
      }
      if oldValue.showPlayer != preferences.showPlayer
        || oldValue.compactMusic != preferences.compactMusic
      {
        updatePlayback()
      }
      if preferences.hoverOnly != oldValue.hoverOnly || preferences.hover != oldValue.hover
        || preferences.delay != oldValue.delay
        || preferences.design.exitDelay != oldValue.design.exitDelay
      {
        rescheduleHover()
      }
    }
  }
  @Published private(set) var mode = NotchMode.closed
  @Published private(set) var pinned = false
  @Published private(set) var timer = NotchTimer()
  @Published private(set) var power: NotchPower?
  @Published private(set) var notice: NotchNotice?
  @Published private(set) var available = false

  var hoverOnly: Bool { preferences.hoverOnly && available }
  private var panel: NotchPanel?
  private var geometry: NotchGeometry?
  private var source: CFRunLoopSource?
  private var observing = false
  private var observers: [(NotificationCenter, NSObjectProtocol)] = []
  private var hoverTask: Task<Void, Never>?
  private var transitionID = 0
  private var toastTask: Task<Void, Never>?
  private var timerTask: Task<Void, Never>?
  private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    appIDs = defaults.dictionary(forKey: Self.appsKey) as? [String: String] ?? [:]
    var pref =
      defaults.data(forKey: Self.key).flatMap {
        try? JSONDecoder().decode(NotchPreferences.self, from: $0)
      } ?? NotchPreferences()
    pref.delay = min(0.8, max(0.1, pref.delay))
    pref.minutes = min(99, max(1, pref.minutes))
    pref.accent = min(3, max(0, pref.accent))
    preferences = pref
    power = NotchPower.read()
    playback.activityChanged = { [weak self] in self?.updateMusic() }
    playback.scrubbingChanged = { [weak self] active in
      guard let self, self.mode == .open else { return }
      if active { self.hoverTask?.cancel() } else { self.rescheduleHover() }
    }
  }
  func start() {
    guard !observing else { return }
    observing = true
    for (center, name) in [
      (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification),
      (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
    ] {
      let entry = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.refresh()
          self?.readPower()
          self?.armTimer()
        }
      }
      observers.append((center, entry))
    }
    let workspace = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
      NSWorkspace.sessionDidResignActiveNotification,
      NSWorkspace.sessionDidBecomeActiveNotification,
    ] {
      let entry = workspace.addObserver(forName: name, object: nil, queue: .main) {
        [weak self] note in
        MainActor.assumeIsolated {
          guard let self else { return }
          switch note.name {
          case NSWorkspace.screensDidSleepNotification: self.screensAsleep = true
          case NSWorkspace.screensDidWakeNotification: self.screensAsleep = false
          case NSWorkspace.sessionDidResignActiveNotification: self.sessionInactive = true
          default: self.sessionInactive = false
          }
          self.updatePlayback()
        }
      }
      observers.append((workspace, entry))
    }
    source = IOPSNotificationCreateRunLoopSource(
      { context in
        guard let context else { return }
        MainActor.assumeIsolated {
          Unmanaged<NotchController>.fromOpaque(context).takeUnretainedValue().readPower()
        }
      }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
    if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    refresh()
  }
  func stop() {
    observing = false
    sessionInactive = false
    screensAsleep = false
    if let source { CFRunLoopSourceInvalidate(source) }
    source = nil
    for (center, entry) in observers { center.removeObserver(entry) }
    observers.removeAll()
    reset()
    removePanel()
  }
  private func removePanel() {
    audio.stop()
    transitionID &+= 1
    toastTask?.cancel()
    hoverTask?.cancel()
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
    geometry = nil
    playback.stop()
    musicPresent = false
    mode = .closed
    pinned = false
    notice = nil
  }
  private func refresh(forceOutline: Bool = false) {
    guard observing else { return }
    let screens = NSScreen.screens.map {
      NotchGeometry($0, showIndicators: preferences.idleIndicators, design: preferences.design)
    }
    let real = screens.first(where: { $0.hasCutout })
    if available != (real != nil) {
      available = real != nil
      if hoverOnly {
        pinned = false
        if mode == .toast { show(.closed) }
      }
    }
    let choice = real ?? (preferences.virtual ? screens.first : nil)
    guard preferences.enabled, let choice, choice.open.width >= 420 else {
      removePanel()
      return
    }
    if let panel, let host = panel.contentView as? NotchHost {
      guard geometry != choice || forceOutline else { return }
      // A width slider can update many times per second. Keep the current
      // window, active timer, pinned state and pending notifications.
      transitionID &+= 1
      geometry = choice
      host.rootView = NotchFace(model: self, geometry: choice, preview: false)
      panel.fit(choice.frame(for: mode, playing: musicPresent))
      host.updateOutline()
      rescheduleHover()
      return
    }
    removePanel()
    geometry = choice
    let window = NotchPanel(choice.closed)
    let host = NotchHost(rootView: NotchFace(model: self, geometry: choice, preview: false))
    window.contentView = host
    window.entered = { [weak self] inside in self?.pointer(inside) }
    window.handleSettings = { [weak self] in self?.settings() }
    panel = window
    installClick()
    window.fit(choice.closed)
    window.orderFrontRegardless()
    updatePlayback()
  }

  private var canMonitor: Bool {
    observing && panel != nil && !screensAsleep && !sessionInactive && preferences.enabled
  }

  private func updatePlayback() {
    if canMonitor && preferences.showPlayer && (preferences.compactMusic || mode == .open) {
      playback.start()
    } else {
      playback.stop()
    }
    updateMusic()
  }

  private func updateMusic() {
    let current = playback.track
    let active = canMonitor && preferences.showsMusicAtRest && current?.isPlaying == true
    if active && mode == .closed, let current {
      audio.start(bundleID: current.bundleID, pid: current.pid)
    } else {
      audio.stop()
    }
    guard active != musicPresent else { return }
    guard mode == .closed, let geometry else {
      musicPresent = active
      return
    }
    // Playback changes must never open the full panel or take focus. Shrink
    // the actual event region as well, so adjacent menu items work at rest.
    let next = geometry.frame(for: .closed, playing: active)
    transition(to: next, playback: true) {
      musicPresent = active
    }
    rescheduleHover()
  }

  // A transition only changes the outline inside the fixed canvas. Keep both
  // endpoints visible until the mask settles, then release the unused menu area.
  private func transition(to target: CGRect, playback: Bool = false, change: () -> Void) {
    guard let panel, let host = panel.contentView as? NotchHost else { return }
    transitionID &+= 1
    let id = transitionID
    let motion = NotchTransition(preferences.design, reduceMotion: reduceMotion, playback: playback)
    let viewport = motion == nil ? target : panel.frame.union(target)
    if panel.frame != viewport { panel.fit(viewport) }
    withAnimation(motion.map { .easeOut(duration: $0.duration * 0.72) }, change)
    host.updateOutline(motion) { [weak self, weak host] in
      guard let self, self.transitionID == id, let geometry = self.geometry else { return }
      host?.finishOutline()
      let current = geometry.frame(for: self.mode, playing: self.musicPresent)
      if self.panel?.frame != current {
        self.panel?.fit(current)
        if self.hoverOnly && self.pointerInside { self.rescheduleHover() }
      }
    }
  }

  private func installClick() {
    panel?.clicked = { [weak self] in
      guard let self, !self.hoverOnly, self.pointerInside else { return }
      self.pinned = self.preferences.pinOnClick
      self.show(.open)
    }
  }
  private var pointerInside: Bool {
    guard panel != nil, let geometry else { return false }
    // Blank parts of the temporary viewport should never reopen the panel.
    let hit = geometry.frame(for: mode, playing: musicPresent)
    return hit.union(hit.offsetBy(dx: 0, dy: 1)).contains(NSEvent.mouseLocation)
  }
  private func rescheduleHover() {
    guard panel != nil else { return }
    pointer(pointerInside)
  }
  private func pointer(_ inside: Bool) {
    hoverTask?.cancel()
    if inside {
      guard hoverOnly || preferences.hover, mode != .open else { return }
    } else if pinned || playback.isScrubbing || mode != .open {
      return
    }
    let delay = inside ? preferences.delay : preferences.design.exitDelay
    hoverTask = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(delay)) } catch { return }
      guard let self, self.panel != nil, !self.pinned, self.pointerInside == inside
      else { return }
      self.show(inside ? .open : .closed)
    }
  }
  private func show(_ state: NotchMode) {
    guard let panel, let geometry, mode != state else { return }
    hoverTask?.cancel()
    if state != .toast {
      toastTask?.cancel()
      notice = nil
    }
    let frame = geometry.frame(for: state, playing: musicPresent)
    if state == .open {
      panel.clicked = nil
      playback.resetPage()
    } else {
      installClick()
    }
    transition(to: frame) {
      mode = state
    }
    updatePlayback()
  }
  func togglePin() {
    guard !hoverOnly else { return }
    pinned.toggle()
    if !pinned, let panel, !panel.frame.contains(NSEvent.mouseLocation) { pointer(false) }
  }
  func settings() {
    start()
    if !pinned { show(.closed) }
    NotchSettings.onOpen?()
  }
  func testAlert() { announce(.example) }
  private func readPower() {
    let prior = power
    let current = NotchPower.read()
    guard prior != current else { return }
    power = current
    guard let current, let prior, preferences.alerts else { return }
    let design = preferences.design
    if design.powerAlerts, prior.ac != current.ac {
      announce(
        .init(
          icon: current.ac ? "powerplug.fill" : "battery.50percent",
          text: current.ac
            ? studioText("Питание от сети", "Power connected")
            : studioText("Питание от батареи", "On battery"),
          color: current.ac ? .green : .white))
    } else if design.lowAlerts, !current.ac, current.level <= design.lowThreshold,
      prior.level > design.lowThreshold || prior.ac
    {
      announce(
        .init(
          icon: "battery.25percent", text: studioText("Низкий заряд", "Low battery"), color: .red))
    }
  }
  private func announce(_ item: NotchNotice) {
    guard panel != nil, !hoverOnly || mode == .open else { return }
    notice = item
    if mode != .open { show(.toast) }
    toastTask?.cancel()
    let duration = preferences.design.alertDuration
    toastTask = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(duration)) } catch { return }
      guard let self else { return }
      if self.mode == .toast { self.show(.closed) }
      if self.mode == .open { self.notice = nil }
    }
  }
  func toggleTimer() {
    if timer.end != nil {
      timer.paused = timer.seconds(at: Date(), defaultMinutes: preferences.minutes)
      timer.end = nil
    } else {
      let seconds = timer.paused ?? preferences.minutes * 60
      if !timer.active { timer.total = seconds }
      timer.end = Date().addingTimeInterval(Double(seconds))
      timer.paused = nil
    }
    armTimer()
  }
  func reset() {
    timerTask?.cancel()
    timer = NotchTimer()
  }
  private func armTimer() {
    timerTask?.cancel()
    guard let end = timer.end else { return }
    timerTask = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow))) } catch { return }
      guard let self, self.timer.end == end else { return }
      self.reset()
      self.announce(
        .init(
          icon: "timer", text: studioText("Время вышло", "Time’s up"), color: self.preferences.tint)
      )
      if self.preferences.sound { NSSound(named: "Tink")?.play() }
    }
  }
  private func unavailableApp() {
    announce(
      .init(
        icon: "app.dashed", text: studioText("Приложение недоступно", "App unavailable"),
        color: .orange))
  }
  private func launchApp(_ app: NotchApp) {
    guard let url = NotchApp.installed(app.id) else {
      unavailableApp()
      return
    }
    if !pinned { show(.closed) }
    if app.id == NotchShortcut.finder.rawValue {
      if !NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser) {
        unavailableApp()
      }
    } else {
      NSWorkspace.shared.openApplication(at: url, configuration: .init()) { [weak self] _, error in
        if error != nil { Task { @MainActor in self?.unavailableApp() } }
      }
    }
  }
  func launch(_ shortcut: NotchShortcut) { launchApp(application(shortcut)) }
  func media(_ code: Int32) {
    guard CGPreflightPostEventAccess() else {
      announce(
        .init(
          icon: "lock.fill",
          text: studioText("Нужен универсальный доступ", "Accessibility access needed"),
          color: .orange))
      return
    }
    for state in [0xA, 0xB] {
      let flags = state << 8
      NSEvent.otherEvent(
        with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(flags)),
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil, subtype: 8,
        data1: Int(code) << 16 | flags, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
    }
  }
}

enum NotchShortcut: String, CaseIterable {
  case finder = "com.apple.finder"
  case calendar = "com.apple.iCal"
  case notes = "com.apple.Notes"

}

@MainActor private final class NotchApp {
  let id: String
  let title: String
  let icon: NSImage?
  private static let cache = NSCache<NSString, NotchApp>()
  static func installed(_ id: String) -> URL? {
    guard !id.isEmpty, id.utf8.count <= 255,
      id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".-_".contains($0)) }),
      let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
      url.isFileURL, url.pathExtension.lowercased() == "app",
      let bundle = Bundle(url: url), bundle.bundleIdentifier == id,
      bundle.infoDictionary?["CFBundlePackageType"] as? String == "APPL",
      let executable = bundle.executableURL,
      FileManager.default.isExecutableFile(atPath: executable.path)
    else { return nil }
    return url
  }
  private init(id: String, url: URL?) {
    self.id = id
    if let url {
      var name = FileManager.default.displayName(atPath: url.path)
      if name.lowercased().hasSuffix(".app") { name.removeLast(4) }
      title = name
      icon = NSWorkspace.shared.icon(forFile: url.path)
    } else {
      title = studioText("Недоступно", "Unavailable")
      icon = nil
    }
  }
  static func resolve(_ id: String) -> NotchApp {
    if let app = cache.object(forKey: id as NSString) { return app }
    let app = NotchApp(id: id, url: installed(id))
    if app.icon != nil { cache.setObject(app, forKey: id as NSString) }
    return app
  }
  static func selected(_ url: URL) -> String? {
    guard url.isFileURL, let id = Bundle(url: url)?.bundleIdentifier, let installed = installed(id),
      installed.resolvingSymlinksInPath().standardizedFileURL.path
        == url.resolvingSymlinksInPath().standardizedFileURL.path
    else { return nil }
    cache.removeObject(forKey: id as NSString)
    return id
  }
}

struct NotchAppPicker: View {
  @ObservedObject var model: NotchController

  var body: some View {
    ForEach(NotchShortcut.allCases, id: \.self) { slot in
      let app = model.application(slot)
      let number = (NotchShortcut.allCases.firstIndex(of: slot) ?? 0) + 1
      let label = studioText("Приложение ", "Application ") + String(number)
      HStack(spacing: 8) {
        Text(String(number)).monospacedDigit().foregroundStyle(.secondary)
        Button {
          choose(slot)
        } label: {
          HStack(spacing: 7) {
            Group {
              if let icon = app.icon {
                Image(nsImage: icon).resizable()
              } else {
                Image(systemName: "app.dashed").resizable().padding(4)
              }
            }.frame(width: 26, height: 26)
            Text(app.title).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Image(systemName: "ellipsis.circle").foregroundStyle(.secondary)
          }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(studioText("Выбрать приложение…", "Choose application…"))
        .accessibilityLabel(label + ", " + app.title)
        .accessibilityIdentifier("notch.app.\(number)")
        Button {
          model.setApplication(nil, for: slot)
        } label: {
          Image(systemName: "arrow.counterclockwise")
        }.buttonStyle(.borderless).disabled(app.id == slot.rawValue)
          .help(studioText("Вернуть исходное приложение", "Restore default app"))
          .accessibilityLabel(
            studioText("Сбросить приложение ", "Reset application ") + String(number))
      }
    }
    Text(
      studioText(
        "Выбор сохраняется на этом Mac для всех профилей.",
        "These apps are shared by all profiles on this Mac.")
    )
    .font(.callout).foregroundStyle(.secondary)
  }

  private func choose(_ slot: NotchShortcut) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.applicationBundle]
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.allowsMultipleSelection = false
    panel.treatsFilePackagesAsDirectories = false
    panel.directoryURL =
      FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
    panel.prompt = studioText("Выбрать", "Choose")
    guard panel.runModal() == .OK else { return }
    guard let url = panel.url, let id = NotchApp.selected(url) else {
      let alert = NSAlert()
      alert.messageText = studioText("Не удалось выбрать приложение", "Couldn’t select this app")
      alert.informativeText = studioText(
        "Выберите установленное приложение. Если есть несколько копий, выберите основную.",
        "Choose an installed app. If you have several copies, choose the default one.")
      alert.runModal()
      return
    }
    model.setApplication(id, for: slot)
  }
}

// A shallow, concave shoulder joins the menu bar, with a continuous black
// surface through the physical camera gap. Only the container changes size.
struct NotchEdge: Shape {
  var surface: CGRect
  var corner: CGFloat
  func layerPath(in bounds: CGRect) -> CGPath {
    // SwiftUI draws downwards, AppKit's unflipped backing layer draws upwards.
    path(in: bounds)
      .applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.height))
      .cgPath
  }
  var animatableData: AnimatablePair<CGRect.AnimatableData, CGFloat> {
    get { .init(surface.animatableData, corner) }
    set {
      surface.animatableData = newValue.first
      corner = newValue.second
    }
  }
  func path(in bounds: CGRect) -> Path {
    let r = surface
    let lip: CGFloat = 9
    let radius = min(corner, r.height * 0.45)
    var p = Path()
    p.move(to: .zero)
    p.addLine(to: .init(x: r.width, y: 0))
    p.addQuadCurve(to: .init(x: r.width - lip, y: lip), control: .init(x: r.width - lip, y: 0))
    p.addLine(to: .init(x: r.width - lip, y: r.height - radius))
    p.addQuadCurve(
      to: .init(x: r.width - lip - radius, y: r.height),
      control: .init(x: r.width - lip, y: r.height))
    p.addLine(to: .init(x: lip + radius, y: r.height))
    p.addQuadCurve(to: .init(x: lip, y: r.height - radius), control: .init(x: lip, y: r.height))
    p.addLine(to: .init(x: lip, y: lip))
    p.addQuadCurve(to: .zero, control: .init(x: lip, y: 0))
    return p.offsetBy(dx: r.minX, dy: 0)
  }
}

private struct NotchButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.contentShape(Rectangle()).opacity(configuration.isPressed ? 0.55 : 1)
      .scaleEffect(configuration.isPressed ? 0.91 : 1)
  }
}

struct NotchFace: View {
  @ObservedObject var model: NotchController
  let geometry: NotchGeometry
  let preview: Bool
  var previewMode: NotchMode
  @ObservedObject private var player: NotchPlayback
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  init(
    model: NotchController, geometry: NotchGeometry, preview: Bool, previewMode: NotchMode = .open
  ) {
    self.model = model
    self.geometry = geometry
    self.preview = preview
    self.previewMode = previewMode
    self.player = model.playback
  }
  private var showingPlayer: Bool {
    !preview && player.showingPlayer && (model.notice == nil || player.isScrubbing)
  }
  private var design: NotchDesign { prefs.design }
  private var prefs: NotchPreferences { model.preferences }
  private var mode: NotchMode { preview ? previewMode : model.mode }
  private var compactMusic: Bool { mode == .closed && model.musicPresent }
  private var shape: CGRect { geometry.surface(for: mode, playing: compactMusic) }
  private struct LayoutID: Hashable {
    let mode: NotchMode
    let compactMusic: Bool
  }
  private var contentFade: AnyTransition {
    guard !reduceMotion, design.duration > 0 else { return .identity }
    // Clear the previous clock and buttons before the new row is revealed.
    // The wider layout needs room at both shoulders before its text appears.
    let duration = mode == .closed ? min(0.20, design.duration) : design.duration
    let delay = mode == .open ? 0.35 : 0.18
    return .asymmetric(
      insertion: .opacity.animation(.easeInOut(duration: duration * 0.56).delay(duration * delay)),
      removal: .opacity.animation(.easeInOut(duration: duration * 0.28)))
  }
  private func shows(_ module: NotchModule) -> Bool {
    design.left == module || design.right == module
  }
  var body: some View {
    Group {
      if preview {
        face.background(Color.black)
          .clipShape(NotchEdge(surface: shape, corner: design.radius))
      } else {
        ZStack {
          Color.black
          face.id(LayoutID(mode: mode, compactMusic: compactMusic))
            .transition(contentFade).zIndex(1)
        }
        .frame(width: geometry.open.width, height: geometry.open.height)
      }
    }
    .allowsHitTesting(!preview)
    .accessibilityHidden(preview)
  }
  private var face: some View {
    VStack(spacing: 0) {
      if compactMusic {
        HStack(spacing: 0) {
          NotchMiniCover(
            artwork: player.artwork, tint: prefs.tint,
            side: min(23, max(1, geometry.music.height - 6)))
          Spacer(minLength: 0)
          NotchMiniMeter(
            audio: model.audio, palette: prefs.meterPalette(cover: player.palette),
            height: min(18, max(1, geometry.music.height - 8))
          )
        }
        .padding(.horizontal, 18)
        .frame(width: geometry.music.width, height: geometry.music.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
          [player.track?.title, player.track?.artist].compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: " — ")
        )
        .accessibilityIdentifier("notch.compact.player")
        .transition(.opacity)
      } else if mode == .closed && !geometry.indicators {
        Color.clear
      } else {
        HStack(spacing: 0) {
          stamp
          Spacer(minLength: 0)
          if mode == .open {
            if !preview && player.track != nil && model.notice == nil {
              key(
                showingPlayer ? "rectangle.split.2x1" : "music.note",
                showingPlayer
                  ? studioText("Показать модули", "Show modules")
                  : studioText("Сейчас играет", "Now Playing"),
                size: 26, ink: prefs.tint
              ) { player.switchPage() }
            }
            if !prefs.hoverOnly || !geometry.hasCutout {
              key(
                model.pinned ? "pin.fill" : "pin",
                model.pinned ? studioText("Открепить", "Unpin") : studioText("Закрепить", "Pin"),
                size: 26,
                ink: model.pinned ? prefs.tint : .secondary
              ) { model.togglePin() }
            }
            key(
              "gearshape.fill", studioText("Настройки чёлки", "Notch settings"), size: 26,
              ink: .secondary
            ) {
              model.settings()
            }
          } else if design.showBattery {
            battery
          }
        }
        .padding(.horizontal, 22)
        .frame(height: geometry.closed.height)
      }
      if mode == .open {
        Group {
          if player.loading && !preview {
            Color.clear
          } else if showingPlayer {
            NotchPlayerView(player: player, tint: prefs.tint)
          } else {
            controls
          }
        }.frame(width: geometry.open.width - 68, height: 100)
          .transition(.opacity)
      } else if mode == .toast, let notice = preview ? NotchNotice.example : model.notice {
        Label(notice.text, systemImage: notice.icon)
          .font(.system(size: 15, weight: .semibold)).foregroundStyle(notice.color)
          .frame(height: 33)
          .transition(.opacity)
      }
    }
    .frame(width: shape.width, height: shape.height, alignment: .top)
    .offset(x: shape.midX - geometry.open.width / 2)
    .frame(width: geometry.open.width, height: geometry.open.height, alignment: .top)
    .font(.system(size: 12, weight: .semibold, design: .rounded))
    .foregroundStyle(.white)
    .buttonStyle(NotchButtonStyle())
    .environment(\.colorScheme, .dark)
  }

  private var stamp: some View {
    Group {
      if model.timer.active && (mode != .open || showingPlayer || !shows(.timer)) {
        if model.timer.end == nil {
          countdown(Date())
        } else {
          TimelineView(.periodic(from: Date(), by: 1)) { countdown($0.date) }
        }
      } else if mode == .open && !showingPlayer && shows(.clock) {
        TimelineView(.everyMinute) { ctx in
          Text(TimeZone.current.abbreviation(for: ctx.date) ?? "UTC")
        }
      } else {
        TimelineView(.everyMinute) { ctx in
          Text(clockString(ctx.date))
        }
      }
    }
    .font(design.font(size: 12, weight: .semibold))
    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.68)
    .frame(width: 55, alignment: .center)
  }
  private func countdown(_ date: Date) -> some View {
    Text(model.timer.text(at: date, defaultMinutes: prefs.minutes)).foregroundStyle(prefs.tint)
  }
  private func clockString(_ date: Date, seconds: Bool = false) -> String {
    if design.time24 {
      let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
      return String(
        format: seconds ? "%02d:%02d:%02d" : "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0,
        parts.second ?? 0)
    }
    return date.formatted(date: .omitted, time: seconds ? .standard : .shortened)
  }
  private func sourceName(_ power: NotchPower) -> String {
    if power.charging { return studioText("Заряжается", "Charging") }
    if power.ac { return studioText("От сети", "Plugged in") }
    return studioText("Батарея", "Battery")
  }
  @ViewBuilder private var battery: some View {
    if let power = model.power {
      HStack(spacing: 4) {
        Text("\(power.level)%").font(design.font(size: 10, weight: .semibold)).monospacedDigit()
        Image(systemName: power.symbol).font(.system(size: 13, weight: .medium))
          .foregroundStyle(power.color(lowThreshold: design.lowThreshold))
      }.lineLimit(1).minimumScaleFactor(0.68).frame(width: 56)
    } else {
      Image(systemName: "powerplug.fill").font(.system(size: 15, weight: .medium)).foregroundStyle(
        prefs.tint
      ).frame(width: 56)
    }
  }
  private func key(
    _ symbol: String, _ title: String, size: CGFloat = 34, ink: Color = .white,
    fill: Color = .clear, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: size <= 26 ? 12 : 16, weight: .semibold))
        .foregroundStyle(ink).frame(width: size, height: size)
        .background(fill, in: Circle())
    }.help(title).accessibilityLabel(title)
  }
  private var controls: some View {
    VStack(spacing: 15) {
      HStack(alignment: .center, spacing: 14) {
        module(design.left)
        Divider().frame(height: 52).overlay(Color(white: 0.17))
        module(design.right)
      }
      if (model.notice != nil && !preview) || design.showDate
        || (design.showBattery && model.power != nil && !shows(.battery))
      {
        footer
      }
    }
  }

  private var footer: some View {
    HStack(spacing: 6) {
      if let item = model.notice, !preview {
        Label(item.text, systemImage: item.icon).foregroundStyle(item.color)
      } else if design.showDate {
        TimelineView(.everyMinute) { ctx in
          Text(ctx.date, format: .dateTime.weekday(.wide).day().month(.wide))
            .environment(\.locale, Locale(identifier: studioText("ru_RU", "en_US")))
        }
      }
      Spacer(minLength: 4)
      if design.showBattery, let power = model.power, !shows(.battery) {
        Text(sourceName(power))
        battery
      }
    }
    .font(.system(size: 11, weight: .medium)).foregroundStyle(Color(white: 0.65))
    .lineLimit(1).minimumScaleFactor(0.8)
  }

  private func module(_ item: NotchModule) -> some View {
    Group {
      switch item {
      case .timer:
        if model.timer.end == nil {
          timerControls(Date())
        } else {
          TimelineView(.periodic(from: Date(), by: 1)) { ctx in
            timerControls(ctx.date)
          }
        }
      case .media:
        mediaControls
      case .clock:
        VStack(spacing: 7) {
          heading(item.title, icon: "clock")
          TimelineView(.periodic(from: Date(), by: 1)) { ctx in
            value(clockString(ctx.date, seconds: true), size: 26)
          }
        }
      case .battery:
        powerControls
      case .shortcuts:
        shortcuts
      }
    }
    .frame(maxWidth: .infinity)
  }

  private func value(_ text: String, size: CGFloat = 28) -> some View {
    Text(text).font(design.font(size: size, weight: .medium)).monospacedDigit()
      .lineLimit(1).minimumScaleFactor(0.48)
  }

  private func heading(_ name: String, icon: String? = nil) -> some View {
    HStack(spacing: 6) {
      if let icon { Image(systemName: icon).foregroundStyle(prefs.tint) }
      Text(name)
    }.font(.system(size: 12, weight: .medium)).foregroundStyle(Color(white: 0.69))
      .lineLimit(1).minimumScaleFactor(0.75)
  }

  private var mediaControls: some View {
    VStack(spacing: 9) {
      heading(studioText("Медиапульт", "Media"), icon: "waveform")
      HStack(spacing: 10) {
        key("backward.end.fill", studioText("Назад", "Previous track")) {
          model.media(NX_KEYTYPE_PREVIOUS)
        }
        key(
          "playpause.fill", studioText("Воспроизведение или пауза", "Play or pause"), size: 40,
          ink: .black, fill: .white
        ) { model.media(NX_KEYTYPE_PLAY) }
        key("forward.end.fill", studioText("Дальше", "Next track")) {
          model.media(NX_KEYTYPE_NEXT)
        }
      }
    }
  }

  private var shortcuts: some View {
    VStack(spacing: 8) {
      heading(studioText("Быстрый доступ", "Quick launch"), icon: "square.grid.2x2")
      HStack(spacing: 8) {
        ForEach(NotchShortcut.allCases, id: \.self) { slot in
          let app = model.application(slot)
          Button {
            model.launch(slot)
          } label: {
            Group {
              if let icon = app.icon {
                Image(nsImage: icon).resizable()
              } else {
                Image(systemName: "app").resizable().padding(6)
              }
            }
            .aspectRatio(contentMode: .fit)
            .frame(width: 41, height: 41)
          }.help(app.title).accessibilityLabel(app.title)
        }
      }
    }
  }

  @ViewBuilder private var powerControls: some View {
    if let power = model.power {
      let ink =
        power.charging || (!power.ac && power.level <= design.lowThreshold)
        ? power.color(lowThreshold: design.lowThreshold) : prefs.tint
      HStack(spacing: 13) {
        ZStack {
          ring(fraction: Double(power.level) / 100, ink: ink)
          Image(systemName: power.symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(
            ink)
        }.frame(width: 48, height: 48)
        VStack(alignment: .leading, spacing: 4) {
          heading(sourceName(power))
          value("\(power.level)%")
        }
      }
    } else {
      VStack(spacing: 9) {
        Image(systemName: "powerplug.fill").font(.system(size: 25)).foregroundStyle(prefs.tint)
        heading(studioText("Нет батареи", "No battery"))
      }
    }
  }

  private func ring(fraction: Double, ink: Color) -> some View {
    ZStack {
      Circle().stroke(Color(white: 0.19), lineWidth: 3)
      Circle().trim(from: 0, to: fraction).stroke(
        ink, style: .init(lineWidth: 3, lineCap: .round)
      ).rotationEffect(.degrees(-90))
    }
  }

  private func timerControls(_ now: Date) -> some View {
    let time = model.timer
    let remaining = time.seconds(at: now, defaultMinutes: prefs.minutes)
    let ratio = time.active ? min(1, Double(remaining) / Double(max(1, time.total))) : 1
    return HStack(spacing: 13) {
      ZStack {
        ring(fraction: ratio, ink: prefs.tint)
        key(
          time.end == nil ? "play.fill" : "pause.fill",
          time.end == nil
            ? studioText("Запустить таймер", "Start timer") : studioText("Приостановить", "Pause"),
          size: 43, ink: prefs.tint
        ) { model.toggleTimer() }
      }.frame(width: 48, height: 48)
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 4) {
          Text(time.paused != nil ? studioText("Пауза", "Paused") : studioText("Таймер", "Timer"))
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Color(white: 0.69))
          if time.active {
            key(
              "arrow.counterclockwise", studioText("Сбросить таймер", "Reset timer"), size: 23,
              ink: prefs.tint
            ) { model.reset() }
          } else {
            Menu {
              ForEach([1, 5, 10, 15, 20, 25, 30, 45, 60, 90], id: \.self) { n in
                Button("\(n) " + studioText("мин", "min")) { model.preferences.minutes = n }
              }
            } label: {
              Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(
              width: 23, height: 23
            )
            .accessibilityLabel(studioText("Длительность таймера", "Timer duration"))
          }
        }.frame(height: 22)
        value(time.text(at: now, defaultMinutes: prefs.minutes))
      }
    }.frame(maxWidth: .infinity)
  }
}
