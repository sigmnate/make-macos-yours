import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

typealias EditorState<Value> = SwiftUI.State<Value>

enum WorkspacePage { case library, battery, creator, switcher, applications, trackpad, notch }

struct Snapshot {
  var document: DesignFile
  var selection: UUID?
  var size: CardSize
}

@MainActor final class Composer: ObservableObject {
  @Published var page = WorkspacePage.library
  var galleryReturn: String?
  @Published var galleryQuery = ""
  @Published var galleryCategory = GalleryCategory.all
  @Published var slot = Slot.custom1
  @Published var size = CardSize.small
  @Published var doc = DesignFile(name: Slot.custom1.name)
  @Published var selected: UUID?
  @Published var history = [Snapshot]()
  @Published var future = [Snapshot]()
  @Published var catalog = [Slot: DesignFile]()
  @Published var toast = ""
  @Published var grid = true
  @Published var previewOnly = false
  @Published var zoom = 1.0
  @Published var now = Date()
  @Published var saved = DesignFile(name: Slot.custom1.name)
  @Published var savedTemplates = [UUID: DesignFile]()
  @Published var showHelp = false
  @Published var showDesktopManager = false
  @Published var placements = [Placement]()
  @Published var removedCopy: RemovedCopy?
  struct RemovedCopy {
    let token = UUID()
    let value: Placement
    let index: Int
  }

