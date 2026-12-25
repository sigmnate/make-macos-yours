import SwiftUI

struct Welcome: View {
  let close: () -> Void
  @ObservedObject private var switcher = WindowSwitcher.shared

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 14) {
        Image(nsImage: NSApp.applicationIconImage)
          .resizable().frame(width: 64, height: 64)
        VStack(alignment: .leading, spacing: 4) {
          Text("Make macOS Yours").font(.system(size: 25, weight: .semibold))
          Text(studioText("Виджеты и чёлка уже готовы.", "Widgets and the notch are ready."))
            .foregroundStyle(.secondary)
        }
      }
      Text(
        studioText(
          "По умолчанию окна переключаются по ⌥Tab. Для ⌘Tab разреши универсальный доступ и выбери сочетание в разделе «Окна» → «Управление».",
          "The default shortcut is ⌥Tab. To use ⌘Tab, allow Accessibility and choose your shortcut in Windows → Controls."
        )
      )
      .fixedSize(horizontal: false, vertical: true)
      Divider()
      permission(
        false, "accessibility", studioText("Универсальный доступ", "Accessibility"),
        studioText(
          "Переключение отдельных окон, жесты и управление Dock.",
          "Switch individual windows, use gestures and control the Dock."))
      permission(
        true, "rectangle.dashed.badge.record", studioText("Запись экрана", "Screen Recording"),
        studioText(
          "Миниатюры в переключателе окон. Снимки остаются в памяти Mac.",
          "Show window previews in the switcher. Images stay in memory on this Mac."))
      Divider()
      HStack {
        Text(studioText("Оба разрешения необязательны.", "Both permissions are optional."))
          .font(.callout).foregroundStyle(.secondary)
        Spacer()
        Button(studioText("Продолжить", "Continue"), action: close).keyboardShortcut(.defaultAction)
      }
    }
    .padding(30).frame(width: 510).fixedSize()
    .onAppear { switcher.checkAccess() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      switcher.checkAccess()
    }
  }

  private func permission(_ screen: Bool, _ icon: String, _ title: String, _ caption: String)
    -> some View
  {
    let granted = screen ? switcher.recording : switcher.accessibility
    return Button {
      switcher.openAccess(screen: screen)
    } label: {
      HStack(spacing: 14) {
        Image(systemName: icon).font(.title).frame(width: 32).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 4) {
          Text(title).fontWeight(.semibold)
          Text(caption).font(.callout).foregroundStyle(.secondary).fixedSize(
            horizontal: false, vertical: true)
        }
        Spacer()
        if granted {
          Label(studioText("Разрешено", "Allowed"), systemImage: "checkmark.circle.fill")
            .foregroundStyle(
              .green)
        } else {
          Text(studioText("Настроить…", "Set Up…")).foregroundStyle(Color.accentColor)
        }
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(granted)
  }
}
