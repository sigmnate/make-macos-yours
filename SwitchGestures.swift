import AppKit

enum SwitchGestureTrigger: String, Codable, CaseIterable {
  case tap = "Касание"
  case swipe = "Смахивание"
  case custom = "Только свои"
}

enum GestureCommand: Equatable {
  case invoke(GestureTarget)
  case assigned(UUID)
  case step(Int)
  case row(Int)
  case lift
}

enum TrackpadPulse: String, Codable, CaseIterable {
  case alignment = "Лёгкий"
  case generic = "Обычный"
  case level = "Ступенька"
  var pattern: NSHapticFeedbackManager.FeedbackPattern {
    switch self {
    case .alignment: .alignment
    case .generic: .generic
    case .level: .levelChange
    }
  }
}

struct GestureTrace: Codable, Equatable {
  let fingers: Int
  let points: [CGPoint]
  static let resolution = 32

  // Equal arc-length samples preserve the shape, direction and aspect ratio.
  // No timing or absolute location on the trackpad is kept in preferences.
  init?(fingers: Int, path: [CGPoint]) {
    guard (3...5).contains(fingers), path.count >= 4, let first = path.first, let last = path.last
    else { return nil }
    var lengths = [0.0]
    for (a, b) in zip(path, path.dropFirst()) {
      lengths.append(lengths.last! + hypot(b.x - a.x, b.y - a.y))
    }
    let total = lengths.last!
    guard total.isFinite, total >= 0.12 else { return nil }
    var values = [first]
    var index = 1
    for i in 1..<(Self.resolution - 1) {
      let position = total * Double(i) / Double(Self.resolution - 1)
      while index < lengths.count - 1 && lengths[index] < position { index += 1 }
      let a = path[index - 1]
      let b = path[index]
      let t = (position - lengths[index - 1]) / max(0.000001, lengths[index] - lengths[index - 1])
      values.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
    }
    values.append(last)
    let bounds = values.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    let span = max(bounds.width, bounds.height)
    guard span >= 0.085, total <= span * 6.5 else { return nil }
    points = values.map { CGPoint(x: ($0.x - bounds.midX) / span, y: ($0.y - bounds.midY) / span) }
    self.fingers = fingers
  }
  var valid: Bool {
    (3...5).contains(fingers) && points.count == Self.resolution
      && points.allSatisfy { abs($0.x) <= 0.51 && abs($0.y) <= 0.51 }
  }
  func difference(_ other: Self) -> Double {
    guard fingers == other.fingers, valid, other.valid else { return .infinity }
    return zip(points, other.points).reduce(0.0) {
      $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y)
    } / Double(points.count)
  }
}

struct SavedGesture: Identifiable, Codable, Equatable {
  var id = UUID()
  var trace: GestureTrace
  var target: GestureTarget
  var name: String
  var appPath: String?
  var shortcut: GestureShortcut?
  var enabled = true
  var title: String {
    if target == .application, let appPath {
      return URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent
    }
    if target == .shortcut, let shortcut { return shortcut.title }
    return target.localizedLabel
  }
  var command: GestureCommand {
    target == .application || target == .shortcut ? .assigned(id) : .invoke(target)
  }
}

extension SavedGesture {
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(UUID.self, forKey: .id)
    name = try values.decode(String.self, forKey: .name)
    trace = try values.decode(GestureTrace.self, forKey: .trace)
    target = try values.decode(GestureTarget.self, forKey: .target)
    enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    appPath = try values.decodeIfPresent(String.self, forKey: .appPath)
    shortcut = try values.decodeIfPresent(GestureShortcut.self, forKey: .shortcut)
  }
}

struct TrackpadPreferences: Codable, Equatable {
  var enabled = true
  var fingers = 4
  var trigger = SwitchGestureTrigger.tap
  var spacing = 0.115
  // Use the stored step as the baseline for both axes. Preserve existing profiles.
  private var savedTransitionGain: Double?
  var transitionGain: Double {
    get { savedTransitionGain ?? 1.15 }
    set { savedTransitionGain = newValue.isFinite ? min(1.6, max(0.3, newValue)) : nil }
  }
  var selectOnLift = true
  var custom = [SavedGesture]()
  var haptics = true
  var pulse = TrackpadPulse.alignment
  var onOpen = false
  var onMove = true
  var onSelect = true

