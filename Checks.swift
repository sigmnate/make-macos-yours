import AppKit
import WidgetKit

@main
struct StudioChecks {
  @MainActor static func main() throws {
    #if STUDIO_TESTS
      try checkNativeCharge()
      try checkPowerFeed()
      try checkAccessoryPower()
    #endif
    precondition(StudioColorCode.normalized("  #f80 ") == "FF8800")
    precondition(StudioColorCode.normalized("aF35c0") == "AF35C0")
    for bad in ["", "#A", "1234", "12345G", "##abc", "0xFFAA00", "#123456ff", "ＡＢＣ"] {
      precondition(StudioColorCode.normalized(bad) == nil)
    }
    print("PASS 3 and 6 digit HEX input and invalid values")
    let m = Studio()
    precondition(m.sample == m.items.isEmpty)
    m.draft = Settings()
    m.saved = Settings()
    precondition(CardSize.allCases.count == 5 && FaceLayout.allCases.count == 4)
    precondition(Theme.builtIn.count == 8 && StudioFonts.names.count == 34)
    precondition(StudioFonts.digitNames.count == 66 && Set(StudioFonts.digitNames).count == 66)
    var face = Style()
    precondition(face.digitFont == nil && face.cornerRadius == nil)
    for family in StudioFonts.digitNames {
      face.digitFont = family
      face.digitWeight = 500
      face.cornerRadius = 0
      let data = try JSONEncoder().encode(face)
      let decoded = try JSONDecoder().decode(Style.self, from: data).validated()
      precondition(decoded == face)
    }
    face.digitFont = "unavailable"
    precondition((try? face.validated()) == nil)
    face.digitFont = nil
    precondition((try? face.validated()) == nil)
    face.digitWeight = nil
    face.cornerRadius = -1
    precondition((try? face.validated()) == nil)
    face.cornerRadius = 41
    precondition((try? face.validated()) == nil)
    m.edit {
      $0.digitFont = "Doto"
      $0.digitWeight = 700
      $0.cornerRadius = 8
    }
    m.undo()
    precondition(m.style == Style())
    m.redo()
    precondition(m.style.digitFont == "Doto" && m.style.cornerRadius == 8)
    print("PASS 66 number fonts, square corners, history and battery compatibility")
    for f in CardSize.allCases {
      m.size = f
      for t in Theme.builtIn {
        let encoded = try JSONEncoder().encode(t.style)
        let style = try JSONDecoder().decode(Style.self, from: encoded).validated()
        precondition(style == t.style)
        m.choose(t)
        precondition(m.style == style)
      }
    }
    m.size = .medium
    let label = m.style.fontName
    m.edit { $0.fontName = "Caveat" }
    m.size = .large
    m.undo()
    precondition(m.size == .medium && m.style.fontName == label)
    m.size = .small
    m.redo()
    precondition(m.size == .medium && m.style.fontName == "Caveat")
    m.items = [PowerItem(icon: "macbook", value: 31)]
    m.sample = false
    precondition(m.preview.count == 1 && m.preview[0].value == 31)
    m.sample = true
    print("PASS real and sample devices, undo and redo across different sizes")
    m.edit { s in
      s.order = ["airpodpro.right", "macbook"]
      s.hidden = ["airpodpro.left"]
    }
    precondition(m.preview.count == 3 && m.preview.first?.icon == "airpodpro.right")
    m.allSizes()
    for size in CardSize.allCases { precondition(m.draft[size] == m.style) }
    var palette = Style()
    let computer = PowerItem(icon: "macbook", value: 100, plugged: true)
    let lowComputer = PowerItem(icon: "macbook", value: 20, plugged: true)
    let right = PowerItem(icon: "airpodpro.right", value: 12)
    palette.enableChargeColor(true)
    precondition(palette.indicatorHex(computer) == palette.chargeColor)
    palette.enableLowColor(true)
    precondition(palette.indicatorHex(lowComputer) == palette.lowColor)
    palette.useDeviceColor("123456", for: computer.icon)
    palette.useDeviceColor("987654", for: right.icon)
    precondition(palette.indicatorHex(lowComputer) == "123456")
    precondition(palette.indicatorHex(right) == "987654")
    palette.enableChargeColor(true)
    precondition(palette.indicatorHex(lowComputer) == palette.chargeColor)
    palette.useCommonColor("2196F3")
    precondition(palette.uniformColor && palette.indicatorHex(computer) == "2196F3")
    palette.useDeviceColor("FFAA33", for: computer.icon)
    precondition(palette.indicatorHex(right) == "2196F3")
    palette.enableDeviceColors(true)
    precondition(palette.indicatorHex(right) == "987654")
    let roundtrip = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(palette))
    precondition(roundtrip == palette)
    print("PASS charge, low, per-device and uniform color precedence")
    var broken = m.style
    broken.contentScale = 0
    precondition((try? broken.validated()) == nil)
    let data = try JSONEncoder().encode(m.draft)
    let restored = try JSONDecoder().decode(Settings.self, from: data)
    precondition(restored == m.draft)
    let previous = try JSONDecoder().decode(
      PowerItem.self, from: Data(#"{"icon":"macbook","value":56}"#.utf8))
    precondition(!previous.offline && !previous.plugged && previous.value == 56)
    print(
      "PASS 5 sizes, 8 themes, 34 fonts, undo/redo, ordering, validation, serialization, compatibility"
    )
  }
}

#if STUDIO_TESTS
  extension StudioChecks {
    static func checkNativeCharge() throws {
      typealias Report = NativeCharge.Report
      func devices(_ data: [[String: Any]], offline: Bool = false) throws -> Report {
        let key = offline ? "device_not_connected" : "device_connected"
        let group = [key: data.map { ["Private name": $0] }]
        let json = try JSONSerialization.data(withJSONObject: ["SPBluetoothDataType": [group]])
        return try Report(data: json)
      }
      func merge(
        _ report: Report, _ rows: [PowerItem], _ stamp: TimeInterval, _ now: TimeInterval
      ) -> [PowerItem] {
        NativeCharge.merge(
          report, accessories: [], previous: .init(rows: rows, modified: stamp), now: now)
      }
      let time: TimeInterval = 1_800_000_000
      let missing = Report()
      let earbuds = try devices([
        [
          "device_batteryLevelLeft": "90\u{00a0}%", "device_batteryLevelRight": "0%",
          "device_batteryLevelCase": "50%", "device_address": "Private address",
        ]
      ])
      let both = earbuds.items
      let caseIcon = "airpodspro.chargingcase.wireless"
      precondition(both.map(\.icon) == ["airpodpro.left", "airpodpro.right", caseIcon])
      precondition(both.map(\.value) == [90, 0, 50] && !both[1].offline)
      let encoded = String(decoding: try JSONEncoder().encode(both), as: UTF8.self)
      precondition(!encoded.contains("Private"))
      let wake = merge(missing, both, time - 28_800, time)
      precondition(
        wake.count == 3
          && wake.allSatisfy {
            $0.offline && !$0.plugged && $0.expiresAt == time + 600
          })
      let gap = merge(missing, wake, time, time + 540)
      precondition(gap == wake)
      precondition(merge(missing, gap, time + 540, time + 600).isEmpty)
      precondition(merge(missing, both, time - 86_400, time).isEmpty)
      precondition(merge(missing, both, time + 300, time).isEmpty)
      let onlyCase = try devices([["device_batteryLevelCase": "47%"]])
      let partial = merge(onlyCase, both, time, time + 1)
      precondition(
        partial.count == 3 && partial[0].value == 47 && partial[1].offline && partial[2].offline)
      let onlyRight = try devices([["device_batteryLevelRight": 38]])
      let right = merge(onlyRight, partial, time + 1, time + 2)
      precondition(
        right.count == 3 && right[0].value == 38 && !right[0].offline && !right[0].retained)
      let combined = try devices([
        [
          "device_minorType": "Headphones", "device_batteryLevelMain": "",
          "device_batteryLevelCombined": "78%",
        ]
      ])
      let grouped = merge(combined, right, time + 2, time + 3)
      precondition(grouped.map(\.icon) == ["headphones", caseIcon])
      precondition(merge(earbuds, grouped, time + 3, time + 4) == both)
      let invalid = [PowerItem(icon: "other", value: 4), PowerItem(icon: "keyboard", value: 110)]
      precondition(merge(missing, invalid, time, time + 1).isEmpty)
      let bad = try devices([
        ["device_batteryLevel": 110], ["device_batteryLevel": true], ["device_batteryLevel": "-1%"],
      ])
      precondition(bad.items.isEmpty && (try? Report(data: Data("{}".utf8))) == nil)
      let peripherals = try devices(
        ["Mouse", "Клавиатура", "Trackpad", "Remote"].map {
          ["device_minorType": $0, "device_batteryLevel": "10%"]
        }, offline: true)
      precondition(
        peripherals.items.map(\.icon) == [
          "magicmouse.fill", "keyboard", "rectangle.roundedtop", "battery.100percent",
        ])
      precondition(peripherals.items.allSatisfy(\.offline))
      let quiet = ["device_minorType": "Headphones"]
      let single = try devices([quiet], offline: true)
      let paired = merge(single, both, time, time + 100)
      precondition(
        paired.count == 3 && paired.allSatisfy { $0.offline && $0.expiresAt == time + 86_400 })
      precondition(
        merge(single, gap, time + 540, time + 550).first?.expiresAt == time - 28_800 + 86_400)
      precondition(merge(single, paired, time + 86_370, time + 86_400).isEmpty)
      precondition(merge(missing, paired, time + 100, time + 140).first?.expiresAt == time + 740)
      let ambiguous = try devices([quiet, quiet], offline: true)
      precondition(merge(ambiguous, both, time, time + 20).first?.expiresAt == time + 620)
      precondition(merge(earbuds, paired, time + 100, time + 200) == both)
      let source: [[String: Any]] = [
        [
          "Part Identifier": "Left", "Accessory Category": "Headphone",
          "Current Capacity": 22, "Is Charging": true,
        ]
      ]
      let cached = NativeCharge.merge(missing, accessories: source, previous: nil, now: time)
      precondition(cached == [PowerItem(icon: "airpodpro.left", value: 22)])
      precondition(AccessoryPower.merging(source, into: cached).first?.plugged == true)
      print(
        "PASS Bluetooth wake, expiry, partial and combined levels, privacy and live-only charging")

      let fs = FileManager.default
      let directory = fs.temporaryDirectory.appendingPathComponent(
        "StudioTests-" + UUID().uuidString)
      try fs.createDirectory(at: directory, withIntermediateDirectories: true)
      defer { try? fs.removeItem(at: directory) }
      let url = directory.appendingPathComponent("accessories.json")
      let legacy = directory.appendingPathComponent("charge.json")
      try JSONEncoder().encode(both).write(to: legacy)
      try NativeCharge.store(missing, accessories: [], at: url)
      let migrated = try PowerItem.snapshot(at: url)
      precondition(migrated.count == 3 && migrated.allSatisfy(\.retained))
      try JSONEncoder().encode(peripherals.items).write(to: legacy)
      try NativeCharge.store(earbuds, accessories: [], at: url)
      let saved = try PowerItem.snapshot(at: url)
      precondition(saved == both)
      print("PASS one-time migration, independent accessory cache and atomic replacement")
    }

