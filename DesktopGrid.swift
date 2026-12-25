import AppKit

/// AppKit screen coordinates. All rectangles describe the visible card without its shadow.
/// Create a fresh snapshot for a placement or drag, excluding the moving card from neighbors.
@MainActor
struct DesktopGrid {
  private static let gap: CGFloat = 16
  private static let pitch: CGFloat = 180
  let surface: CGRect
  private let neighbors: [CGRect]

  init(screen: NSScreen, neighbors: [CGRect]) {
    self.init(screen: screen, neighbors: neighbors, native: Self.nativeCards())
  }
  init(screen: NSScreen, neighbors: [CGRect], native: [CGRect]) {
    let safe = screen.safeAreaInsets
    let bounds = screen.frame
    let visible = screen.visibleFrame
    let left = max(visible.minX, bounds.minX + safe.left)
    let right = min(visible.maxX, bounds.maxX - safe.right)
    let bottom = max(visible.minY, bounds.minY + safe.bottom)
    // The first widget row starts one point below the menu bar separator.
    let top = min(visible.maxY, bounds.maxY - safe.top)
    let separator: CGFloat = top < bounds.maxY ? 1 : 0
    let usable = CGRect(
      x: left, y: bottom, width: max(0, right - left),
      height: max(0, top - bottom - separator))
    let margin = min(Self.gap, usable.width / 2, usable.height / 2)
    let desktop = usable.insetBy(dx: margin, dy: margin)
    self.init(surface: desktop, neighbors: neighbors + native)
  }

  init(surface: CGRect, neighbors: [CGRect]) {
    self.surface = surface
    let region = surface.insetBy(dx: -Self.gap, dy: -Self.gap)
    self.neighbors = neighbors.filter { Self.valid($0) && region.intersects($0) }
  }

  static func nativeCards() -> [CGRect] {
    guard let primaryTop = NSScreen.screens.first?.frame.maxY,
      let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
        as? [[String: Any]]
    else { return [] }
    // Notification Center's desktop card windows are two levels above Finder icons.
    // The level below those cards also contains placement guides and must be ignored.
    let level = Int(CGWindowLevelForKey(.desktopIconWindow)) + 2
    let ownPID = ProcessInfo.processInfo.processIdentifier
    return windows.compactMap { window in
      guard window[kCGWindowLayer as String] as? Int == level,
        window[kCGWindowOwnerPID as String] as? pid_t != ownPID,
        let bounds = window[kCGWindowBounds as String] as? NSDictionary,
        let box = CGRect(dictionaryRepresentation: bounds), valid(box),
        [box.width, box.height].allSatisfy({ length in
          [pitch, 2 * pitch, 4 * pitch].contains { abs(length - $0) < 1 }
        })
      else { return nil }
      // CG uses a global top-left origin. On displays above the primary screen Y is negative.
      let frame = CGRect(
        x: box.minX, y: primaryTop - box.maxY, width: box.width, height: box.height)
      return frame.insetBy(dx: gap / 2, dy: gap / 2)
    }
  }

  private static func valid(_ rect: CGRect) -> Bool {
    rect.size.width > 0 && rect.size.height > 0 && rect.minX.isFinite && rect.minY.isFinite
      && rect.maxX.isFinite && rect.maxY.isFinite && !rect.isInfinite
  }

  func isFree(_ frame: CGRect) -> Bool {
    guard Self.valid(frame), surface.contains(frame) else { return false }
    let gutter = frame.insetBy(dx: -Self.gap, dy: -Self.gap)
    // Shared edges are legal. CGRect.intersects also counts edge contact as a hit.
    return !neighbors.contains { card in
      gutter.minX < card.maxX && gutter.maxX > card.minX
        && gutter.minY < card.maxY && gutter.maxY > card.minY
    }
  }

  struct CenterLine: Equatable {
    let coordinate: CGFloat
    let span: ClosedRange<CGFloat>
    // The nearest facing edges are drawing limits only, never snap targets.
    let before: CGFloat?
    let after: CGFloat?
  }

  struct Destination: Equatable {
    let frame: CGRect
    let guided: Bool
    var x: CenterLine?
    var y: CenterLine?
  }

  func snap(frame: CGRect) -> CGRect {
    destination(for: frame)?.frame ?? .zero
  }

