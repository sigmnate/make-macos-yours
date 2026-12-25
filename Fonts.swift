import CoreText
import SwiftUI

enum StudioFonts {
  private static let bundled = [
    "Inter", "Manrope", "Montserrat", "Nunito", "Oswald", "Roboto", "Rubik",
    "Comfortaa", "Unbounded", "Lora", "Playfair Display", "Caveat",
    "Fira Code", "JetBrains Mono",
  ]

  static let names: [String] =
    [
      "SF Pro", "SF Rounded", "SF Mono", "New York",
    ] + bundled + [
      "Avenir Next", "Helvetica Neue", "Gill Sans", "PT Sans", "Trebuchet MS", "Verdana",
      "American Typewriter", "Baskerville", "Georgia", "Iowan Old Style", "Palatino",
      "PT Serif", "Times New Roman", "Menlo", "Chalkboard SE", "Marker Felt",
    ]

  static let digitGroups: [(title: String, names: [String])] = [
    (
      studioText("Электронные", "Digital"),
      ["Orbitron", "Oxanium", "Audiowide", "Wallpoet", "Michroma", "Bruno Ace"]
    ),
    (
      studioText("Пиксельные", "Pixel"),
      ["Doto", "Pixelify Sans", "Jersey 10", "Silkscreen", "Press Start 2P", "VT323"]
    ),
    (
      studioText("Моноширинные", "Monospaced"),
      [
        "Space Mono", "Martian Mono", "Roboto Mono", "Share Tech Mono", "Major Mono Display",
        "Inconsolata",
      ]
    ),
    (studioText("Узкие", "Condensed"), ["Bebas Neue", "Anton", "Teko", "Big Shoulders Display"]),
    (
      studioText("Акцентные", "Display"),
      ["Bungee", "Black Ops One", "Bagel Fat One", "Lilita One", "Monoton", "Russo One"]
    ),
    (
      studioText("С засечками", "Serif"),
      ["Fraunces", "Bodoni Moda", "Abril Fatface", "Alfa Slab One"]
    ),
  ]

  private static let digitFamilies = digitGroups.flatMap(\.names)
  static let digitNames = digitFamilies + names

  private struct Face: Sendable {
    let postScript: String
    let weights: ClosedRange<Int>
  }
  private static let weightAxis = 0x7767_6874  // OpenType 'wght'

  // Each process registers its own resources. The user's Font Book is unchanged.
  private static let faces: [String: Face] = {
    var fonts: [String: Face] = [:]
    for family in bundled + digitFamilies {
      let file = family.lowercased().replacingOccurrences(of: " ", with: "")
      // Some variable families list an ultra-condensed face first. Keep legacy layouts unchanged.
      let useRegular = digitFamilies.contains(family)
      guard
        let url = Bundle.main.url(forResource: file, withExtension: "ttf", subdirectory: "Fonts"),
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL)
          as? [CTFontDescriptor],
        let descriptor = descriptors.first(where: {
          !useRegular
            || CTFontDescriptorCopyAttribute($0, kCTFontStyleNameAttribute) as? String == "Regular"
        }) ?? descriptors.first,
        let postscript = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String
      else {
        NSLog("Batteries: missing font resource %@", family)
        continue
      }
      var error: Unmanaged<CFError>?
      if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error),
        let reason = error?.takeRetainedValue(),
        CFErrorGetCode(reason) != CTFontManagerError.alreadyRegistered.rawValue
      {
        NSLog("Batteries: unable to register %@ (%@)", family, reason.localizedDescription)
      }
      let font = CTFontCreateWithFontDescriptor(descriptor, 12, nil)
      let range: ClosedRange<Int>
      if let axes = CTFontCopyVariationAxes(font) as? [[CFString: Any]],
        let weight = axes.first(where: {
          $0[kCTFontVariationAxisIdentifierKey] as? Int == weightAxis
        }),
        let low = weight[kCTFontVariationAxisMinimumValueKey] as? Int,
        let high = weight[kCTFontVariationAxisMaximumValueKey] as? Int, low <= high
      {
        range = low...high
      } else {
        // The single-weight files in this bundle are all Regular.
        range = 400...400
      }
      fonts[family] = Face(postScript: postscript, weights: range)
    }
    return fonts
  }()

  static func registerFonts() {
    _ = faces
  }

  static func weightRange(_ name: String) -> ClosedRange<Int> {
    faces[name]?.weights ?? 100...900
  }

  static func font(_ name: String, size: CGFloat, weight: Int) -> Font {
    let pointSize = size.isFinite ? max(1, size) : 12
    let w = min(900, max(100, weight))
    let weights: [Font.Weight] = [
      .ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black,
    ]
    let style = weights[(w + 50) / 100 - 1]
    switch name {
    case "SF Pro": return .system(size: pointSize, weight: style)
    case "SF Rounded": return .system(size: pointSize, weight: style, design: .rounded)
    case "SF Mono": return .system(size: pointSize, weight: style, design: .monospaced)
    case "New York": return .system(size: pointSize, weight: style, design: .serif)
    default:
      if let face = faces[name] {
        let descriptor = CTFontDescriptorCreateWithNameAndSize(
          face.postScript as CFString, pointSize)
        if face.weights.lowerBound == face.weights.upperBound {
          return Font(CTFontCreateWithFontDescriptor(descriptor, pointSize, nil))
        }
        let value = min(face.weights.upperBound, max(face.weights.lowerBound, w))
        let instance = CTFontDescriptorCreateCopyWithVariation(
          descriptor, NSNumber(value: weightAxis), CGFloat(value))
        return Font(CTFontCreateWithFontDescriptor(instance, pointSize, nil))
      }
      guard names.contains(name) else { return .system(size: pointSize, weight: style) }
      return .custom(name, fixedSize: pointSize).weight(style)
    }
  }
}