  func rememberRemoval(_ placement: Placement, at index: Int) {
    let removed = RemovedCopy(value: placement, index: index)
    removedCopy = removed
    toast = ""
    battery.note = ""
    DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak self] in
      if self?.removedCopy?.token == removed.token { self?.removedCopy = nil }
    }
  }
  lazy var desktop = DesktopManager(self)
  @Published var panelVisible = false
  let battery: Studio
  private var lastKey = ""
  private var lastTime = Date.distantPast
  private var notice = 0
  private var originals = [CardSize: Board]()
  private var library: URL {
    Settings.url.deletingLastPathComponent().appendingPathComponent("designs")
  }
  init(battery: Studio) {
    self.battery = battery
    let found: [Slot]
    do { found = try Slot.documents() } catch {
      found = Slot.allCases.filter { FileManager.default.fileExists(atPath: $0.file.path) }
      toast = studioText("Не удалось прочесть папку проектов", "Could not read the projects folder")
    }
    for item in found {
      do { catalog[item] = try item.load() } catch {
        NSLog("Studio: %@, %@", item.rawValue, error.localizedDescription)
      }
    }
    if FileManager.default.fileExists(atPath: library.path) {
      do {
        for f in try FileManager.default.contentsOfDirectory(
          at: library, includingPropertiesForKeys: nil) where f.pathExtension == "json"
        {
          guard let id = UUID(uuidString: f.deletingPathExtension().lastPathComponent) else {
            continue
          }
          do { savedTemplates[id] = try DesignFile.read(f) } catch {
            NSLog("Studio: %@", error.localizedDescription)
          }
        }
      } catch { NSLog("Studio: %@", error.localizedDescription) }
    }
  }
  var board: Board {
    doc.sizes[size.rawValue] ?? doc.savedBoard(slot, size) ?? originals[size] ?? Board()
  }
  func originalsHaveContent(_ size: CardSize) -> Bool {
    originals[size]?.visible.isEmpty == false
  }
  var layer: Piece? { board.layers.first { $0.id == selected } }
  var dirty: Bool { doc != saved }
  var snapshot: Snapshot { Snapshot(document: doc, selection: selected, size: size) }
  var hasAll: Bool { doc.sizes.isEmpty && (doc.shared != nil || slot.custom) }
  var projects: [Slot] {
    catalog.keys.filter(\.custom).sorted { a, b in
      let left = catalog[a]?.name ?? a.name
      let right = catalog[b]?.name ?? b.name
      let order = left.localizedStandardCompare(right)
      return order == .orderedSame ? a.rawValue < b.rawValue : order == .orderedAscending
    }
  }
  func label(_ item: Slot?) -> String {
    guard let item else { return studioText("Батареи", "Batteries") }
    return catalog[item]?.name ?? item.name
  }
  func uniqueTitle(_ initial: String) -> String {
    let taken = Set(catalog.values.map { $0.name.lowercased() })
    let stem = String(initial.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
    let base = stem.isEmpty ? studioText("Мой виджет", "My Widget") : stem
    var result = base
    var suffix = 2
    while taken.contains(result.lowercased()) {
      result = base + " " + String(suffix)
      suffix += 1
    }
    return result
  }
  func notify(_ text: String) {
    if page == .battery { battery.message(text) } else { message(text) }
  }
  func count(_ slot: Slot?) -> Int { placements.filter { $0.slot == slot }.count }
  var currentSlot: Slot? { page == .battery ? nil : slot }
  var currentSize: CardSize { page == .battery ? battery.size : size }
  var currentCopies: [Placement] { placements.filter { $0.slot == currentSlot } }
  var canPlace: Bool {
    page == .battery || (page == .creator && !board.visible.isEmpty && draftIssue == nil)
  }
  private func saveForPlacement() -> Bool {
    if page == .battery {
      if battery.dirty { battery.apply() }
      return !battery.dirty
    }
    guard page == .creator else { return false }
    if let issue = draftIssue {
      reveal(issue)
      return false
    }
    guard !board.visible.isEmpty else {
      notify(studioText("Добавьте видимый слой", "Add a visible layer"))
      return false
    }
    if dirty || catalog[slot] == nil { apply() }
    return !dirty && catalog[slot] != nil
  }
  func placeCurrent() {
    guard saveForPlacement() else { return }
    desktop.add(currentSlot, currentSize)
  }
  func resizeCurrent(_ id: UUID) {
    guard let item = desktop.record(id), item.slot == currentSlot,
      item.size != currentSize, saveForPlacement()
    else { return }
    if desktop.resize(id, currentSize) {
      notify(
        studioText("Размер на столе изменён на «", "Desktop size changed to “") + currentSize.label
          + studioText("»", "”"))
    }
  }
  func placeSaved(_ item: Slot?, size requested: CardSize? = nil) {
    let size = requested ?? displaySize(item)
    if let item, item == .timer || item == .countdown, catalog[item]?.savedBoard(item, size) == nil
    {
      var file = catalog[item] ?? DesignFile(name: item.name)
      file.sizes[size.rawValue] = file.board(item, size)
      do {
        try write(file, to: item.file)
        catalog[item] = file
        WidgetCenter.shared.reloadTimelines(ofKind: item.kind)
      } catch {
        battery.report(error)
        return
      }
    }
    desktop.add(item, size)
  }
  func duplicate(_ source: Slot) {
    var f = catalog[source] ?? DesignFile(name: source.name)
    if !source.custom && f.shared == nil {
      for family in CardSize.allCases where f.sizes[family.rawValue] == nil {
        f.sizes[family.rawValue] = Board.template(source, family)
      }
    }
    f.name = uniqueTitle(f.name + studioText(" (копия)", " (copy)"))
    create(from: f)
  }
  func removeProject(_ key: Slot) {
    guard key.custom, let file = catalog[key] else { return }
    let copies = count(key)
    let confirm = NSAlert()
    confirm.messageText =
      studioText("Переместить «", "Move “") + file.name
      + studioText("» в Корзину?", "” to the Trash?")
    confirm.informativeText =
      key.personal
      ? studioText(
        "Файл можно восстановить из Корзины.", "You can restore this file from the Trash.")
      : studioText(
        "Одноимённые карточки WidgetKit вернутся к исходному виду. Файл можно восстановить из Корзины.",
        "WidgetKit cards with the same name will return to their default appearance. You can restore this file from the Trash."
      )
    if copies > 0 {
      let warning =
        copies == 1
        ? studioText(
          "Виджет будет убран с рабочего стола. ", "The widget will leave your desktop. ")
        : studioText(
          "Все копии этого виджета будут убраны с рабочего стола (\(copies)). ",
          "All \(copies) copies of this widget will leave your desktop. ")
      confirm.informativeText = warning + confirm.informativeText
    }
    confirm.addButton(withTitle: studioText("В Корзину", "Move to Trash"))
    confirm.addButton(withTitle: studioText("Отмена", "Cancel"))
    guard confirm.runModal() == .alertFirstButtonReturn else { return }
    do {
      try desktop.detachCopies(of: key) {
        try FileManager.default.trashItem(at: key.file, resultingItemURL: nil)
      }
      catalog[key] = nil
      if removedCopy?.value.slot == key { removedCopy = nil }
      message(studioText("Макет перемещён в Корзину", "Layout moved to the Trash"))
      if !key.personal { WidgetCenter.shared.reloadTimelines(ofKind: key.kind) }
    } catch { battery.report(error) }
  }
  func message(_ value: String) {
    notice += 1
    let n = notice
    toast = value
    DispatchQueue.main.asyncAfter(deadline: .now() + 4.8) { [weak self] in
      if self?.notice == n { self?.toast = "" }
    }
  }
  // Opening the notch from a live panel must not force a widget draft to be committed.
  private var beforeNotch: WorkspacePage = .library
  func notchPage() {
    guard page != .notch else { return }
    beforeNotch = page
    page = .notch
  }
  func backFromNotch() {
    if page == .notch { page = beforeNotch }
  }
  func applicationsPage() {
    guard exit() else { return }
    page = .applications
  }
  func trackpadPage() {
    guard exit() else { return }
    page = .trackpad
  }
  func switcherPage() {
    guard exit() else { return }
    page = .switcher
  }
  func libraryPage() {
    guard exit() else { return }
    page = .library
  }
  func batteries(_ family: CardSize? = nil) {
    if page != .battery && !exit() { return }
    if let family { battery.size = family }
    page = .battery
  }
  func create(from template: DesignFile? = nil) {
    var file = template
    if let f = file { file?.name = uniqueTitle(f.name) }
    open(.project(), file?.preferredSize ?? .small, template: file)
  }
  func open(_ item: Slot, _ family: CardSize = .small, template: DesignFile? = nil) {
    if page == .creator && slot == item && template == nil {
      switchSize(family)
      return
    }
    guard exit() else { return }
    do {
      var old = try item.load()
      if item.personal && catalog[item] == nil { old.name = uniqueTitle(old.name) }
      slot = item
      originals = Dictionary(
        uniqueKeysWithValues: CardSize.allCases.map { ($0, Board.template(item, $0)) })
      saved = old
      doc = old
      size = family
      selected = nil
      history = []
      future = []
      lastKey = ""
      zoom = 1
      previewOnly = false
      toast = ""
      panelVisible = false
      page = .creator
      if let template { change(template) }
      selected = board.layers.last?.id
    } catch { battery.report(error) }
  }
  func switchSize(_ value: CardSize) {
    size = value
    zoom = 1
    if layer == nil { selected = board.layers.last?.id }
    lastKey = ""
  }
  private func snapshot(for family: CardSize) -> Snapshot {
    guard size != family else { return snapshot }
    let b = doc.sizes[family.rawValue] ?? doc.savedBoard(slot, family) ?? originals[family]
    let retained = b?.layers.first { $0.id == selected }?.id
    return Snapshot(document: doc, selection: retained ?? b?.layers.last?.id, size: family)
  }
  func restore(_ value: Snapshot) {
    if size != value.size { zoom = 1 }
    doc = value.document
    size = value.size
    selected = value.selection
    lastKey = ""
    toast = ""
  }
  func undo() {
    if page == .battery {
      battery.undo()
      return
    }
    guard page == .creator, let value = history.popLast() else { return }
    future.append(snapshot(for: value.size))
    restore(value)
  }
  func redo() {
    if page == .battery {
      battery.redo()
      return
    }
    guard page == .creator, let value = future.popLast() else { return }
    history.append(snapshot(for: value.size))
    restore(value)
  }
  func change(_ value: DesignFile, key: String = "") {
    guard doc != value else { return }
    if key.isEmpty || key != lastKey || Date().timeIntervalSince(lastTime) > 0.55 {
      history = Array((history + [snapshot]).suffix(45))
    }
    lastKey = key
    lastTime = Date()
    future = []
    doc = value
    toast = ""
  }
  func edit(_ key: String = "", suggesting title: String? = nil, _ apply: (inout Board) -> Void) {
    var b = board
    apply(&b)
    guard b != board else { return }
    var d = doc
    if let title, slot.personal, catalog[slot] == nil, doc.name == saved.name,
      doc.activeBoards.allSatisfy({ $0.layers.isEmpty })
    {
      d.name = uniqueTitle(title)
    }
    if hasAll {
      d.shared = b
    } else {
      d.sizes[size.rawValue] = b
    }
    change(d, key: key)
  }
  func linkSizes(_ enabled: Bool) {
    var d = doc
    if enabled {
      if !d.sizes.isEmpty {
        let a = NSAlert()
        a.messageText = studioText(
          "Использовать этот макет для всех размеров?", "Use this layout for every size?")
        a.informativeText =
          studioText(
            "Индивидуальные макеты других размеров будут заменены. Действие можно отменить.",
            "This replaces the layouts for other sizes. You can undo this change.")
        a.addButton(withTitle: studioText("Использовать", "Use Layout"))
        a.addButton(withTitle: studioText("Отмена", "Cancel"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
      }
      d.shared = board
      d.sizes = [:]
    } else {
      for s in CardSize.allCases {
        d.sizes[s.rawValue] = doc.sizes[s.rawValue] ?? doc.shared ?? originals[s]
      }
      d.shared = nil
    }
    change(d)
  }
  func update(_ id: UUID, key: String = "", _ set: (inout Piece) -> Void) {
    edit(key) { b in
      guard let i = b.layers.firstIndex(where: { $0.id == id }) else { return }
      set(&b.layers[i])
    }
  }
  func bind(_ p: Piece) -> Binding<Piece> {
    let family = size
    let project = slot
    return Binding(
      get: { self.board.layers.first { $0.id == p.id } ?? p },
      set: { v in
        guard self.size == family && self.slot == project && self.page == .creator else { return }
        self.update(p.id, key: "field" + p.id.uuidString) { $0 = v }
      })
  }
  func bind<T>(_ key: WritableKeyPath<Board, T>) -> Binding<T> {
    let family = size
    let project = slot
    return Binding(
      get: { self.board[keyPath: key] },
      set: { v in
        guard self.size == family && self.slot == project && self.page == .creator else { return }
        self.edit(String(describing: key)) { $0[keyPath: key] = v }
      })
  }
  func add(_ k: PieceKind) {
    guard board.layers.count < 32 else {
      message(studioText("В этом макете уже 32 слоя", "This layout already has 32 layers"))
      return
    }
    if k == .weather, let item = board.layers.first(where: { $0.kind == .weather }) {
      selected = item.id
      message(
        studioText("Для одного виджета доступен один прогноз", "Each widget supports one forecast"))
      return
    }
    var p = Piece.make(k)
    let n = (board.layers.count % 5)
    if n > 0 { p.y = Double([50, 67, 33, 78, 22][n]) }
    if [.text, .time, .date, .symbol, .world, .calendar].contains(k),
      let v = UInt64(board.base, radix: 16), v >> 16 > 205, (v >> 8) & 255 > 205
    {
      p.color = "19191B"
    }
    if k == .photo {
      guard let data = pickImage() else { return }
      p.image = data
      if board.layers.isEmpty {
        p.w = 100
        p.h = 100
        p.corner = 0
      }
    }
    edit(suggesting: k.suggestedName) { $0.layers.append(p) }
    selected = p.id
    previewOnly = false
  }
  func copyLayer(_ p: Piece) {
    guard board.layers.count < 32, p.kind != .weather else { return }
    var copy = p
    copy.id = UUID()
    copy.locked = false
    copy.x = min(94, p.x + 4)
    copy.y = min(94, p.y + 4)
    edit { $0.layers.append(copy) }
    selected = copy.id
  }
  func remove(_ id: UUID) {
    edit { $0.layers.removeAll { $0.id == id } }
    if id == selected { selected = board.layers.last?.id }
  }
  func reorder(_ id: UUID, by delta: Int) {
    edit { b in
      if let i = b.layers.firstIndex(where: { $0.id == id }), b.layers.indices.contains(i + delta) {
        b.layers.swapAt(i, i + delta)
      }
    }
  }
  var photoBackground: Piece? {
    guard let first = board.layers.first, first.kind == .photo,
      first.x == 50, first.y == 50, first.w >= 100, first.h >= 100, first.angle == 0
    else { return nil }
    return first
  }
  func setPhotoBackground(_ data: Data) {
    let previous = photoBackground
    guard previous != nil || board.layers.count < 32 else {
      message(studioText("В этом макете уже 32 слоя", "This layout already has 32 layers"))
      return
    }
    var photo = previous ?? Piece.make(.photo)
    photo.image = data
    photo.w = 100
    photo.h = 100
    photo.corner = 0
    photo.locked = true
    photo.hidden = false
    if photo.opacity == 0 { photo.opacity = 1 }
    photo.option = 0
    edit(suggesting: studioText("Фото", "Photo")) { layout in
      if previous == nil { layout.layers.insert(photo, at: 0) } else { layout.layers[0] = photo }
    }
    selected = nil
    previewOnly = false
  }
  func pickImage() -> Data? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.jpeg, .png, .heic, .tiff, .webP]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return nil }
    do {
      guard let count = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
        count < 100_000_000
      else { throw CocoaError(.fileReadTooLarge) }
      let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
      for maxSize in [1100, 780, 512] {
        guard let cg = StudioImage.thumbnail(bytes, maxSize) else {
          throw CocoaError(.fileReadCorruptFile)
        }
        let bitmap = NSBitmapImageRep(cgImage: cg)
        if let png = bitmap.representation(using: .png, properties: [:]), png.count <= 700000 {
          return png
        }
        if let compressed = bitmap.representation(
          using: .jpeg, properties: [.compressionFactor: 0.86]), compressed.count <= 900000
        {
          return compressed
        }
      }
      throw CocoaError(.fileReadTooLarge)
    } catch {
      battery.report(error)
      return nil
    }
  }
  func useTemplate(_ s: Slot) {
    let b = Board.template(s, size)
    edit(suggesting: s.name) { $0 = b }
    selected = b.layers.last?.id
    previewOnly = false
  }
  var canResetLayout: Bool {
    (saved.savedBoard(slot, size) ?? originals[size])?.visible.isEmpty == false
  }
  func resetLayout() {
    guard canResetLayout else { return }
    if hasAll && saved.shared == nil && (!saved.sizes.isEmpty || !slot.custom) {
      var original = saved
      original.name = doc.name
      change(original)
    } else if let b = saved.savedBoard(slot, size) ?? originals[size] {
      edit { $0 = b }
    }
    selected = board.layers.last?.id
    previewOnly = false
  }
  func revertDocument() {
    change(saved)
    selected = board.layers.last?.id
    previewOnly = false
  }
  func usePreset(_ preset: DesignFile) {
    if slot.personal && catalog[slot] == nil && doc.activeBoards.allSatisfy({ $0.layers.isEmpty }) {
      var copy = preset
      copy.name = doc.name == saved.name ? uniqueTitle(preset.name) : doc.name
      change(copy)
      switchSize(size)
    } else {
      edit { $0 = preset.board(.custom1, size) }
    }
    selected = nil
    previewOnly = false
  }
  func materialized() -> DesignFile {
    var result = doc
    result.lastSize = board.visible.isEmpty ? doc.preferredSize : size
    if result.shared == nil {
      result.sizes = result.sizes.filter { !$0.value.layers.isEmpty }
      for s in CardSize.allCases where result.sizes[s.rawValue] == nil {
        result.sizes[s.rawValue] = result.savedBoard(slot, s) ?? originals[s]
      }
    }
    return result
  }
  func check(_ file: DesignFile) throws {
    guard file.valid else {
      throw ValidationProblem(
        reason:
          studioText(
            "Проверьте текст и изображения. На один размер доступно 32 слоя и до 3,5 МБ фотографий.",
            "Check the text and images. Each size allows 32 layers and up to 3.5 MB of photos."))
    }
    for b in file.activeBoards {
      if b.layers.contains(where: { $0.kind == .link && $0.url == nil }) {
        throw ValidationProblem(
          reason: studioText(
            "Укажите полный HTTPS-адрес в слое «Ссылка».",
            "Enter a complete HTTPS address in the Link layer."))
      }
    }
  }
  func write(_ file: DesignFile, to url: URL) throws {
    try check(file)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let bytes = try JSONEncoder().encode(file)
    guard bytes.count < 30_000_000 else { throw CocoaError(.fileWriteOutOfSpace) }
    try bytes.write(to: url, options: .atomic)
  }
  var canApply: Bool {
    (dirty || catalog[slot] == nil) && draftIssue == nil
      && (!board.visible.isEmpty || doc.activeBoards.contains { !$0.visible.isEmpty })
  }
  func apply() {
    if page == .battery {
      battery.apply()
      return
    }
    guard page == .creator else { return }
    guard canApply else {
      if let issue = draftIssue {
        reveal(issue)
      }
      return
    }
    do {
      var normalized = doc
      normalized.name = String(doc.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
      if normalized.name.isEmpty {
        normalized.name = slot.personal ? uniqueTitle(slot.name) : slot.name
      }
      if normalized.shared == nil && normalized.sizes[size.rawValue] == nil
        && !board.visible.isEmpty
      {
        normalized.sizes[size.rawValue] = board
      }
      normalized.sizes = normalized.sizes.filter { !$0.value.layers.isEmpty }
      if !board.visible.isEmpty { normalized.lastSize = size }
      try write(normalized, to: slot.file)
      doc = normalized
      saved = normalized
      let firstSave = slot.custom && catalog[slot] == nil
      catalog[slot] = normalized
      if firstSave {
        if !galleryCards(in: galleryCategory, search: WidgetSearch(galleryQuery)).contains(slot) {
          galleryQuery = ""
          galleryCategory = .mine
        }
        galleryReturn = slot.rawValue
      }
      lastKey = ""
      if !slot.personal { WidgetCenter.shared.reloadTimelines(ofKind: slot.kind) }
      desktop.refresh(slot)
      message(
        count(slot) > 0
          ? studioText("Изменения применены на рабочем столе", "Desktop widgets updated")
          : studioText("Виджет сохранён в галерее", "Widget saved to Gallery"))
    } catch { battery.report(error) }
  }
  func exit() -> Bool {
    backFromNotch()
    if page == .battery { return battery.exitEditor() }
    guard page == .creator, dirty else { return true }
    if !canApply {
      let alert = NSAlert()
      alert.messageText = studioText("Выйти без сохранения изменений?", "Discard unsaved changes?")
      if let issue = draftIssue {
        alert.informativeText =
          studioText("Размер «", "Size “") + issue.size.label + studioText("». ", "”. ")
          + issue.message
      } else {
        alert.informativeText = studioText(
          "Выберите размер с видимыми слоями, чтобы сохранить макет.",
          "Choose a size with visible layers to save the layout.")
      }
      alert.addButton(withTitle: studioText("Продолжить редактирование", "Keep Editing"))
      alert.addButton(withTitle: studioText("Выйти без сохранения", "Discard Changes"))
      guard alert.runModal() == .alertSecondButtonReturn else {
        if let issue = draftIssue { reveal(issue) }
        return false
      }
      doc = saved
      history = []
      future = []
      return true
    }
    let a = NSAlert()
    a.messageText =
      studioText("Сохранить изменения в «", "Save changes to “") + doc.name + studioText("»?", "”?")
    a.addButton(withTitle: studioText("Применить", "Apply"))
    a.addButton(withTitle: studioText("Отмена", "Cancel"))
    a.addButton(withTitle: studioText("Не сохранять", "Don’t Save"))
    switch a.runModal() {
    case .alertFirstButtonReturn:
      apply()
      return !dirty
    case .alertThirdButtonReturn:
      doc = saved
      history = []
      future = []
      return true
    default: return false
    }
  }
  func saveCopy() {
    guard canPlace else { return }
    let a = NSAlert()
    a.messageText = studioText("Сохранить копию в коллекцию", "Save Copy to Collection")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 26))
    field.stringValue = doc.name
    a.accessoryView = field
    a.window.initialFirstResponder = field
    a.addButton(withTitle: studioText("Сохранить", "Save"))
    a.addButton(withTitle: studioText("Отмена", "Cancel"))
    guard a.runModal() == .alertFirstButtonReturn else { return }
    var file = materialized()
    file.name = String(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
    guard !file.name.isEmpty else {
      message(studioText("Укажите название", "Enter a name"))
      return
    }
    let id = UUID()
    do {
      try write(file, to: library.appendingPathComponent(id.uuidString + ".json"))
      savedTemplates[id] = file
      message(studioText("Копия в коллекции", "Copy saved to Collection"))
    } catch { battery.report(error) }
  }
  func deleteCopy(_ id: UUID) {
    guard let f = savedTemplates[id] else { return }
    let a = NSAlert()
    a.messageText =
      studioText("Удалить копию «", "Delete “") + f.name
      + studioText("» из коллекции?", "” from Collection?")
    a.addButton(withTitle: studioText("Удалить", "Delete"))
    a.addButton(withTitle: studioText("Отмена", "Cancel"))
    guard a.runModal() == .alertFirstButtonReturn else { return }
    do {
      try FileManager.default.removeItem(
        at: library.appendingPathComponent(id.uuidString + ".json"))
      savedTemplates[id] = nil
    } catch { battery.report(error) }
  }
  func exportFile() {
    guard canPlace else { return }
    let p = NSSavePanel()
    p.allowedContentTypes = [.json]
    p.nameFieldStringValue = doc.name.replacingOccurrences(of: "/", with: "-") + ".json"
    p.message = studioText(
      "Файл включает текст, выбранные фото, ссылки и город прогноза.",
      "This file includes text, selected photos, links and the forecast city.")
    guard p.runModal() == .OK, let u = p.url else { return }
    do { try write(materialized(), to: u) } catch { battery.report(error) }
  }
  func importFile() {
    let p = NSOpenPanel()
    p.allowedContentTypes = [.json]
    p.allowsMultipleSelection = false
    guard p.runModal() == .OK, let u = p.url else { return }
    do {
      var file = try DesignFile.read(u)
      guard file.activeBoards.contains(where: { !$0.layers.isEmpty }) else {
        throw ValidationProblem(
          reason: studioText(
            "В файле нет слоёв. Выберите другой виджет.",
            "This file has no layers. Choose another widget."))
      }
      let domains = Set(file.activeBoards.flatMap { $0.layers.compactMap { $0.url?.host } })
      let weather = file.kinds.contains(.weather)
      file.prepareForImport()
      if !domains.isEmpty {
        let a = NSAlert()
        a.messageText = studioText("В макете есть ссылки", "This layout contains links")
        a.informativeText =
          studioText(
            "Слои со ссылками будут скрыты. Чтобы включить их, проверьте адреса и нажмите на значок глаза. Сайты на всех размерах\n",
            "Link layers will be hidden. Check the addresses and click the eye to enable them. Websites in all sizes\n"
          )
          + domains.sorted().joined(separator: ", ")
        a.addButton(withTitle: studioText("Продолжить", "Continue"))
        a.addButton(withTitle: studioText("Отмена", "Cancel"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
      }
      try check(file)
      if page == .library {
        create(from: file)
      } else {
        change(file)
        switchSize(file.preferredSize)
        selected = board.layers.last?.id
        previewOnly = false
      }
      if weather && !domains.isEmpty {
        message(
          studioText(
            "Ссылки скрыты. Выберите город для прогноза.",
            "Links hidden. Choose a city for the forecast."))
      } else if weather {
        message(studioText("Выберите город для прогноза.", "Choose a city for the forecast."))
      } else if !domains.isEmpty {
        message(
          studioText(
            "Ссылки скрыты. Проверьте адреса перед включением.",
            "Links hidden. Check their addresses before enabling them."))
      } else {
        message(
          studioText(
            "Виджет импортирован. Сохраните макет или добавьте его на стол.",
            "Widget imported. Save the layout or add it to your desktop."))
      }
    } catch { battery.report(error) }
  }
}

struct ValidationProblem: LocalizedError {
  let reason: String
  var errorDescription: String? { reason }
}

struct ForecastKey: Equatable {
  let place: ForecastPlace?
  let interval: Int
  let attempt: Int
  init(place: ForecastPlace?, now: Date, attempt: Int = 0) {
    self.attempt = attempt
    self.place = place
    interval = Int(now.timeIntervalSince1970 / 900)
  }
}
