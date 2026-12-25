import SwiftUI

typealias DigitState<Value> = SwiftUI.State<Value>

enum DigitSample: String, CaseIterable {
  case time = "12:48"
  case battery = "86%"
  case degrees = "−17°"
  case row = "0123456789"

  init(_ kind: PieceKind) {
    switch kind {
    case .time, .timer, .world, .agenda, .reminders: self = .time
    case .battery, .disk, .memory, .year: self = .battery
    case .weather: self = .degrees
    default: self = .row
    }
  }
}

struct DigitFontControl: View {
  let textFont: String
  let textWeight: Int
  let fontName: String?
  let weight: Int?
  let sample: DigitSample
  var numbersOnly = false
  let select: (String?, Int?) -> Void
  @DigitState private var presented = false

  var body: some View {
    let active = fontName ?? textFont
    let title = numbersOnly ? active : (fontName ?? studioText("Как у текста", "Match Text"))
    let range = StudioFonts.weightRange(active)
    let number = min(range.upperBound, max(range.lowerBound, weight ?? textWeight))
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(studioText("Шрифт цифр", "Number Font")).font(.headline)
        Spacer()
        if fontName != nil {
          Button(studioText("Сбросить", "Reset")) { select(nil, nil) }.buttonStyle(.link).font(
            .caption
          )
          .help(
            numbersOnly
              ? studioText("Вернуть шрифт «", "Restore font “") + textFont + studioText("»", "”")
              : studioText("Использовать шрифт текста", "Use the text font"))
        }
      }
      Button {
        presented = true
      } label: {
        HStack(spacing: 7) {
          Text(title).lineLimit(1).minimumScaleFactor(0.8)
          Spacer(minLength: 0)
          Text(verbatim: sample == .row ? "0123" : sample.rawValue)
            .font(StudioFonts.font(active, size: 21, weight: number))
            .lineLimit(1).minimumScaleFactor(0.52).frame(maxWidth: 86, alignment: .trailing)
          Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
        }.frame(height: 33).padding(.horizontal, 5).contentShape(Rectangle())
      }
      .accessibilityLabel(studioText("Шрифт цифр", "Number Font")).accessibilityValue(title)
      .help(studioText("Выбрать шрифт для чисел", "Choose a font for numbers"))
      .popover(isPresented: $presented) {
        DigitFontBrowser(
          selected: numbersOnly ? active : fontName, weight: weight ?? textWeight, sample: sample
        ) { name in
          if name != fontName {
            let limits = StudioFonts.weightRange(name)
            select(name, min(limits.upperBound, max(limits.lowerBound, textWeight)))
          }
        } done: {
          presented = false
        }
      }
      if (fontName != nil || numbersOnly) && range.lowerBound < range.upperBound {
        HStack {
          Text(studioText("Насыщенность цифр", "Number Weight"))
          Spacer()
          Text(String(number)).monospacedDigit().foregroundStyle(.secondary)
        }
        Slider(
          value: Binding(
            get: { Double(number) },
            set: { select(active, Int($0.rounded())) }
          ), in: Double(range.lowerBound)...Double(range.upperBound), step: 100
        ).controlSize(.small).accessibilityLabel(studioText("Насыщенность цифр", "Number Weight"))
      }
    }
  }
}

struct DigitFontBrowser: View {
  let selected: String?
  let weight: Int
  @DigitState var sample: DigitSample
  let select: (String) -> Void
  let done: () -> Void
  @DigitState private var search = ""
  @DigitState private var category = ""

  private struct Group: Identifiable {
    let id: String
    let names: [String]
  }

  private static let groups =
    (StudioFonts.digitGroups + [(studioText("Основные", "General"), StudioFonts.names)]).map {
      Group(id: $0.0, names: $0.1)
    }

  private var matches: [Group] {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    return Self.groups.compactMap { group in
      guard category.isEmpty || category == group.id else { return nil }
      if query.isEmpty || group.id.localizedCaseInsensitiveContains(query) { return group }
      let names = group.names.filter { $0.localizedCaseInsensitiveContains(query) }
      return names.isEmpty ? nil : Group(id: group.id, names: names)
    }
  }

  var body: some View {
    let results = matches
    VStack(spacing: 12) {
      HStack {
        Text(studioText("Шрифт цифр", "Number Font")).font(.title3.weight(.semibold))
        Text(String(results.reduce(0) { $0 + $1.names.count }))
          .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        Spacer()
        Button(studioText("Готово", "Done"), action: done).keyboardShortcut(.defaultAction)
      }
      HStack(spacing: 8) {
        TextField(studioText("Поиск шрифта", "Search fonts"), text: $search).textFieldStyle(
          .roundedBorder)
        Picker(studioText("Стиль", "Style"), selection: $category) {
          Text(studioText("Все стили", "All Styles")).tag("")
          Divider()
          ForEach(Self.groups) { group in Text(group.id).tag(group.id) }
        }.labelsHidden().frame(width: 146)
      }
      Picker(studioText("Пример", "Preview"), selection: $sample) {
        ForEach(DigitSample.allCases, id: \.self) { item in
          Text(verbatim: item.rawValue).tag(item)
        }
      }.pickerStyle(.segmented).labelsHidden()
      if results.isEmpty {
        VStack(spacing: 10) {
          Text(studioText("Шрифт не найден", "No font found")).foregroundStyle(.secondary)
          Button(studioText("Показать все", "Show All")) {
            search = ""
            category = ""
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVGrid(
              columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2),
              alignment: .leading, spacing: 7
            ) {
              ForEach(results) { group in
                Section {
                  ForEach(group.names, id: \.self) { name in
                    specimen(name).id(name)
                  }
                } header: {
                  Text(group.id).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.top, 4)
                }
              }
            }.padding(.trailing, 6)
          }
          .onAppear {
            if let selected, search.isEmpty, category.isEmpty {
              proxy.scrollTo(selected, anchor: .center)
            }
          }
        }
      }
    }.padding(16).frame(width: 414, height: 480)
  }

  private func specimen(_ name: String) -> some View {
    let active = selected == name
    return Button {
      select(name)
    } label: {
      VStack(spacing: 3) {
        Text(verbatim: sample.rawValue)
          .font(StudioFonts.font(name, size: sample == .row ? 24 : 31, weight: weight))
          .lineLimit(1).minimumScaleFactor(0.48).frame(maxWidth: .infinity, minHeight: 41)
        Text(name).font(.caption).foregroundStyle(.secondary)
          .lineLimit(1).minimumScaleFactor(0.85)
      }
      .padding(.horizontal, 9).frame(height: 74)
      .background(
        active ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.05),
        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
      )
      .overlay(alignment: .topTrailing) {
        if active {
          Image(systemName: "checkmark.circle.fill").font(.callout)
            .foregroundStyle(Color.accentColor).padding(5)
        }
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(active ? .isSelected : [])
  }
}
