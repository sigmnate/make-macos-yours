import EventKit
import SwiftUI
import WidgetKit

extension ScheduleCache {
  func write(_ value: ScheduleSnapshot, for kind: PieceKind) throws {
    let manager = FileManager.default
    try manager.createDirectory(
      at: directory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let info = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    guard info.isDirectory == true, info.isSymbolicLink == false else {
      throw CocoaError(.fileWriteNoPermission)
    }
    try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    var folder = directory
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try folder.setResourceValues(values)
    let url = file(kind)
    try JSONEncoder().encode(value).write(to: url, options: .atomic)
    try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }

  func erase(_ kind: PieceKind) throws -> Bool {
    let url = file(kind)
    guard FileManager.default.fileExists(atPath: url.path) else { return false }
    let info = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    guard info.isDirectory == true, info.isSymbolicLink == false,
      try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
    else {
      throw CocoaError(.fileWriteNoPermission)
    }
    try FileManager.default.removeItem(at: url)
    return true
  }
}

private enum LocalScheduleReader {
  static func granted(_ kind: PieceKind) -> Bool {
    EKEventStore.authorizationStatus(for: kind == .agenda ? .event : .reminder) == .fullAccess
  }

  static func request(_ kind: PieceKind) async throws -> Bool {
    if granted(kind) { return true }
    let store = EKEventStore()
    if kind == .agenda { return try await store.requestFullAccessToEvents() }
    return try await store.requestFullAccessToReminders()
  }

  static func read(_ kind: PieceKind) async -> [ScheduleRow]? {
    guard !Task.isCancelled, granted(kind) else { return nil }
    let store = EKEventStore()
    if kind == .agenda {
      let now = Date()
      let end =
        Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now.addingTimeInterval(604800)
      let query = store.predicateForEvents(withStart: now, end: end, calendars: nil)
      return store.events(matching: query)
        .filter { $0.status != .canceled && $0.endDate > now }
        .sorted { $0.startDate < $1.startDate }
        .prefix(ScheduleSnapshot.limit)
        .map {
          ScheduleRow(title: $0.title, date: $0.startDate, end: $0.endDate, allDay: $0.isAllDay)
        }
    }
    let predicate = store.predicateForIncompleteReminders(
      withDueDateStarting: nil, ending: nil, calendars: nil)
    defer { withExtendedLifetime(store) {} }
    return await withCheckedContinuation { continuation in
      store.fetchReminders(matching: predicate) { reminders in
        let rows = reminders?.map { reminder in
          let due = reminder.dueDateComponents
          let date = due.flatMap { ($0.calendar ?? Calendar.current).date(from: $0) }
          return ScheduleRow(title: reminder.title, date: date, allDay: due?.hour == nil)
        }.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        continuation.resume(returning: rows.map { Array($0.prefix(ScheduleSnapshot.limit)) })
      }
    }
  }
}

@MainActor
final class ScheduleSync: ObservableObject {
  static let shared = ScheduleSync()
  private let cache = ScheduleCache()
  @Published private(set) var busy = Set<PieceKind>()
  @Published private(set) var issues = [PieceKind: String]()
  private var jobs = [PieceKind: Task<Void, Never>]()
  private var generations = [PieceKind: UUID]()

  private func key(_ kind: PieceKind) -> String { "ScheduleEnabled." + kind.rawValue }

  func enabled(_ kind: PieceKind) -> Bool {
    UserDefaults.standard.bool(forKey: key(kind))
  }

  private func changed() {
    NotificationCenter.default.post(name: Notification.Name("ScheduleUpdated"), object: nil)
    WidgetCenter.shared.reloadAllTimelines()
  }

  func disconnect(_ kind: PieceKind) {
    guard kind.privateSource else { return }
    generations[kind] = nil
    jobs.removeValue(forKey: kind)?.cancel()
    UserDefaults.standard.removeObject(forKey: key(kind))
    busy.remove(kind)
    issues[kind] = nil
    do {
      if try cache.erase(kind) { changed() }
    } catch {
      issues[kind] =
        studioText(
          "Не удалось удалить локальную копию. Проверьте права доступа к папке Make macOS Yours.",
          "Could not remove the local copy. Check access to the Make macOS Yours folder.")
    }
  }

  static func refresh() {
    for kind in [PieceKind.agenda, .reminders] {
      guard shared.enabled(kind) else {
        if FileManager.default.fileExists(atPath: shared.cache.file(kind).path) {
          shared.disconnect(kind)
        }
        continue
      }
      if LocalScheduleReader.granted(kind) {
        shared.update(kind)
      } else {
        shared.disconnect(kind)
      }
    }
  }

