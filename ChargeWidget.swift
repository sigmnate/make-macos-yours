import SwiftUI
import WidgetKit

struct Reading: TimelineEntry {
  let date = Date()
  let items: [PowerItem]
  let style: Style
  let size: CardSize
  init(_ family: WidgetFamily, example: Bool) {
    size = .forFamily(family)
    style = Settings.load()[size]
    items = style.arranged(example ? PowerItem.sample : PowerItem.current())
  }
}

struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Reading { Reading(context.family, example: true) }
  func getSnapshot(in context: Context, completion: @escaping (Reading) -> Void) {
    completion(Reading(context.family, example: context.isPreview))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Reading>) -> Void) {
    let entry = Reading(context.family, example: false)
    completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(900))))
  }
}

struct ChargeWidget: Widget {
  var families: [WidgetFamily] {
    var result: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge]
    if #available(macOS 27, *) { result.append(.systemExtraLargePortrait) }
    return result
  }
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "UbersichtCharge", provider: Provider()) { entry in
      BatteryFace(items: entry.items, style: entry.style)
        .containerBackground(for: .widget) { BatteryBackground(style: entry.style, widget: true) }
        .widgetURL(URL(string: "ubcharge://open/\(entry.size.rawValue)"))
    }
    .configurationDisplayName(studioText("Батареи Make macOS Yours", "Make macOS Yours Batteries"))
    .description(
      studioText(
        "Заряд MacBook и Bluetooth-устройств. Нажмите виджет, чтобы настроить оформление.",
        "See battery levels for your MacBook and Bluetooth devices. Click to customize.")
    )
    .supportedFamilies(families)
    .contentMarginsDisabled()
    .containerBackgroundRemovable(false)
  }
}
