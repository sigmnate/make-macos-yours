import Foundation

extension Board {
  static func template(_ slot: Slot, _ size: CardSize) -> Board {
    var board = Board()
    let wide = size == .medium || size == .wide
    let tall = size == .tall
    func background(_ base: String, _ second: String? = nil) {
      board.base = base
      board.gradient = second != nil
      board.second = second ?? "354D69"
    }
    func insert(
      _ kind: PieceKind, _ x: Double = 50, _ y: Double = 50, _ w: Double = 82, _ h: Double = 82,
      _ tune: (inout Piece) -> Void = { _ in }
    ) {
      var p = Piece.make(kind)
      p.x = x
      p.y = y
      p.w = w
      p.h = h
      tune(&p)
      board.layers.append(p)
    }
    switch slot {
    case .calendar:
      background("FEFEFF")
      insert(.calendar, wide ? 71 : 50, tall ? 69 : 50, wide ? 46 : 85, tall ? 44 : 85) {
        $0.color = "1C1C1E"
        $0.accent = "E53836"
        $0.weight = 600
      }
      if wide || tall {
        insert(.date, wide ? 24 : 50, tall ? 14 : 22, wide ? 38 : 80, 14) {
          $0.color = "E53836"
          $0.option = 1
          $0.fontSize = 16
          $0.weight = 600
        }
        insert(.date, wide ? 24 : 50, tall ? 30 : 58, wide ? 38 : 80, tall ? 25 : 55) {
          $0.color = "1D1E23"
          $0.option = 2
          $0.fontSize = 76
          $0.weight = 300
        }
      }
    case .dial:
      background("242426", "101012")
      insert(.dial, 50, 50, 92, 92) {
        $0.accent = "FF9F0A"
        $0.weight = 400
      }
    case .digital:
      background("3B6EDC", "12244A")
      insert(.time, 50, 45, 88, 48) {
        $0.fontSize = wide ? 86 : 53
        $0.font = "SF Rounded"
      }
      insert(.date, 50, 72, 88, 18) {
        $0.option = 3
        $0.fontSize = 14
        $0.weight = 500
        $0.color = "C9DDFF"
      }
    case .world:
      background("202024", "101012")
      let list = [
        (studioText("Лондон", "London"), "Europe/London"),
        (studioText("Токио", "Tokyo"), "Asia/Tokyo"),
        (studioText("Нью-Йорк", "New York"), "America/New_York"),
        (studioText("Сидней", "Sydney"), "Australia/Sydney"),
      ]
      for i in 0..<(wide || tall ? 4 : 3) {
        insert(
          .world, wide ? (i > 1 ? 73 : 27) : 50,
          wide ? (i % 2 == 0 ? 30 : 71) : (tall ? 17 + Double(i) * 22 : 22 + Double(i) * 28),
          wide ? 40 : 82, wide ? 36 : (tall ? 19 : 24)
        ) {
          $0.title = list[i].0
          $0.zone = list[i].1
          $0.accent = "FFA632"
        }
      }
    case .weather:
      background("24518F", "3D72B4")
      board.angle = 85
      insert(.weather, 50, 50, 85, 85) { $0.accent = "FFDB60" }
    case .tasks, .agenda, .reminders:
      let tone = slot == .tasks ? "FFC343" : (slot == .agenda ? "FF6B62" : "54A3FF")
      background("242426", "19191B")
      insert(.text, 50, 17, 80, 16) {
        $0.text = slot == .tasks ? studioText("На сегодня", "Today") : slot.name
        $0.color = tone
        $0.fontSize = 18
        $0.weight = 700
        $0.alignment = -1
      }
      insert(slot == .tasks ? .checklist : (slot == .agenda ? .agenda : .reminders), 50, 60, 82, 60)
      { $0.accent = tone }
    case .notes:
      background("FFFDF5")
      insert(.shape, 50, 7, 102, 15) {
        $0.corner = 0
        $0.color = "F8C23A"
      }
      insert(.text, 50, 32, 80, 20) {
        $0.text = studioText("Мои идеи", "My Ideas")
        $0.alignment = -1
        $0.fontSize = 20
        $0.weight = 700
        $0.color = "232125"
      }
      insert(.text, 50, 64, 80, 45) {
        $0.text = studioText(
          "Снять рассвет\nу воды и собрать\nальбом за год.",
          "Catch the sunrise\nby the water and make\na yearbook.")
        $0.fontSize = 14
        $0.alignment = -1
        $0.color = "5E5951"
        $0.weight = 400
      }
    case .photo:
      background("253342")
      insert(.photo, 50, 50, 100, 100) {
        $0.corner = 0
        $0.locked = true
      }
    case .today:
      background("F7F5F0", "E9E3D7")
      insert(.date, 50, 18, 84, 16) {
        $0.option = 1
        $0.color = "B55638"
        $0.weight = 700
        $0.fontSize = 16
      }
      insert(.date, 50, 50, 90, 56) {
        $0.option = 2
        $0.fontSize = 84
        $0.font = "New York"
        $0.weight = 400
        $0.color = "302C28"
      }
      insert(.date, 50, 83, 86, 14) {
        $0.option = 4
        $0.fontSize = 15
        $0.color = "705649"
      }
    case .system:
      background("18212C", "101419")
      insert(.memory, wide ? 26 : 50, wide ? 50 : 28, wide ? 42 : 80, wide ? 80 : 38) {
        $0.accent = "6CDBC8"
      }
      insert(.disk, wide ? 74 : 50, wide ? 50 : 72, wide ? 42 : 80, wide ? 80 : 38) {
        $0.accent = "73B4FF"
      }
    case .countdown:
      background("633879", "261A48")
      insert(.countdown) {
        $0.accent = "F6B8F4"
        $0.font = "SF Rounded"
        $0.title = studioText("До Нового года", "Until New Year")
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        $0.target =
          cal.date(
            from: DateComponents(year: cal.component(.year, from: Date()) + 1, month: 1, day: 1))
          ?? $0.target
      }
    case .year:
      background("102629", "081B19")
      insert(.year) {
        $0.accent = "6EEAC9"
        $0.font = "SF Rounded"
        $0.weight = 600
      }
    case .timer:
      background("211B12", "100D0F")
      insert(.symbol, 50, 26, 28, 23) {
        $0.text = "timer"
        $0.color = "FFAB35"
      }
      insert(.timer, 50, 62, 86, 40) {
        $0.accent = "FFAB35"
        $0.font = "SF Rounded"
        $0.title = studioText("Осталось", "Remaining")
      }
    case .shortcut:
      background("373E68", "1F2138")
      insert(.symbol, 50, 39, 45, 35) {
        $0.text = "safari.fill"
        $0.color = "B1D5FF"
      }
      insert(.link, 50, 74, 80, 24) {
        $0.title = "Apple"
        $0.weight = 600
        $0.accent = "6378CF"
      }
    default:
      background("242532", "383953")
    }
    return board
  }
}