  // The inspector button is the only caller that may request access.
  func connect(_ kind: PieceKind) {
    guard kind.privateSource, !busy.contains(kind) else { return }
    issues[kind] = nil
    busy.insert(kind)
    jobs[kind] = Task {
      do {
        let allowed = try await LocalScheduleReader.request(kind)
        guard !Task.isCancelled else { return }
        busy.remove(kind)
        guard allowed, LocalScheduleReader.granted(kind) else {
          disconnect(kind)
          issues[kind] =
            studioText(
              "Разрешите доступ в разделе «Конфиденциальность и безопасность» системных настроек.",
              "Allow access in System Settings under Privacy & Security.")
          return
        }
        UserDefaults.standard.set(true, forKey: key(kind))
        update(kind)
      } catch {
        guard !Task.isCancelled else { return }
        disconnect(kind)
        issues[kind] = studioText(
          "Не удалось получить доступ. Проверьте разрешения macOS.",
          "Access unavailable. Check macOS permissions.")
      }
    }
  }

  private func update(_ kind: PieceKind) {
    guard !busy.contains(kind), enabled(kind) else { return }
    let generation = UUID()
    generations[kind] = generation
    busy.insert(kind)
    jobs[kind] = Task {
      let result = await LocalScheduleReader.read(kind)
      // An older request must never repopulate the cache after disconnection.
      guard !Task.isCancelled, generations[kind] == generation, enabled(kind) else { return }
      defer {
        busy.remove(kind)
        jobs[kind] = nil
      }
      guard LocalScheduleReader.granted(kind) else {
        disconnect(kind)
        return
      }
      do {
        let previous: ScheduleSnapshot?
        do {
          previous = try cache.read(kind)
        } catch {
          if try cache.erase(kind) { changed() }
          previous = nil
        }
        guard let rows = result else {
          if previous?.visible(at: Date()) == nil, try cache.erase(kind) { changed() }
          issues[kind] = studioText(
            "Данные временно недоступны. Повторим через минуту.",
            "Data temporarily unavailable. Retrying in one minute.")
          return
        }
        issues[kind] = nil
        if let previous, previous.rows == rows, abs(previous.updated.timeIntervalSinceNow) < 1800 {
          return
        }
        try cache.write(ScheduleSnapshot(updated: Date(), rows: rows), for: kind)
        changed()
      } catch {
        issues[kind] =
          studioText(
            "Не удалось обновить локальную копию. Проверьте права доступа к папке Make macOS Yours.",
            "Could not update the local copy. Check access to the Make macOS Yours folder.")
      }
    }
  }
}

struct ScheduleSetup: View {
  let kind: PieceKind
  @ObservedObject private var sync = ScheduleSync.shared

  var body: some View {
    let events = kind == .agenda
    let active = sync.enabled(kind)
    let busy = sync.busy.contains(kind)
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label(
          events ? studioText("Календарь", "Calendar") : studioText("Напоминания", "Reminders"),
          systemImage: kind.icon
        ).font(.headline)
        Spacer()
        if busy { ProgressView().controlSize(.small) }
      }
      Text(
        events
          ? studioText(
            "События на ближайшие 7 дней из всех календарей.",
            "Events from all calendars for the next 7 days.")
          : studioText(
            "Незавершённые задачи из всех списков, сначала ближайшие по сроку.",
            "Open tasks from all lists, sorted by due date."))
      if active {
        Text(
          studioText(
            "Данные обновляются раз в минуту, пока работает Make macOS Yours. Отключение удалит локальную копию для всех виджетов.",
            "Data refreshes every minute while Make macOS Yours is running. Turning this off removes the local copy for all widgets."
          )
        )
      } else {
        Text(
          studioText(
            "macOS запросит полный доступ. Make macOS Yours только читает данные. Названия и время сохраняются на Mac и видны в виджетах до 24 часов после обновления.",
            "macOS will request full access. Make macOS Yours only reads data. Titles and times are stored on your Mac and appear in widgets for up to 24 hours after each update."
          )
        )
      }
      if let issue = sync.issues[kind] { Text(issue).foregroundStyle(.primary) }
      if active {
        Button(
          studioText("Отключить для всех виджетов", "Disable for All Widgets"), role: .destructive
        ) {
          sync.disconnect(kind)
        }
      } else {
        Button(
          events
            ? studioText("Подключить Календарь", "Connect Calendar")
            : studioText("Подключить Напоминания", "Connect Reminders")
        ) {
          sync.connect(kind)
        }.buttonStyle(.borderedProminent).disabled(busy)
      }
    }
    .foregroundStyle(.secondary).font(.callout)
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