  // Only interactive placement uses center magnets. Restoring, resizing or adding
  // another widget must never nudge a previously saved position toward a guide.
  func dragDestination(for raw: CGRect, free: Bool, holding last: Destination? = nil)
    -> Destination?
  {
    guard let base = destination(for: raw, free: free) else { return nil }
    guard !free else { return base }
    let x = centerLine(for: raw, vertical: true, holding: last?.x)
    let y = centerLine(for: raw, vertical: false, holding: last?.y)
    guard x != nil || y != nil else { return base }

    func aligned(_ x: CenterLine?, _ y: CenterLine?) -> Destination? {
      guard x != nil || y != nil else { return nil }
      var frame = base.frame
      if let x { frame.origin.x = x.coordinate - frame.width / 2 }
      if let y { frame.origin.y = y.coordinate - frame.height / 2 }
      guard isFree(frame) else { return nil }
      return Destination(frame: frame, guided: base.guided, x: x, y: y)
    }
    if let both = aligned(x, y) { return both }
    // The intersection can be occupied even if a single axis is available.
    guard let x, let y else { return base }
    if abs(x.coordinate - raw.midX) <= abs(y.coordinate - raw.midY) {
      return aligned(x, nil) ?? aligned(nil, y) ?? base
    }
    return aligned(nil, y) ?? aligned(x, nil) ?? base
  }

  private func centerLine(for raw: CGRect, vertical: Bool, holding last: CenterLine?)
    -> CenterLine?
  {
    func center(_ rect: CGRect) -> CGFloat { vertical ? rect.midX : rect.midY }
    let position = center(raw)
    // AppKit places desktop panels at integral point origins.
    let half = (vertical ? raw.width : raw.height) / 2
    func alignedCenter(_ rect: CGRect) -> CGFloat {
      (center(rect) - half).rounded() + half
    }
    let desktop = alignedCenter(surface)
    var best = desktop
    var distance = CGFloat.infinity
    func consider(_ value: CGFloat) {
      let delta = abs(position - value)
      let held = value == last?.coordinate
      guard delta <= (held ? 16 : 10) else { return }
      // Once caught, stay aligned despite slight hand movement on the other axis.
      if held || !distance.isFinite
        || (best != last?.coordinate && (delta < distance || (delta == distance && value < best)))
      {
        best = value
        distance = delta
      }
    }
    consider(desktop)
    for card in neighbors { consider(alignedCenter(card)) }
    guard distance.isFinite else { return nil }
    var extent = surface
    if best != desktop {
      extent = raw
      for card in neighbors where alignedCenter(card) == best { extent = extent.union(card) }
      extent = extent.insetBy(dx: -8, dy: -8).intersection(surface)
    }
    guard !extent.isEmpty else { return nil }
    let span = vertical ? extent.minY...extent.maxY : extent.minX...extent.maxX
    let pivot = vertical ? raw.midY : raw.midX
    var before: CGFloat?
    var after: CGFloat?
    for card in neighbors {
      let across = vertical ? card.minX...card.maxX : card.minY...card.maxY
      guard across.contains(best) else { continue }
      let edge = vertical ? card.minY...card.maxY : card.minX...card.maxX
      if edge.lowerBound <= pivot, edge.upperBound >= span.lowerBound {
        before = max(before ?? span.lowerBound, edge.upperBound)
      }
      if edge.upperBound >= pivot, edge.lowerBound <= span.upperBound {
        after = min(after ?? span.upperBound, edge.lowerBound)
      }
    }
    return CenterLine(coordinate: best, span: span, before: before, after: after)
  }

  /// Use a single decision both for the outline and for the final position.
  func destination(for frame: CGRect, free: Bool = false) -> Destination? {
    let size = frame.size
    guard Self.valid(frame), Self.valid(surface), size.width <= surface.width,
      size.height <= surface.height
    else { return nil }
    let x = min(surface.maxX - size.width, max(surface.minX, frame.minX.rounded()))
    let y = min(surface.maxY - size.height, max(surface.minY, frame.minY.rounded()))
    let target = CGRect(x: x, y: y, width: size.width, height: size.height)
    if !free {
      if let anchor = attached(to: target) {
        return Destination(frame: anchor, guided: true)
      }
      var edge = target
      if target.minX - surface.minX < Self.gap {
        edge.origin.x = surface.minX
      } else if surface.maxX - target.maxX < Self.gap {
        edge.origin.x = surface.maxX - size.width
      }
      if target.minY - surface.minY < Self.gap {
        edge.origin.y = surface.minY
      } else if surface.maxY - target.maxY < Self.gap {
        edge.origin.y = surface.maxY - size.height
      }
      if isFree(edge) {
        let atEdge =
          edge.minX == surface.minX || edge.maxX == surface.maxX
          || edge.minY == surface.minY || edge.maxY == surface.maxY
        return Destination(frame: edge, guided: atEdge)
      }
    }
    if isFree(target) { return Destination(frame: target, guided: false) }
    guard let next = opening(size: size, target: target) else { return nil }
    let result = free ? next : (attached(to: next) ?? next)
    return Destination(frame: result, guided: !free)
  }

