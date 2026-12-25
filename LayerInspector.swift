import SwiftUI

// Use the property wrapper directly when Command Line Tools omit SwiftUIMacros.
private typealias InspectorState<Value> = SwiftUI.State<Value>

struct LayerInspector: View {
  @Binding var p: Piece
  let choosePhoto: () -> Void
  @FocusState private var addressFocused: Bool
  @InspectorState private var chooseFont = false
  @InspectorState private var chooseZone = false
  @InspectorState private var chooseSymbol = false

  private var plainText: Bool { [.text, .date, .time].contains(p.kind) }
  private var hasType: Bool { ![.photo, .shape, .symbol, .progress].contains(p.kind) }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      content
      if p.kind != .photo {
        Divider()
        colors
      }
      if hasType {
        Divider()
        if p.showsNumberFont {
          DigitFontControl(
            textFont: p.font, textWeight: p.weight, fontName: p.digitFont, weight: p.digitWeight,
            sample: DigitSample(p.kind), numbersOnly: p.numbersOnly
          ) { family, weight in
            var copy = p
            copy.digitFont = family
            copy.digitWeight = weight
            p = copy
          }
        }
        typography
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .id(p.id)
  }

  @ViewBuilder private var content: some View {
    switch p.kind {
    case .text:
      TextField(studioText("Введите текст", "Enter text"), text: contentText, axis: .vertical)
        .lineLimit(3...8).textFieldStyle(.roundedBorder)
    case .symbol:
      Button {
        chooseSymbol = true
      } label: {
        HStack {
          Image(systemName: p.text).font(.title2).frame(width: 30)
          Text(p.text).lineLimit(1).truncationMode(.middle)
          Spacer(minLength: 4)
          Image(systemName: "square.grid.2x2").foregroundStyle(.secondary)
        }.padding(.horizontal, 7).frame(height: 34)
      }
      .help(studioText("Выбрать символ SF Symbols", "Choose SF Symbol"))
      .popover(isPresented: $chooseSymbol) {
        SymbolCatalog(selected: p.text) { value in
          p.text = value
          chooseSymbol = false
        }
      }
    case .photo:
      HStack {
        Button(action: choosePhoto) {
          Label(
            p.image == nil
              ? studioText("Выбрать фото…", "Choose Photo…")
              : studioText("Заменить фото…", "Replace Photo…"),
            systemImage: "photo")
        }
        if p.image != nil {
          Spacer()
          Button(studioText("Сбросить", "Reset")) { p.image = nil }.buttonStyle(.link)
            .help(studioText("Вернуть стандартные обои", "Restore Default Wallpaper"))
        }
      }
      options(
        studioText("Масштаб", "Scale"),
        [studioText("Заполнить", "Fill"), studioText("Вписать", "Fit")], segmented: true)
      turnCorners
    case .shape:
      options(
        studioText("Фигура", "Shape"),
        [studioText("Прямоугольник", "Rectangle"), studioText("Эллипс", "Ellipse")],
        segmented: true)
      if p.option == 0 { turnCorners }
      slider(studioText("Обводка", "Border"), $p.line, 0...20, 0.5)
    case .progress:
      slider(studioText("Заполнение", "Fill"), $p.value, 0...100, 1, unit: "%")
    case .link:
      captionField(studioText("Подпись ссылки", "Link Label"))
      TextField("https://", text: contentText).textFieldStyle(.roundedBorder)
        .autocorrectionDisabled().accessibilityLabel(studioText("Адрес сайта", "Website Address"))
        .focused($addressFocused)
        .onReceive(NotificationCenter.default.publisher(for: .editLayerAddress)) { event in
          if event.object as? UUID == p.id { addressFocused = true }
        }
      if p.url == nil {
        Label(
          studioText(
            "Введите адрес сайта с https:// без логина и пароля.",
            "Enter an https:// address without a username or password."),
          systemImage: "exclamationmark.triangle"
        )
        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
      } else {
        hint(
          studioText(
            "На малом виджете первая ссылка открывается при нажатии на всю карточку.",
            "On small widgets, clicking anywhere on the card opens the first link."))
      }
      turnCorners
    case .checklist:
      TaskListEditor(text: contentText)
    case .time, .date:
      options(
        studioText("Формат", "Format"),
        p.kind == .time
          ? [
            studioText("24 часа", "24-Hour"), studioText("12 часов", "12-Hour"),
            studioText("С часовым поясом", "With Time Zone"),
          ]
          : [
            studioText("День и месяц", "Day and Month"), studioText("День недели", "Weekday"),
            studioText("Число", "Day"),
            studioText("День недели и дата", "Weekday and Date"),
            studioText("Месяц и год", "Month and Year"),
            studioText("ДД.ММ.ГГГГ", "DD.MM.YYYY"), studioText("Полная дата", "Full Date"),
            studioText("Краткий день недели", "Short Weekday"), studioText("Год", "Year"),
          ])
      timeZone
    case .calendar, .world, .year, .dial:
      timeZone
      if p.kind != .dial {
        captionField(
          p.kind == .world
            ? studioText("Название города", "City Name")
            : studioText("Свой заголовок", "Custom Title")
        )
      }
    case .timer:
      captionField(studioText("Название таймера", "Timer Name"))
      DatePicker(
        studioText("До", "Until"), selection: $p.target,
        displayedComponents: [.date, .hourAndMinute])
      HStack {
        ForEach([5, 15, 25, 60], id: \.self) { minutes in
          Button(studioText("\(minutes) мин", "\(minutes) min")) {
            p.target = Date().addingTimeInterval(Double(minutes * 60))
          }
          .controlSize(.small).help(studioText("Отсчитать от текущего времени", "Count from Now"))
        }
      }
      hint(
        studioText(
          "Задайте время окончания. Виджет показывает обратный отсчёт без сигнала.",
          "Set an end time for a silent countdown."))
    case .countdown:
      captionField(studioText("Название события", "Event Name"))
      DatePicker(studioText("Дата", "Date"), selection: $p.target, displayedComponents: .date)
        .environment(\.timeZone, TimeZone(identifier: p.zone) ?? .current)
      timeZone
    case .battery, .memory, .disk:
      captionField(studioText("Свой заголовок", "Custom Title"))
    case .weather:
      ForecastSetup(place: $p.place)
      if p.place != nil { captionField(studioText("Своё название города", "Custom City Name")) }
    case .agenda, .reminders:
      ScheduleSetup(kind: p.kind)
    }
  }

