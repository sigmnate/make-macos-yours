import AppKit

@MainActor enum SwitchParticles {
  // Repeat the same currents in the editor so adjustments can be compared.
  private struct Scatter {
    private var state: UInt32 = 0x7d12_83d1

    mutating func next() -> CGFloat {
      state = state &* 1_664_525 &+ 1_013_904_223
      return CGFloat(state) / 4_294_967_296
    }
  }

  private static func bitmap(_ width: Int, _ height: Int) -> CGContext? {
    CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  }

  // The contour travels from -0.3 to 1.3 window widths, leaving room for its feathered edges.
  private static func crest(_ y: CGFloat) -> CGFloat {
    0.064 * sin(y * 5.4 - 0.75) + 0.074 * (0.5 - y)
  }

  private static let veil: CGImage? = {
    guard let context = bitmap(650, 128),
      let pixels = context.data?.assumingMemoryBound(to: UInt8.self)
    else { return nil }
    for y in 0..<128 {
      let ridge = 325 + crest(1 - (CGFloat(y) + 0.5) / 128) * 250
      for x in 0..<650 {
        let t = min(1, max(0, 0.5 + (ridge - CGFloat(x)) / 77))
        pixels[4 * (y * 650 + x) + 3] = UInt8(255 * t * t * (3 - 2 * t))
      }
    }
    return context.makeImage()
  }()

  static func add(
    to layer: CALayer, image: CGImage, settings: SwitchEntrance, tint: CGColor,
    preview: CALayer? = nil, lead: Double = 0
  ) {
    let bounds = layer.bounds
    guard bounds.width >= 1, bounds.height >= 1 else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }

    let picture = preview ?? CALayer()
    if preview == nil {
      picture.frame = bounds
      picture.contents = image
      picture.cornerRadius = layer.cornerRadius
      picture.masksToBounds = true
      layer.addSublayer(picture)
    }
    guard let veil else { return }
    let mask = picture.mask ?? CALayer()
    mask.frame = CGRect(x: 0, y: 0, width: bounds.width * 2.6, height: bounds.height)
    mask.contents = veil
    picture.mask = mask
    let wave = CABasicAnimation(keyPath: "position.x")
    wave.fromValue = -0.3 * bounds.width
    wave.toValue = mask.position.x
    wave.duration = 0.9 * settings.duration
    wave.timingFunction = CAMediaTimingFunction(name: .linear)
    SwitchEntranceLayers.install(
      wave, on: mask, key: "wave", lead: lead, start: -0.3 * bounds.width)

    // Sample the destination colours once. Each colour family shares one soft round sprite.
    guard let sample = bitmap(64, 48), let pixels = sample.data?.assumingMemoryBound(to: UInt8.self)
    else { return }
    defer { withExtendedLifetime(sample) {} }
    sample.interpolationQuality = .low
    sample.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 48))
    let custom =
      settings.colorHex == nil ? nil : NSColor(cgColor: tint)?.usingColorSpace(.deviceRGB)
    var colors = [Int: CGImage]()
    let dust = CALayer()
    dust.frame = bounds
    layer.addSublayer(dust)
    let side = min(bounds.width, bounds.height)
    let scale = min(2.4, max(0.86, sqrt(side / 275)))
    let travel = settings.scatter * min(side, 780)
    let glide = CAMediaTimingFunction(controlPoints: 0.42, 0.12, 0.44, 1)
    var random = Scatter()
    for _ in 0..<Int(320 + 880 * settings.density) {
      let u = random.next()
      let v = random.next()
      let target = CGPoint(x: u * bounds.width, y: v * bounds.height)
      let rgb = pixels.advanced(by: (Int(u * 64) + (47 - Int(v * 48)) * 64) * 4)
      let key = Int(rgb[0] >> 5) * 64 + Int(rgb[1] >> 5) * 8 + Int(rgb[2] >> 5)
      if colors[key] == nil { colors[key] = spark(rgb, tint: custom) }
      let grain = CALayer()
      let extent = scale * (5 + 8 * pow(random.next(), 2))
      grain.bounds = CGRect(x: 0, y: 0, width: extent, height: extent)
      grain.position = target
      grain.contents = colors[key]
      grain.opacity = 0
      dust.addSublayer(grain)

      // Grains ride the same curved currents, then separate as they reach their sampled pixels.
      let current = sin(v * 10 + u * 3.2)
      let dx = travel * (0.08 + 0.44 * random.next())
      let dy = travel * (0.31 * current + 0.2 * (random.next() - 0.5))
      let bend = travel * 0.17 * cos(v * 7 - u * 3)
      let path = CGMutablePath()
      path.move(to: CGPoint(x: target.x + dx, y: target.y + dy))
      path.addCurve(
        to: target,
        control1: CGPoint(x: target.x + 0.58 * dx, y: target.y + dy + bend),
        control2: CGPoint(x: target.x + 0.15 * dx, y: target.y - 0.30 * bend))
      let arrival = settings.duration * (0.9 * (u + 0.3 - crest(v)) / 1.6 + 0.09 * random.next())
      let flight = CAKeyframeAnimation(keyPath: "position")
      flight.path = path
      flight.timingFunction = glide
      flight.duration = arrival

      let opacity = (0.56 + 0.44 * random.next()) * (0.3 + 0.7 * settings.intensity)
      let alpha = CAKeyframeAnimation(keyPath: "opacity")
      alpha.values = [0, 0, opacity * 0.65, opacity, 0]
      alpha.keyTimes = [0, NSNumber(value: 0.01 + 0.21 * u), 0.47, 0.77, 1]
      alpha.duration = min(settings.duration * 0.94, arrival + settings.duration * 0.07)
      if lead > 0 {
        let group = CAAnimationGroup()
        flight.beginTime = lead
        alpha.beginTime = lead
        group.animations = [flight, alpha]
        group.duration = lead + alpha.duration
        grain.add(group, forKey: "assemble")
      } else {
        grain.add(flight, forKey: "flight")
        grain.add(alpha, forKey: "opacity")
      }
    }
  }

  private static func spark(_ pixel: UnsafePointer<UInt8>, tint: NSColor?) -> CGImage? {
    guard let context = bitmap(24, 24) else { return nil }
    // Keep dark window chrome luminous without washing out saturated colours.
    let darkness = 1 - CGFloat(max(pixel[0], pixel[1], pixel[2])) / 255
    let lift = 0.18 + 0.39 * darkness * darkness
    func component(_ n: Int, _ accent: CGFloat?) -> CGFloat {
      let value = lift + (1 - lift) * CGFloat(pixel[n]) / 255
      return 0.73 * value + 0.27 * (accent ?? value)
    }
    let color = NSColor(
      deviceRed: component(0, tint?.redComponent),
      green: component(1, tint?.greenComponent), blue: component(2, tint?.blueComponent), alpha: 1)
    let center = color.blended(withFraction: 0.43, of: .white) ?? color
    let ramp = [
      center.cgColor, color.cgColor, color.withAlphaComponent(0.23).cgColor,
      color.withAlphaComponent(0).cgColor,
    ]
    guard
      let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: ramp as CFArray,
        locations: [0, 0.16, 0.37, 1])
    else { return nil }
    let point = CGPoint(x: 12, y: 12)
    context.drawRadialGradient(
      gradient, startCenter: point, startRadius: 0, endCenter: point, endRadius: 12, options: [])
    return context.makeImage()
  }
}
