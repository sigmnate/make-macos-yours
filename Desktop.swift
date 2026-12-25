import AppKit
import SwiftUI

// A slot identifies the saved design. Each placement has its own position and size.
struct Placement: Codable, Equatable, Identifiable {
  let id: UUID
  let slot: Slot?
  var size: CardSize
  var display: UInt32
  var origin: CGPoint
  var locked: Bool = false
  var frame: CGRect { CGRect(origin: origin, size: size.dimensions) }
  static func read(_ url: URL) throws -> [Self] {
    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
    let state = try JSONDecoder().decode([Self].self, from: Data(contentsOf: url))
    guard Set(state.map(\.id)).count == state.count,
      state.allSatisfy({ $0.origin.x.isFinite && $0.origin.y.isFinite })
    else { throw CocoaError(.fileReadCorruptFile) }
    return state
  }
}

extension NSScreen {
  fileprivate var studioDisplayID: UInt32 {
    (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
  }
}

struct DesktopCard: View {
  let board: Board?
  let style: Style
  let power: [PowerItem]
  let now: Date
  @EditorState private var forecast: Forecast?
  @EditorState private var loadingWeather = false
  var body: some View {
    GeometryReader { g in
      let custom = if let board { board.cornerRadius } else { style.cornerRadius }
      let radius = CardCorners.radius(custom, in: g.size)
      let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
      ZStack {
        if let board {
          BoardBackground(board: board, cornerRadius: radius)
          BoardFace(
            board: board,
            data: CardContent(
              date: now, power: power, weather: forecast, loadingWeather: loadingWeather))
        } else {
          BatteryBackground(style: style, cornerRadius: radius)
          BatteryFace(items: style.arranged(power), style: style)
        }
      }.frame(width: g.size.width, height: g.size.height).clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.11), lineWidth: 0.6) }
    }.task(id: ForecastKey(place: board?.place, now: now)) {
      guard let place = board?.place else {
        forecast = nil
        loadingWeather = false
        return
      }
      loadingWeather = true
      let result = await Forecast.load(place)
      guard !Task.isCancelled else { return }
      forecast = result
      loadingWeather = false
    }
  }
}

private final class DeskPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
  init(frame: CGRect) {
    super.init(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    isReleasedWhenClosed = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    hidesOnDeactivate = false
    canHide = false
    isExcludedFromWindowsMenu = true
    isMovable = false
    isFloatingPanel = false
    animationBehavior = .none
    collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
  }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}

// Draw outward from the actual lifted card. Stop at the facing edge of another
// card, or taper into the wallpaper when aligning to the desktop.
private final class AlignmentStrip: NSView {
  let vertical: Bool
  private var line: DesktopGrid.CenterLine?
  private var edges: ClosedRange<CGFloat> = 0...0

  init(vertical: Bool) {
    self.vertical = vertical
    super.init(frame: .zero)
    wantsLayer = true
    layerContentsRedrawPolicy = .onSetNeedsDisplay
    setAccessibilityElement(false)
  }

  required init?(coder: NSCoder) { nil }

  func update(_ line: DesktopGrid.CenterLine, around card: CGRect) {
    let edges = vertical ? card.minY...card.maxY : card.minX...card.maxX
    guard self.line != line || self.edges != edges else { return }
    self.edges = edges
    self.line = line
    needsDisplay = true
  }

  override func draw(_ dirtyRect: CGRect) {
    guard let line, let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.clear(dirtyRect)
    ctx.saveGState()
    defer { ctx.restoreGState() }
    if vertical {
      ctx.translateBy(x: bounds.midX, y: 0)
      ctx.rotate(by: .pi / 2)
    } else {
      ctx.translateBy(x: 0, y: bounds.midY)
    }
    ctx.translateBy(x: edges.upperBound - line.span.lowerBound, y: 0)
    drawArm(
      in: ctx, distance: (line.after ?? line.span.upperBound) - edges.upperBound,
      connected: line.after != nil)
    ctx.translateBy(x: edges.lowerBound - edges.upperBound, y: 0)
    ctx.scaleBy(x: -1, y: 1)
    drawArm(
      in: ctx, distance: edges.lowerBound - (line.before ?? line.span.lowerBound),
      connected: line.before != nil)
  }