  private var contentText: Binding<String> {
    Binding(
      get: { p.text },
      set: { value in
        guard value.utf8.count <= 16_000 else { return }
        p.text = value
      })
  }

  private func captionField(_ placeholder: String) -> some View {
    TextField(
      placeholder, text: Binding(get: { p.title }, set: { p.title = String($0.prefix(160)) })
    )
    .textFieldStyle(.roundedBorder)
  }

  private func hint(_ text: String) -> some View {
    Text(text).font(.caption).foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var turnCorners: some View {
    slider(studioText("Скругление", "Rounding"), $p.corner, 0...100, 1)
  }

  @ViewBuilder private func options(_ label: String, _ values: [String], segmented: Bool = false)
    -> some View
  {
    let picker = Picker(label, selection: $p.option) {
      ForEach(values.indices, id: \.self) { i in Text(values[i]).tag(i) }
    }
    if segmented {
      picker.labelsHidden().pickerStyle(.segmented)
    } else {
      picker.pickerStyle(.menu)
    }
  }

  private var timeZone: some View {
    Button {
      chooseZone = true
    } label: {
      HStack(spacing: 7) {
        Image(systemName: "globe")
        Text(ZoneChoices.name(p.zone)).lineLimit(1).truncationMode(.tail)
        Spacer(minLength: 2)
        Image(systemName: "chevron.up.chevron.down").font(.caption)
      }.padding(.horizontal, 3).frame(minHeight: 23)
    }
    .accessibilityLabel(studioText("Часовой пояс", "Time Zone")).accessibilityValue(
      ZoneChoices.name(p.zone)
    )
    .popover(isPresented: $chooseZone) {
      ZoneChoices(selected: p.zone) { zone in
        var next = p
        if next.kind == .world && (next.title.isEmpty || next.title == ZoneChoices.name(next.zone))
        {
          next.title = ZoneChoices.name(zone)
        }
        if next.kind == .countdown {
          var calendar = Calendar(identifier: .gregorian)
          calendar.timeZone = TimeZone(identifier: p.zone) ?? .current
          let day = calendar.dateComponents([.year, .month, .day], from: next.target)
          calendar.timeZone = TimeZone(identifier: zone) ?? .current
          next.target = calendar.date(from: day) ?? next.target
        }
        next.zone = zone
        p = next
        chooseZone = false
      }
    }
  }

  private var colors: some View {
    VStack(alignment: .leading, spacing: 8) {
      switch p.kind {
      case .shape:
        TintRow(label: studioText("Заливка", "Fill"), hex: $p.color)
        if p.line > 0 { TintRow(label: studioText("Контур", "Outline"), hex: $p.accent) }
      case .progress:
        TintRow(label: studioText("Полоса", "Bar"), hex: $p.accent)
        TintRow(label: studioText("Шкала", "Gauge"), hex: $p.color)
      case .symbol:
        TintRow(label: studioText("Цвет символа", "Symbol Color"), hex: $p.color)
      case .dial:
        TintRow(label: studioText("Циферблат", "Clock Face"), hex: $p.color)
        TintRow(label: studioText("Минутная стрелка", "Minute Hand"), hex: $p.accent)
      default:
        TintRow(label: studioText("Цвет текста", "Text Color"), hex: $p.color)
        if !plainText {
          TintRow(
            label: p.kind == .link
              ? studioText("Фон кнопки", "Button Background") : studioText("Акцент", "Accent"),
            hex: $p.accent)
        }
      }
    }
  }

  private var typography: some View {
    VStack(alignment: .leading, spacing: 12) {
      if !p.numbersOnly {
        Text(studioText("Шрифт текста", "Text Font")).font(.headline)
        Button {
          chooseFont = true
        } label: {
          HStack {
            Text(p.font).font(StudioFonts.font(p.font, size: 16, weight: p.weight))
              .lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 6)
            Image(systemName: "chevron.up.chevron.down").font(.caption)
          }.frame(height: 28).padding(.horizontal, 5)
        }
        .popover(isPresented: $chooseFont) {
          FontChoices(selected: p.font, weight: p.weight) { name in
            let limits = StudioFonts.weightRange(name)
            var copy = p
            copy.font = name
            copy.weight = max(limits.lowerBound, min(limits.upperBound, copy.weight))
            p = copy
            chooseFont = false
          }
        }
        let limits = StudioFonts.weightRange(p.font)
        let weight = Binding<Double>(get: { Double(p.weight) }, set: { p.weight = Int($0) })
        slider(
          studioText("Насыщенность текста", "Text Weight"), weight,
          Double(limits.lowerBound)...Double(limits.upperBound), 100,
          unit: ""
        )
      }
      if plainText || p.kind == .link {
        slider(studioText("Размер", "Size"), $p.fontSize, 1...200, 1)
      } else {
        let magnification = Binding<Double>(
          get: { p.fontSize * 100 / 24 }, set: { p.fontSize = $0 * 24 / 100 })
        slider(
          p.numbersOnly
            ? studioText("Масштаб цифр", "Number Scale")
            : studioText("Масштаб текста", "Text Scale"),
          magnification,
          p.kind == .weather ? 65...135 : 60...180, 5, unit: "%")
      }
      if plainText {
        slider(studioText("Межбуквенный интервал", "Character Spacing"), $p.tracking, -5...20, 0.5)
        Picker(studioText("Выравнивание", "Alignment"), selection: $p.alignment) {
          Image(systemName: "text.alignleft").accessibilityLabel(studioText("Слева", "Left")).tag(
            -1)
          Image(systemName: "text.aligncenter").accessibilityLabel(
            studioText("По центру", "Center")
          ).tag(0)
          Image(systemName: "text.alignright").accessibilityLabel(studioText("Справа", "Right"))
            .tag(1)
        }.labelsHidden().pickerStyle(.segmented)
      }
    }
  }

