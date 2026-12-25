import AppKit
import SwiftUI

// Both the Studio sample and the click-through overlay use AppKit coordinates.
@MainActor enum SwitchEntranceLayers {
  static func image(_ source: NSImage?) -> CGImage? {
    source?.cgImage(forProposedRect: nil, context: nil, hints: nil)
  }

  private static func sequence(
    _ layer: CALayer, _ property: String, _ values: [Any], _ times: [NSNumber], _ duration: Double,
    curves: [CAMediaTimingFunction]? = nil, lead: Double = 0
  ) {
    let motion = CAKeyframeAnimation(keyPath: property)
    motion.values = values
    motion.keyTimes = times
    motion.duration = duration
    motion.timingFunctions = curves
    install(motion, on: layer, key: property, lead: lead, start: values[0])
  }

  // The Studio starts with a visible, full-sized window. Ease that same
  // layer into its starting pose before playing the real entrance timing.
  static func install(
    _ motion: CAPropertyAnimation, on layer: CALayer, key: String,
    lead: Double, start: Any
  ) {
    guard lead > 0, let path = motion.keyPath else {
      layer.add(motion, forKey: key)
      return
    }
    let prepare = CABasicAnimation(keyPath: path)
    prepare.fromValue = (layer.presentation() ?? layer).value(forKeyPath: path)
    prepare.toValue = start
    prepare.duration = lead
    prepare.timingFunction = smooth
    motion.beginTime = lead
    let both = CAAnimationGroup()
    both.animations = [prepare, motion]
    both.duration = lead + motion.duration
    layer.add(both, forKey: key)
  }

  private static let easeOut = CAMediaTimingFunction(controlPoints: 0.18, 0.78, 0.28, 1)
  private static let smooth = CAMediaTimingFunction(controlPoints: 0.35, 0, 0.35, 1)