  var safe: Self {
    var result = self
    result.fingers = min(5, max(3, fingers))
    result.spacing = spacing.isFinite ? min(0.19, max(0.06, spacing)) : 0.115
    if let savedTransitionGain { result.transitionGain = savedTransitionGain }
    var ids = Set<UUID>()
    result.custom = custom.filter { $0.trace.valid && ids.insert($0.id).inserted }
    return result
  }
  func match(_ trace: GestureTrace) -> SavedGesture? { resolve(trace).choice }
  fileprivate func resolve(_ trace: GestureTrace) -> (choice: SavedGesture?, ambiguous: Bool) {
    guard enabled else { return (nil, false) }
    let scores = custom.filter { $0.enabled && $0.trace.fingers == trace.fingers }
      .map { ($0, $0.trace.difference(trace)) }.sorted { $0.1 < $1.1 }
    guard let best = scores.first, best.1 < 0.125 else { return (nil, false) }
    if scores.count > 1 && scores[1].1 - best.1 < 0.025 { return (nil, true) }
    return (best.0, false)
  }
  func hasCustom(_ fingers: Int) -> Bool {
    custom.contains { $0.enabled && $0.trace.fingers == fingers }
  }
}

// A stable contact may briefly lose a finger. Rebase its centre instead of
// converting the changed finger spacing into a move or ending the gesture.
struct GestureSession {
  private(set) var device: Int?
  private(set) var fingers = 0
  private(set) var path: [CGPoint] = []
  private var started = 0.0
  private var lastTime = 0.0
  private var maxTravel = 0.0
  private var moved = false
  private var anchor = CGPoint.zero
  private var probe = CGPoint.zero
  private var inPanel = false
  private var cancelled = false
  private var contacts = 0
  private var previous = CGPoint.zero
  private var offset = CGPoint.zero
  private enum Axis { case horizontal, vertical }
  private var axis: Axis?
  private var rowDirection = 0

  mutating func panelClosed() {
    if device != nil { cancelled = true }
  }
  func reservesSwipe(_ frame: TouchFrame, preferences p: TrackpadPreferences) -> Bool {
    !cancelled && p.enabled && p.trigger == .swipe && device == frame.device
      && frame.count == p.fingers && fingers == p.fingers && !p.hasCustom(fingers)
  }
  private mutating func rebase(_ point: CGPoint) {
    anchor = point
    probe = point
    axis = nil
  }
  mutating func push(
    _ frame: TouchFrame, preferences p: TrackpadPreferences, record: Bool, panelOpen: Bool = false
  ) -> [GestureCommand] {
    guard record || p.enabled else {
      self = Self()
      return []
    }
    guard frame.count >= 0 && frame.time.isFinite else { return [] }
    if frame.time - lastTime > 1.5 && frame.count > 0 { self = Self() }
    guard device == nil || device == frame.device else { return [] }
    let navigating = panelOpen && !record
    if inPanel && !navigating { panelClosed() }
    lastTime = frame.time
    if cancelled {
      if frame.count == 0 { self = Self() }
      return []
    }
    if frame.count == 0 {
      defer { self = Self() }
      if moved { return [.lift] }
      guard fingers >= 3 else { return [] }
      let elapsed = frame.time - started
      guard !record && elapsed >= 0 && elapsed < 3.0 else { return [] }
      if p.trigger == .tap && fingers == p.fingers && elapsed <= 0.32 && elapsed >= 0.02
        && maxTravel <= 0.031
      {
        return [.invoke(.panel)]
      }
      if let trace = GestureTrace(fingers: fingers, path: path) {
        let result = p.resolve(trace)
        if result.ambiguous { return [] }
        if let saved = result.choice {
          guard !navigating || saved.target.switchesWindows else { return [] }
          return [saved.command]
        }
      }
      // A custom path can start horizontally. Give it first refusal on release,
      // falling back to the built-in gesture only for a straight, clear swipe.
      if !navigating && p.trigger == .swipe && fingers == p.fingers && p.hasCustom(fingers),
        let origin = path.first, elapsed >= 0.018, elapsed < 1.5
      {
        let dx = previous.x - origin.x
        let excursion = path.map { abs($0.y - origin.y) }.max() ?? 0
        guard abs(dx) >= min(0.052, max(0.034, p.spacing * 0.47)),
          abs(dx) * frame.aspect > excursion * 1.65, abs(dx) > maxTravel * 0.8
        else { return [] }
        return [.step(dx > 0 ? 1 : -1), .lift]
      }
      return []
    }
    guard frame.count >= (navigating ? 2 : 3) || fingers > 0, frame.x.isFinite && frame.y.isFinite
    else { return [] }
    device = frame.device
    inPanel = navigating
    let changed = frame.count != contacts || frame.resumed
    contacts = frame.count
    if !moved
      && (fingers == 0 || frame.count > fingers
        || (fingers > p.fingers && frame.count == p.fingers && !record && maxTravel < 0.018
          && frame.time - started < 0.08))
    {
      fingers = frame.count
      started = frame.time
      path.removeAll(keepingCapacity: true)
      maxTravel = 0
      offset = .zero
    }
    guard frame.count <= 5 && (frame.count == fingers || (moved && frame.count >= 2)) else {
      return []
    }
    let raw = CGPoint(x: frame.x, y: frame.y)
    if path.isEmpty {
      path.append(raw)
      previous = raw
      rebase(raw)
      return []
    }
    if changed {
      offset = CGPoint(x: previous.x - raw.x, y: previous.y - raw.y)
      rebase(previous)
      return []
    }
    let point = CGPoint(x: raw.x + offset.x, y: raw.y + offset.y)
    previous = point
    let first = path[0]
    let dx = point.x - first.x
    let dy = point.y - first.y
    maxTravel = max(maxTravel, hypot(dx, dy))
    if (record || !p.custom.isEmpty) && path.count < 600, let last = path.last,
      hypot(point.x - last.x, point.y - last.y) > 0.004
    {
      path.append(point)
    }
    if navigating {
      guard fingers == 2 || fingers == p.fingers, frame.time - started >= 0.012 else { return [] }
      return navigate(
        point, spacing: p.spacing, aspect: frame.aspect, transitionGain: p.transitionGain)
    }
    guard !record, p.trigger == .swipe && p.fingers == fingers, !p.hasCustom(fingers) else {
      return []
    }
    if !moved {
      // Avoid losing short strokes between the last sample and finger lift.
      let threshold = min(0.052, max(0.034, p.spacing * 0.47))
      guard abs(dx) >= threshold, abs(dx) * frame.aspect > abs(dy) * 1.65,
        frame.time - started >= 0.018
      else { return [] }
      moved = true
      rebase(point)
      axis = .horizontal
      return [.step(dx > 0 ? 1 : -1)]
    }
    return navigate(
      point, spacing: p.spacing, aspect: frame.aspect, transitionGain: p.transitionGain,
      horizontalOnly: true)
  }

