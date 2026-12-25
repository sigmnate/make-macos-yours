import Foundation

enum GalleryCategory: String, CaseIterable {
  case all = "Все"
  case mine = "Мои"
  case time = "Дата и время"
  case plans = "Планы"
  case devices = "Устройства"
}

struct WidgetSearch {
  let words: [String]
  init(_ input: String) {
    words = Self.normalized(input).split(whereSeparator: \.isWhitespace).map(String.init)
  }
  var isEmpty: Bool { words.isEmpty }
  private static func normalized(_ string: String) -> String {
    string.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
      locale: Locale(identifier: studioText("ru_RU", "en_US")))
  }
  func matches(_ fields: [String]) -> Bool {
    if isEmpty { return true }
    let text = Self.normalized(fields.joined(separator: " "))
    return words.allSatisfy { text.contains($0) }
  }
  func matches(_ kind: PieceKind) -> Bool {
    matches([kind.label, kind.rawValue, kind.synonyms])
  }
}

extension PieceKind {
  var synonyms: String {
    switch self {
    case .memory: "ОЗУ RAM оперативная память memory"
    case .disk: "SSD место накопитель хранилище ГБ space storage disk GB"
    case .battery: "батарея батареи аккумулятор питание проценты battery batteries power percentage"
    case .time: "часы цифровые электронные clock digital time"
    case .dial: "часы стрелки аналоговые clock analog hands"
    case .date: "число день месяц год day month year date"
    case .world: "мировые часы город время world clock city time"
    case .calendar: "дата месяц date month"
    case .countdown: "отсчёт осталось countdown remaining"
    case .timer: "отсчёт минуты countdown minutes"
    case .year: "прогресс год progress year"
    case .weather: "город температура прогноз градусы city temperature forecast degrees"
    case .checklist: "задачи чеклист дела tasks checklist to-do"
    case .agenda: "календарь встречи расписание calendar events schedule"
    case .reminders: "задачи дела tasks to-do"
    case .photo: "картинка изображение фон обои picture image background wallpaper"
    case .shape: "круг квадрат прямоугольник линия circle square rectangle line"
    case .text: "подпись надпись заметка caption label note"
    case .symbol: "иконка значок SF Symbols icon symbol"
    case .link: "кнопка сайт URL button website"
    case .progress: "полоса шкала процент bar scale percent"
    }
  }
  var suggestedName: String {
    switch self {
    case .memory: studioText("ОЗУ", "RAM")
    case .text: studioText("Заметка", "Note")
    case .time: studioText("Часы", "Clock")
    default: label
    }
  }
}

extension Piece {
  var numbersOnly: Bool {
    kind == .dial || (kind == .time && option == 0)
      || (kind == .date && [2, 5, 8].contains(option))
  }
  var showsNumberFont: Bool { kind != .date || ![1, 7].contains(option) }
}

struct DraftIssue: Equatable {
  let size: CardSize
  let layer: UUID?
  let message: String
  enum Action: Equatable { case show, select, link, add }
  var action: Action = .select
}

extension DesignFile {
  var kinds: Set<PieceKind> {
    Set(activeBoards.flatMap { $0.layers.map(\.kind) })
  }
}

extension Composer {
  private static let builtIns: [Slot: Set<PieceKind>] = Dictionary(
    uniqueKeysWithValues: Slot.allCases.filter { !$0.custom }.map { slot in
      (slot, Set(Board.template(slot, .small).layers.map(\.kind)))
    })
  func displaySize(_ slot: Slot?) -> CardSize {
    if let item = placements.first(where: { $0.slot == slot }) { return item.size }
    if let slot { return catalog[slot]?.preferredSize ?? .small }
    return .small
  }
  func galleryCards(in category: GalleryCategory, search: WidgetSearch) -> [Slot] {
    let list = projects + Slot.allCases.filter { !$0.custom }
    if category == .all && search.isEmpty { return list }
    return list.filter { slot in
      let document = catalog[slot]
      if category == .mine && !slot.custom { return false }
      var kinds = document?.kinds ?? []
      if !slot.custom && document?.shared == nil
        && (document?.sizes.count ?? 0) < CardSize.allCases.count
      {
        kinds.formUnion(Self.builtIns[slot] ?? [])
      }
      return matchesGallery(
        category, search: search, slot: slot, name: document?.name ?? "", kinds: kinds)
    }
  }
  func galleryCopies(in category: GalleryCategory, search: WidgetSearch) -> [UUID] {
    savedTemplates.compactMap { id, file in
      matchesGallery(category, search: search, slot: nil, name: file.name, kinds: file.kinds)
        ? id : nil
    }.sorted {
      (savedTemplates[$0]?.name ?? "").localizedStandardCompare(savedTemplates[$1]?.name ?? "")
        == .orderedAscending
    }
  }
  private func matchesGallery(
    _ category: GalleryCategory, search: WidgetSearch, slot: Slot?, name: String,
    kinds: Set<PieceKind>
  ) -> Bool {
    switch category {
    case .time:
      guard
        !kinds.isDisjoint(with: [
          .dial, .time, .date, .calendar, .world, .timer, .year, .countdown,
        ])
      else { return false }
    case .plans:
      guard
        (slot.map { [.notes, .tasks, .agenda, .reminders, .shortcut].contains($0) } ?? false)
          || !kinds.isDisjoint(with: [.agenda, .reminders, .checklist, .link])
      else { return false }
    case .devices:
      guard !kinds.isDisjoint(with: [.memory, .disk, .battery]) else { return false }
    case .all, .mine: break
    }
    if search.isEmpty { return true }
    return search.matches(
      [slot?.name ?? "", name]
        + kinds.map {
          [$0.label, $0.rawValue, $0.synonyms].joined(separator: " ")
        })
  }
  func galleryBattery(in category: GalleryCategory, search: WidgetSearch) -> Bool {
    (category == .all || category == .devices)
      && search.matches([
        "Батареи Make macOS Yours устройства MacBook AirPods Bluetooth Batteries devices",
        PieceKind.battery.synonyms, "заряд battery charge",
      ])
  }