  static func draw(
    in root: CALayer, window box: CGRect, from card: CGRect, settings: SwitchEntrance,
    image: CGImage?, radius: CGFloat, backdrop: CGImage? = nil
  ) {
    guard settings.style != .none, !box.isEmpty else { return }
    let duration = settings.duration
    let amount = settings.intensity
    let style = settings.style
    let tint = settings.colorHex.map { NSColor(Color(hex: $0)) } ?? NSColor.controlAccentColor
    let edge = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
    let outside = CGMutablePath()
    outside.addRect(root.bounds)
    outside.addPath(edge)

    if style == .focus || style == .glassFocus {
      let shade = CAShapeLayer()
      shade.frame = root.bounds
      shade.path = outside
      shade.fillRule = .evenOdd
      shade.fillColor = NSColor.black.cgColor
      shade.opacity = 0
      root.addSublayer(shade)
      let peak = amount * (style == .focus ? 0.41 : 0.29)
      sequence(
        shade, "opacity", [0, peak, peak * 0.83, 0], [0, 0.22, 0.46, 1], duration,
        curves: [easeOut, smooth, smooth])
    }

    if style == .glass || style == .glassFocus {
      // Only the moving reflection is tinted. No persistent stroke around the window.
      let glass = CAGradientLayer()
      glass.frame = box
      glass.masksToBounds = true
      glass.cornerRadius = radius
      glass.cornerCurve = .continuous
      glass.startPoint = CGPoint(x: 0, y: 0.19)
      glass.endPoint = CGPoint(x: 1, y: 0.81)
      let clear = NSColor.white.withAlphaComponent(0).cgColor
      glass.colors = [
        clear, tint.withAlphaComponent(0.14).cgColor,
        NSColor.white.withAlphaComponent(0.07).cgColor,
        NSColor.white.withAlphaComponent(0.40).cgColor,
        NSColor.white.withAlphaComponent(0.13).cgColor,
        tint.withAlphaComponent(0.07).cgColor, clear,
      ]
      glass.locations = [0, 0.21, 0.35, 0.45, 0.51, 0.74, 1]
      glass.opacity = 0
      root.addSublayer(glass)
      let sweep = CAMediaTimingFunction(controlPoints: 0.30, 0.28, 0.56, 0.92)
      let range = 1.8
      sequence(
        glass, "startPoint", [CGPoint(x: -0.8, y: 0.16), CGPoint(x: range - 0.60, y: 0.16)],
        [0, 1], duration, curves: [sweep])
      sequence(
        glass, "endPoint", [CGPoint(x: 0.0, y: 0.79), CGPoint(x: range + 0.20, y: 0.79)],
        [0, 1], duration, curves: [sweep])
      sequence(glass, "opacity", [0, amount, amount, 0], [0, 0.11, 0.70, 1], duration)
      let glint = CAGradientLayer()
      glint.frame = box
      glint.startPoint = CGPoint(x: 0, y: 0.5)
      glint.endPoint = CGPoint(x: 1, y: 0.5)
      glint.colors = [clear, NSColor.white.cgColor, clear]
      let rim = CAShapeLayer()
      rim.frame = glint.bounds
      rim.path = CGPath(
        roundedRect: glass.bounds.insetBy(dx: 0.8, dy: 0.8), cornerWidth: radius,
        cornerHeight: radius, transform: nil)
      rim.strokeColor = NSColor.white.cgColor
      rim.fillColor = nil
      rim.lineWidth = 1.6
      glint.mask = rim
      glint.opacity = 0
      root.addSublayer(glint)
      sequence(
        glint, "startPoint", [CGPoint(x: -0.48, y: 0.5), CGPoint(x: 1, y: 0.5)], [0, 1], duration,
        curves: [sweep])
      sequence(
        glint, "endPoint", [CGPoint(x: 0, y: 0.5), CGPoint(x: 1.48, y: 0.5)], [0, 1], duration,
        curves: [sweep])
      sequence(glint, "opacity", [0, amount, amount, 0], [0, 0.1, 0.70, 1], duration)
    }

    if style == .glow {
      // Cast a soft pool of light outside the silhouette instead of drawing a border.
      let halo = CALayer()
      halo.frame = root.bounds
      let cutout = CAShapeLayer()
      cutout.frame = halo.bounds
      cutout.path = outside
      cutout.fillRule = .evenOdd
      halo.mask = cutout
      root.addSublayer(halo)
      let spread = min(40, max(14, box.height * 0.068))
      for (width, weight) in [(0.48, 0.78), (1.2, 0.58)] {
        let light = CALayer()
        light.frame = halo.bounds
        light.shadowPath = edge
        light.shadowColor = tint.cgColor
        light.shadowRadius = spread * width
        light.shadowOffset = .zero
        light.shadowOpacity = 0
        halo.addSublayer(light)
        sequence(
          light, "shadowOpacity", [0, amount * weight, 0], [0, 0.31, 1], duration,
          curves: [easeOut, smooth])
        sequence(
          light, "shadowRadius", [spread * width * 0.46, spread * width * 1.45],
          [0, 1], duration, curves: [easeOut])
      }
    }

    guard style.needsImage, let image else { return }
    let layer = CALayer()
    layer.frame = box
    root.addSublayer(layer)
    let cover = CALayer()
    cover.frame = layer.bounds
    cover.cornerRadius = radius
    cover.masksToBounds = true
    // Only a cached, matching background may hide the newly activated window.
    // For a quick tap use a soft defocused copy of the destination instead.
    cover.contents = backdrop ?? diffuse(image)
    cover.opacity = 0
    layer.addSublayer(cover)
    let alpha = backdrop == nil ? 0.84 : 1.0
    sequence(cover, "opacity", [alpha, alpha, 0], [0, 0.76, 1], duration)
    if style == .particles {
      layer.cornerRadius = radius
      SwitchParticles.add(to: layer, image: image, settings: settings, tint: tint.cgColor)
    } else {
      let sheet = CALayer()
      sheet.frame = layer.bounds
      sheet.shadowColor = NSColor.black.cgColor
      sheet.shadowOffset = CGSize(width: 0, height: -5)
      sheet.shadowRadius = min(20, box.height * 0.04)
      sheet.shadowPath = CGPath(
        roundedRect: sheet.bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
      let picture = CALayer()
      picture.frame = sheet.bounds
      picture.contents = image
      picture.cornerRadius = radius
      picture.masksToBounds = true
      sheet.addSublayer(picture)
      layer.addSublayer(sheet)
      animateSheet(
        sheet, picture: picture, from: card.offsetBy(dx: -box.minX, dy: -box.minY),
        settings: settings)
    }
    layer.opacity = 0
    sequence(layer, "opacity", [1, 1, 0], [0, 0.91, 1], duration)
  }

  static func animateSheet(
    _ sheet: CALayer, picture: CALayer, from card: CGRect,
    settings: SwitchEntrance, lead: Double = 0
  ) {
    let box = sheet.bounds
    let radius = picture.cornerRadius
    let duration = settings.duration
    let amount = settings.intensity
    switch settings.style {
    case .card:
      let start = CGPoint(x: card.midX, y: card.midY)
      let size = min(1, max(0.05, min(card.width / box.width, card.height / box.height)))
      let travel = CAMediaTimingFunction(
        controlPoints: 0.23, Float(0.32 + amount * 0.46), 0.29, 1)
      let lift = CGPoint(
        x: (start.x + sheet.position.x) / 2,
        y: (start.y + sheet.position.y) / 2 + min(90, box.height * 0.13) * amount)
      let path = CGMutablePath()
      path.move(to: start)
      path.addQuadCurve(to: sheet.position, control: lift)
      let fly = CAKeyframeAnimation(keyPath: "position")
      fly.path = path
      fly.duration = duration
      fly.timingFunction = travel
      install(fly, on: sheet, key: "position", lead: lead, start: start)
      sequence(
        sheet, "transform.scale", [size, 1], [0, 1], duration, curves: [travel], lead: lead)
      sequence(
        picture, "cornerRadius", [min(0.33 * box.height, 15 / size), radius], [0, 1], duration,
        curves: [travel], lead: lead)
      if lead == 0 {
        sequence(sheet, "shadowOpacity", [0.47, 0.34, 0], [0, 0.48, 1], duration)
        sequence(sheet, "opacity", [0.76, 1], [0, 1], duration * 0.18)
      }
    case .spring:
      // A damped step with zero initial velocity and a single soft overshoot.
      let samples = (0...40).map { Double($0) / 40 }
      let scales = samples.map { t -> Double in
        if t == 1 { return 1 }
        let k = 6.4
        let omega = 10.1
        return 1 - (0.055 + 0.14 * amount) * exp(-k * t)
          * (cos(omega * t) + k / omega * sin(omega * t))
      }
      sequence(
        sheet, "transform.scale", scales, samples.map { NSNumber(value: $0) }, duration, lead: lead)
      if lead == 0 {
        sequence(sheet, "shadowOpacity", [0.39, 0.22, 0], [0, 0.42, 1], duration)
        sequence(sheet, "opacity", [0.74, 1], [0, 1], duration * 0.15)
      }
    case .fade:
      sequence(
        sheet, "opacity", [0.60 * (1 - amount), 1], [0, 1], duration * 0.96,
        curves: [smooth], lead: lead)
    default: break
    }
  }

  private static func diffuse(_ image: CGImage) -> CGImage? {
    let size = 22
    guard
      let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    return context.makeImage()
  }
}

struct SwitchEntranceDemo: NSViewRepresentable {
  let settings: SwitchEntrance
  let replay: Int
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeNSView(context: Context) -> SwitchDemoView { SwitchDemoView() }
  func updateNSView(_ view: SwitchDemoView, context: Context) {
    view.update(settings, replay: replay, reduceMotion: reduceMotion)
  }
}

@MainActor final class SwitchDemoView: NSView {
  private let foreground = CALayer()
  private let sample = CALayer()
  private var effects: CALayer?
  private var lastReplay: Int?
  private var playback: SwitchEntrance?
  private var lastBounds: CGRect = .zero
  private var clearing: Task<Void, Never>?
  private var reduceMotion = false

  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if window == nil {
      clearing?.cancel()
      effects?.removeFromSuperlayer()
      effects = nil
      sample.mask = nil
      lastBounds = .zero
    }
  }
  func update(_ settings: SwitchEntrance, replay: Int, reduceMotion: Bool) {
    if lastReplay != replay || self.reduceMotion != reduceMotion {
      self.reduceMotion = reduceMotion
      lastReplay = replay
      playback = settings
      needsLayout = true
    }
  }
  // Keep the sample on screen across gestures. Only size changes rebuild the scene.
  private func layoutScene(in root: CALayer, poster: CGImage) {
    lastBounds = bounds
    foreground.removeAllAnimations()
    sample.removeAllAnimations()
    sample.mask = nil
    effects?.removeFromSuperlayer()
    effects = nil
    let w = min(bounds.width * 0.68, bounds.height * 0.78 * 320 / 208)
    let h = w * 208 / 320
    let box = CGRect(x: bounds.midX - w * 0.39, y: bounds.midY - h * 0.57, width: w, height: h)
      .integral
    let radius = min(13, box.height * 0.065)
    root.sublayers = nil
    if let finder = SwitchEntranceLayers.image(SwitchExamples.images["ex1"]) {
      let behind = CALayer()
      behind.frame =
        CGRect(
          x: bounds.midX - w * 0.65, y: bounds.midY - h * 0.20,
          width: w * 0.80, height: h * 0.80
        ).integral
      behind.shadowColor = NSColor.black.cgColor
      behind.shadowOpacity = 0.27
      behind.shadowOffset = CGSize(width: 0, height: -3)
      behind.shadowRadius = 9
      let desk = CALayer()
      desk.frame = behind.bounds
      desk.contents = finder
      desk.cornerRadius = radius * 0.80
      desk.masksToBounds = true
      behind.addSublayer(desk)
      root.addSublayer(behind)
    }
    foreground.frame = box
    foreground.shadowColor = NSColor.black.cgColor
    foreground.shadowOffset = CGSize(width: 0, height: -5)
    foreground.shadowOpacity = 0.34
    foreground.shadowRadius = 10
    sample.frame = foreground.bounds
    sample.contents = poster
    sample.cornerRadius = radius
    sample.masksToBounds = true
    foreground.addSublayer(sample)
    root.addSublayer(foreground)
  }

