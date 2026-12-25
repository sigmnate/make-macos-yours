import SwiftUI
import WidgetKit

struct BatteryBackground: View {
  let style: Style
  var widget = false
  var cornerRadius: CGFloat?
  var body: some View {
    if let g = style.glass, g.enabled, g.valid {
      GlassSurface(
        settings: g, base: style.background, second: style.background2, gradient: style.gradient,
        angle: style.angle, widget: widget, cornerRadius: cornerRadius)
    } else if style.gradient {
      let radians = style.angle * .pi / 180
      let dx = cos(radians) / 2
      let dy = sin(radians) / 2
      LinearGradient(
        colors: [Color(hex: style.background), Color(hex: style.background2)],
        startPoint: UnitPoint(x: 0.5 - dx, y: 0.5 - dy),
        endPoint: UnitPoint(x: 0.5 + dx, y: 0.5 + dy))
    } else {
      Color(hex: style.background)
    }
  }
}

// The preview and the widget have different background hosts but share this exact layout.
struct BatteryFace: View {
  @Environment(\.widgetRenderingMode) private var renderingMode
  let items: [PowerItem]
  let style: Style

  var body: some View {
    GeometryReader { geometry in
      let size = geometry.size
      let count = style.layout == .focus ? 1 : style.showEmpty ? 4 : min(items.count, 4)
      let scale = min(size.width, size.height) / 164
      ZStack {
        if items.isEmpty && !style.showEmpty {
          VStack(spacing: 8 * scale) {
            Image(systemName: "battery.0percent")
              .font(.system(size: 24 * scale, weight: .light))
            Text(studioText("Нет данных", "No Data"))
              .font(type(13 * scale))
              .lineLimit(1)
              .minimumScaleFactor(0.65)
          }
          .foregroundStyle(Color(hex: style.ink))
        } else if style.layout == .bars {
          bars(size, count: count, scale: scale)
        } else {
          cells(size, count: count, scale: scale)
        }
      }
      .frame(width: size.width, height: size.height)
      .scaleEffect(style.contentScale)
    }
  }

  // In monochrome modes, value and track must stay distinct even if the system strips RGB.
  private var track: Color {
    renderingMode == .fullColor ? Color(hex: style.track) : Color.primary.opacity(0.18)
  }

  private func type(_ points: CGFloat) -> Font {
    StudioFonts.font(style.fontName, size: points * style.textScale, weight: style.fontWeight)
  }

  private func name(_ item: PowerItem) -> String {
    let title = style.names[item.icon]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return title.isEmpty ? item.title : title
  }

  private func accent(_ item: PowerItem) -> Color {
    Color(hex: style.indicatorHex(item))
  }

  private func status(_ item: PowerItem?) -> String {
    guard let item else { return "" }
    return "\(name(item)), \(item.value)%\(item.statusSuffix)"
  }

  private func stroke(_ width: CGFloat) -> StrokeStyle {
    let dash: [CGFloat] = style.striped ? [width * 1.3, width * 1.7] : []
    return StrokeStyle(lineWidth: width, lineCap: style.rounded ? .round : .butt, dash: dash)
  }

