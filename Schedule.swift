import SwiftUI

// Only these display values cross the host/extension boundary. Calendar identifiers,
// locations, participants, links and source notes never enter the widget cache.
struct ScheduleRow: Codable, Equatable, Sendable {
  let title: String
  let date: Date?
  let end: Date?
  let allDay: Bool

  init(title: String?, date: Date?, end: Date? = nil, allDay: Bool = false) {
    let label = (title ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    self.title = label.isEmpty ? studioText("Без названия", "Untitled") : String(label.prefix(96))
    self.date = date
    self.end = end
    self.allDay = allDay
  }

  func time(at now: Date) -> String {
    guard let date else { return studioText("Без срока", "No Due Date") }
    if let end, date <= now, end > now {
      return allDay ? studioText("Весь день", "All Day") : studioText("Сейчас", "Now")
    }
    let today = Calendar.current.isDate(now, inSameDayAs: date)
    if allDay && today { return studioText("Сегодня", "Today") }
    return StudioDate.string(date, format: today ? "HH:mm" : (allDay ? "d MMM" : "d MMM, HH:mm"))
  }
}

struct ScheduleSnapshot: Codable, Sendable {
  static let limit = 8
  let updated: Date
  let rows: [ScheduleRow]

  func visible(at date: Date) -> [ScheduleRow]? {
    let age = date.timeIntervalSince(updated)
    guard age >= -300, age < 86400 else { return nil }
    return rows.filter { ($0.end ?? .distantFuture) > date }
  }
}

struct ScheduleCache: Sendable {
  let directory: URL

  init(
    directory: URL = Settings.url.deletingLastPathComponent().appendingPathComponent(
      "schedule", isDirectory: true)
  ) {
    self.directory = directory
  }

  func file(_ kind: PieceKind) -> URL {
    precondition(kind.privateSource)
    return directory.appendingPathComponent(kind.rawValue + ".json")
  }

  func read(_ kind: PieceKind) throws -> ScheduleSnapshot? {
    let url = file(kind)
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let info = try url.resourceValues(forKeys: [
      .fileSizeKey, .isSymbolicLinkKey, .isRegularFileKey,
    ])
    guard info.isRegularFile == true, info.isSymbolicLink == false,
      let bytes = info.fileSize, bytes <= 65_536
    else { throw CocoaError(.fileReadCorruptFile) }
    let snapshot = try JSONDecoder().decode(ScheduleSnapshot.self, from: Data(contentsOf: url))
    guard snapshot.rows.count <= ScheduleSnapshot.limit,
      snapshot.rows.allSatisfy({ $0.title.count <= 96 })
    else { throw CocoaError(.fileReadCorruptFile) }
    return snapshot
  }
}

struct ScheduleFace: View {
  let layer: Piece
  let date: Date
  private let snapshot: ScheduleSnapshot?
  private let failed: Bool

  init(layer: Piece, date: Date = Date(), cache: ScheduleCache = ScheduleCache()) {
    self.layer = layer
    self.date = date
    do {
      snapshot = try cache.read(layer.kind)
      failed = false
    } catch {
      snapshot = nil
      failed = true
    }
  }

  private var events: Bool { layer.kind == .agenda }
  private var accent: Color { Color(hex: layer.accent) }
  private var ink: Color { Color(hex: layer.color) }

  private func text(_ value: String, _ size: CGFloat) -> Text {
    layer.styledText(value, size: max(1, size * min(1.8, max(0.6, layer.fontSize / 24))))
  }

  private var hint: String {
    if failed {
      return studioText(
        "Откройте Make macOS Yours для обновления", "Open Make macOS Yours to refresh")
    }
    if snapshot == nil {
      return events
        ? studioText("Включите Календарь в Make macOS Yours", "Enable Calendar in Make macOS Yours")
        : studioText(
          "Включите Напоминания в Make macOS Yours", "Enable Reminders in Make macOS Yours")
    }
    if snapshot?.visible(at: date) == nil {
      return studioText(
        "Откройте Make macOS Yours для обновления", "Open Make macOS Yours to refresh")
    }
    return events
      ? studioText("На ближайшую неделю событий нет", "No events in the next week")
      : studioText("Все задачи выполнены", "All tasks completed")
  }

  var body: some View {
    GeometryReader { geo in
      let size = geo.size
      let unit = max(1, min(160, size.width * 0.78, size.height))
      let values = snapshot?.visible(at: date) ?? []
      if values.isEmpty {
        VStack(alignment: .leading, spacing: unit * 0.09) {
          Image(systemName: layer.kind.icon)
            .font(.system(size: unit * 0.225, weight: .medium)).foregroundStyle(accent)
          text(hint, unit * 0.134)
            .lineLimit(3).minimumScaleFactor(0.5).foregroundStyle(ink.opacity(0.84))
        }
        .frame(width: size.width, height: size.height, alignment: .leading)
      } else {
        let capacity = max(1, Int(size.height / (unit * 0.321)))
        let rowHeight = min(unit * 0.405, size.height / CGFloat(min(capacity, values.count)))
        VStack(alignment: .leading, spacing: 0) {
          ForEach(0..<min(values.count, capacity), id: \.self) { i in
            let item = values[i]
            HStack(spacing: unit * 0.064) {
              if events {
                Capsule().fill(accent).frame(width: unit * 0.032, height: rowHeight * 0.73)
              } else {
                Image(systemName: "circle").font(.system(size: unit * 0.127))
                  .foregroundStyle(accent)
              }
              VStack(alignment: .leading, spacing: 0) {
                text(item.title, unit * 0.132)
                  .foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.81)
                text(item.time(at: date), unit * 0.107)
                  .monospacedDigit().foregroundStyle(ink.opacity(0.7)).lineLimit(1)
                  .minimumScaleFactor(0.6)
              }
            }.frame(height: rowHeight)
          }
        }.frame(width: size.width, height: size.height, alignment: .topLeading)
          .clipped()
      }
    }.privacySensitive()
  }
}
