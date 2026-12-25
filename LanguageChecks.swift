#if STUDIO_TESTS
  import Foundation

  @MainActor enum LanguageChecks {
    static func run() throws {
      precondition(studioPrefersRussian(["ru-RU", "en"]))
      precondition(studioPrefersRussian(["ru"]))
      precondition(!studioPrefersRussian(["de-DE", "ru", "en"]))
      precondition(!studioPrefersRussian(["en-GB", "ru-RU"]))
      precondition(!studioPrefersRussian([]))
      precondition(studioText("Русский", "English") == "English")
      precondition(ProjectEditor.presets.map(\.name) == ["Prism", "Quartz"])
      let january = StudioDate.string(
        Date(timeIntervalSince1970: 0), format: "MMMM", zone: TimeZone(secondsFromGMT: 0)!)
      precondition(january == "January")
      let labels: [[String]] = [
        CardSize.allCases.map(\.label), Slot.allCases.map(\.name), PieceKind.allCases.map(\.label),
        Panel.allCases.map(\.localizedLabel), GalleryCategory.allCases.map(\.localizedLabel),
        Theme.builtIn.map(\.title), SwitchKey.allCases.map(\.localizedLabel),
        SwitchLayout.allCases.map(\.localizedLabel), SwitchSort.allCases.map(\.localizedLabel),
        SwitchPosition.allCases.map(\.localizedLabel), SwitchTheme.allCases.map(\.localizedLabel),
        SwitchMaterial.allCases.map(\.localizedLabel), SwitchMotion.allCases.map(\.localizedLabel),
        SwitchEntranceStyle.allCases.map(\.localizedLabel),
        SwitchEntranceStyle.allCases.map(\.detail),
        GestureTarget.allCases.map(\.localizedLabel),
        SwitchGestureTrigger.allCases.map(\.localizedLabel),
        TrackpadPulse.allCases.map(\.localizedLabel),
        LauncherBinding.allCases.map(\.localizedLabel), AppCatalog.categories,
        PowerItem.sample.map(\.title), NotchModule.allCases.map(\.title),
        NotchMotion.allCases.map(\.title), NotchTypeface.allCases.map(\.title),
        NotchDesign.presets.map { $0.name },
      ]
      for group in labels {
        for text in group {
          precondition(
            !text.isEmpty && text.range(of: "[А-Яа-яЁё]", options: .regularExpression) == nil,
            "Untranslated label: \(text)")
        }
      }
      precondition(CardSize.small.label == "Small" && GalleryCategory.mine.localizedLabel == "Mine")
      precondition(
        WidgetSearch("memory").matches(.memory) && WidgetSearch("память").matches(.memory))
      precondition(WidgetSearch("countdown").matches(.countdown))
      print("PASS English widget, launcher, trackpad and switcher labels and bilingual search")

      // Decode a profile value that predates English UI, then keep its on-disk spelling.
      let decoder = JSONDecoder()
      let encoder = JSONEncoder()
      // A shortcut recorded on a Russian Mac uses the current key name without
      // rewriting the stored Russian label or transliterating typed characters.
      let chord = Data(#"{"code":49,"modifiers":1048576,"label":"Пробел"}"#.utf8)
      let shortcut = try decoder.decode(GestureShortcut.self, from: chord)
      precondition(shortcut.valid && shortcut.title == "⌘Space")
      let saved = try JSONSerialization.jsonObject(with: encoder.encode(shortcut)) as? [String: Any]
      precondition(saved?["label"] as? String == "Пробел")
      let letter = Data(#"{"code":40,"modifiers":1048576,"label":"Л"}"#.utf8)
      let recorded = try decoder.decode(GestureShortcut.self, from: letter)
      precondition(recorded.title == "⌘Л")
      print("PASS primary language, English presets and localized recorded shortcuts")

      let legacy = Data(#""Показать рабочий стол""#.utf8)
      let gesture = try decoder.decode(GestureTarget.self, from: legacy)
      precondition(gesture == .desktop && gesture.localizedLabel == "Show Desktop")
      let encoded = try encoder.encode(gesture)
      precondition(encoded == legacy)

      var options = SwitchOptions()
      options.key = .optionSpace
      options.chooseEntrance(.glassFocus)
      options.entrance.duration = 0.37
      options.chooseEntrance(.particles)
      let data = try encoder.encode(options)
      let restored = try decoder.decode(SwitchOptions.self, from: data)
      precondition(restored.key.rawValue == "⌥ Пробел" && restored.key.localizedLabel == "⌥ Space")
      precondition(restored.entrance.style == .particles)
      precondition(String(decoding: data, as: UTF8.self).contains("Liquid Glass + Фокус"))
      precondition(restored.effect(.glassFocus).duration == 0.37)
      precondition(restored.effect(.glassFocus).style.localizedLabel == "Liquid Glass + Focus")
      print("PASS language-independent gesture, shortcut and effect profile identifiers")
    }
  }
#endif