  private func slider(
    _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double,
    unit: String = studioText(" пт", " pt")
  ) -> some View {
    let number = Binding<Double>(
      get: { min(range.upperBound, max(range.lowerBound, value.wrappedValue)) },
      set: { number in
        let rounded = range.lowerBound + ((number - range.lowerBound) / step).rounded() * step
        value.wrappedValue = min(range.upperBound, max(range.lowerBound, rounded))
      })
    return VStack(spacing: 4) {
      HStack(spacing: 4) {
        Text(title).lineLimit(1).minimumScaleFactor(0.85)
        Spacer(minLength: 2)
        Text(number.wrappedValue.formatted(.number.precision(.fractionLength(0...1))) + unit)
          .monospacedDigit().foregroundStyle(.secondary)
        Stepper(title, value: number, in: range, step: step).labelsHidden().controlSize(.mini)
      }
      Slider(value: number, in: range).controlSize(.small).accessibilityLabel(title)
    }
  }
}

private struct FontChoices: View {
  let selected: String
  let weight: Int
  let pick: (String) -> Void
  @InspectorState private var search = ""
  var body: some View {
    VStack(spacing: 8) {
      TextField(studioText("Поиск шрифта", "Search fonts"), text: $search).textFieldStyle(
        .roundedBorder)
      let matches = StudioFonts.names.filter {
        search.isEmpty || $0.localizedCaseInsensitiveContains(search)
      }
      ScrollView {
        LazyVStack(spacing: 2) {
          if matches.isEmpty {
            Text(studioText("Шрифт не найден", "No font found")).foregroundStyle(.secondary)
              .padding()
          }
          ForEach(matches, id: \.self) { name in
            Button {
              pick(name)
            } label: {
              HStack {
                Text(name).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 3)
                Text(studioText("Ая 42", "Aa 42"))
              }
              .font(StudioFonts.font(name, size: 16, weight: weight))
              .padding(9).contentShape(Rectangle())
              .background(
                name == selected ? Color.accentColor.opacity(0.15) : .clear,
                in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain)
          }
        }
      }
    }.padding(12).frame(width: 312, height: 390)
  }
}

