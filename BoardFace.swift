import ImageIO
import SwiftUI

struct BoardBackground: View {
  let board: Board
  var widget = false
  var cornerRadius: CGFloat?
  var body: some View {
    if let g = board.glass, g.enabled, g.valid {
      GlassSurface(
        settings: g, base: board.base, second: board.second, gradient: board.gradient,
        angle: board.angle, widget: widget, cornerRadius: cornerRadius)
    } else {
      let a = board.angle * .pi / 180
      let c = cos(a) * 0.5
      let s = sin(a) * 0.5
      LinearGradient(
        colors: [Color(hex: board.base), Color(hex: board.gradient ? board.second : board.base)],
        startPoint: UnitPoint(x: 0.5 - c, y: 0.5 - s), endPoint: UnitPoint(x: 0.5 + c, y: 0.5 + s))
    }
  }
}

enum StudioImage {
  // Slider changes and clock updates reuse the same photos. Cache only bounded
  // project data at display resolution, never the original file being imported.
  private static let images: NSCache<NSData, CGImage> = {
    let cache = NSCache<NSData, CGImage>()
    cache.countLimit = 12
    cache.totalCostLimit = (Bundle.main.bundleURL.pathExtension == "appex" ? 7 : 24) * 1024 * 1024
    return cache
  }()
  static func thumbnail(_ bytes: Data, _ limit: Int = 1100) -> CGImage? {
    let key: NSData? = limit == 1100 && bytes.count <= 1_200_000 ? bytes as NSData : nil
    if let key, let image = images.object(forKey: key) { return image }
    guard let src = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
    let opts: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: limit, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
      return nil
    }
    if let key {
      images.setObject(image, forKey: key, cost: bytes.count + image.bytesPerRow * image.height)
    }
    return image
  }
  static let fallback: CGImage? = {
    guard
      let src = CGImageSourceCreateWithURL(
        URL(fileURLWithPath: "/System/Library/CoreServices/DefaultDesktop.heic") as CFURL, nil)
    else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(
      src, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 900,
      ] as CFDictionary)
  }()
}

enum StudioDate {
  private static let formatters: NSCache<NSString, DateFormatter> = {
    let cache = NSCache<NSString, DateFormatter>()
    cache.countLimit = 48
    return cache
  }()
  static func string(
    _ date: Date, format: String, locale: String = studioText("ru_RU", "en_US"),
    zone: TimeZone = .current
  ) -> String {
    let key = (locale + "|" + zone.identifier + "|" + format) as NSString
    if let ready = formatters.object(forKey: key) { return ready.string(from: date) }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: locale)
    formatter.timeZone = zone
    formatter.dateFormat = format
    formatters.setObject(formatter, forKey: key)
    return formatter.string(from: date)
  }
}

struct CardContent {
  var date = Date()
  var power: [PowerItem] = []
  var weather: Forecast?
  var loadingWeather = false
  var interactive = false
}

