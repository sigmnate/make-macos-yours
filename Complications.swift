import Darwin
import SwiftUI
import WidgetKit

// The editor and WidgetKit render the same views. Sensor reads are per process,
// only for layers that need them, never on the clock's per-second timer.
private struct Capacity {
  let bytes: UInt64
  let total: UInt64

  @MainActor private static var cache: [Bool: (expires: TimeInterval, value: Capacity?)] = [:]
  @MainActor static func sample(memory: Bool) -> Capacity? {
    let now = ProcessInfo.processInfo.systemUptime
    if let sample = cache[memory], sample.expires > now { return sample.value }
    let value = memory ? usedRAM() : availableDisk()
    cache[memory] = (now + 30, value)
    return value
  }

  private static func availableDisk() -> Capacity? {
    let home = FileManager.default.homeDirectoryForCurrentUser
    guard
      let info = try? home.resourceValues(forKeys: [
        .volumeAvailableCapacityKey, .volumeTotalCapacityKey,
      ]),
      let bytes = info.volumeAvailableCapacity, let total = info.volumeTotalCapacity,
      total > 0, bytes >= 0
    else { return nil }
    return Capacity(bytes: UInt64(min(bytes, total)), total: UInt64(total))
  }

  private static func usedRAM() -> Capacity? {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var stats = vm_statistics64()
    let words = MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride
    var count = mach_msg_type_number_t(words)
    let status = withUnsafeMutablePointer(to: &stats) {
      $0.withMemoryRebound(to: integer_t.self, capacity: words) {
        host_statistics64(host, HOST_VM_INFO64, $0, &count)
      }
    }
    let total = ProcessInfo.processInfo.physicalMemory
    guard status == KERN_SUCCESS, total > 0 else { return nil }
    // Anonymous pages excluding purgeable memory, plus wired and compressed
    // physical pages. File cache and swapped-out pages are not counted.
    let app = max(Int64(stats.internal_page_count) - Int64(stats.purgeable_count), 0)
    let pages = UInt64(app) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
    return Capacity(bytes: min(total, pages * UInt64(vm_kernel_page_size)), total: total)
  }
}

private struct MinuteMarks: Shape {
  let major: Bool
  func path(in rect: CGRect) -> Path {
    var path = Path()
    let radius = min(rect.width, rect.height) / 2
    for index in 0..<60 where index.isMultiple(of: 5) == major {
      let angle = Double(index) * .pi / 30
      func point(_ scale: CGFloat) -> CGPoint {
        CGPoint(
          x: rect.midX + radius * scale * sin(angle), y: rect.midY - radius * scale * cos(angle))
      }
      path.move(to: point(major ? 0.85 : 0.925))
      path.addLine(to: point(0.965))
    }
    return path
  }
}

struct Complication: View {
  let layer: Piece
  let date: Date
  let power: [PowerItem]
  @Environment(\.widgetRenderingMode) private var renderingMode
  private let capacity: Capacity?
  private var ink: Color { Color(hex: layer.color) }
  private var accent: Color { Color(hex: layer.accent) }
  private var title: String { layer.title.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var calendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.locale = Locale(identifier: studioText("ru_RU", "en_US"))
    cal.timeZone = TimeZone(identifier: layer.zone) ?? .current
    cal.firstWeekday = 2
    return cal
  }

  init(layer: Piece, date: Date, power: [PowerItem]) {
    self.layer = layer
    self.date = date
    self.power = power
    switch layer.kind {
    case .disk: capacity = Capacity.sample(memory: false)
    case .memory: capacity = Capacity.sample(memory: true)
    default: capacity = nil
    }
  }

  private func scaled(_ points: CGFloat) -> CGFloat {
    points * (layer.fontSize.isFinite ? min(1.8, max(0.6, layer.fontSize / 24)) : 1)
  }

  private func label(_ value: String, _ points: CGFloat, _ color: Color? = nil) -> some View {
    layer.styledText(value, size: scaled(points)).foregroundStyle(color ?? ink)
      .lineLimit(1).minimumScaleFactor(0.35).allowsTightening(true)
  }

  private func symbol(_ name: String, _ points: CGFloat) -> some View {
    Image(systemName: name).font(.system(size: max(1, points), weight: .medium))
      .foregroundStyle(accent).accessibilityHidden(true)
  }

