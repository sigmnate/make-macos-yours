import SwiftUI

struct DesktopListButton: View {
  @ObservedObject var m: Composer
  var body: some View {
    Button {
      m.showDesktopManager = true
    } label: {
      Label(
        m.placements.isEmpty
          ? studioText("На рабочем столе", "On Desktop")
          : studioText("На столе (\(m.placements.count))", "On Desktop (\(m.placements.count))"),
        systemImage: "desktopcomputer")
    }.help(studioText("Управлять виджетами на рабочем столе", "Manage desktop widgets"))
  }
}

struct RemoveFromDesktop: View {
  @ObservedObject var m: Composer
  let slot: Slot?

  var body: some View {
    let count = m.count(slot)
    if count > 0 {
      let title =
        count == 1
        ? studioText("Убрать со стола", "Remove from Desktop")
        : studioText("Убрать со стола…", "Remove from Desktop…")
      Button {
        let copies = m.placements.filter { $0.slot == slot }
        if copies.count == 1, let copy = copies.first {
          m.desktop.remove(copy.id)
        } else if !copies.isEmpty {
          m.showDesktopManager = true
        }
      } label: {
        Label(title, systemImage: "minus.circle")
      }
      .accessibilityLabel(title + ", " + m.label(slot))
      .help(
        count == 1
          ? studioText(
            "Убрать виджет со стола и оставить макет в галерее",
            "Remove this desktop widget and keep its layout in Gallery")
          : studioText(
            "Выбрать копию для снятия со стола", "Choose a copy to remove from the desktop"))
    }
  }
}

struct PlaceButton: View {
  @ObservedObject var m: Composer
  var body: some View {
    let copies = m.currentCopies
    if copies.isEmpty {
      Button {
        m.placeCurrent()
      } label: {
        Label(studioText("На стол", "Add to Desktop"), systemImage: "plus")
      }
      .controlSize(.large).buttonStyle(.borderedProminent).fixedSize()
      .disabled(!m.canPlace)
      .help(
        studioText(
          "Сохранить макет и добавить на рабочий стол  ⇧⌘D", "Save and add to the desktop  ⇧⌘D")
      )
      .accessibilityLabel(studioText("Добавить на рабочий стол", "Add to Desktop"))
    } else {
      Menu {
        if copies.count == 1, let copy = copies.first, copy.size != m.currentSize {
          Button(
            studioText("Применить размер «", "Use “") + m.currentSize.label
              + studioText("» на столе", "” on Desktop")
          ) {
            m.resizeCurrent(copy.id)
          }.disabled(!m.canPlace)
          Divider()
        }
        Button(studioText("Добавить ещё одну копию", "Add Another Copy")) { m.placeCurrent() }
          .disabled(
            !m.canPlace)
        Button(studioText("Управлять виджетами на столе", "Manage Desktop Widgets")) {
          m.showDesktopManager = true
        }
        Divider()
        RemoveFromDesktop(m: m, slot: m.currentSlot)
      } label: {
        Label(
          copies.count == 1
            ? studioText("На столе", "On Desktop")
            : studioText("На столе (\(copies.count))", "On Desktop (\(copies.count))"),
          systemImage: "checkmark.circle")
      }
      .controlSize(.large).fixedSize()
      .help(
        studioText(
          "Изменить размер, добавить копию или убрать виджет со стола",
          "Resize, add a copy or remove from desktop"))
    }
  }
}