  var draftIssue: DraftIssue? {
    func inspect(_ board: Board, _ family: CardSize, optional: Bool) -> DraftIssue? {
      if board.visible.isEmpty {
        if optional && board.layers.isEmpty { return nil }
        if let layer = board.layers.last(where: { $0.kind != .link }) {
          return DraftIssue(
            size: family, layer: layer.id,
            message: studioText(
              "Все слои скрыты. Покажите хотя бы один.", "All layers are hidden. Show at least one."
            ),
            action: .show)
        }
        if let link = board.layers.last {
          return DraftIssue(
            size: family, layer: link.id,
            message: studioText(
              "Проверьте ссылку и включите слой значком глаза.",
              "Check the link and use the eye icon to show the layer."), action: .link)
        }
        return DraftIssue(
          size: family, layer: nil,
          message: studioText(
            "Добавьте слой, чтобы сохранить виджет.", "Add a layer to save your widget."),
          action: .add)
      }
      if let link = board.layers.first(where: { $0.kind == .link && $0.url == nil }) {
        return DraftIssue(
          size: family, layer: link.id,
          message: studioText(
            "Укажите полный адрес ссылки с https://", "Enter a full URL starting with https://"),
          action: .link)
      }
      if board.layers.reduce(0, { $0 + ($1.image?.count ?? 0) }) >= 3_500_000 {
        return DraftIssue(
          size: family, layer: board.layers.last(where: { $0.kind == .photo })?.id,
          message: studioText(
            "На один размер доступно до 3,5 МБ фотографий. Замените или уберите одно фото.",
            "Each size supports up to 3.5 MB of photos. Replace or remove a photo."))
      }
      return nil
    }
    if let shared = doc.shared, let issue = inspect(shared, size, optional: false) { return issue }
    let any = doc.activeBoards.contains { !$0.visible.isEmpty }
    if !any && doc.shared == nil && doc.sizes.isEmpty {
      return inspect(board, size, optional: false)
    }
    for family in [size] + CardSize.allCases.filter({ $0 != size }) {
      guard let current = doc.sizes[family.rawValue] else { continue }
      let previous = saved.sizes[family.rawValue] ?? saved.shared
      let optional = any && previous?.visible.isEmpty != false && !originalsHaveContent(family)
      if let issue = inspect(current, family, optional: optional) { return issue }
    }
    return nil
  }
  func reveal(_ issue: DraftIssue) {
    if issue.size != size { switchSize(issue.size) }
    previewOnly = false
    selected = issue.layer
    if issue.action == .add { panelVisible = true }
    if issue.action == .link, let id = issue.layer {
      DispatchQueue.main.async {
        NotificationCenter.default.post(name: .editLayerAddress, object: id)
      }
    }
  }
  func fix(_ issue: DraftIssue) {
    guard issue == draftIssue else { return }
    let same = issue.size == size
    reveal(issue)
    guard same && issue.action == .show, let id = issue.layer else { return }
    update(id) { layer in
      layer.hidden = false
      if layer.opacity == 0 { layer.opacity = 1 }
    }
  }
}

extension Notification.Name {
  static let editLayerAddress = Notification.Name("Studio.EditLayerAddress")
}

extension GalleryCategory {
  var localizedLabel: String {
    switch self {
    case .all: studioText(rawValue, "All")
    case .mine: studioText(rawValue, "Mine")
    case .time: studioText(rawValue, "Date & Time")
    case .plans: studioText(rawValue, "Agenda")
    case .devices: studioText(rawValue, "Devices")
    }
  }
}