  // If another style interrupts a motion, finish from the currently displayed
  // position, scale and opacity rather than snapping to the final frame.
  private func settle(_ layer: CALayer) {
    guard !reduceMotion, let shown = layer.presentation() else {
      layer.removeAllAnimations()
      return
    }
    for key in layer.animationKeys() ?? [] {
      let path = key == "wave" ? "position.x" : key
      let finish = CABasicAnimation(keyPath: path)
      finish.fromValue = shown.value(forKeyPath: path)
      finish.toValue = layer.value(forKeyPath: path)
      finish.duration = 0.10
      finish.timingFunction = CAMediaTimingFunction(name: .easeOut)
      layer.add(finish, forKey: key)
    }
  }

  override func layout() {
    super.layout()
    guard bounds.width > 40, bounds.height > 32,
      lastBounds != bounds || playback != nil
    else { return }
    wantsLayer = true
    guard let root = layer, let poster = SwitchEntranceLayers.image(SwitchExamples.images["ex2"])
    else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    clearing?.cancel()
    if lastBounds != bounds { layoutScene(in: root, poster: poster) }
    guard let playback else { return }
    self.playback = nil
    var settings = playback.resolved(reduceMotion: reduceMotion, hasImage: true)
    settings.duration = min(1.50, max(0.08, playback.duration))
    settle(foreground)
    settle(sample)
    if let mask = sample.mask { settle(mask) }
    if let old = effects {
      if reduceMotion {
        old.removeFromSuperlayer()
      } else {
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak old] in old?.removeFromSuperlayer() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.09
        old.opacity = 0
        old.add(fade, forKey: "retire")
        CATransaction.commit()
      }
      effects = nil
    }
    let box = foreground.frame
    let style = settings.style
    let lead = style.needsImage ? min(0.26, max(0.12, settings.duration * 0.42)) : 0
    switch style {
    case .card, .spring, .fade:
      let card = CGRect(
        x: bounds.width * 0.1, y: bounds.height * 0.16,
        width: box.width * 0.38, height: box.height * 0.38)
      SwitchEntranceLayers.animateSheet(
        foreground, picture: sample, from: card, settings: settings, lead: lead)
    case .particles:
      let dust = CALayer()
      dust.frame = box
      root.addSublayer(dust)
      effects = dust
      let tint = settings.colorHex.map { NSColor(Color(hex: $0)) } ?? NSColor.controlAccentColor
      SwitchParticles.add(
        to: dust, image: poster, settings: settings, tint: tint.cgColor, preview: sample, lead: lead
      )
    case .none:
      break
    default:
      let light = CALayer()
      light.frame = root.bounds
      root.addSublayer(light)
      effects = light
      SwitchEntranceLayers.draw(
        in: light, window: box, from: .zero, settings: settings, image: nil,
        radius: sample.cornerRadius)
    }
    let delay = style == .none ? 0.11 : lead + settings.duration + 0.05
    clearing = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(delay)) } catch { return }
      guard let self, !Task.isCancelled else { return }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      self.effects?.removeFromSuperlayer()
      self.effects = nil
      self.sample.mask = nil
      CATransaction.commit()
    }
  }
}