    @MainActor static func checkAccessoryPower() throws {
      let icons = ["airpodpro.left", "airpodpro.right", "airpodspro.chargingcase.wireless"]
      let parts = ["Left", "Right", "Case"]
      let levels = [100, 42, 0]
      let mac = PowerItem(icon: "macbook", value: 51, plugged: true)
      let saved = try JSONDecoder().decode(
        [PowerItem].self,
        from: JSONSerialization.data(
          withJSONObject: icons.map {
            ["icon": $0, "value": 35, "offline": true, "expiresAt": 1_800_000_300] as [String: Any]
          }))
      let snapshot = [mac] + saved
      func report(_ bits: Int) -> [[String: Any]] {
        parts.indices.map { i in
          [
            "Part Identifier": parts[i], "Group Identifier": "pair",
            "Accessory Category": i == 2 ? "Audio Battery Case" : "Headphone",
            "Current Capacity": levels[i], "Max Capacity": 100,
            "Is Charging": bits & (1 << i) != 0, "Is Present": true,
          ]
        }
      }
      var style = Settings()[.small]
      precondition(style.showCharging)
      style.showOffline = false
      style.enableLowColor(true)
      style.enableChargeColor(true)
      var sources = report(0)
      let studio = Studio(readPower: { AccessoryPower.merging(sources, into: snapshot) })
      var reloads = 0
      studio.onPowerChange = { if $0 { reloads += 1 } }
      for bits in 0...7 {
        sources = Array(report(bits).reversed())
        studio.refreshPower()
        studio.refreshPower()
        let result = style.arranged(studio.items)
        precondition(reloads == bits && result.count == 4 && result[0] == mac)
        for index in parts.indices {
          let item = result[index + 1]
          let charging = bits & (1 << index) != 0
          precondition(item.icon == icons[index] && item.value == levels[index])
          precondition(item.plugged == charging && !item.offline && !item.retained)
          precondition(
            item.statusSuffix == (charging ? studioText(", заряжается", ", charging") : ""))
          let expected = charging ? style.chargeColor : index == 2 ? style.lowColor : style.ring
          precondition(style.indicatorHex(item) == expected)
        }
      }
      for item in studio.items.dropFirst() {
        style.useDeviceColor("A5002D", for: item.icon)
        precondition(style.indicatorHex(item) == "A5002D")
        style.enableChargeColor(true)
        precondition(style.indicatorHex(item) == style.chargeColor)
      }
      sources = []
      studio.refreshPower()
      precondition(
        reloads == 8 && studio.items == snapshot && style.arranged(studio.items) == [mac])
      precondition(
        studio.items.dropFirst().allSatisfy {
          !$0.plugged && $0.retained && style.indicatorHex($0) != style.chargeColor
        })
      print(
        "PASS all eight charging combinations, unchanged level, status, colors and disconnection")

      func merge(_ rows: [[String: Any]]) -> [PowerItem] {
        AccessoryPower.merging(rows, into: snapshot)
      }
      let left = report(7)[0]
      let right = report(7)[1]
      let single = merge([right])
      precondition(single[1].retained && single[2].plugged && single[3].retained)
      precondition(merge([right, right]) == snapshot)
      var other = left
      other["Group Identifier"] = "other"
      precondition(merge([other, right]) == snapshot)
      for (key, value) in [
        ("Is Present", false as Any), ("Current Capacity", -1), ("Current Capacity", 101),
        ("Max Capacity", 0), ("Accessory Category", "Mouse"), ("Part Identifier", "Unknown"),
      ] {
        var invalid = right
        invalid[key] = value
        precondition(merge([invalid]) == snapshot)
      }
      var partial = right
      partial["Is Charging"] = nil
      partial["Power Source State"] = "AC Power"
      precondition(!merge([partial])[2].plugged)
      partial["Show Charging UI"] = true
      precondition(merge([partial])[2].plugged)
      partial["Is Charging"] = false
      precondition(!merge([partial])[2].plugged)
      partial["Is Finishing Charge"] = true
      precondition(merge([partial])[2].plugged)
      let combined =
        [
          "Part Identifier": "Combined", "Current Capacity": 1, "Max Capacity": 2,
          "Is Charging": true,
        ] as [String: Any]
      let one = merge([combined])
      precondition(
        one.count == 3 && one[2].retained && one[1].icon == "airpodspro" && one[1].value == 50)
      let standalone = AccessoryPower.merging(Array(report(6).reversed()), into: [mac])
      precondition(standalone.dropFirst().map(\.icon) == icons)
      precondition(AccessoryPower.merging(report(6), into: one) == standalone)
      var nested = combined
      nested["Combined Parts"] = [report(0)[1], report(1)[0]]
      let split = merge([nested])
      precondition(split.count == 4 && split[1].plugged && !split[2].plugged && split[3].retained)
      nested["Combined Parts"] = [["Part Identifier": "Right"]]
      precondition(merge([nested]) == one)
      nested["Is Present"] = false
      precondition(merge([nested]) == snapshot)
      precondition(merge([report(6)[2]])[3].plugged)
      let reverse = AccessoryPower.merging(
        [left, right], into: [mac, saved[2], saved[1], saved[0]])
      precondition(reverse.dropFirst().map(\.icon) == icons && reverse.last?.retained == true)
      print(
        "PASS missing parts, charge hints, ambiguous groups, invalid levels and combined batteries")
    }