  private mutating func navigate(
    _ point: CGPoint, spacing: Double, aspect: Double,
    transitionGain: Double, horizontalOnly: Bool = false
  ) -> [GestureCommand] {
    // Compare physical travel. Accumulate sub-threshold samples; a slow swipe
    // should take the same distance as a fast one.
    let x = abs(point.x - probe.x) * aspect
    let y = abs(point.y - probe.y)
    // Let a slow stroke finish the step without waiting for a new direction sample.
    let continuing = (axis == .vertical && y > x * 0.82) || (axis == .horizontal && x > y * 1.05)
    guard max(x, y) >= 0.017 || continuing else { return [] }
    let next: Axis
    if horizontalOnly || x > y * (axis == .horizontal ? 1.05 : 1.7) {
      next = .horizontal
    } else if y > x * (axis == .vertical ? 0.82 : 1.12) {
      next = .vertical
    } else {
      // Do not let a long diagonal become two simultaneous steps.
      if max(x, y) > 0.055 { rebase(point) }
      return []
    }
    let turning = axis != next
    if turning { anchor = probe }
    axis = next
    probe = point
    let vertical = next == .vertical
    if vertical { anchor.x = point.x } else { anchor.y = point.y }
    let delta = vertical ? point.y - anchor.y : point.x - anchor.x
    let sign = delta > 0 ? 1 : -1
    let rowSpacing = max(0.097, min(0.21, spacing * aspect * 0.85))
    var stride = vertical ? rowSpacing : spacing
    var threshold = moved ? stride : min(0.068, stride * 0.68)
    if vertical {
      if rowDirection == 0 {
        threshold = min(0.09, max(0.064, rowSpacing * 0.63))
      }
      // Reversing a row takes a deliberate movement, even at maximum sensitivity.
      else if sign != rowDirection {
        threshold = min(0.145, max(0.108, rowSpacing * 0.79))
      }
    }
    threshold /= transitionGain
    stride /= transitionGain
    if vertical && rowDirection != 0 && sign != rowDirection {
      threshold = max(0.088, threshold)
    }
    let distance = abs(delta) + 0.000001
    guard distance >= threshold else { return [] }
    let count = min(6, 1 + Int((distance - threshold) / stride))
    moved = true
    if vertical {
      rowDirection = sign
      // Do not carry fractional overshoot into a return stroke.
      anchor.y = point.y
    } else {
      anchor.x += Double(sign) * (threshold + Double(count - 1) * stride)
    }
    return Array(repeating: vertical ? .row(-sign) : .step(sign), count: count)
  }
}

