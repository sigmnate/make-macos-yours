import SwiftUI

extension StudioFonts {
  // Style only numeric runs. Labels, units and Cyrillic text keep their own typeface.
  static func digitRanges(in value: String) -> [Range<String.Index>] {
    var ranges: [Range<String.Index>] = []
    var i = value.startIndex
    func digit(_ c: Character) -> Bool { c.isASCII && c.isNumber }
    while i < value.endIndex {
      let start = i
      if value[i] == "-" || value[i] == "+" || value[i] == "−" {
        value.formIndex(after: &i)
        if i == value.endIndex || !digit(value[i]) { continue }
      }
      guard digit(value[i]) else {
        value.formIndex(after: &i)
        continue
      }
      value.formIndex(after: &i)
      while i < value.endIndex {
        let c = value[i]
        if digit(c) {
          value.formIndex(after: &i)
        } else if c == "%" || c == "°" {
          value.formIndex(after: &i)
          break
        } else if c == ":" || c == "." || c == "," || c == "/" {
          let next = value.index(after: i)
          guard next < value.endIndex, digit(value[next]) else { break }
          i = value.index(after: next)
        } else {
          break
        }
      }
      ranges.append(start..<i)
    }
    return ranges
  }

  static func text(
    _ value: String, base: String, digits: String?, size: CGFloat, weight: Int, digitWeight: Int?
  ) -> Text {
    let normal = font(base, size: size, weight: weight)
    guard let digits else { return Text(verbatim: value).font(normal) }
    let runs = digitRanges(in: value)
    guard !runs.isEmpty else { return Text(verbatim: value).font(normal) }
    let numeric = font(digits, size: size, weight: digitWeight ?? weight)
    if runs.count == 1 && runs[0] == value.startIndex..<value.endIndex {
      return Text(verbatim: value).font(numeric)
    }
    var result = AttributedString()
    var offset = value.startIndex
    for range in runs {
      result.append(AttributedString(value[offset..<range.lowerBound]))
      var part = AttributedString(value[range])
      part.font = numeric
      result.append(part)
      offset = range.upperBound
    }
    result.append(AttributedString(value[offset...]))
    return Text(result).font(normal)
  }
}

extension Piece {
  func styledText(_ value: String, size: CGFloat, delta: Int = 0) -> Text {
    StudioFonts.text(
      value, base: font, digits: digitFont, size: size, weight: weight + delta,
      digitWeight: digitWeight)
  }
  func numberFont(size: CGFloat) -> Font {
    StudioFonts.font(digitFont ?? font, size: size, weight: digitWeight ?? weight)
  }
}