private struct ZoneChoices: View {
  let selected: String
  let pick: (String) -> Void
  @InspectorState private var search = ""

  private struct Choice: Identifiable {
    let id: String
    let name: String
  }
  private static let all: [Choice] = {
    let f = DateFormatter()
    f.dateFormat = "VVV"
    f.locale = Locale(identifier: studioText("ru_RU", "en_US"))
    let now = Date()
    let cities = TimeZone.knownTimeZoneIdentifiers.map { zone in
      f.timeZone = TimeZone(identifier: zone)
      let name = f.string(from: now)
      return Choice(
        id: zone,
        name: name.caseInsensitiveCompare(studioText("Неизвестный город", "Unknown City"))
          == .orderedSame
          ? zone : name)
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    return [Choice(id: "", name: studioText("Местное время", "Local Time"))] + cities
  }()

  static func name(_ id: String) -> String { all.first { $0.id == id }?.name ?? id }

  var body: some View {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let choices = Self.all.filter {
      query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
        || $0.id.localizedCaseInsensitiveContains(query)
    }
    VStack(spacing: 8) {
      TextField(studioText("Город или часовой пояс", "City or time zone"), text: $search)
        .textFieldStyle(
          .roundedBorder)
      ScrollView {
        LazyVStack(spacing: 2) {
          if choices.isEmpty {
            Text(studioText("Нет совпадений", "No matches")).foregroundStyle(.secondary).padding()
          }
          ForEach(choices) { choice in
            Button {
              pick(choice.id)
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text(choice.name).fontWeight(.medium)
                  Text(choice.id.isEmpty ? TimeZone.current.identifier : choice.id).font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                if selected == choice.id {
                  Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                }
              }
              .padding(8).contentShape(Rectangle())
              .background(
                selected == choice.id ? Color.accentColor.opacity(0.13) : .clear,
                in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain)
          }
        }
      }
    }.padding(12).frame(width: 306, height: 390)
  }
}

private struct SymbolCatalog: View {
  let selected: String
  let pick: (String) -> Void
  @InspectorState private var search = ""
  private static let groups = [
    (
      studioText("Избранное", "Favorites"),
      "heart.fill star.fill bookmark.fill flag.fill bell.fill pin.fill tag.fill gift.fill crown.fill trophy.fill medal.fill diamond.fill balloon.fill"
    ),
    (
      studioText("Дата и время", "Date & Time"),
      "calendar calendar.circle.fill calendar.badge.clock clock.fill clock.badge.checkmark.fill alarm.fill timer hourglass stopwatch.fill deskclock.fill"
    ),
    (
      studioText("Погода и природа", "Weather & Nature"),
      "sun.max.fill moon.fill cloud.fill cloud.sun.fill cloud.rain.fill cloud.snow.fill rainbow snowflake wind sunrise.fill sunset.fill drop.fill leaf.fill tree.fill mountain.2.fill flower.fill pawprint.fill bird.fill"
    ),
    (
      studioText("Техника", "Devices"),
      "macbook display laptopcomputer macmini.fill desktopcomputer tv.fill iphone ipad airpodspro applewatch headphones camera.fill keyboard.fill printer.fill cpu memorychip internaldrive.fill battery.100percent wifi antenna.radiowaves.left.and.right"
    ),
    (
      studioText("Связь", "Communication"),
      "phone.fill message.fill bubble.left.fill envelope.fill paperplane.fill person.fill person.2.fill person.crop.circle.fill at link video.fill globe network safari.fill"
    ),
    (
      studioText("Дела и учёба", "Work & Study"),
      "book.fill books.vertical.fill graduationcap.fill briefcase.fill folder.fill doc.fill note.text checklist list.bullet clipboard.fill paperclip pencil highlighter pen.tip magnifyingglass chart.bar.fill chart.pie.fill"
    ),
    (
      studioText("Дом и отдых", "Home & Leisure"),
      "house.fill bed.double.fill sofa.fill chair.fill lightbulb.fill cup.and.saucer.fill mug.fill fork.knife cart.fill bag.fill creditcard.fill banknote.fill wallet.pass.fill birthday.cake.fill"
    ),
    (
      studioText("Дорога", "Travel"),
      "location.fill mappin map.fill signpost.right.fill car.fill bus.fill tram.fill bicycle airplane ferry.fill sailboat.fill suitcase.fill"
    ),
    (
      studioText("Музыка и спорт", "Music & Sports"),
      "music.note music.note.list music.mic play.fill pause.fill forward.fill speaker.wave.3.fill guitar.fill piano gamecontroller.fill film.fill photo.fill figure.walk figure.run figure.yoga dumbbell.fill heart.text.square.fill"
    ),
    (
      studioText("Управление", "Controls"),
      "checkmark checkmark.circle.fill xmark.circle.fill plus.circle.fill minus.circle.fill arrow.up.right arrow.right arrow.clockwise arrow.down.to.line gearshape.fill lock.fill lock.open.fill key.fill shield.fill eye.fill info.circle.fill questionmark.circle.fill"
    ),
  ]
  private static let keywords = [
    "серд": "heart", "звезд": "star", "звёзд": "star", "закладка": "bookmark", "флаг": "flag",
    "колокол": "bell", "подар": "gift", "календар": "calendar", "час": "clock", "таймер": "timer",
    "солн": "sun", "луна": "moon", "облак": "cloud", "снег": "snow", "вода": "drop",
    "телефон": "phone", "телевизор": "tv", "наушник": "headphones", "заряд": "battery",
    "батарея": "battery", "ноутбук": "macbook", "камера": "camera", "письмо": "envelope",
    "человек": "person", "ссылка": "link", "книга": "book", "папка": "folder", "замет": "note",
    "список": "checklist", "дом": "house", "кофе": "cup", "кружка": "mug", "машина": "car",
    "самол": "airplane", "карта": "map", "музык": "music", "фото": "photo", "замок": "lock",
    "стрел": "arrow", "галоч": "checkmark", "настрой": "gearshape", "лупа": "magnifyingglass",
  ]
  private static let symbols = groups.map { title, names in
    (
      title,
      names.split(separator: " ").map(String.init).filter {
        NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil
      }
    )
  }