struct LayerContent: View {
  let piece: Piece
  let scale: CGFloat
  let data: CardContent
  var ink: Color { Color(hex: piece.color) }
  var accent: Color { Color(hex: piece.accent) }
  var anchor: Alignment {
    piece.alignment < 0 ? .leading : (piece.alignment == 0 ? .center : .trailing)
  }
  func formatted() -> String {
    let fmt: [String] =
      piece.kind == .time
      ? ["HH:mm", "h:mm a", "HH:mm zzz"]
      : [
        "d MMMM", "EEEE", "d", "EEE, d MMMM", "LLLL yyyy", "dd.MM.yyyy", "d MMMM yyyy", "EE",
        "yyyy",
      ]
    let text = StudioDate.string(
      data.date, format: fmt.indices.contains(piece.option) ? fmt[piece.option] : fmt[0],
      locale: piece.kind == .time ? "en_US_POSIX" : studioText("ru_RU", "en_US"),
      zone: TimeZone(identifier: piece.zone) ?? .current)
    return text.prefix(1).uppercased() + text.dropFirst()
  }
  var body: some View {
    content.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
      .opacity(piece.opacity)
      .shadow(
        color: .black.opacity(piece.shadow ? 0.32 : 0), radius: piece.shadow ? 3 * scale : 0,
        y: 2 * scale)
  }
  @ViewBuilder var content: some View {
    switch piece.kind {
    case .time, .date, .text:
      piece.styledText(piece.kind == .text ? piece.text : formatted(), size: piece.fontSize * scale)
        .tracking(piece.tracking * scale)
        .foregroundStyle(ink).lineLimit(piece.kind == .text ? 24 : 1)
        .minimumScaleFactor(piece.kind == .text ? 0.65 : 0.25)
        .multilineTextAlignment(
          piece.alignment < 0 ? .leading : (piece.alignment == 0 ? .center : .trailing)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: anchor)
    case .shape:
      if piece.option == 1 {
        Ellipse().fill(ink).overlay {
          Ellipse().strokeBorder(accent, lineWidth: piece.line * scale)
        }
      } else {
        let shape = RoundedRectangle(cornerRadius: piece.corner * scale, style: .continuous)
        shape.fill(ink).overlay { shape.strokeBorder(accent, lineWidth: piece.line * scale) }
      }
    case .symbol:
      Image(systemName: piece.text).resizable().scaledToFit().foregroundStyle(ink)
    case .photo:
      GeometryReader { g in
        if let photo = piece.image.flatMap({ StudioImage.thumbnail($0) }) ?? StudioImage.fallback {
          Image(decorative: photo, scale: 1).resizable().aspectRatio(
            contentMode: piece.option == 1 ? .fit : .fill
          )
          .frame(width: g.size.width, height: g.size.height)
          .clipShape(RoundedRectangle(cornerRadius: piece.corner * scale, style: .continuous))
        } else {
          Image(systemName: "photo").resizable().scaledToFit().padding().foregroundStyle(ink)
        }
      }
    case .progress:
      GeometryReader { g in
        Capsule().fill(ink.opacity(0.21)).overlay(alignment: .leading) {
          Capsule().fill(accent).frame(width: g.size.width * piece.value / 100)
        }
      }
    case .link:
      if data.interactive, let url = piece.url {
        Link(destination: url) { linkLabel }
      } else {
        linkLabel
      }
    case .weather: ForecastFace(layer: piece, weather: data.weather, loading: data.loadingWeather)
    case .agenda, .reminders: ScheduleFace(layer: piece, date: data.date).privacySensitive()
    default: Complication(layer: piece, date: data.date, power: data.power)
    }
  }
  var linkLabel: some View {
    Label {
      piece.styledText(piece.title, size: piece.fontSize * scale)
    } icon: {
      Image(systemName: "arrow.up.right")
    }
    .font(StudioFonts.font(piece.font, size: piece.fontSize * scale, weight: piece.weight))
    .foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.4)
    .padding(.horizontal, 5).frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(
      accent, in: RoundedRectangle(cornerRadius: piece.corner * scale, style: .continuous))
  }
}

struct BoardFace: View {
  let board: Board
  var data = CardContent()
  var body: some View {
    GeometryReader { geo in
      let s = geo.size
      ZStack {
        if board.visible.isEmpty {
          VStack(spacing: 6) {
            Image(systemName: "plus.square.dashed").font(.title)
            Text(studioText("Создать виджет", "Create Widget")).font(.callout.weight(.medium))
          }.foregroundStyle(.white)
        }
        ForEach(board.visible) { p in
          LayerContent(piece: p, scale: min(s.width, s.height) / 164, data: data)
            .frame(width: s.width * p.w / 100, height: s.height * p.h / 100)
            .rotationEffect(.degrees(p.angle))
            .position(x: s.width * p.x / 100, y: s.height * p.y / 100)
        }
      }.frame(width: s.width, height: s.height).clipped()
    }
  }
}
