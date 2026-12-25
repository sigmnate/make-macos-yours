import Foundation

// Host only. WidgetKit reads the small cache and never starts a subprocess.
enum NativeCharge {
  private static let sides: Set<String> = ["airpodpro.left", "airpodpro.right"]
  private static let combined: Set<String> = ["airpodspro", "headphones"]
  private static let audio = sides.union(combined).union(["airpodspro.chargingcase.wireless"])
  private static let supported = audio.union([
    "keyboard", "magicmouse.fill", "rectangle.roundedtop", "battery.100percent",
  ])

  struct Report {
    private(set) var items: [PowerItem] = []
    private var headsets = 0
    private var connectedHeadset = false
    var onePairedHeadset: Bool { headsets == 1 && !connectedHeadset }

    init() {}

    init(data: Data) throws {
      guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
        let groups = object["SPBluetoothDataType"] as? [[String: Any]]
      else { throw CocoaError(.fileReadCorruptFile) }
      for key in ["device_connected", "device_not_connected"] {
        let offline = key == "device_not_connected"
        for group in groups {
          guard let devices = group[key] as? [[String: Any]] else { continue }
          for device in devices {
            guard let (name, raw) = device.first, let info = raw as? [String: Any] else { continue }
            let type = (name + " " + (info["device_minorType"] as? String ?? "")).lowercased()
            let symbol = Self.icon(for: type)
            if combined.contains(symbol) {
              headsets += 1
              if !offline { connectedHeadset = true }
            }
            func add(_ value: Int?, _ icon: String) {
              if let value, items.count < 16 {
                items.append(PowerItem(icon: icon, value: value, offline: offline))
              }
            }
            let left = Self.level(info["device_batteryLevelLeft"])
            let right = Self.level(info["device_batteryLevelRight"])
            if left != nil || right != nil {
              add(left, "airpodpro.left")
              add(right, "airpodpro.right")
            } else {
              let value =
                Self.level(info["device_batteryLevelMain"])
                ?? Self.level(info["device_batteryLevel"])
                ?? Self.level(info["device_batteryLevelCombined"])
              add(value, symbol)
            }
            add(Self.level(info["device_batteryLevelCase"]), "airpodspro.chargingcase.wireless")
          }
        }
      }
    }

    private static func icon(for text: String) -> String {
      if text.contains("airpods") { return "airpodspro" }
      if text.contains("headphone") || text.contains("headset") || text.contains("наушник") {
        return "headphones"
      }
      if text.contains("keyboard") || text.contains("клавиатур") { return "keyboard" }
      if text.contains("mouse") || text.contains("мыш") { return "magicmouse.fill" }
      if text.contains("trackpad") || text.contains("трекпад") { return "rectangle.roundedtop" }
      return "battery.100percent"
    }

    private static func level(_ raw: Any?) -> Int? {
      guard let raw, raw is String || raw is NSNumber else { return nil }
      if let n = raw as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
      var text = String(describing: raw).trimmingCharacters(in: .whitespacesAndNewlines)
      if text.last == "%" {
        text.removeLast()
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
      }
      guard text.utf8.count <= 3, text.utf8.allSatisfy({ (48...57).contains($0) }),
        let level = Int(text), level <= 100
      else { return nil }
      return level
    }
  }

  // Only store levels. A charging badge always requires live IOKit evidence.
  static func merge(
    _ report: Report, accessories: [[String: Any]], previous: PowerItem.Snapshot?,
    now: TimeInterval
  ) -> [PowerItem] {
    var items = AccessoryPower.merging(accessories, into: report.items).map {
      PowerItem(icon: $0.icon, value: $0.value, offline: $0.offline)
    }
    guard let previous, now - previous.modified < 86400, previous.modified - now < 300
    else { return Array(items.prefix(16)) }
    var present = Set(items.map(\.icon))
    let paired = present.isDisjoint(with: audio) && report.onePairedHeadset
    if !present.isDisjoint(with: sides) {
      present.formUnion(combined)
    } else if !present.isDisjoint(with: combined) {
      present.formUnion(sides.union(combined))
    }
    for old in previous.rows.prefix(16) {
      guard items.count < 16, supported.contains(old.icon), !present.contains(old.icon),
        (0...100).contains(old.value), old.expiresAt.map({ $0 > now }) ?? true
      else { continue }
      let observed = min(now, previous.modified, old.observedAt ?? previous.modified)
      let bound = observed + 86400
      let expires =
        paired && audio.contains(old.icon)
        ? bound : min(bound, old.expiresAt ?? now + 600, now + 600)
      guard expires > now else { continue }
      items.append(old.lastKnown(at: observed, until: expires))
      present.insert(old.icon)
    }
    return Array(items.prefix(16))
  }

  static func read() throws -> Report {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
    process.arguments = ["SPBluetoothDataType", "-json", "-timeout", "8"]
    process.qualityOfService = .utility
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    defer {
      pipe.fileHandleForReading.closeFile()
      if process.isRunning { process.terminate() }
    }
    var data = Data()
    while let part = try pipe.fileHandleForReading.read(upToCount: 65_536), !part.isEmpty {
      guard data.count + part.count <= 4 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
      data.append(part)
    }
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
    return try Report(data: data)
  }

  static func store(
    _ report: Report, accessories: [[String: Any]], at url: URL,
    now: Date = Date()
  ) throws {
    let folder = url.deletingLastPathComponent()
    let fs = FileManager.default
    let exists = fs.fileExists(atPath: url.path)
    let previousURL = exists ? url : folder.appendingPathComponent("charge.json")
    var previous: PowerItem.Snapshot?
    if fs.fileExists(atPath: previousURL.path) {
      do {
        previous = try PowerItem.loadSnapshot(at: previousURL, now: now)
      } catch is DecodingError {
        NSLog("Studio: discarded malformed accessory cache")
      }
    }
    let rows = merge(
      report, accessories: accessories, previous: previous,
      now: now.timeIntervalSince1970)
    if exists, let previous, previous.rows == rows,
      rows.isEmpty || now.timeIntervalSince1970 - previous.modified < 120
    {
      return
    }
    try fs.createDirectory(at: folder, withIntermediateDirectories: true)
    try JSONEncoder().encode(rows).write(to: url, options: .atomic)
  }

  @MainActor private static var refreshing = false

  @MainActor static func refresh(completion: (@MainActor () -> Void)? = nil) {
    guard !refreshing else { return }
    refreshing = true
    Task {
      defer { refreshing = false }
      await Task.detached(priority: .utility) {
        let report: Report
        do { report = try read() } catch {
          NSLog("Studio: Bluetooth report unavailable (%d)", (error as NSError).code)
          report = Report()
        }
        do {
          try store(report, accessories: AccessoryPower.read(), at: PowerItem.snapshotURL)
        } catch {
          NSLog("Studio: accessory cache unavailable (%d)", (error as NSError).code)
        }
      }.value
      completion?()
    }
  }
}