  func place(size: CGSize, near: CGPoint?) -> CGRect {
    guard Self.valid(CGRect(origin: .zero, size: size)), Self.valid(surface),
      size.width <= surface.width, size.height <= surface.height
    else { return .zero }
    guard let near, near.x.isFinite, near.y.isFinite else {
      return opening(size: size, target: nil) ?? .zero
    }
    return snap(
      frame: CGRect(
        x: near.x - size.width / 2, y: near.y - size.height / 2,
        width: size.width, height: size.height))
  }

  // macOS magnets are local. Far from a corner or another card, preserve free placement.
  private func attached(to target: CGRect) -> CGRect? {
    let gap = Self.gap
    let pitch = Self.pitch
    var nearest: CGRect?
    var radius = pitch / 2
    func consider(_ x: CGFloat, _ y: CGFloat) {
      let distance = hypot(target.minX - x, target.minY - y)
      guard distance < radius else { return }
      let frame = CGRect(origin: CGPoint(x: x, y: y), size: target.size)
      if isFree(frame) {
        radius = distance
        nearest = frame
      }
    }
    for card in neighbors {
      // Align every overlapping unit along the shared side, even on a 4×2 or 2×4 card.
      let firstX = max(surface.minX, card.minX - target.width + pitch - gap)
      let lastX = min(surface.maxX - target.width, card.maxX - pitch + gap)
      let firstY = max(surface.minY, card.minY - target.height + pitch - gap)
      let lastY = min(surface.maxY - target.height, card.maxY - pitch + gap)
      let x0 = card.minX + ceil((firstX - card.minX) / pitch) * pitch
      let y0 = card.minY + ceil((firstY - card.minY) / pitch) * pitch
      for x in stride(from: x0, through: lastX, by: pitch) {
        consider(x, card.minY - gap - target.height)
        consider(x, card.maxY + gap)
      }
      for y in stride(from: y0, through: lastY, by: pitch) {
        consider(card.minX - gap - target.width, y)
        consider(card.maxX + gap, y)
      }
    }
    for x in [surface.minX, surface.maxX - target.width] {
      consider(x, surface.maxY - target.height)
      consider(x, surface.minY)
    }
    return nearest
  }

  // The nearest valid origin is the requested coordinate or an obstacle/desktop edge
  // on each axis. Intersecting those boundaries also finds openings between off-grid cards.
  private func opening(size: CGSize, target: CGRect?) -> CGRect? {
    var xs: Set<CGFloat> = [surface.minX, surface.maxX - size.width]
    var ys: Set<CGFloat> = [surface.minY, surface.maxY - size.height]
    if let target {
      xs.insert(target.minX)
      ys.insert(target.minY)
    }
    for card in neighbors {
      xs.insert(card.maxX + Self.gap)
      xs.insert(card.minX - Self.gap - size.width)
      ys.insert(card.maxY + Self.gap)
      ys.insert(card.minY - Self.gap - size.height)
    }
    let columns = xs.filter { $0 >= surface.minX && $0 <= surface.maxX - size.width }.sorted()
    let rows = ys.filter { $0 >= surface.minY && $0 <= surface.maxY - size.height }.sorted(by: >)
    var nearest: CGRect?
    var radius: CGFloat = .infinity
    for y in rows {
      for x in columns {
        let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
        guard let target else {
          if isFree(frame) { return frame }
          continue
        }
        let distance = hypot(target.minX - x, target.minY - y)
        if distance < radius && isFree(frame) {
          radius = distance
          nearest = frame
        }
      }
    }
    return nearest
  }
}
