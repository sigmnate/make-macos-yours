import SwiftUI
import WidgetKit

struct ProjectEntry: TimelineEntry {
  let date: Date
  let board: Board
  let size: CardSize
  let power: [PowerItem]
  let weather: Forecast?
}

struct ProjectProvider: TimelineProvider {
  let slot: Slot
  func read(_ size: CardSize) -> Board {
    do {
      let file = try slot.load()
      if slot == .timer && file.savedBoard(slot, size) == nil {
        var board = Board.template(.timer, size)
        var prompt = Piece.make(.text)
        prompt.fontSize = 16
        prompt.text = studioText(
          "Задайте таймер в Make macOS Yours", "Set a timer in Make macOS Yours")
        prompt.y = 63
        prompt.h = 43
        board.layers[1] = prompt
        return board
      }
      return file.board(slot, size)
    } catch {
      NSLog("Studio: cannot read %@ (%@)", slot.rawValue, error.localizedDescription)
      return Board.template(slot, size)
    }
  }
  func placeholder(in context: Context) -> ProjectEntry {
    let size = CardSize.forFamily(context.family)
    return ProjectEntry(
      date: Date(), board: Board.template(slot, size), size: size, power: PowerItem.sample,
      weather: nil)
  }
  func getSnapshot(in context: Context, completion: @escaping (ProjectEntry) -> Void) {
    let size = CardSize.forFamily(context.family)
    let board = read(size)
    completion(
      ProjectEntry(
        date: Date(), board: board, size: size,
        power: board.visible.contains(where: { $0.kind == .battery }) ? PowerItem.current() : [],
        weather: nil))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<ProjectEntry>) -> Void) {
    let size = CardSize.forFamily(context.family)
    let board = read(size)
    Task {
      var forecast: Forecast?
      if let city = board.place { forecast = await Forecast.load(city) }
      let now = Date()
      let power = board.visible.contains(where: { $0.kind == .battery }) ? PowerItem.current() : []
      let clock = board.visible.contains { $0.kind.temporal }
      let start = Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
      let minutes = clock ? (board.visible.contains { $0.image != nil } ? 20 : 60) : 1
      let entries = (0..<minutes).map { minute in
        ProjectEntry(
          date: start.addingTimeInterval(Double(minute) * 60), board: board, size: size,
          power: power, weather: forecast)
      }
      let next =
        board.visible.compactMap { piece -> Date? in
          var calendar = Calendar.current
          calendar.timeZone = TimeZone(identifier: piece.zone) ?? .current
          return calendar.dateInterval(of: .day, for: now)?.end
        }.min() ?? now.addingTimeInterval(3600)
      let fresh = board.visible.contains {
        [PieceKind.battery, .memory, .disk, .agenda, .reminders, .weather].contains($0.kind)
      }
      let refresh = min(clock ? Double(minutes - 6) * 60 : 3600, fresh ? 900 : 3600)
      completion(
        Timeline(entries: entries, policy: .after(min(next, now.addingTimeInterval(refresh)))))
    }
  }
}

protocol CardIdentifier { static var key: Slot { get } }
private enum Custom1ID: CardIdentifier { static let key = Slot.custom1 }
private enum Custom2ID: CardIdentifier { static let key = Slot.custom2 }
private enum Custom3ID: CardIdentifier { static let key = Slot.custom3 }
private enum Custom4ID: CardIdentifier { static let key = Slot.custom4 }
private enum CalendarID: CardIdentifier { static let key = Slot.calendar }
private enum DialID: CardIdentifier { static let key = Slot.dial }
private enum DigitalID: CardIdentifier { static let key = Slot.digital }
private enum WorldID: CardIdentifier { static let key = Slot.world }
private enum WeatherID: CardIdentifier { static let key = Slot.weather }
private enum PhotoID: CardIdentifier { static let key = Slot.photo }
private enum NotesID: CardIdentifier { static let key = Slot.notes }
private enum TasksID: CardIdentifier { static let key = Slot.tasks }
private enum AgendaID: CardIdentifier { static let key = Slot.agenda }
private enum RemindersID: CardIdentifier { static let key = Slot.reminders }
private enum TodayID: CardIdentifier { static let key = Slot.today }
private enum SystemID: CardIdentifier { static let key = Slot.system }
private enum CountdownID: CardIdentifier { static let key = Slot.countdown }
private enum YearID: CardIdentifier { static let key = Slot.year }
private enum TimerID: CardIdentifier { static let key = Slot.timer }
private enum ShortcutID: CardIdentifier { static let key = Slot.shortcut }
struct ProjectWidget<Key: CardIdentifier>: Widget {
  var slot: Slot { Key.key }
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: slot.kind, provider: ProjectProvider(slot: slot)) { entry in
      let url = URL(string: "ubcharge://edit/\(slot.rawValue)/\(entry.size.rawValue)")
      let small = entry.size == .small
      let link = small ? entry.board.visible.first(where: { $0.kind == .link })?.url : nil
      BoardFace(
        board: entry.board,
        data: CardContent(
          date: entry.date, power: entry.power, weather: entry.weather, interactive: !small)
      )
      .containerBackground(for: .widget) { BoardBackground(board: entry.board, widget: true) }
      .widgetURL(link ?? url)
    }
    .configurationDisplayName(Text(verbatim: slot.name))
    .description(
      Text(
        verbatim: studioText(
          "Настройте виджет в Make macOS Yours.", "Set up this widget in Make macOS Yours."))
    )
    .supportedFamilies(ChargeWidget().families)
    .contentMarginsDisabled()
    .containerBackgroundRemovable(false)
  }
}

@main
struct StudioWidgets: WidgetBundle {
  init() { StudioFonts.registerFonts() }
  var body: some Widget {
    ChargeWidget()
    ProjectWidget<Custom1ID>()
    ProjectWidget<Custom2ID>()
    ProjectWidget<Custom3ID>()
    ProjectWidget<Custom4ID>()
    ProjectWidget<CalendarID>()
    ProjectWidget<DialID>()
    ProjectWidget<DigitalID>()
    ProjectWidget<WorldID>()
    ProjectWidget<WeatherID>()
    ProjectWidget<PhotoID>()
    ProjectWidget<NotesID>()
    ProjectWidget<TasksID>()
    ProjectWidget<AgendaID>()
    ProjectWidget<RemindersID>()
    ProjectWidget<TodayID>()
    ProjectWidget<SystemID>()
    ProjectWidget<CountdownID>()
    ProjectWidget<YearID>()
    ProjectWidget<TimerID>()
    ProjectWidget<ShortcutID>()
  }
}