  var body: some View {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let alternatives = Self.keywords.compactMap {
      query.hasPrefix($0.key) || $0.key.hasPrefix(query) ? $0.value : nil
    }
    let choices = Self.symbols.map { title, names in
      (
        title,
        names.filter {
          name in
          query.isEmpty || title.localizedCaseInsensitiveContains(query) || name.contains(query)
            || alternatives.contains(where: { name.contains($0) })
        }
      )
    }.filter { !$0.1.isEmpty }
    VStack(alignment: .leading, spacing: 10) {
      Text("SF Symbols").font(.headline)
      TextField(
        studioText("Например, «сердце» или heart.fill", "Try “heart” or heart.fill"), text: $search
      )
      .textFieldStyle(.roundedBorder)
      .autocorrectionDisabled()
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 9) {
          if !query.isEmpty && query.count < 100
            && !choices.contains(where: { $0.1.contains(query) })
            && NSImage(systemSymbolName: query, accessibilityDescription: nil) != nil
          {
            tile(query)
          } else if choices.isEmpty {
            Text(
              studioText(
                "Совпадений нет. Попробуйте точное имя из SF Symbols.",
                "No matches. Try the exact SF Symbols name.")
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
          ForEach(choices.indices, id: \.self) { i in
            Text(choices[i].0).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(37)), count: 7), spacing: 4) {
              ForEach(choices[i].1, id: \.self) { name in tile(name) }
            }
          }
        }
      }
    }.padding(14).frame(width: 352, height: 400)
  }

  private func tile(_ name: String) -> some View {
    Button {
      pick(name)
    } label: {
      Image(systemName: name).font(.system(size: 19, weight: .medium))
        .frame(width: 37, height: 35)
        .background(
          selected == name ? Color.accentColor : Color.primary.opacity(0.055),
          in: RoundedRectangle(cornerRadius: 8)
        )
        .foregroundStyle(selected == name ? Color.white : Color.primary)
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(name).help(name)
  }
}