private final class SwitchEffectPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  init(screen: CGRect) {
    super.init(
      contentRect: screen, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    title = studioText("Эффект переключения", "Window Effect")
    level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 2)
    collectionBehavior = [
      .moveToActiveSpace, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle, .transient,
    ]
    ignoresMouseEvents = true
    hidesOnDeactivate = false
    animationBehavior = .none
    isReleasedWhenClosed = false
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    setAccessibilityElement(false)
    let canvas = NSView(frame: CGRect(origin: .zero, size: screen.size))
    canvas.wantsLayer = true
    contentView = canvas
    setFrame(screen, display: false)
  }
}

@MainActor final class SwitchEntrancePlayer {
  private var presentation: Task<Void, Never>?
  private var panel: SwitchEffectPanel?

  func cancel() {
    presentation?.cancel()
    presentation = nil
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
  }

  static func windowFrame(_ bounds: CGRect, primaryTop: CGFloat) -> CGRect {
    CGRect(x: bounds.minX, y: primaryTop - bounds.maxY, width: bounds.width, height: bounds.height)
  }

  // Read only the chosen window once it is on screen. Restoring from the
  // Dock and changing Spaces can both make the old catalog frame inaccurate.
  private nonisolated static func locate(pid: pid_t, id: CGWindowID?) async -> CGRect? {
    let list: CGWindowListOption =
      id == nil ? [.optionOnScreenOnly, .excludeDesktopElements] : .optionIncludingWindow
    guard let rows = CGWindowListCopyWindowInfo(list, id ?? kCGNullWindowID) as? [[String: Any]]
    else { return nil }
    for row in rows {
      guard row[kCGWindowOwnerPID as String] as? pid_t == pid,
        row[kCGWindowIsOnscreen as String] as? Bool == true,
        (row[kCGWindowAlpha as String] as? CGFloat ?? 1) > 0,
        id == nil
          ? row[kCGWindowLayer as String] as? Int == 0
          : row[kCGWindowNumber as String] as? CGWindowID == id,
        let data = row[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: data), rect.width >= 32, rect.height >= 28
      else { continue }
      return rect
    }
    return nil
  }