  @ViewBuilder private func glyph(_ systemName: String) -> some View {
    if #available(macOS 15, *) {
      Image(systemName: systemName).widgetAccentedRenderingMode(.fullColor)
    } else {
      Image(systemName: systemName)
    }
  }

  private func symbol(_ item: PowerItem, points: CGFloat) -> some View {
    let ink = Color(hex: style.iconColor)
    return glyph(item.icon)
      .font(.system(size: points * style.iconScale, weight: .light))
      .symbolRenderingMode(.palette)
      .foregroundStyle(ink, ink.opacity(item.icon == "macbook" ? 0.25 : 0.5))
  }

  private func title(_ item: PowerItem, points: CGFloat, compact: Bool) -> some View {
    var label = name(item)
    if compact && label == item.title {
      if item.icon == "airpodpro.left" { label = studioText("Левый", "Left") }
      if item.icon == "airpodpro.right" { label = studioText("Правый", "Right") }
    }
    return Text(verbatim: label)
      .font(type(points))
      .foregroundStyle(Color(hex: style.ink))
      .lineLimit(1)
      .minimumScaleFactor(0.65)
  }

  private func percent(_ item: PowerItem, points: CGFloat, color: Color) -> some View {
    Text(verbatim: "\(item.value)%")
      .font(
        StudioFonts.font(
          style.digitFont ?? style.fontName, size: points * style.textScale,
          weight: style.digitWeight ?? style.fontWeight)
      )
      .foregroundStyle(color)
      .lineLimit(1)
      .minimumScaleFactor(0.48)
  }

  private func showsBadge(_ item: PowerItem) -> Bool {
    (style.showCharging && item.plugged) || (style.showIcons && item.retained)
  }

  private func badge(_ item: PowerItem, points: CGFloat) -> some View {
    Image(systemName: item.retained ? "clock" : "bolt.fill")
      .font(.system(size: item.retained ? points * 1.12 : points, weight: .semibold))
      .foregroundStyle(item.retained ? Color(hex: style.iconColor) : accent(item))
  }

  // At 164 pt this reproduces the native 12 pt inset, 64.5 pt dials and 11 pt spacing.
  private func cells(_ size: CGSize, count: Int, scale: CGFloat) -> some View {
    let wide = size.width > 1.5 * size.height
    let tall = size.height > 1.5 * size.width
    let columns = wide ? count : tall ? 1 : min(2, count)
    let rows = (count + columns - 1) / columns
    let padding = (wide ? 16.0 : 12.0) * scale
    let gap = style.gap * scale
    let w = max(0, (size.width - 2 * padding - CGFloat(columns - 1) * gap) / CGFloat(columns))
    let h = max(0, (size.height - 24 * scale - CGFloat(rows - 1) * gap) / CGFloat(rows))
    let caption =
      style.showNames ? min(0.25 * h, (rows >= 2 ? 14 : 20) * scale * style.textScale) : 0
    let side = min(w, h - caption)
    return ForEach(0..<count, id: \.self) { index in
      let item = index < items.count ? items[index] : nil
      let row = index / columns
      let n = min(count - row * columns, columns)
      let x = size.width / 2 + (CGFloat(index % columns) - CGFloat(n - 1) / 2) * (w + gap)
      let y = 12 * scale + h / 2 + CGFloat(row) * (h + gap)
      VStack(spacing: 0) {
        if style.layout == .digits {
          digits(item, width: w, side: side)
        } else {
          ring(item, side: side)
        }
        if caption > 0 {
          Group {
            if let item {
              title(item, points: (rows >= 2 ? 10.5 : 12) * scale, compact: w < 95 * scale)
            } else {
              Color.clear
            }
          }.frame(width: w, height: caption, alignment: .bottom)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: status(item)))
      .help(Text(verbatim: status(item)))
      .accessibilityHidden(item == nil)
      .position(x: x, y: y)
    }
  }

  private func ring(_ item: PowerItem?, side: CGFloat) -> some View {
    let weight = style.stroke * side / 64.5
    let diameter = side - weight
    let available = side - 2 * weight
    return ZStack {
      Circle()
        .stroke(track, style: stroke(weight))
      if let item {
        if item.value > 0 {
          Circle()
            .trim(from: 0, to: min(1, CGFloat(item.value) / 100))
            .stroke(accent(item), style: stroke(weight))
            .rotationEffect(.degrees(-90))
            .widgetAccentable()
        }
        VStack(spacing: side * 0.02) {
          if style.showIcons {
            let maxIcon = available * (style.showPercent ? 0.31 : 0.49)
            symbol(
              item,
              points: min(
                side * (style.showPercent ? 0.22 : 23 / 64.5), maxIcon / max(style.iconScale, 0.1)))
          }
          if style.showPercent {
            percent(
              item, points: side * (style.showIcons ? 0.17 : 0.25), color: Color(hex: style.ink)
            )
            .frame(width: available * (style.showIcons ? 0.73 : 0.87))
          }
        }
        if showsBadge(item) {
          badge(item, points: side * 0.14)
            .frame(width: side * 0.23, height: side * 0.23)
            .background(Color(hex: style.background), in: Circle())
            .offset(x: diameter * 0.354, y: diameter * 0.354)
        }
      }
    }
    .frame(width: diameter, height: diameter)
    .frame(width: side, height: side)
  }

  @ViewBuilder private func digits(_ item: PowerItem?, width: CGFloat, side: CGFloat) -> some View {
    if let item {
      VStack(spacing: side * 0.045) {
        if style.showIcons || showsBadge(item) {
          HStack(spacing: side * 0.04) {
            if style.showIcons { symbol(item, points: side * 0.28) }
            if showsBadge(item) { badge(item, points: side * 0.17) }
          }
        }
        percent(item, points: side * (style.showIcons ? 0.345 : 0.4), color: accent(item))
      }
      .frame(width: width, height: side)
    } else {
      Capsule().fill(track)
        .frame(width: side * 0.36, height: side * 0.07)
        .frame(width: width, height: side)
    }
  }

  private func bars(_ size: CGSize, count: Int, scale: CGFloat) -> some View {
    let inset = 15 * scale
    let gap = style.gap * 0.65 * scale
    let row = (size.height - 2 * inset - gap * CGFloat(count - 1)) / CGFloat(count)
    let unit = min(row, min(size.width * 0.168, 46 * scale))
    let weight = style.stroke * unit / 35
    return VStack(spacing: gap) {
      ForEach(0..<count, id: \.self) { index in
        let item = index < items.count ? items[index] : nil
        HStack(spacing: unit * 0.23) {
          if style.showIcons {
            ZStack {
              if let item { symbol(item, points: unit * 0.52) }
            }.frame(width: unit)
          }
          VStack(spacing: unit * 0.14) {
            if style.showNames, let item {
              HStack(spacing: unit * 0.08) {
                title(item, points: unit * 0.39, compact: size.width < 7 * unit)
                Spacer(minLength: 0)
                if showsBadge(item) { badge(item, points: unit * 0.3) }
                percent(item, points: unit * 0.42, color: Color(hex: style.ink)).layoutPriority(1)
              }
            }
            ZStack(alignment: .leading) {
              Bar().stroke(track, style: stroke(weight))
              if let item, item.value > 0 {
                Bar().trim(from: 0, to: min(1, CGFloat(item.value) / 100))
                  .stroke(accent(item), style: stroke(weight))
                  .widgetAccentable()
              }
            }
            .padding(.horizontal, style.rounded ? weight / 2 : 0)
            .frame(height: weight)
          }
          if !style.showNames, let item {
            if showsBadge(item) { badge(item, points: unit * 0.3) }
            percent(item, points: unit * 0.45, color: Color(hex: style.ink))
              .frame(width: unit * 1.26, alignment: .trailing)
          }
        }
        .frame(width: size.width - 2 * inset, height: row)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: status(item)))
        .help(Text(verbatim: status(item)))
        .accessibilityHidden(item == nil)
      }
    }
  }
}

private struct Bar: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.midY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
    return path
  }
}
