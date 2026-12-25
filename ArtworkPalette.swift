import CoreGraphics
import Foundation

struct ArtworkPalette: Equatable, Sendable {
  let primary: String
  let secondary: String

  private typealias RGB = SIMD3<Double>
  private static let white = RGB(repeating: 1)

  private struct Swatch {
    var weight = 0.0
    var sum = RGB.zero
    var mean: RGB { sum / weight }

    mutating func add(_ color: RGB, weight value: Double) {
      weight += value
      sum += color * value
    }
  }

  static func extract(from image: CGImage) -> ArtworkPalette? {
    guard !image.isMask, image.width > 0, image.height > 0,
      let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }
    let scale = min(1, 48.0 / Double(max(image.width, image.height)))
    let width = max(1, Int((Double(image.width) * scale).rounded()))
    let height = max(1, Int((Double(image.height) * scale).rounded()))
    let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: space, bitmapInfo: format), let storage = context.data
    else { return nil }
    context.interpolationQuality = .medium
    context.setBlendMode(.copy)
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let bytes = storage.assumingMemoryBound(to: UInt8.self)

    // Accumulate three overlapping 30° neighborhoods per pixel. The circular
    // histogram keeps hues together across bin edges, including the red seam.
    var hues = [Swatch](repeating: Swatch(), count: 36)
    var visible = Swatch()
    var neutral = Swatch()
    for pixel in stride(from: 0, to: width * height * 4, by: 4) {
      let alpha = Double(bytes[pixel + 3])
      guard alpha >= 48 else { continue }
      let rgb =
        RGB(Double(bytes[pixel]), Double(bytes[pixel + 1]), Double(bytes[pixel + 2])) / alpha
      let weight = alpha / 255
      visible.add(rgb, weight: weight)
      let value = rgb.max()
      let chroma = value - rgb.min()
      guard chroma >= 0.035 && chroma >= value * 0.10 else {
        // Keep gray artwork neutral. Avoid letting black and white bars set its brightness.
        if value > 0.06 && value < 0.95 { neutral.add(rgb, weight: weight) }
        continue
      }
      let slot = Int((hue(rgb) * 36).rounded())
      // Area matters more than saturation. Within a hue, prefer clear color over shadow.
      let strength = weight * (0.6 + 0.4 * chroma)
      for offset in -1...1 {
        hues[(slot + offset + 36) % 36].add(rgb, weight: strength)
      }
    }
    withExtendedLifetime(context) {}
    guard visible.weight > 0 else { return nil }
    let first: RGB
    var second: RGB?
    if let winner = hues.max(by: { $0.weight < $1.weight }),
      winner.weight >= visible.weight * 0.035
    {
      first = winner.mean
      let base = hue(first)
      var best = 0.0
      for swatch in hues where swatch.weight >= max(visible.weight * 0.04, winner.weight * 0.08) {
        let difference = abs(hue(swatch.mean) - base)
        let distance = min(difference, 1 - difference)
        guard distance >= 0.10 else { continue }
        let score = swatch.weight * (0.35 + 1.3 * distance)
        if score > best {
          best = score
          second = swatch.mean
        }
      }
    } else {
      let gray = neutral.weight > 0 ? neutral.mean : visible.mean
      first = RGB(repeating: (gray.x + gray.y + gray.z) / 3)
    }
    let main = legible(first)
    // A single-color image gets a tint or shade of the same hue.
    let other =
      second.map(legible) ?? (luminance(main) > 0.62 ? main * 0.82 : main * 0.68 + white * 0.32)
    return ArtworkPalette(primary: hex(main), secondary: hex(other))
  }

  private static func hue(_ color: RGB) -> Double {
    let high = color.max()
    let spread = high - color.min()
    guard spread > 0 else { return 0 }
    if high == color.x {
      let angle = (color.y - color.z) / spread
      return (angle < 0 ? angle + 6 : angle) / 6
    }
    if high == color.y { return (2 + (color.z - color.x) / spread) / 6 }
    return (4 + (color.x - color.y) / spread) / 6
  }

  private static func luminance(_ rgb: RGB) -> Double {
    func linear(_ c: Double) -> Double {
      c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return linear(rgb.x) * 0.2126 + linear(rgb.y) * 0.7152 + linear(rgb.z) * 0.0722
  }

  private static func legible(_ rgb: RGB) -> RGB {
    // Aim above 4.5:1 on black after 8-bit rounding. Lift dark chromatic
    // colors first, then add only enough white to make deep blues readable.
    if luminance(rgb) >= 0.19 { return rgb }
    let value = rgb.max()
    let base = value > rgb.min() && value < 0.78 ? rgb * (0.78 / value) : rgb
    if luminance(base) >= 0.19 { return base }
    var low = 0.0
    var high = 1.0
    for _ in 0..<10 {
      let t = (low + high) / 2
      if luminance(base + (white - base) * t) < 0.19 { low = t } else { high = t }
    }
    return base + (white - base) * high
  }

  private static func hex(_ rgb: RGB) -> String {
    func byte(_ x: Double) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
    return String(format: "%02X%02X%02X", byte(rgb.x), byte(rgb.y), byte(rgb.z))
  }
}