@MainActor final class SwitchGestures: ObservableObject {
  enum Feedback { case open, move, select, sample }
  private let key = "studio.switchGestures.v1"
  private let defaults: UserDefaults
  private let source = SwitchTouch()
  private var active = false
  private var listening = false
  private var session = GestureSession()
  private var lastPulse = -1.0
  @Published private(set) var preferences = TrackpadPreferences()
  @Published private(set) var error = ""
  @Published private(set) var recording = false
  @Published private(set) var samples: [CGPoint] = []
  @Published private(set) var detected = 0
  @Published private(set) var draft: GestureTrace?
  @Published private(set) var guidance = ""
  var panelOpen = false {
    didSet {
      if oldValue && !panelOpen && !recording { session.panelClosed() }
    }
  }
  private var blocked = Set<Int>()
  var capturingShortcut = false {
    didSet { if capturingShortcut { blockCurrentContact() } }
  }
  var needsConnection: Bool { active && preferences.enabled && !listening }
  var canNavigate: Bool {
    active && preferences.enabled && listening && !capturingShortcut && !recording
  }
  var send: ((GestureCommand) -> Void)?
  var reserveSwipe: ((Bool) -> Void)?
  private func blockCurrentContact() {
    reserveSwipe?(false)
    if let device = session.device { blocked.insert(device) }
    session = GestureSession()
  }

