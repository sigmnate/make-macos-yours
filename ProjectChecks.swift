import SwiftUI

@main struct ProjectChecks {
  @MainActor static func main() throws {
    let c = Composer(battery: Studio())
    let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent("build/tests-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: directory) } catch {
        fatalError(error.localizedDescription)
      }
    }
    let url = directory.appendingPathComponent("case.json")
    let keys = (0..<100).map { _ in Slot.project() }
    precondition(Set(keys).count == 100)
    for key in keys {
      let back = try JSONDecoder().decode(Slot.self, from: JSONEncoder().encode(key))
      precondition(back == key && key.personal && key.custom)
    }
    for value in ["project-not-a-uuid", "project-..", "custom5", "/", "../custom1", ""] {
      precondition(Slot(rawValue: value) == nil)
    }
    let prism = try DesignFile.read(URL(fileURLWithPath: "Prism.json"))
    let legacy = try DesignFile.read(URL(fileURLWithPath: "Horizon.json"))
    precondition(prism.valid && legacy.valid && prism.sizes.count == 5)
    for size in CardSize.allCases {
      precondition(
        prism.board(.custom1, size).glass?.enabled == true
          && legacy.board(.custom1, size).glass == nil)
    }
    let line = "Сегодня 21.06.2026, в 13:48 на улице −17°, заряд 86%, осталось 3,5 ч."
    let numbers = StudioFonts.digitRanges(in: line).map { String(line[$0]) }
    precondition(numbers == ["21.06.2026", "13:48", "−17°", "86%", "3,5"])
    precondition(StudioFonts.digitRanges(in: "Пн: +— / , : -%°").isEmpty)
    precondition(StudioFonts.digitRanges(in: String(repeating: "a9", count: 8000)).count == 8000)
    let dimensions = CardSize.small.dimensions
    precondition(CardCorners.radius(nil, in: dimensions) == dimensions.width * 0.18)
    for value in [0.0, 8, 12, 40] {
      precondition(CardCorners.radius(value, in: dimensions) == value)
      var design = prism
      design.sizes["small"]?.cornerRadius = value
      design.sizes["small"]?.layers[0].digitFont = "Orbitron"
      design.sizes["small"]?.layers[0].digitWeight = 900
      try c.write(design, to: url)
      let loaded = try DesignFile.read(url)
      precondition(loaded == design && loaded.sizes["large"]?.cornerRadius == nil)
    }
    var malformed = prism
    malformed.sizes["small"]?.cornerRadius = 40.1
    precondition(!malformed.valid)
    malformed.sizes["small"]?.cornerRadius = .nan
    precondition(!malformed.valid)
    malformed.sizes["small"]?.cornerRadius = 0
    malformed.sizes["small"]?.layers[0].digitFont = "Unknown"
    precondition(!malformed.valid)
    malformed.sizes["small"]?.layers[0].digitFont = "Orbitron"
    malformed.sizes["small"]?.layers[0].digitWeight = 999
    precondition(!malformed.valid)
    print(
      "PASS mixed text, independent number fonts, corners, per-size persistence and invalid values")
    var damaged = prism
    damaged.sizes["small"]?.glass?.edge = 3
    precondition(!damaged.valid)
    let one = DesignFile(name: "Один размер", sizes: ["small": prism.board(.custom1, .small)])
    precondition(one.board(keys[0], .wide) == one.board(keys[0], .small))
    let timer = DesignFile(
      name: "Обратный отсчёт", sizes: ["small": Board.template(.timer, .small)])
    precondition(timer.board(.timer, .small) == timer.board(.timer, .medium))
    let items = keys.map {
      Placement(id: UUID(), slot: $0, size: .small, display: 1, origin: .zero)
    }
    try JSONEncoder().encode(items).write(to: url)
    let restored = try Placement.read(url)
    precondition(restored == items)
    let manager = DesktopManager(c, url: url)
    let extra = Placement(id: UUID(), slot: keys[0], size: .medium, display: 1, origin: .zero)
    let initial = [items[0], extra, items[1]]
    try JSONEncoder().encode(initial).write(to: url)
    manager.restore()
    do {
      try manager.detachCopies(of: keys[0]) { throw CocoaError(.fileWriteNoPermission) }
      preconditionFailure("Unexpected success")
    } catch {
      let failed = try Placement.read(url)
      precondition(failed == initial && c.placements == initial)
    }
    manager.remove(items[0].id)
    let remaining = try Placement.read(url)
    precondition(remaining == [extra, items[1]] && c.placements == remaining)
    try manager.detachCopies(of: keys[0]) {}
    let after = try Placement.read(url)
    precondition(after == [items[1]] && c.placements == after)
    manager.remove(items[1].id)
    manager.restore()
    precondition(c.placements.isEmpty)
    print("PASS single and bulk removal, unrelated placements, rollback and restart")
    try JSONEncoder().encode([items[0], items[0]]).write(to: url)
    precondition((try? Placement.read(url)) == nil)
    print(
      "PASS 100 project IDs and placements, legacy cards, glass, invalid IDs, duplicate records and timers"
    )
    precondition(Slot.allCases.count == 20 && PieceKind.allCases.count == 21)
    for slot in Slot.allCases {
      var project = DesignFile(name: slot.name)
      for family in CardSize.allCases {
        let b = Board.template(slot, family)
        precondition(b.isValid)
        project.sizes[family.rawValue] = b
      }
      try c.write(project, to: url)
      let decoded = try DesignFile.read(url)
      precondition(decoded == project)
    }
    var file = DesignFile(name: "Проверка")
    var board = Board()
    for kind in PieceKind.allCases {
      board.layers.append(.make(kind))
    }
    precondition(board.isValid)
    board.layers[0].place = ForecastPlace(name: "Тест", latitude: 0, longitude: 0)
    file.shared = board
    file.prepareForImport()
    precondition(file.shared?.layers.first?.place == nil)
    precondition(file.shared?.visible.contains(where: { $0.kind == .link }) == false)
    var invalid = board
    invalid.layers.append(board.layers[0])
    precondition(!invalid.isValid)
    invalid = board
    invalid.layers[0].w = .nan
    precondition(!invalid.isValid)
    invalid = board
    invalid.base = "__"
    precondition(!invalid.isValid)
    invalid = board
    invalid.layers[0].image = Data(count: 1_200_001)
    precondition(!invalid.isValid)
    invalid = board
    invalid.layers[0].target = Date(timeIntervalSince1970: 1e13)
    precondition(!invalid.isValid)
    try Data("{".utf8).write(to: url)
    precondition((try? DesignFile.read(url)) == nil)
    var link = Piece.make(.link)
    for value in ["file:///etc", "https://user@host", "http://localhost", "javascript:test", ""] {
      link.text = value
      precondition(link.url == nil)
    }
    c.page = .creator
    precondition(!c.canApply)
    c.add(.time)
    let clock = c.layer!
    precondition(c.hasAll && c.canApply)
    c.switchSize(.tall)
    precondition(c.layer == clock)
    c.linkSizes(false)
    c.add(.calendar)
    precondition(c.board.layers.count == 2 && !c.hasAll)
    c.undo()
    precondition(c.board.layers.count == 1)
    c.redo()
    precondition(c.board.layers.count == 2)
    c.switchSize(.wide)
    precondition(c.board.layers.count == 1)
    c.add(.weather)
    c.add(.weather)
    precondition(c.board.layers.count == 2)
    c.reorder(clock.id, by: 1)
    precondition(c.board.layers.last == clock)
    c.copyLayer(clock)
    precondition(c.layer?.id != clock.id)
    c.remove(c.layer!.id)
    precondition(c.board.layers.count == 2)
    try c.write(c.materialized(), to: url)
    let saved = try DesignFile.read(url)
    var toExport = c.doc
    toExport.lastSize = .wide
    precondition(saved == toExport)
    #if STUDIO_TESTS
      try workflowChecks()
    #endif
    print(
      "PASS 100 layouts, 21 layer types, undo, size overrides, copy, reordering, round trips, bad data and links"
    )
  }
}