  func play(
    item: SwitchItem, from card: CGRect?, settings: SwitchEntrance, snapshot: NSImage?,
    background: SwitchCatalog.Backdrop? = nil
  ) {
    cancel()
    guard settings.style != .none, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
      return
    }
    let started = ProcessInfo.processInfo.systemUptime
    presentation = Task { [weak self] in
      defer { if !Task.isCancelled { self?.cancel() } }
      // Only a quick tap or a window restored from the Dock may have no cached picture.
      var photo = snapshot
      if settings.style.needsImage, photo == nil, CGPreflightScreenCaptureAccess() {
        let session = SwitchCatalog()
        photo = await session.image(for: item, width: 1600)
        session.clearImages()
      }
      let deadline = started + (item.minimized || item.hidden || item.fullscreen ? 0.65 : 0.26)
      while !Task.isCancelled, ProcessInfo.processInfo.systemUptime < deadline {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == item.pid,
          let box = await Self.locate(pid: item.pid, id: item.windowID),
          !Task.isCancelled, let self,
          NSWorkspace.shared.frontmostApplication?.processIdentifier == item.pid,
          ProcessInfo.processInfo.systemUptime < deadline
        {
          self.present(
            box: box, from: card, settings: settings, photo: photo,
            backdrop: background?.bounds == box ? background?.image : nil)
          let end = ProcessInfo.processInfo.systemUptime + settings.duration
          while !Task.isCancelled {
            let time = ProcessInfo.processInfo.systemUptime
            let interrupted = [
              CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown,
            ].contains {
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < time
                - started
            }
            guard time < end, !interrupted,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == item.pid
            else { return }
            do { try await Task.sleep(for: .seconds(min(end - time, 0.020))) } catch { return }
          }
          return
        }
        do { try await Task.sleep(for: .milliseconds(12)) } catch { return }
      }
    }
  }

  private func present(
    box: CGRect, from card: CGRect?, settings: SwitchEntrance, photo: NSImage?,
    backdrop: CGImage?
  ) {
    guard let top = NSScreen.screens.first?.frame.maxY else { return }
    let window = Self.windowFrame(box, primaryTop: top)
    func overlap(_ screen: NSScreen) -> CGFloat {
      let rect = screen.frame.intersection(window)
      return rect.isNull ? 0 : rect.width * rect.height
    }
    guard let display = NSScreen.screens.max(by: { overlap($0) < overlap($1) }),
      overlap(display) > 0
    else { return }
    let fullscreen = window.contains(display.frame)
    let screen = fullscreen ? display.frame : display.visibleFrame
    let local = window.offsetBy(dx: -screen.minX, dy: -screen.minY)
    guard local.intersects(CGRect(origin: .zero, size: screen.size)) else { return }
    let source =
      card.flatMap { $0.intersects(screen) ? $0.offsetBy(dx: -screen.minX, dy: -screen.minY) : nil }
      ?? CGRect(x: screen.width / 2 - 95, y: screen.height / 2 - 65, width: 190, height: 130)
    let picture = settings.style.needsImage ? SwitchEntranceLayers.image(photo) : nil
    let active = settings.resolved(
      reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
      hasImage: picture != nil)
    guard active.style != .none else { return }
    let panel = SwitchEffectPanel(screen: screen)
    guard let root = panel.contentView?.layer else { return }
    self.panel = panel
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    SwitchEntranceLayers.draw(
      in: root, window: local, from: source, settings: active, image: picture,
      radius: fullscreen ? 0 : 14, backdrop: backdrop)
    panel.orderFrontRegardless()
    CATransaction.commit()
  }
}