  init(defaults: UserDefaults) {
    self.defaults = defaults
    if let data = defaults.data(forKey: key),
      let saved = try? JSONDecoder().decode(TrackpadPreferences.self, from: data)
    {
      preferences = saved.safe
    }
  }
  func update(_ value: TrackpadPreferences) {
    preferences = value.safe
    defaults.set(try? JSONEncoder().encode(preferences), forKey: key)
    blockCurrentContact()
    error = ""
    reconcile()
  }
  func setActive(_ value: Bool) {
    active = value
    if !value {
      endRecording()
      return
    }
    reconcile()
  }
  func reconnect() {
    reserveSwipe?(false)
    if listening {
      source.stop()
      listening = false
    }
    blocked.removeAll()
    session = GestureSession()
    reconcile()
  }
  private func reconcile() {
    let needed = (active && preferences.enabled) || recording
    if !needed {
      reserveSwipe?(false)
      if listening { source.stop() }
      blocked.removeAll()
      session = GestureSession()
      listening = false
      error = ""
    } else if !listening {
      listening = source.start { [weak self] frame in self?.accept(frame) }
      error =
        listening
        ? ""
        : studioText(
          "Не удалось подключить трекпад. Подключите его и повторите попытку.",
          "Couldn’t connect to the trackpad. Connect it and try again.")
    }
  }
  func beginRecording() {
    blockCurrentContact()
    if listening { error = "" }
    samples = []
    detected = 0
    draft = nil
    guidance = ""
    recording = true
    reconcile()
  }
  func endRecording() {
    recording = false
    blockCurrentContact()
    samples = []
    draft = nil
    detected = 0
    guidance = ""
    reconcile()
  }
  func save(
    name: String, target: GestureTarget, appPath: String? = nil, shortcut: GestureShortcut? = nil
  ) -> Bool {
    store(
      id: nil, name: name, target: target, appPath: appPath, shortcut: shortcut,
      replacingTrace: true)
  }
  func assign(
    id: UUID, name: String, target: GestureTarget, appPath: String? = nil,
    shortcut: GestureShortcut? = nil, replacingTrace: Bool = false
  ) -> Bool {
    store(
      id: id, name: name, target: target, appPath: appPath, shortcut: shortcut,
      replacingTrace: replacingTrace)
  }
  private func store(
    id: UUID?, name: String, target: GestureTarget, appPath: String?, shortcut: GestureShortcut?,
    replacingTrace: Bool
  ) -> Bool {
    let old = preferences.custom.first { $0.id == id }
    guard id == nil || old != nil else {
      guidance = studioText("Жест уже удалён.", "This gesture has already been deleted.")
      return false
    }
    guard let trace = replacingTrace ? draft : old?.trace else {
      guidance = studioText("Сначала запишите движение.", "Record a gesture first.")
      return false
    }
    if replacingTrace
      && preferences.custom.contains(where: { $0.id != id && $0.trace.difference(trace) < 0.095 })
    {
      guidance = studioText(
        "Похожий жест уже сохранён. Измените направление или число пальцев.",
        "A similar gesture already exists. Change direction or use a different number of fingers.")
      return false
    }
    if target == .application && GestureActions.appURL(appPath) == nil {
      guidance = studioText("Выберите доступное приложение.", "Choose an available app.")
      return false
    }
    if target == .shortcut && shortcut?.valid != true {
      guidance = studioText("Нажмите клавишу вместе с ⌘, ⌥ или ⌃.", "Press a key with ⌘, ⌥, or ⌃.")
      return false
    }
    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
    var next = preferences
    var value = SavedGesture(
      id: old?.id ?? UUID(), trace: trace, target: target, name: title,
      appPath: target == .application ? appPath : nil,
      shortcut: target == .shortcut ? shortcut : nil,
      enabled: old?.enabled ?? true)
    value.name = title.isEmpty ? value.title : String(title.prefix(42))
    if let index = next.custom.firstIndex(where: { $0.id == id }) {
      next.custom[index] = value
    } else {
      next.custom.append(value)
    }
    if replacingTrace { endRecording() }
    guidance = ""
    update(next)
    return true
  }
  private var blockedByUI: Bool {
    capturingShortcut || NSApp?.modalWindow != nil || NSApp?.keyWindow?.sheetParent != nil
      || NSApp?.mainWindow?.attachedSheet != nil
  }
  private func dispatch(_ command: GestureCommand) {
    guard active, preferences.enabled, !recording, !blockedByUI else { return }
    let saved: SavedGesture?
    let target: GestureTarget
    switch command {
    case .assigned(let id):
      guard let item = preferences.custom.first(where: { $0.id == id && $0.enabled }) else {
        return
      }
      saved = item
      target = item.target
    case .invoke(let value) where !value.switchesWindows:
      saved = nil
      target = value
    default:
      send?(command)
      return
    }
    guard !panelOpen else { return }
    error = ""
    GestureActions.run(target, saved: saved) { [weak self] message in self?.error = message }
  }
  func accept(_ frame: TouchFrame) {
    guard active && preferences.enabled || recording else { return }
    if blocked.contains(frame.device) {
      if frame.count == 0 { blocked.remove(frame.device) }
      return
    }
    if capturingShortcut || (!recording && blockedByUI) {
      reserveSwipe?(false)
      if frame.count > 0 { blocked.insert(frame.device) }
      session = GestureSession()
      return
    }
    if recording {
      guard draft == nil && NSApp.isActive else { return }
      guard frame.device == session.device || session.device == nil else { return }
      if frame.count == 0 && session.fingers >= 3 {
        draft = GestureTrace(fingers: session.fingers, path: session.path)
        if draft == nil {
          guidance = studioText(
            "Сделайте движение длиннее тремя, четырьмя или пятью пальцами.",
            "Make a longer gesture with three, four, or five fingers.")
          samples = []
          detected = 0
        }
        session = GestureSession()
        return
      }
      _ = session.push(frame, preferences: preferences, record: true)
      if session.fingers >= 3 {
        if detected != session.fingers { detected = session.fingers }
        if samples.count != session.path.count || samples.first != session.path.first {
          samples = session.path
          guidance = ""
        }
      }
      return
    }
    let commands = session.push(
      frame, preferences: preferences, record: false, panelOpen: panelOpen)
    if !panelOpen && preferences.trigger == .swipe {
      reserveSwipe?(session.reservesSwipe(frame, preferences: preferences))
    }
    for command in commands {
      let wasOpen = panelOpen
      dispatch(command)
      if wasOpen && !panelOpen { break }
    }
  }
  func pulse(_ event: Feedback) {
    let p = preferences
    guard
      event == .sample
        || p.haptics
          && (event == .open && p.onOpen || event == .move && p.onMove
            || event == .select && p.onSelect)
    else { return }
    let time = ProcessInfo.processInfo.systemUptime
    guard event == .sample || time - lastPulse >= 0.064 else { return }
    lastPulse = time
    NSHapticFeedbackManager.defaultPerformer.perform(p.pulse.pattern, performanceTime: .now)
  }
}

extension SwitchGestureTrigger {
  var localizedLabel: String {
    switch self {
    case .tap: studioText(rawValue, "Tap")
    case .swipe: studioText(rawValue, "Swipe")
    case .custom: studioText(rawValue, "Custom Only")
    }
  }
}

extension TrackpadPulse {
  var localizedLabel: String {
    switch self {
    case .alignment: studioText(rawValue, "Light")
    case .generic: studioText(rawValue, "Regular")
    case .level: studioText(rawValue, "Level Change")
    }
  }
}
