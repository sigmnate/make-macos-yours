import Darwin
import Foundation
import IOKit.ps

struct PowerItem: Codable, Equatable, Sendable {
  let icon: String
  let value: Int

  var plugged = false
  var offline = false
  private(set) var expiresAt: TimeInterval?
  private(set) var observedAt: TimeInterval?
  var retained: Bool { expiresAt != nil }

  var statusSuffix: String {
    if plugged && !retained {
      return icon == "macbook"
        ? studioText(", питание от сети", ", on AC power")
        : studioText(", заряжается", ", charging")
    }
    return retained || offline
      ? studioText(", последний известный заряд", ", last known charge") : ""
  }

  init(icon: String, value: Int, plugged: Bool = false, offline: Bool = false) {
    self.icon = icon
    self.value = value
    self.plugged = plugged
    self.offline = offline
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    icon = try c.decode(String.self, forKey: .icon)
    value = try c.decode(Int.self, forKey: .value)
    plugged = try c.decodeIfPresent(Bool.self, forKey: .plugged) ?? false
    offline = try c.decodeIfPresent(Bool.self, forKey: .offline) ?? false
    expiresAt = try c.decodeIfPresent(TimeInterval.self, forKey: .expiresAt)
    observedAt = try c.decodeIfPresent(TimeInterval.self, forKey: .observedAt)
  }

  func lastKnown(at time: TimeInterval, until expiry: TimeInterval) -> Self {
    var item = PowerItem(icon: icon, value: value, offline: true)
    item.observedAt = time
    item.expiresAt = expiry
    return item
  }

  static let sample = [
    PowerItem(icon: "macbook", value: 86, plugged: true),
    PowerItem(icon: "airpodpro.left", value: 72),
    PowerItem(icon: "airpodpro.right", value: 64),
    PowerItem(icon: "airpodspro.chargingcase.wireless", value: 18),
  ]

  var title: String {
    switch icon {
    case "macbook": return "MacBook"
    case "airpodpro.left": return studioText("Левый наушник", "Left earbud")
    case "airpodpro.right": return studioText("Правый наушник", "Right earbud")
    case "airpodspro.chargingcase.wireless": return studioText("Футляр", "Case")
    case "airpodspro", "headphones": return studioText("Наушники", "Headphones")
    case "keyboard": return studioText("Клавиатура", "Keyboard")
    case "magicmouse.fill": return studioText("Мышь", "Mouse")
    case "rectangle.roundedtop": return studioText("Трекпад", "Trackpad")
    default: return studioText("Устройство", "Device")
    }
  }

  static let snapshotURL = Settings.url.deletingLastPathComponent()
    .appendingPathComponent("accessories.json")

  struct Snapshot {
    let rows: [PowerItem]
    let modified: TimeInterval
  }

  static func loadSnapshot(at url: URL, now: Date) throws -> Snapshot? {
    // Keep the timestamp and bytes on one file descriptor across atomic replacements.
    let file = try FileHandle(forReadingFrom: url)
    defer { file.closeFile() }
    var info = stat()
    guard fstat(file.fileDescriptor, &info) == 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    guard info.st_size > 0, info.st_size <= 65_536 else { return nil }
    let modified = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
    let age = now.timeIntervalSince1970 - modified
    guard age > -300, age < 86_400 else { return nil }
    guard let data = try file.read(upToCount: 65_537), data.count == info.st_size else {
      return nil
    }
    let rows = try JSONDecoder().decode([PowerItem?].self, from: data).compactMap { $0 }
    return Snapshot(
      rows: rows.prefix(16).filter {
        (0...100).contains($0.value) && !$0.icon.isEmpty && $0.icon.count < 60
      }, modified: modified)
  }

  static func snapshot(at url: URL, now: Date = Date()) throws -> [PowerItem] {
    guard let snapshot = try loadSnapshot(at: url, now: now) else { return [] }
    let modified = snapshot.modified
    let age = now.timeIntervalSince1970 - modified
    return snapshot.rows.compactMap { row in
      if row.icon == "macbook" { return age < 300 && !row.retained ? row : nil }
      var item = row
      if let expiry = row.expiresAt {
        guard expiry > now.timeIntervalSince1970, expiry <= modified + 86_400 else { return nil }
      } else if age >= 300 {
        item.expiresAt = modified + 86_400
      }
      if item.retained {
        item.offline = true
        item.plugged = false
      } else if item.plugged {
        item.offline = false
      }
      return item
    }
  }

  static func current(accessories: [[String: Any]] = AccessoryPower.read()) -> [PowerItem] {
    var result: [PowerItem] = []
    do {
      result = try snapshot(at: snapshotURL)
    } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
      // The collector may not have produced its first reading yet.
    } catch {
      NSLog("Studio: battery snapshot unavailable (%@)", error.localizedDescription)
    }
    if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
    {
      for source in sources {
        guard
          let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
            as? [String: Any],
          d[kIOPSTypeKey] as? String == "InternalBattery",
          let value = d[kIOPSCurrentCapacityKey] as? Int
        else { continue }
        result.removeAll { $0.icon == "macbook" }
        result.insert(
          PowerItem(
            icon: "macbook", value: value,
            plugged: d[kIOPSPowerSourceStateKey] as? String == "AC Power"), at: 0)
        break
      }
    }
    return Array(AccessoryPower.merging(accessories, into: result).prefix(16))
  }
}