private struct TaskListEditor: View {
  @Binding var text: String
  @InspectorState private var newTask = ""
  @InspectorState private var raw = false

  private var rows: [String] {
    text.isEmpty ? [] : text.components(separatedBy: "\n")
  }

  private func split(_ row: String) -> (Bool, String) {
    var content = row.drop(while: { $0.isWhitespace })
    if content.hasPrefix("- ") { content.removeFirst(2) }
    let flag = content.prefix(3).lowercased()
    if flag == "[x]" || flag == "[ ]" {
      content = content.dropFirst(3).drop(while: { $0.isWhitespace })
    }
    return (flag == "[x]", String(content))
  }

  private func state(_ index: Int) -> (Bool, String) {
    let values = rows
    guard values.indices.contains(index) else { return (false, "") }
    return split(values[index])
  }

  private func replace(_ index: Int, checked: Bool, name: String) {
    var values = rows
    guard values.indices.contains(index) else { return }
    values[index] = (checked ? "[x] " : "[ ] ") + name
    text = values.joined(separator: "\n")
  }

  private func append() {
    let name = newTask.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return }
    let updated = (rows + [name]).joined(separator: "\n")
    guard updated.utf8.count <= 16_000 else { return }
    text = updated
    newTask = ""
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(studioText("Задачи", "Tasks")).font(.headline)
        Spacer()
        if rows.count <= 60 {
          Button(
            raw ? studioText("По пунктам", "Checklist") : studioText("Сплошной текст", "Plain Text")
          ) {
            raw.toggle()
          }.buttonStyle(.link)
        }
      }
      if raw || rows.count > 60 {
        TextField(
          studioText("Каждая задача с новой строки", "One task per line"), text: $text,
          axis: .vertical
        )
        .lineLimit(4...9).textFieldStyle(.roundedBorder)
        Text(
          studioText(
            "Для выполненных задач добавьте [x] в начале строки.", "Start completed tasks with [x]."
          )
        )
        .font(.caption).foregroundStyle(.secondary)
      } else {
        ForEach(rows.indices, id: \.self) { i in
          HStack(spacing: 6) {
            Toggle(
              studioText("Выполнено", "Completed"),
              isOn: Binding(
                get: { state(i).0 }, set: { replace(i, checked: $0, name: state(i).1) })
            )
            .toggleStyle(.checkbox).labelsHidden()
            TextField(
              studioText("Задача", "Task"),
              text: Binding(
                get: { state(i).1 }, set: { replace(i, checked: state(i).0, name: $0) })
            )
            .textFieldStyle(.roundedBorder)
            Button {
              var items = rows
              guard items.indices.contains(i) else { return }
              items.remove(at: i)
              text = items.joined(separator: "\n")
            } label: {
              Image(systemName: "minus.circle").foregroundStyle(.secondary)
            }.buttonStyle(.plain).help(studioText("Удалить задачу", "Delete Task"))
          }
        }
        HStack(spacing: 6) {
          TextField(studioText("Новая задача", "New Task"), text: $newTask).textFieldStyle(
            .roundedBorder
          )
          .onSubmit(append)
          Button(action: append) { Image(systemName: "plus") }
            .disabled(newTask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .help(studioText("Добавить задачу", "Add Task"))
        }
      }
    }
  }
}