  private func drawArm(in ctx: CGContext, distance: CGFloat, connected: Bool) {
    guard distance > 9 else { return }
    let inset = min(9, floor(distance * 0.24))
    let length = (connected ? distance : min(210, distance)) - inset * 2
    let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.translateBy(x: inset, y: 0)

    // A graphite keyline stays legible over snow and bright desktop pictures.
    let graphite = NSColor.black.withAlphaComponent(highContrast ? 0.6 : 0.36)
    let pearl = NSColor.white.withAlphaComponent(highContrast ? 1 : 0.88)
    if length > 16 {
      let alpha: [CGFloat] = connected ? [0.86, 0.55, 0.86] : [0.95, 0.4, 0]
      for (color, width) in [(graphite, CGFloat(2)), (pearl, CGFloat(1))] {
        let colors = alpha.map { color.withAlphaComponent(color.alphaComponent * $0).cgColor }
        guard
          let fade = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors as CFArray, locations: [0, 0.42, 1])
        else { continue }
        ctx.saveGState()
        ctx.addPath(
          CGPath(
            roundedRect: CGRect(x: 0, y: -width / 2, width: length, height: width),
            cornerWidth: width / 2, cornerHeight: width / 2, transform: nil))
        ctx.clip()
        ctx.drawLinearGradient(fade, start: .zero, end: CGPoint(x: length, y: 0), options: [])
        ctx.restoreGState()
      }
    }
    let mark = CGRect(x: 0, y: -1.5, width: min(length, 16), height: 3)
    ctx.setShadow(offset: .zero, blur: 2, color: graphite.cgColor)
    ctx.setFillColor(pearl.cgColor)
    ctx.setStrokeColor(graphite.cgColor)
    ctx.setLineWidth(0.5)
    ctx.addPath(CGPath(roundedRect: mark, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
    ctx.drawPath(using: .fillStroke)
  }
}

@MainActor private final class CenterGuide {
  private let panel = DeskPanel(frame: .zero)
  private let strip: AlignmentStrip

  init(vertical: Bool) {
    strip = AlignmentStrip(vertical: vertical)
    panel.identifier = NSUserInterfaceItemIdentifier(
      vertical ? "SkyWidgetsCenterX" : "SkyWidgetsCenterY")
    panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 4)
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.setAccessibilityElement(false)
    panel.contentView = strip
  }

  func show(_ line: DesktopGrid.CenterLine?, around card: CGRect) {
    guard let line else { return hide() }
    let start = line.span.lowerBound
    let length = line.span.upperBound - start
    let frame =
      strip.vertical
      ? CGRect(x: line.coordinate - 6, y: start, width: 12, height: length)
      : CGRect(x: start, y: line.coordinate - 6, width: length, height: 12)
    if panel.frame != frame { panel.setFrame(frame, display: false) }
    strip.update(line, around: card)
    if !panel.isVisible {
      panel.orderFrontRegardless()
      if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.1
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        strip.layer?.add(fade, forKey: "appear")
      }
    }
  }

  func hide() {
    if panel.isVisible { panel.orderOut(nil) }
  }
}

// The outline stays behind the lifted card and marks the final grid position.
@MainActor private final class DropGuide {
  private let panel = DeskPanel(frame: .zero)
  private let vertical = CenterGuide(vertical: true)
  private let horizontal = CenterGuide(vertical: false)
  init() {
    panel.identifier = NSUserInterfaceItemIdentifier("StudioPlacementGuide")
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.setAccessibilityElement(false)
    let view = NSView()
    view.wantsLayer = true
    panel.contentView = view
    view.layer?.cornerCurve = .continuous
    view.layer?.borderWidth = 1.5
    view.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor
    view.layer?.borderColor = NSColor.white.withAlphaComponent(0.72).cgColor
    view.layer?.shadowColor = NSColor.black.cgColor
    view.layer?.shadowOpacity = 0.4
    view.layer?.shadowOffset = .zero
    view.layer?.shadowRadius = 1.6
  }
  func show(_ drop: DesktopGrid.Destination, around card: CGRect, radius: CGFloat) {
    vertical.show(drop.x, around: card)
    horizontal.show(drop.y, around: card)
    guard drop.guided else {
      if panel.isVisible { panel.orderOut(nil) }
      return
    }
    let outline = drop.frame.insetBy(dx: -5, dy: -5)
    if panel.frame != outline { panel.setFrame(outline, display: true) }
    panel.contentView?.layer?.cornerRadius = radius == 0 ? 0 : radius + 5
    if !panel.isVisible { panel.orderFrontRegardless() }
  }
  func hide() {
    vertical.hide()
    horizontal.hide()
    if panel.isVisible { panel.orderOut(nil) }
  }
}