    @MainActor static func checkPowerFeed() throws {
      let url = PowerItem.snapshotURL
      let directory = url.deletingLastPathComponent()
      precondition(directory.lastPathComponent.hasPrefix("StudioTests-"))
      let fs = FileManager.default
      try fs.createDirectory(at: directory, withIntermediateDirectories: true)
      defer {
        do { try fs.removeItem(at: directory) } catch { fatalError(error.localizedDescription) }
      }
      let now = Date(timeIntervalSince1970: 1_800_000_000)
      func read(_ json: String, age: Double) throws -> [PowerItem] {
        try Data(json.utf8).write(to: url, options: .atomic)
        try fs.setAttributes(
          [.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: url.path)
        return try PowerItem.snapshot(at: url, now: now)
      }
      let sample =
        #"[{"icon":"macbook","value":45},{"icon":"airpodpro.right","value":38,"plugged":true}]"#
      let recent = try read(sample, age: 299)
      precondition(
        recent.count == 2 && !recent[1].retained && recent[1].plugged && !recent[1].offline)
      let noAudio = try read(
        #"[{"icon":"airpodpro.left","value":44,"offline":true,"plugged":true},{"icon":"airpodpro.right","value":33,"offline":true,"plugged":true,"expiresAt":1800000020}]"#,
        age: 1)
      precondition(noAudio[0].plugged && !noAudio[0].offline)
      precondition(noAudio[1].offline && !noAudio[1].plugged && noAudio[1].retained)
      for age in [300.0, 301, 28_800, 86_399] {
        let stale = try read(sample, age: age)
        precondition(stale.count == 1 && stale[0].icon == "airpodpro.right" && stale[0].value == 38)
        precondition(stale[0].retained && stale[0].offline && !stale[0].plugged)
        var style = Style()
        precondition(style.arranged(stale).count == 1)
        style.showOffline = false
        precondition(style.arranged(stale).isEmpty)
      }
      for age in [86400.0, -1000] {
        let obsolete = try read(sample, age: age)
        precondition(obsolete.isEmpty)
      }
      let partial = try read(
        #"[{"icon":"airpodpro.left","value":84,"expiresAt":1800000000},{"icon":"airpodpro.right","value":20,"expiresAt":1800000060},{"icon":"keyboard","value":200}]"#,
        age: 5)
      precondition(
        partial.count == 1 && partial[0].retained && partial[0].offline && partial[0].value == 20)
      let overnight = try read(
        #"[{"icon":"airpodpro.right","value":72,"offline":true,"expiresAt":1800000300}]"#,
        age: 28800)
      precondition(overnight.first?.retained == true && overnight.first?.offline == true)
      let tooLong = try read(#"[{"icon":"headphones","value":72,"expiresAt":1800090000}]"#, age: 0)
      precondition(tooLong.isEmpty)
      precondition((try? read("{", age: 0)) == nil)
      print("PASS 299s, 300s, 301s, overnight, expiry, invalid data and hidden offline readings")
      try Data("[]".utf8).write(to: url, options: .atomic)
      let model = Studio(readPower: { PowerItem.current(accessories: []) })
      model.observePower()
      model.observePower()
      var reloads = 0
      model.onPowerChange = { if $0 { reloads += 1 } }
      for value in [75, 74, 0] {
        let json = #"[{"icon":"airpodpro.right","value":\#(value),"offline":true}]"#
        try Data(json.utf8).write(to: url, options: .atomic)
        let until = Date(timeIntervalSinceNow: 2)
        while !model.items.contains(where: { $0.icon == "airpodpro.right" && $0.value == value })
          && Date() < until
        {
          RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        precondition(model.items.contains { $0.icon == "airpodpro.right" && $0.value == value })
      }
      model.refreshPower()
      precondition(reloads == 3)
      print("PASS three successive atomic file replacements and deduplicated reloads")
    }
  }
#endif