  var body: some View {
    GeometryReader { geometry in
      let size = geometry.size
      let side = max(1, min(size.width, size.height))
      Group {
        switch layer.kind {
        case .calendar: month(size, side)
        case .dial: clock(side)
        case .battery:
          let item = power.first { $0.icon == "macbook" }
          let value = item.map { min(100, max(0, $0.value)) }
          ring(
            side, fraction: Double(value ?? 0) / 100,
            value: value.map { "\($0)%" } ?? "—",
            name: title.isEmpty ? "MacBook" : title,
            icon: item?.plugged == true ? "bolt.fill" : "macbook")
        case .disk: resource(size, side, memory: false)
        case .memory: resource(size, side, memory: true)
        case .year:
          let cal = calendar
          let interval = cal.dateInterval(of: .year, for: date)
          let elapsed = interval.map { date.timeIntervalSince($0.start) / $0.duration } ?? 0
          ring(
            side, fraction: elapsed, value: "\(Int(elapsed * 100))%",
            name: title.isEmpty ? String(cal.component(.year, from: date)) : title, icon: "calendar"
          )
        case .countdown: countdown(side)
        case .checklist: checklist(size, side)
        case .world: world(size, side)
        case .timer: timer(side)
        default: EmptyView()
        }
      }
      .frame(width: size.width, height: size.height)
      .clipped()
    }
  }

  private func month(_ size: CGSize, _ side: CGFloat) -> some View {
    let cal = calendar
    let components = cal.dateComponents([.day, .month, .year], from: date)
    let start = cal.dateInterval(of: .month, for: date)?.start ?? date
    let offset = (cal.component(.weekday, from: start) + 5) % 7
    let count = cal.range(of: .day, in: .month, for: date)?.count ?? 0
    let rows = (offset + count + 6) / 7
    let name = cal.standaloneMonthSymbols[(components.month ?? 1) - 1].capitalized
    let days = [
      studioText("Пн", "Mo"), studioText("Вт", "Tu"), studioText("Ср", "We"),
      studioText("Чт", "Th"), studioText("Пт", "Fr"), studioText("Сб", "Sa"),
      studioText("Вс", "Su"),
    ]
    let width = size.width / 7
    let height = size.height * 0.72 / CGFloat(max(rows, 1))
    let unit = min(width, height)
    return VStack(spacing: 0) {
      HStack(spacing: side * 0.04) {
        label(title.isEmpty ? name : title, side * 0.106, accent)
        Spacer(minLength: 0)
        label(String(components.year ?? 0), side * 0.088).opacity(0.64)
      }
      .padding(.horizontal, width * 0.18)
      .frame(height: size.height * 0.16)
      HStack(spacing: 0) {
        ForEach(0..<7, id: \.self) { i in
          label(days[i], side * 0.069).opacity(i < 5 ? 0.64 : 0.42)
            .frame(width: width * 0.82)
            .frame(width: width)
        }
      }.frame(height: size.height * 0.12)
      ForEach(0..<rows, id: \.self) { row in
        HStack(spacing: 0) {
          ForEach(0..<7, id: \.self) { col in
            let number = row * 7 + col - offset + 1
            let today = number == components.day
            ZStack {
              if number > 0 && number <= count {
                if today {
                  Circle().fill(accent.opacity(renderingMode == .fullColor ? 1 : 0.38)).frame(
                    width: unit, height: unit)
                }
                label(String(number), unit * 0.62, today ? selectedInk : ink)
                  .opacity(col < 5 || today ? 1 : 0.55)
                  .frame(width: unit * 0.9, height: unit)
              }
            }.frame(width: width, height: height)
          }
        }
      }
    }
  }

