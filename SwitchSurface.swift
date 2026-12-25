import SwiftUI

struct SwitchSurface: View {
  let options: SwitchOptions
  let geometry: SwitchGeometry
  let items: [SwitchItem]
  let selected: Int
  let images: [String: NSImage]
  var query = ""
  var replay = 0
  var demo = false
  var hover: (Int) -> Void = { _ in }
  var choose: (Int) -> Void = { _ in }
  var move: (Int) -> Void = { _ in }
  var minimize: () -> Void = {}
  var close: () -> Void = {}
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EditorState private var visible = false
  @Namespace private var group
  private var span: Range<Int> {
    let start = min(max(0, selected / geometry.capacity * geometry.capacity), items.count)
    return start..<min(start + geometry.capacity, items.count)
  }
  private var current: SwitchItem? { items.indices.contains(selected) ? items[selected] : nil }
  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: options.radius, style: .continuous)
  }
  private var dark: Bool { (options.theme.scheme ?? scheme) == .dark }
  private var base: Color { dark ? Color(hex: "18191C") : Color(hex: "F6F6F8") }
  private var animation: Animation? { reduceMotion ? nil : options.animation }
  private var clearance: Double {
    min(geometry.padding * 0.5, 7, (options.popScale - 1) * 48)
  }
  private var moveX: Double { options.motion == .glide ? -26 * options.lift : 0 }
  private var moveY: Double { options.motion == .slide ? 26 * options.lift : 0 }
  private var scale: Double {
    switch options.motion {
    case .zoom: return 1 - 0.24 * options.lift
    case .spring: return 1 - 0.19 * options.lift
    default: return 1
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      if geometry.header > 0 {
        HStack {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          Text(verbatim: query).lineLimit(1).truncationMode(.head)
          Spacer()
          Text("\(items.count)").monospacedDigit().foregroundStyle(.secondary)
        }.padding(.horizontal, 9).frame(height: geometry.header).offset(y: -clearance)
      }
      if items.isEmpty {
        Label(
          query.isEmpty
            ? studioText("Нет подходящих окон", "No Matching Windows")
            : studioText("Ничего не найдено", "No results"),
          systemImage: "magnifyingglass"
        ).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        let raised = raisedFrame
        ZStack(alignment: .topLeading) {
          ForEach(Array(span), id: \.self) { index in
            cell(index, raised)
          }
        }.frame(
          width: geometry.frame.width - 2 * geometry.padding,
          height: geometry.frame.height - 2 * geometry.padding - geometry.header - geometry.footer,
          alignment: .topLeading)
      }
      if geometry.footer > 0 { bar.offset(y: clearance) }
    }
    .padding(geometry.padding)
    .frame(width: geometry.frame.width, height: geometry.frame.height)
    .background { glass }
    .animation(
      animation == nil ? nil : .easeInOut(duration: min(0.20, options.duration * 0.6)),
      value: selected
    )
    .scaleEffect(visible ? 1 : scale)
    .offset(x: visible ? 0 : moveX, y: visible ? 0 : moveY)
    .opacity(visible || animation == nil ? 1 : 0)
    .task(id: replay) {
      guard let animation else {
        visible = true
        return
      }
      visible = false
      try? await Task.sleep(for: .milliseconds(14))
      if !Task.isCancelled { withAnimation(animation) { visible = true } }
    }
  }

  private func slotFrame(_ index: Int) -> CGRect {
    let size = geometry.tile
    let slot = index - span.lowerBound
    let width = geometry.frame.width - 2 * geometry.padding
    let step = size.width + options.gap
    let left = max(0, (width + options.gap - Double(geometry.columns) * step) / 2)
    let x = left + Double(slot % geometry.columns) * step
    let y = Double(slot / geometry.columns) * (size.height + options.gap)
    return CGRect(x: x, y: y, width: size.width, height: size.height)
  }

  private func cell(_ index: Int, _ raised: CGRect) -> some View {
    let item = items[index]
    let active = index == selected
    let slot = slotFrame(index)
    let drawing = active ? raised : exposed(slot, under: raised)

    // Only the raised card extends its hit area. Neighbours keep their stable grid slots.
    let target = active ? raised : slot
    let scale = active ? drawing.width / slot.width : 1
    let radius = active && options.popScale > 1 ? cornerRadius(slot.size) * scale : 0
    return Button {
      choose(index)
    } label: {
      Color.clear.frame(width: target.width, height: target.height)
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .background {
          tile(item, active, active ? slot.size : drawing.size)
            .scaleEffect(scale)
            .offset(x: drawing.midX - target.midX, y: drawing.midY - target.midY)
            .allowsHitTesting(false)
        }
    }
    .buttonStyle(.plain).focusable(false)
    .accessibilityLabel(options.showTitles ? item.appName + ", " + item.title : item.appName)
    .accessibilityAddTraits(active ? .isSelected : [])
    .onHover { if $0 && options.hover { hover(index) } }
    .offset(x: target.minX, y: target.minY)
    .zIndex(active ? 1 : 0)
  }

  // Leave the neighbour's label and thumbnail visible, even at the largest zoom.
  private func exposed(_ slot: CGRect, under raised: CGRect) -> CGRect {
    let overlap = slot.intersection(raised)
    guard !overlap.isNull else { return slot }
    if overlap.width / slot.width < overlap.height / slot.height {
      let inset = max(0, overlap.width - 5)
      return slot.divided(atDistance: inset, from: raised.midX > slot.midX ? .maxXEdge : .minXEdge)
        .remainder
    }
    let inset = max(0, overlap.height - 4)
    return slot.divided(atDistance: inset, from: raised.midY > slot.midY ? .maxYEdge : .minYEdge)
      .remainder
  }

  // Convert the selected tile's top-left SwiftUI coordinates into AppKit screen coordinates.
  func cardFrame(in panel: CGRect) -> CGRect {
    let tile = raisedFrame
    return CGRect(
      x: panel.midX - geometry.frame.width / 2 + geometry.padding + tile.minX,
      y: panel.midY + geometry.frame.height / 2 - geometry.padding - geometry.header - tile.maxY,
      width: tile.width, height: tile.height)
  }

  private var raisedFrame: CGRect {
    let slot = slotFrame(selected)
    guard options.popScale > 1 else { return slot }
    let w = slot.width
    let h = slot.height
    // The floating panel reserves 48 pt on every side. The preview has tighter margins.
    let bleed = demo ? 12.0 : 22.0
    let left = geometry.padding + bleed + slot.minX
    let right = geometry.frame.width + 2 * bleed - w - left
    let top = slot.minY + (geometry.header > 0 ? clearance + 6 : geometry.padding + bleed)
    let after =
      geometry.frame.height - 2 * geometry.padding - geometry.header - geometry.footer - slot.maxY
    let bottom = after + (geometry.footer > 0 ? clearance + 8 : geometry.padding + bleed)
    let extra = max(0, min(options.popScale - 1, (left + right) / w, (top + bottom) / h))
    let dx = w * extra / 2
    let dy = h * extra / 2
    let lift = min(12, h * 0.1, extra * 63)
    return slot.insetBy(dx: -dx, dy: -dy).offsetBy(
      dx: min(right - dx, max(dx - left, 0)), dy: min(bottom - dy, max(dy - top, -lift)))
  }

  @ViewBuilder private var glass: some View {
    let tint = options.palette.tint
    if reduceTransparency || options.material == .solid {
      shape.fill(base).overlay { shape.fill(tint.opacity(options.tint)) }
    } else {
      ZStack {
        if #available(macOS 26, *) {
          let material: Glass = options.material == .clear ? .clear : .regular
          Color.clear.glassEffect(material.tint(tint.opacity(options.tint)), in: shape)
        } else {
          shape.fill(options.material == .clear ? Material.ultraThin : .regular)
        }
        shape.fill(base.opacity(options.opacity * (options.material == .clear ? 0.7 : 1)))
        shape.fill(tint.opacity(options.tint * 0.55))
        shape.strokeBorder(
          LinearGradient(
            colors: [.white.opacity(0.52), .white.opacity(0.09), .white.opacity(0.27)],
            startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
      }
    }
  }
  private var bar: some View {
    HStack(spacing: 8) {
      if let item = current {
        Image(nsImage: item.icon).resizable().scaledToFit().frame(width: 20, height: 20)
        Text(verbatim: item.appName).lineLimit(1).truncationMode(
          .middle
        ).font(.system(size: 13, weight: .medium))
        Spacer(minLength: 0)
        if geometry.capacity < items.count {
          Button {
            move(-1)
          } label: {
            Image(systemName: "chevron.left")
          }.help(studioText("Назад", "Previous"))
        }
        Text("\(selected+1) / \(items.count)").monospacedDigit().foregroundStyle(.secondary)
        if geometry.capacity < items.count {
          Button {
            move(1)
          } label: {
            Image(systemName: "chevron.right")
          }.help(studioText("Дальше", "Next"))
        }
        if item.canManage && !demo {
          Divider().frame(height: 14)
          Button(action: minimize) {
            Image(
              systemName: item.minimized
                ? "arrow.up.left.and.arrow.down.right.circle" : "minus.circle")
          }.help(studioText("Свернуть или развернуть  ⌘M", "Minimize or Restore  ⌘M"))
          Button(action: close) { Image(systemName: "xmark.circle") }.help(
            studioText("Закрыть окно  ⌘W", "Close Window  ⌘W"))
        }
      }
    }.font(.system(size: 13)).buttonStyle(.plain).padding(.horizontal, 6).padding(.top, 10)
      .frame(height: geometry.footer)
  }
  private func cornerRadius(_ size: CGSize) -> CGFloat {
    min(options.radius * 0.63, min(size.width, size.height) * 0.32)
  }
  private func tile(_ item: SwitchItem, _ active: Bool, _ size: CGSize) -> some View {
    let w = size.width
    let h = size.height
    let radius = cornerRadius(size)
    let border = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let list = options.layout == .list
    let titleHeight = (list || !options.showTitles) ? 0 : options.fontSize + 17
    let space = max(8, h - titleHeight - 18)
    let title = item.title.isEmpty ? item.appName : item.title
    return Group {
      if list {
        HStack(spacing: 12) {
          icon(item, space)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: options.showTitles ? title : item.appName).font(
              .system(size: options.fontSize, weight: .medium))
            if options.showTitles && title != item.appName && space >= 30 {
              Text(verbatim: item.appName).font(.caption).foregroundStyle(.secondary)
            }
          }.lineLimit(1)
          Spacer(minLength: 0)
          status(item)
        }.padding(.horizontal, 12)
      } else {
        VStack(spacing: 0) {
          ZStack {
            if options.layout == .windows, let image = images[item.id] {
              Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: min(9, radius / 2), style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
            } else {
              icon(item, min(space, w - 16) * 0.92)
            }
          }
          .frame(width: max(10, w - 18), height: space)
          .overlay(alignment: .topTrailing) { status(item) }
          if options.showTitles {
            HStack(spacing: 6) {
              if options.layout == .windows && images[item.id] != nil {
                icon(item, options.fontSize + 6)
              }
              Text(verbatim: options.layout == .icons ? item.appName : title)
                .font(.system(size: options.fontSize, weight: .medium)).lineLimit(1).truncationMode(
                  .middle)
            }.padding(.horizontal, 10).padding(.top, 6).frame(height: titleHeight)
          }
        }
      }
    }.frame(width: w, height: h)
      .background {
        if active {
          let palette = options.palette
          let accent = border.fill(palette.outline.opacity(0.21))
            .overlay {
              if palette.width > 0 {
                border.strokeBorder(palette.outline, lineWidth: palette.width)
              }
            }
          if options.popScale > 1 {
            accent.background {
              border.fill(base)
                .overlay { border.fill(palette.tint.opacity(options.tint * 0.55)) }
                .shadow(color: .black.opacity(dark ? 0.38 : 0.22), radius: 10, y: 6)
            }
          } else {
            accent.matchedGeometryEffect(id: "active", in: group)
          }
        }
      }.contentShape(Rectangle())
  }
  private func icon(_ item: SwitchItem, _ size: CGFloat) -> some View {
    Image(nsImage: item.icon).resizable().interpolation(.high).scaledToFit().frame(
      width: size, height: size)
  }
  @ViewBuilder private func status(_ item: SwitchItem) -> some View {
    if options.showStatus && (item.minimized || item.hidden || item.fullscreen) {
      Image(
        systemName: item.minimized
          ? "minus" : (item.hidden ? "eye.slash" : "arrow.up.left.and.arrow.down.right")
      )
      .font(.system(size: 10, weight: .bold)).frame(width: 22, height: 22)
      .background(.regularMaterial, in: Circle()).padding(3)
      .accessibilityLabel(
        item.minimized
          ? studioText("Свёрнуто", "Minimized")
          : item.hidden
            ? studioText("Скрыто", "Hidden") : studioText("Во весь экран", "Full Screen"))
    }
  }
}