private final class DeskView: NSHostingView<DesktopCard> {
  var identity = UUID()
  weak var manager: DesktopManager?
  var start: CGPoint?
  var home: CGRect?
  var moving = false
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }
  override func hitTest(_ point: NSPoint) -> NSView? {
    guard bounds.contains(convert(point, from: superview)) else { return nil }
    return self
  }
  override func mouseDown(with event: NSEvent) {
    if event.modifierFlags.contains(.control) {
      rightMouseDown(with: event)
      return
    }
    start = window?.convertPoint(toScreen: event.locationInWindow)
    home = window?.frame
    moving = false
  }
  override func mouseDragged(with event: NSEvent) {
    guard let start, let home, let window, let manager, manager.record(identity)?.locked == false
    else { return }
    let mouse = window.convertPoint(toScreen: event.locationInWindow)
    let dx = mouse.x - start.x
    let dy = mouse.y - start.y
    guard moving || hypot(dx, dy) > 3 else { return }
    moving = true
    manager.trackDrag(
      identity, origin: CGPoint(x: home.minX + dx, y: home.minY + dy),
      initial: home, free: event.modifierFlags.contains(.option))
  }
  override func mouseUp(with event: NSEvent) {
    guard let home, window != nil, start != nil else { return }
    defer { resetDrag() }
    if moving {
      manager?.finishDrag(identity, initial: home, free: event.modifierFlags.contains(.option))
    } else {
      var p = convert(event.locationInWindow, from: nil)
      if !isFlipped { p.y = bounds.height - p.y }
      manager?.click(identity, point: p)
    }
  }
  override func cancelOperation(_ sender: Any?) {
    manager?.cancelDrag()
    resetDrag()
  }
  func resetDrag() {
    start = nil
    home = nil
    moving = false
  }
  override func rightMouseDown(with event: NSEvent) {
    guard let manager, let p = manager.record(identity) else { return }
    let menu = NSMenu()
    func action(_ title: String, _ selector: Selector, checked: Bool = false, key: String? = nil) {
      let i = menu.addItem(withTitle: title, action: selector, keyEquivalent: "")
      i.target = self
      i.representedObject = key
      i.state = checked ? .on : .off
    }
    action(studioText("Редактировать виджет", "Edit Widget"), #selector(editCard))
    action(
      p.locked
        ? studioText("Разблокировать", "Unlock")
        : studioText("Закрепить на месте", "Lock in Place"),
      #selector(lockCard))
    menu.addItem(.separator())
    for size in CardSize.allCases {
      action(size.label, #selector(sizeCard(_:)), checked: p.size == size, key: size.rawValue)
    }
    menu.addItem(.separator())
    action(studioText("Добавить копию", "Add Copy"), #selector(copyCard))
    action(studioText("Убрать со стола", "Remove from Desktop"), #selector(removeCard))
    NSMenu.popUpContextMenu(menu, with: event, for: self)
  }
  @objc func sizeCard(_ item: NSMenuItem) {
    if let key = item.representedObject as? String, let size = CardSize(rawValue: key) {
      manager?.resize(identity, size)
    }
  }
  @objc func lockCard() { manager?.lock(identity) }
  @objc func copyCard() { manager?.duplicate(identity) }
  @objc func removeCard() { manager?.remove(identity) }
  @objc func editCard() { manager?.edit(identity) }
}

@MainActor final class DesktopManager {
  unowned let model: Composer
  private var windows = [UUID: DeskPanel]()
  private struct Drag {
    let id: UUID
    let initial: CGRect
    let level: NSWindow.Level
    let radius: CGFloat
    var screen: NSScreen
    var grid: DesktopGrid
    var raw: CGRect
    var drop: DesktopGrid.Destination?
  }
  private var drag: Drag?
  private var guide: DropGuide?
  private var restoreError: Error?
  private var lastNative: [CGRect]?
  private let url: URL
  var activate: (() -> Void)?
  init(
    _ editor: Composer,
    url: URL = Settings.url.deletingLastPathComponent().appendingPathComponent("desktop.json")
  ) {
    model = editor
    self.url = url
  }
  func record(_ id: UUID) -> Placement? { model.placements.first { $0.id == id } }
  func frame(_ id: UUID) -> CGRect? { windows[id]?.frame }
  func onScreen(_ id: UUID) -> Bool { windows[id]?.isVisible == true }
  private func screen(_ display: UInt32) -> NSScreen? {
    NSScreen.screens.first { $0.studioDisplayID == display } ?? NSScreen.main
      ?? NSScreen.screens.first
  }
  private func grid(_ screen: NSScreen, excluding id: UUID? = nil) -> DesktopGrid {
    let occupied = windows.compactMap { key, w in key != id && w.isVisible ? w.frame : nil }
    return DesktopGrid(screen: screen, neighbors: occupied)
  }
  private func board(_ item: Slot, _ size: CardSize) -> Board {
    let file = model.catalog[item]

    return file?.board(item, size) ?? Board.template(item, size)
  }
  private func content(_ p: Placement) -> DesktopCard {
    DesktopCard(
      board: p.slot.map { board($0, p.size) }, style: model.battery.saved[p.size],
      power: model.battery.items, now: Date())
  }
  private func install(_ p: Placement, at frame: CGRect) {
    guard windows[p.id] == nil else { return }
    let panel = DeskPanel(frame: frame)
    panel.title = model.label(p.slot)
    let host = DeskView(rootView: content(p))
    host.sizingOptions = []
    host.identity = p.id
    host.manager = self
    panel.contentView = host
    panel.setFrame(frame, display: true)
    windows[p.id] = panel
    panel.orderFrontRegardless()
  }
  func restore() {
    do {
      model.placements = try Placement.read(url)
      restoreError = nil
      reconcile()
    } catch {
      restoreError = error
      model.message(
        studioText(
          "Не удалось прочитать размещение виджетов. Сохранённый файл оставлен без изменений.",
          "Could not read widget positions. The saved file is unchanged."))
    }
  }
  func checkAvailableSpace() {
    guard drag == nil && !model.placements.isEmpty else { return }
    let current = DesktopGrid.nativeCards()
    guard current != lastNative else { return }
    reconcile(native: current)
  }
  func hasDesign(_ item: Placement) -> Bool {
    guard let slot = item.slot, slot.custom else { return true }
    return model.catalog[slot] != nil
  }
  func reconcile() {
    reconcile(native: model.placements.isEmpty ? [] : DesktopGrid.nativeCards())
  }
  func reconcile(native: [CGRect]) {
    cancelDrag()
    lastNative = native
    let placements = model.placements.filter(hasDesign)
    let ids = Set(placements.map(\.id))
    for id in Array(windows.keys) where !ids.contains(id) {
      if let panel = windows.removeValue(forKey: id) {
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
      }
    }
    guard !placements.isEmpty else { return }
    // Reserve valid originals before finding alternatives. A displaced card should
    // never take another card's place just because it was saved first.
    let screens = NSScreen.screens
    let primary = NSScreen.main ?? screens.first
    func display(_ item: Placement) -> NSScreen? {
      screens.first { $0.studioDisplayID == item.display } ?? primary
    }
    var occupied = [CGRect]()
    var frames = [UUID: CGRect]()
    for item in placements where screens.contains(where: { $0.studioDisplayID == item.display }) {
      guard let screen = display(item) else { continue }
      let layout = DesktopGrid(screen: screen, neighbors: occupied, native: native)
      if layout.isFree(item.frame) {
        frames[item.id] = item.frame
        occupied.append(item.frame)
      }
    }
    for item in placements {
      if frames[item.id] == nil, let screen = display(item) {
        let layout = DesktopGrid(screen: screen, neighbors: occupied, native: native)
        let candidate = layout.isFree(item.frame) ? item.frame : layout.snap(frame: item.frame)
        if layout.isFree(candidate) {
          frames[item.id] = candidate
          occupied.append(candidate)
        }
      }
      guard let rect = frames[item.id] else {
        windows[item.id]?.orderOut(nil)
        continue
      }
      if let w = windows[item.id] {
        if w.frame != rect { w.setFrame(rect, display: true) }
        if !w.isVisible { w.orderFrontRegardless() }
      } else {
        install(item, at: rect)
      }
    }
    // Reflow is temporary. Keep the original locations for reconnection.
    if model.showDesktopManager { model.objectWillChange.send() }
  }
  private func persist(_ next: [Placement]) throws {
    if let restoreError { throw restoreError }
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(next).write(to: url, options: .atomic)
  }
  private func commit(_ next: [Placement]) -> Bool {
    do {
      try persist(next)
      model.placements = next
      return true
    } catch {
      model.battery.report(error)
      return false
    }
  }
  func refresh(_ target: Slot?) {
    for p in model.placements where p.slot == target { refreshCard(p) }
  }
  private func refreshCard(_ p: Placement) {
    if let w = windows[p.id], let view = w.contentView as? DeskView {
      w.title = model.label(p.slot)
      view.rootView = content(p)
    }
  }
  func tick() {
    for p in model.placements {
      if let s = p.slot {
        let cards = board(s, p.size).visible
        guard
          cards.contains(where: {
            ![PieceKind.text, .symbol, .link, .progress, .photo, .shape, .checklist].contains(
              $0.kind)
          })
        else { continue }
      }
      refreshCard(p)
    }
  }
  private func noSpace() {
    if NSApp.keyWindow == nil { activate?() }
    model.notify(
      studioText(
        "Нет свободного места. Выберите меньший размер или уберите виджет со стола.",
        "No free space. Choose a smaller size or remove a desktop widget."))
  }
  @discardableResult func add(_ item: Slot?, _ size: CardSize, on display: NSScreen? = nil) -> UUID?
  {
    if let item, item.custom, model.catalog[item] == nil {
      model.notify(studioText("Сначала сохраните виджет", "Save the widget first"))
      return nil
    }
    guard let screen = display ?? NSApp.keyWindow?.screen ?? NSScreen.main else { return nil }
    let layout = grid(screen)
    let frame = layout.place(size: size.dimensions, near: nil)
    guard layout.isFree(frame) else {
      noSpace()
      return nil
    }
    let p = Placement(
      id: UUID(), slot: item, size: size, display: screen.studioDisplayID, origin: frame.origin)
    guard commit(model.placements + [p]) else { return nil }
    install(p, at: frame)
    if model.removedCopy?.value.slot == item { model.removedCopy = nil }
    model.notify(
      studioText("«", "“") + model.label(item)
        + studioText("» добавлен на рабочий стол", "” added to desktop"))
    return p.id
  }
  func remove(_ id: UUID) {
    guard let index = model.placements.firstIndex(where: { $0.id == id }) else { return }
    var list = model.placements
    let removed = list.remove(at: index)
    guard commit(list) else { return }
    reconcile()
    model.rememberRemoval(removed, at: index)
  }
  func undoRemoval() {
    guard let removed = model.removedCopy else { return }
    var item = removed.value
    guard record(item.id) == nil else {
      model.removedCopy = nil
      return
    }
    if let slot = item.slot, slot.custom, model.catalog[slot] == nil {
      model.removedCopy = nil
      model.notify(
        studioText("Сначала восстановите макет в галерее.", "Restore the layout in Gallery first."))
      return
    }
    guard let display = screen(item.display) else { return }
    let layout = grid(display)
    let target = layout.isFree(item.frame) ? item.frame : layout.snap(frame: item.frame)
    guard layout.isFree(target) else {
      noSpace()
      return
    }
    item.origin = target.origin
    item.display = display.studioDisplayID
    var next = model.placements
    next.insert(item, at: min(next.count, removed.index))
    guard commit(next) else { return }
    model.removedCopy = nil
    install(item, at: target)
    model.notify(studioText("Виджет возвращён на стол", "Widget restored to desktop"))
  }
  // A failed move to Trash must leave both the project and its placements available.
  func detachCopies(of slot: Slot, removingProject: () throws -> Void) throws {
    let previous = model.placements
    let remaining = previous.filter { $0.slot != slot }
    if remaining.count == previous.count {
      try removingProject()
      return
    }
    try persist(remaining)
    do {
      try removingProject()
    } catch {
      do {
        try persist(previous)
      } catch {
        model.placements = remaining
        reconcile()
        throw error
      }
      throw error
    }
    model.placements = remaining
    reconcile()
  }
  func duplicate(_ id: UUID) {
    guard let p = record(id) else { return }
    add(p.slot, p.size, on: windows[id]?.screen)
  }
  func lock(_ id: UUID) {
    var list = model.placements
    guard let i = list.firstIndex(where: { $0.id == id }) else { return }
    list[i].locked.toggle()
    _ = commit(list)
  }
  private func move(_ id: UUID, to frame: CGRect, on display: NSScreen, size: CardSize) -> Bool {
    var list = model.placements
    guard let i = list.firstIndex(where: { $0.id == id }) else { return false }
    list[i].origin = frame.origin
    list[i].display = display.studioDisplayID
    list[i].size = size
    guard commit(list) else { return false }
    if let w = windows[id] {
      w.setFrame(frame, display: true)
      if !w.isVisible { w.orderFrontRegardless() }
      refreshCard(list[i])
    } else {
      install(list[i], at: frame)
    }
    return true
  }
  func trackDrag(_ id: UUID, origin: CGPoint, initial: CGRect, free: Bool) {
    guard let w = windows[id], let p = record(id), !p.locked else { return }
    let raw = CGRect(origin: origin, size: initial.size)
    if drag?.id != id {
      cancelDrag()
      guard let display = w.screen ?? screen(p.display) else { return }
      let custom =
        if let slot = p.slot {
          board(slot, p.size).cornerRadius
        } else {
          model.battery.saved[p.size].cornerRadius
        }
      drag = Drag(
        id: id, initial: initial, level: w.level,
        radius: CardCorners.radius(custom, in: initial.size), screen: display,
        grid: grid(display, excluding: id), raw: raw)
      w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)
    }
    guard var state = drag else { return }
    state.raw = raw
    let center = CGPoint(x: raw.midX, y: raw.midY)
    if !state.screen.frame.contains(center),
      let display = NSScreen.screens.first(where: { $0.frame.contains(center) })
    {
      state.screen = display
      state.grid = grid(display, excluding: id)
      state.drop = nil
    }
    // Always measure from the unsnapped pointer position so a held axis can release.
    state.drop = state.grid.dragDestination(for: raw, free: free, holding: state.drop)
    drag = state
    var live = origin
    if let drop = state.drop {
      if drop.x != nil { live.x = drop.frame.minX }
      if drop.y != nil { live.y = drop.frame.minY }
    }
    if w.frame.origin != live { w.setFrameOrigin(live) }
    guard let drop = state.drop, drop.guided || drop.x != nil || drop.y != nil else {
      guide?.hide()
      return
    }
    if guide == nil { guide = DropGuide() }
    guide?.show(drop, around: w.frame, radius: state.radius)
  }
  private func endDrag() {
    guide?.hide()
    if let drag, let w = windows[drag.id] {
      w.level = drag.level
      (w.contentView as? DeskView)?.resetDrag()
    }
    drag = nil
  }
  func cancelDrag() {
    if let drag { windows[drag.id]?.setFrame(drag.initial, display: true) }
    endDrag()
  }
  func finishDrag(_ id: UUID, initial: CGRect, free: Bool = false) {
    guard let drag, drag.id == id else { return }
    defer { endDrag() }
    guard let p = record(id), let w = windows[id] else { return }
    guard !p.locked else {
      w.setFrame(initial, display: true)
      return
    }
    // Recheck the live desktop once on release in case WidgetKit changed during the drag.
    let layout = grid(drag.screen, excluding: id)
    guard let drop = layout.dragDestination(for: drag.raw, free: free, holding: drag.drop),
      move(id, to: drop.frame, on: drag.screen, size: p.size)
    else {
      w.setFrame(initial, display: true)
      return
    }
  }
  @discardableResult func resize(_ id: UUID, _ size: CardSize) -> Bool {
    guard let p = record(id), hasDesign(p), let screen = windows[id]?.screen ?? screen(p.display)
    else {
      return false
    }
    let current = windows[id]?.frame ?? p.frame
    let layout = grid(screen, excluding: id)
    let d = size.dimensions
    let next = layout.place(
      size: d, near: CGPoint(x: current.minX + d.width / 2, y: current.maxY - d.height / 2))
    guard layout.isFree(next) else {
      noSpace()
      return false
    }
    guard move(id, to: next, on: screen, size: size) else { return false }
    if model.placements.contains(where: { !onScreen($0.id) }) { reconcile() }
    return true
  }
  func click(_ id: UUID, point: CGPoint) {
    guard let p = record(id) else { return }
    if let slot = p.slot {
      let d = p.size.dimensions
      for layer in board(slot, p.size).visible.reversed() {
        let radians = -layer.angle * .pi / 180
        let dx = point.x - d.width * layer.x / 100
        let dy = point.y - d.height * layer.y / 100
        guard abs(dx * cos(radians) - dy * sin(radians)) <= d.width * layer.w / 200,
          abs(dx * sin(radians) + dy * cos(radians)) <= d.height * layer.h / 200
        else { continue }
        if let url = layer.url {
          NSWorkspace.shared.open(url)
          return
        }
        break
      }
    }
    edit(id)
  }
  func edit(_ id: UUID) {
    guard let p = record(id) else { return }
    model.showDesktopManager = false
    activate?()
    if let slot = p.slot { model.open(slot, p.size) } else { model.batteries(p.size) }
  }
}