  private var selectedInk: Color {
    guard renderingMode == .fullColor else { return ink }
    let n =
      UInt64(layer.accent.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
    let luma = (n >> 16 & 255) * 299 + (n >> 8 & 255) * 587 + (n & 255) * 114
    return luma > 145000 ? .black : .white
  }

  private func clock(_ side: CGFloat) -> some View {
    let time = calendar.dateComponents([.hour, .minute], from: date)
    let minutes = Double(time.minute ?? 0)
    let hours = Double((time.hour ?? 0) % 12) + minutes / 60
    return ZStack {
      MinuteMarks(major: false).stroke(ink.opacity(0.32), lineWidth: side * 0.007)
      MinuteMarks(major: true).stroke(ink, style: .init(lineWidth: side * 0.013, lineCap: .round))
      ForEach(0..<4, id: \.self) { index in
        let angle = Double(index) * .pi / 2
        label(String([12, 3, 6, 9][index]), side * 0.119)
          .frame(width: side * 0.23, height: side * 0.16)
          .offset(x: side * 0.33 * sin(angle), y: -side * 0.33 * cos(angle))
      }
      Capsule().fill(ink)
        .frame(width: side * 0.041, height: side * 0.26)
        .offset(y: -side * 0.105).rotationEffect(.degrees(hours * 30))
      Capsule().fill(accent)
        .frame(width: side * 0.022, height: side * 0.43)
        .offset(y: -side * 0.18).rotationEffect(.degrees(minutes * 6))
      Circle().fill(accent).frame(width: side * 0.068, height: side * 0.068)
      Circle().fill(ink).frame(width: side * 0.026, height: side * 0.026)
    }
    .frame(width: side, height: side)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(clockText)
  }

  private var clockText: String {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
  }

  private func ring(_ side: CGFloat, fraction: Double, value: String, name: String, icon: String)
    -> some View
  {
    let width = side * 0.071
    return ZStack {
      Circle().stroke(ink.opacity(0.16), lineWidth: width)
      Circle().trim(from: 0, to: min(1, max(0, fraction)))
        .stroke(accent, style: StrokeStyle(lineWidth: width, lineCap: .round))
        .rotationEffect(.degrees(-90))
      VStack(spacing: side * 0.026) {
        symbol(icon, side * 0.126)
        label(value, side * 0.225).monospacedDigit()
          .frame(width: side * 0.71, height: side * 0.256)
        label(name, side * 0.091).opacity(0.77)
          .frame(width: side * 0.56, height: side * 0.12)
      }
    }.frame(width: side - width, height: side - width)
  }

  private func resource(_ size: CGSize, _ side: CGFloat, memory: Bool) -> some View {
    let divisor = memory ? 1_073_741_824.0 : 1_000_000_000.0
    let caption = memory ? studioText("Занято ОЗУ", "RAM Used") : studioText("Свободно", "Free")
    let fraction = capacity.map { Double($0.bytes) / Double($0.total) } ?? 0
    func number(_ bytes: UInt64) -> String {
      let quantity = Double(bytes) / divisor
      return quantity.formatted(
        .number.locale(Locale(identifier: studioText("ru_RU", "en_US")))
          .precision(.fractionLength(0...(quantity < 100 ? 1 : 0))))
    }
    let name = title.isEmpty ? caption : title
    let icon = memory ? "memorychip" : "internaldrive"
    let value = capacity.map { number($0.bytes) } ?? "—"
    let total =
      capacity.map { studioText("из ", "of ") + number($0.total) + studioText(" ГБ", " GB") }
      ?? studioText("Нет данных", "No Data")
    let bar = Capsule().fill(ink.opacity(0.15))
      .overlay(alignment: .leading) {
        Capsule().fill(accent).frame(width: size.width * fraction)
      }
      .frame(height: side * 0.058)
    return Group {
      if size.width >= side * 1.65 {
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: side * 0.08) {
            symbol(icon, side * 0.19)
            label(name, side * 0.181)
          }.frame(height: side * 0.25)
          Spacer(minLength: 0)
          HStack(alignment: .firstTextBaseline, spacing: side * 0.08) {
            label(value, side * 0.369).monospacedDigit()
            label(total, side * 0.165).opacity(0.65)
          }.frame(height: side * 0.438)
          Spacer(minLength: 0)
          bar
        }.frame(width: size.width, height: side * 0.92)
      } else {
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: side * 0.046) {
            symbol(icon, side * 0.124)
            label(name, side * 0.093)
          }.frame(height: side * 0.176)
          Spacer(minLength: 0)
          HStack(alignment: .firstTextBaseline, spacing: side * 0.04) {
            label(value, side * 0.255).monospacedDigit()
            if capacity != nil { label(studioText("ГБ", "GB"), side * 0.105).opacity(0.74) }
          }.frame(height: side * 0.31)
          label(total, side * 0.092).opacity(0.64).frame(height: side * 0.136)
          Spacer(minLength: 0)
          bar
        }
        .frame(width: size.width, height: side * 0.91, alignment: .leading)
      }
    }

  }

  private func countdown(_ side: CGFloat) -> some View {
    let cal = calendar
    let days =
      cal.dateComponents(
        [.day], from: cal.startOfDay(for: date),
        to: cal.startOfDay(for: layer.target)
      ).day ?? 0
    let magnitude = abs(days)
    let unit: String
    switch (magnitude % 100, magnitude % 10) {
    case (11...14, _): unit = studioText("дней", "days")
    case (_, 1): unit = studioText("день", magnitude == 1 ? "day" : "days")
    case (_, 2...4): unit = studioText("дня", "days")
    default: unit = studioText("дней", "days")
    }
    let name =
      title.isEmpty
      ? (days < 0
        ? studioText("После события", "Since Event") : studioText("До события", "Countdown"))
      : title
    return VStack(spacing: side * 0.021) {
      label(name, side * 0.144).frame(height: side * 0.205)
      label(
        days == 0 ? studioText("Сегодня", "Today") : String(magnitude),
        days == 0 ? side * 0.282 : side * 0.432, accent
      )
      .monospacedDigit().frame(height: side * 0.488)
      if days != 0 {
        label(days < 0 ? studioText("\(unit) назад", "\(unit) ago") : unit, side * 0.144)
          .opacity(0.76).frame(height: side * 0.18)
      }
    }
  }

  private func checklist(_ size: CGSize, _ side: CGFloat) -> some View {
    let lines = layer.text.split(whereSeparator: { $0.isNewline }).compactMap {
      row -> (done: Bool, text: String)? in
      var text = row.trimmingCharacters(in: .whitespaces)
      if text.hasPrefix("- ") { text.removeFirst(2) }
      let marker = text.prefix(3).lowercased()
      if marker == "[x]" || marker == "[ ]" {
        text = text.dropFirst(3).trimmingCharacters(in: .whitespaces)
      }
      return text.isEmpty ? nil : (marker == "[x]", text)
    }
    let limit = min(24, max(1, Int(size.height / max(1, side * 0.195))))
    let count = lines.count > limit && limit > 1 ? limit - 1 : min(limit, lines.count)
    let height = min(side * 0.248, size.height / CGFloat(min(limit, max(1, lines.count))))
    return VStack(alignment: .leading, spacing: 0) {
      if lines.isEmpty {
        label(studioText("Нет задач", "No tasks"), side * 0.13).opacity(0.62)
      }
      ForEach(0..<count, id: \.self) { index in
        let task = lines[index]
        HStack(spacing: side * 0.064) {
          Image(systemName: task.done ? "checkmark.circle.fill" : "circle")
            .font(.system(size: max(1, side * 0.146), weight: .medium))
            .foregroundStyle(task.done ? accent : ink.opacity(0.45))
            .accessibilityLabel(
              task.done
                ? studioText("Выполнено", "Completed") : studioText("Запланировано", "Scheduled"))
          layer.styledText(task.text, size: scaled(side * 0.131))
            .foregroundStyle(ink.opacity(task.done ? 0.54 : 1))
            .strikethrough(task.done).lineLimit(1).minimumScaleFactor(0.78)
        }.frame(height: height)
      }
      if lines.count > count && limit > 1 {
        label(
          studioText("Ещё \(lines.count - count)", "\(lines.count - count) more"), side * 0.111,
          accent
        )
        .frame(height: height)
      }
    }.frame(width: size.width, height: size.height, alignment: .topLeading)
  }

  private func world(_ size: CGSize, _ side: CGFloat) -> some View {
    let zone = calendar.timeZone
    let fallback =
      layer.zone.isEmpty
      ? studioText("Местное время", "Local Time")
      : String(zone.identifier.split(separator: "/").last ?? "").replacingOccurrences(
        of: "_", with: " ")
    let offset = zone.secondsFromGMT(for: date) / 60
    let minutes = abs(offset) % 60
    let suffix = minutes == 0 ? "" : String(format: ":%02d", minutes)
    let sign = offset < 0 ? "−" : "+"
    let difference = offset == 0 ? "UTC" : "UTC\(sign)\(abs(offset) / 60)\(suffix)"
    return VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: side * 0.08) {
        label(title.isEmpty ? fallback : title, side * 0.257, accent)
        Spacer(minLength: 0)
        label(difference, side * 0.209).opacity(0.66)
      }.frame(height: side * 0.338)
      label(clockText, side * 0.58).monospacedDigit()
        .frame(height: side * 0.662)
    }.frame(width: size.width, alignment: .leading)
  }

  private func timer(_ side: CGFloat) -> some View {
    VStack(spacing: 0) {
      label(title.isEmpty ? studioText("Таймер", "Timer") : title, side * 0.243, accent)
        .frame(height: side * 0.334)
      Group {
        if layer.target > date {
          Text(timerInterval: date...layer.target, countsDown: true, showsHours: true)
        } else {
          Text(verbatim: "0:00")
        }
      }
      .font(layer.numberFont(size: scaled(side * 0.56))).monospacedDigit().foregroundStyle(ink)
      .lineLimit(1).minimumScaleFactor(0.35)
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
      .frame(height: side * 0.666)
    }
  }
}