struct RemovalNotice: View {
  @ObservedObject var m: Composer
  var body: some View {
    if let removed = m.removedCopy {
      HStack(spacing: 10) {
        Image(systemName: "minus.circle")
        Text(
          studioText("«", "“") + m.label(removed.value.slot)
            + studioText("» убран со стола", "” removed from desktop")
        )
        .lineLimit(1).truncationMode(.middle)
        Button(studioText("Вернуть", "Undo")) { m.desktop.undoRemoval() }
          .buttonStyle(.link).fontWeight(.semibold)
        Button {
          m.removedCopy = nil
        } label: {
          Image(systemName: "xmark")
        }.buttonStyle(.plain).foregroundStyle(.secondary)
          .accessibilityLabel(studioText("Закрыть сообщение", "Dismiss Message"))
      }.font(.callout).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct DesktopList: View {
  @ObservedObject var m: Composer
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(studioText("На рабочем столе", "On Desktop")).font(.title2.bold())
        Spacer()
        Button(studioText("Готово", "Done")) { m.showDesktopManager = false }.keyboardShortcut(
          .defaultAction)
      }
      Text(
        studioText(
          "Здесь видны только виджеты из Make macOS Yours. «Убрать» снимает выбранную копию со стола. Макет остаётся в галерее.",
          "Only widgets added through the app appear here. Remove takes a copy off the desktop and keeps its layout in Gallery."
        )
      )
      .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      .lineSpacing(2)
      if m.removedCopy != nil {
        RemovalNotice(m: m).padding(.vertical, 3)
      }
      Divider()
      if m.placements.isEmpty {
        ContentUnavailableView(
          studioText("Пока пусто", "No widgets yet"), systemImage: "desktopcomputer",
          description: Text(
            studioText(
              "Откройте виджет и нажмите «На стол».", "Open a widget and click Add to Desktop."))
        ).frame(height: 190)
      } else {
        ScrollView {
          LazyVStack(spacing: 10) {
            ForEach(m.placements) { p in row(p) }
          }
        }.frame(height: min(350, CGFloat(m.placements.count * 74)))
      }
    }.padding(23).frame(width: 575)
  }
  private func location(_ p: Placement) -> String {
    guard m.desktop.hasDesign(p) else {
      return studioText("Не удалось открыть макет", "Could not open layout")
    }
    guard let frame = m.desktop.frame(p.id), m.desktop.onScreen(p.id) else {
      return studioText("Нет места на экране", "No room on screen")
    }
    let center = CGPoint(x: frame.midX, y: frame.midY)
    let state =
      p.locked ? studioText("Закреплён", "Locked") : studioText("Можно перемещать", "Movable")
    guard m.count(p.slot) > 1,
      let display = NSScreen.screens.first(where: { $0.frame.contains(center) })
    else { return state }
    let left = Int((frame.minX - display.frame.minX).rounded())
    let top = Int((display.frame.maxY - frame.maxY).rounded())
    let screen = NSScreen.screens.count > 1 ? display.localizedName + ", " : ""
    return screen + studioText("Слева \(left), сверху \(top) пт", "Left \(left), top \(top) pt")
  }
  func row(_ p: Placement) -> some View {
    let status = location(p)
    return HStack(spacing: 10) {
      thumbnail(p)
      VStack(alignment: .leading, spacing: 3) {
        Text(m.label(p.slot)).lineLimit(1).fontWeight(.semibold)
        Text(status).font(.caption).lineLimit(2)
          .foregroundStyle(m.desktop.onScreen(p.id) ? Color.secondary : .orange)
          .help(status)
      }
      Spacer(minLength: 0)
      Picker(
        studioText("Размер", "Size"),
        selection: Binding(get: { p.size }, set: { m.desktop.resize(p.id, $0) })
      ) {
        ForEach(CardSize.allCases) { s in Text(s.label).tag(s) }
      }.labelsHidden().frame(width: 111).disabled(!m.desktop.hasDesign(p))
      Button {
        m.desktop.lock(p.id)
      } label: {
        Image(systemName: p.locked ? "lock.fill" : "lock.open")
      }.help(
        p.locked
          ? studioText("Разблокировать", "Unlock")
          : studioText("Закрепить на месте", "Lock in Place")
      )
      .accessibilityLabel(
        p.locked
          ? studioText("Разблокировать", "Unlock")
          : studioText("Закрепить на месте", "Lock in Place"))
      Button {
        m.desktop.edit(p.id)
      } label: {
        Image(systemName: "pencil")
      }.help(studioText("Открыть в Make macOS Yours", "Open in Make macOS Yours"))
        .accessibilityLabel(
          studioText("Открыть в Make macOS Yours", "Open in Make macOS Yours")
        ).disabled(
          !m.desktop.hasDesign(p))
      Button {
        m.desktop.remove(p.id)
      } label: {
        Label(studioText("Убрать", "Remove"), systemImage: "minus.circle")
      }.fixedSize().help(studioText("Убрать со стола", "Remove from Desktop"))
        .accessibilityIdentifier("desktop.remove." + p.id.uuidString)
        .accessibilityLabel(
          studioText("Убрать со стола, ", "Remove from desktop, ") + m.label(p.slot) + ", " + status
        )
    }.frame(height: 64)
  }
  @ViewBuilder func thumbnail(_ p: Placement) -> some View {
    if let slot = p.slot {
      let board = m.catalog[slot]?.board(slot, p.size) ?? Board.template(slot, p.size)
      PreviewTile(
        board: board, size: p.size, side: 54, data: CardContent(date: m.now, power: m.battery.items)
      )
    } else {
      let style = m.battery.saved[p.size]
      RenderedCard(
        items: style.arranged(m.battery.items), style: style, dimensions: p.size.dimensions,
        scale: 54 / max(p.size.dimensions.width, p.size.dimensions.height)
      )
      .frame(width: 54, height: 54)
    }
  }
}