#if STUDIO_TESTS
  extension ArtworkPalette {
    static func runChecks() {
      func cover(_ draw: (CGContext) -> Void) -> CGImage {
        let bitmap = CGContext(
          data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 160,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        bitmap.clear(CGRect(x: 0, y: 0, width: 40, height: 30))
        draw(bitmap)
        return bitmap.makeImage()!
      }
      func paint(
        _ bitmap: CGContext, _ value: Int,
        _ rect: CGRect = CGRect(x: 0, y: 0, width: 40, height: 30),
        alpha: CGFloat = 1
      ) {
        bitmap.setFillColor(
          red: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
          blue: CGFloat(value & 255) / 255, alpha: alpha)
        bitmap.fill(rect)
      }
      func unpack(_ hex: String) -> RGB {
        precondition(hex.count == 6 && hex == hex.uppercased() && hex.allSatisfy(\.isHexDigit))
        let n = Int(hex, radix: 16)!
        return RGB(Double(n >> 16), Double((n >> 8) & 255), Double(n & 255)) / 255
      }
      func checked(_ image: CGImage) -> Self {
        let palette = extract(from: image)!
        precondition(palette == extract(from: image))
        for color in [palette.primary, palette.secondary] {
          precondition((luminance(unpack(color)) + 0.05) / 0.05 >= 4.5)
        }
        return palette
      }
      let red = checked(cover { paint($0, 0xFF0000) })
      precondition(red.primary == "FF0000" && red.secondary != red.primary)
      precondition(hue(unpack(red.secondary)) == 0)
      precondition(checked(cover { paint($0, 0x00FF00) }).primary == "00FF00")
      let deep = unpack(checked(cover { paint($0, 0x020321) }).primary)
      precondition(deep.z > deep.y && deep.y >= deep.x)
      for gray in [0, 0x181818, 0x8C8C8C, 0xFFFFFF] {
        let pair = checked(cover { paint($0, gray) })
        for rgb in [unpack(pair.primary), unpack(pair.secondary)] {
          precondition(rgb.min() == rgb.max())
        }
      }
      precondition(extract(from: cover { _ in }) == nil)
      let translucent = checked(
        cover {
          paint($0, 0xFF0000, alpha: 0.02)
          $0.clear(CGRect(x: 5, y: 5, width: 15, height: 15))
          paint($0, 0x00FF00, CGRect(x: 5, y: 5, width: 15, height: 15), alpha: 0.5)
        })
      precondition(translucent.primary == "00FF00")
      let base = checked(cover { paint($0, 0x319E77) })
      let speck = checked(
        cover {
          paint($0, 0x319E77)
          paint($0, 0xFF00FF, CGRect(x: 2, y: 3, width: 3, height: 3))
        })
      precondition(speck == base)
      let framed = checked(
        cover {
          paint($0, 0)
          paint($0, 0xFFFFFF, CGRect(x: 0, y: 20, width: 40, height: 10))
          paint($0, 0x18C49A, CGRect(x: 0, y: 10, width: 26, height: 10))
          paint($0, 0xFF8000, CGRect(x: 26, y: 10, width: 14, height: 10))
        })
      precondition(framed == Self(primary: "18C49A", secondary: "FF8000"))
      print("PASS artwork colors, contrast, neutral art, alpha, specks and letterboxing")
    }
  }
#endif