#if STUDIO_TESTS
  extension ProjectChecks {
    @MainActor static func workflowChecks() throws {
      let root = Settings.url.deletingLastPathComponent()
      precondition(root.lastPathComponent.hasPrefix("StudioTests-"))
      let fm = FileManager.default
      defer {
        if fm.fileExists(atPath: root.path) {
          do { try fm.removeItem(at: root) } catch { fatalError(error.localizedDescription) }
        }
      }
      let m = Composer(battery: Studio())
      m.create()
      m.galleryCategory = .time
      m.galleryQuery = "часы"
      m.switchSize(.medium)
      m.add(.memory)
      let first = m.slot
      precondition(m.canApply && m.doc.name == "ОЗУ")
      m.apply()
      precondition(
        m.galleryCategory == .mine && m.galleryQuery.isEmpty && m.galleryReturn == first.rawValue)
      let file = try first.load()
      precondition(file.preferredSize == .medium && file.shared?.layers.count == 1)
      let templateID = UUID()
      var template = file
      template.name = "Проверка"
      m.savedTemplates[templateID] = template
      precondition(m.galleryCopies(in: .devices, search: WidgetSearch("RAM")) == [templateID])
      precondition(m.galleryCopies(in: .time, search: WidgetSearch("")).isEmpty)
      let cold = Composer(battery: Studio())
      precondition(cold.displaySize(first) == .medium)
      for query in ["озу", " RAM ", "оЗу память", "Оперативная память"] {
        let search = WidgetSearch(query)
        precondition(search.matches(.memory) && !search.matches(.calendar))
        precondition(cold.galleryCards(in: .mine, search: search) == [first])
        precondition(cold.galleryCards(in: .devices, search: search).contains(.system))
        precondition(cold.galleryCards(in: .time, search: search).isEmpty)
      }
      precondition(cold.galleryBattery(in: .devices, search: WidgetSearch("Airpods")))
      precondition(!cold.galleryBattery(in: .mine, search: WidgetSearch("")))
      precondition(WidgetSearch("отсчет").matches(.countdown))
      m.create()
      m.add(.memory)
      precondition(m.doc.name == "ОЗУ 2")
      m.undo()
      precondition(!m.dirty)
      m.open(first, m.displaySize(first))
      precondition(m.size == .medium && m.board.layers.count == 1)
      print("PASS search, categories, personal names, saved size after relaunch")
      m.linkSizes(false)
      m.apply()
      let layer = m.board.layers.first!
      let delayed = m.bind(layer)
      let color = m.bind(\.base)
      m.add(.dial)
      m.switchSize(.tall)
      delayed.wrappedValue.hidden = true
      color.wrappedValue = "FF8800"
      precondition(!m.board.visible.isEmpty && m.board.base != "FF8800")
      m.undo()
      precondition(m.size == .medium && !m.dirty)
      m.switchSize(.large)
      m.redo()
      precondition(m.size == .medium && m.board.layers.count == 2)
      m.undo()
      precondition(!m.dirty)
      print("PASS switching sizes, late field updates and returning to a new project")

      m.update(layer.id) {
        $0.hidden = true
        $0.opacity = 0
      }
      m.switchSize(.tall)
      precondition(!m.canApply && !m.canPlace)
      let problem = m.draftIssue!
      precondition(problem.action == .show && problem.size == .medium && problem.layer == layer.id)
      m.fix(problem)
      precondition(m.size == .medium && !m.canApply)
      m.fix(problem)
      precondition(!m.dirty && m.board.visible == [layer])
      m.undo()
      precondition(m.board.visible.isEmpty && !m.canApply)
      m.resetLayout()
      precondition(!m.dirty)
      m.remove(layer.id)
      precondition(!m.canApply && m.draftIssue?.action == .add)
      m.resetLayout()
      precondition(m.board.layers == [layer] && !m.dirty)
      m.add(.link)
      m.update(m.layer!.id) { $0.text = "invalid" }
      precondition(!m.canPlace && m.draftIssue?.action == .link)
      m.revertDocument()
      precondition(!m.dirty)
      m.undo()
      precondition(m.dirty)
      m.redo()
      precondition(!m.dirty)
      print("PASS hidden and transparent layers, clear, reveal, reset, links and undo across sizes")
      let a = Data([0, 1, 2])
      let b = Data([3, 4, 5])
      m.setPhotoBackground(a)
      precondition(m.selected == nil)
      m.bind(m.photoBackground!).opacity.wrappedValue = 0.64
      let image = m.photoBackground!
      precondition(image.image == a && image.locked && m.board.layers.last == layer)
      m.setPhotoBackground(b)
      precondition(
        m.board.layers.count == 2 && m.photoBackground?.image == b
          && m.photoBackground?.id == image.id && m.photoBackground?.opacity == 0.64)
      m.undo()
      precondition(m.photoBackground == image)
      m.undo()
      precondition(m.photoBackground?.opacity == 1)
      m.undo()
      precondition(!m.dirty && m.board.layers == [layer])
      m.add(.time)
      precondition(m.layer!.numbersOnly)
      m.update(m.layer!.id) { $0.option = 1 }
      precondition(!m.layer!.numbersOnly)
      m.add(.date)
      m.update(m.layer!.id) { $0.option = 7 }
      precondition(!m.layer!.showsNumberFont)
      m.update(m.layer!.id) { $0.option = 5 }
      precondition(m.layer!.numbersOnly && m.layer!.showsNumberFont)
      m.revertDocument()
      m.create()
      m.add(.link)
      m.doc.prepareForImport()
      precondition(m.draftIssue?.action == .link)
      m.fix(m.draftIssue!)
      precondition(m.board.visible.isEmpty && !m.canPlace)
      print("PASS photo under content, replacement, undo, number formats and hidden imported links")
    }
  }
#endif
