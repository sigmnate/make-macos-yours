import Foundation
import IOKit.ps

// IOPowerSourcesPrivate.h and IOPSKeysPrivate.h. These exports are optional.
// Without them the host's local Bluetooth cache still supplies percentages.
enum AccessoryPower {
  private static let kit = CFBundleGetBundleWithIdentifier("com.apple.framework.IOKit" as CFString)
  private typealias CopySources = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
  private typealias Subscribe =
    @convention(c) (
      IOPowerSourceCallbackType, UnsafeMutableRawPointer?
    ) -> Unmanaged<CFRunLoopSource>?

  static func read() -> [[String: Any]] {
    let accessories: Int32 = 4  // kIOPSSourceForAccessories
    guard let kit,
      let symbol = CFBundleGetFunctionPointerForName(kit, "IOPSCopyPowerSourcesByType" as CFString),
      let info = unsafeBitCast(symbol, to: CopySources.self)(accessories)?.takeRetainedValue(),
      let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
    else { return [] }
    return sources.compactMap {
      IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
    }
  }

  @MainActor static func observe(_ update: @escaping IOPowerSourceCallbackType) -> [CFRunLoopSource]
  {
    guard let kit else { return [] }
    let notifications = [
      "IOPSAccCreateAttachNotification", "IOPSAccCreateLimitedPowerNotification",
      "IOPSAccNotificationCreateRunLoopSource",
    ]
    return notifications.compactMap { name in
      guard let symbol = CFBundleGetFunctionPointerForName(kit, name as CFString),
        let source = unsafeBitCast(symbol, to: Subscribe.self)(update, nil)?.takeRetainedValue()
      else {
        NSLog("Studio: %@ unavailable, using periodic battery refresh", name)
        return nil
      }
      CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
      return source
    }
  }

  private enum Part: String, CaseIterable {
    case left, right, combined
    case chargingCase = "case"

    var icon: String {
      switch self {
      case .left: return "airpodpro.left"
      case .right: return "airpodpro.right"
      case .combined: return "airpodspro"
      case .chargingCase: return "airpodspro.chargingcase.wireless"
      }
    }

    init?(_ source: [String: Any]) {
      let category = source["Accessory Category"] as? String
      if category == "Audio Battery Case" {
        self = .chargingCase
        return
      }
      if let category, !["Headphone", "Headset", "Battery Case"].contains(category) { return nil }
      let label = source["Part Identifier"] as? String ?? source["Part Name"] as? String
      guard let label else { return nil }
      self.init(rawValue: label.lowercased())
    }
  }

  private struct Reading {
    let part: Part
    let item: PowerItem
    let group: AnyHashable?

    init?(_ source: [String: Any]) {
      guard let part = Part(source), source[kIOPSIsPresentKey] as? Bool != false,
        let capacity = source[kIOPSCurrentCapacityKey] as? Int
      else { return nil }
      let maximum = source[kIOPSMaxCapacityKey] as? Int ?? 100
      guard maximum > 0, capacity >= 0, capacity <= maximum else { return nil }
      let charging =
        source[kIOPSIsChargingKey] as? Bool ?? source["Show Charging UI"] as? Bool ?? false
      let finishing = source[kIOPSIsFinishingChargeKey] as? Bool == true
      self.part = part
      group = source["Group Identifier"] as? AnyHashable
      item = PowerItem(
        icon: part.icon, value: Int((100 * Double(capacity) / Double(maximum)).rounded()),
        plugged: charging || finishing)
    }

    // macOS can collapse two earbuds into one source. The aggregate charging
    // flag is not evidence that either specific earbud is drawing power.
    static func parts(of source: [String: Any]) -> [Reading] {
      guard source[kIOPSIsPresentKey] as? Bool != false else { return [] }
      if let children = source["Combined Parts"] as? [[String: Any]] {
        let parts = children.compactMap { child -> Reading? in
          var entry = child
          for key in ["Group Identifier", "Accessory Category"] where entry[key] == nil {
            entry[key] = source[key]
          }
          return Reading(entry)
        }
        if !parts.isEmpty { return parts }
      }
      guard let single = Reading(source) else { return [] }
      return [single]
    }
  }

  static func merging(_ sources: [[String: Any]], into snapshot: [PowerItem]) -> [PowerItem] {
    var live: [Part: PowerItem] = [:]
    var groups = Set<AnyHashable>()
    for reading in sources.flatMap(Reading.parts) {
      // The cache omits device IDs. Do not guess between pairs.
      if let group = reading.group { groups.insert(group) }
      guard groups.count <= 1, live[reading.part] == nil
      else { return snapshot }
      live[reading.part] = reading.item
    }
    guard !live.isEmpty else { return snapshot }

    // Keep positions stable through case-only reports and changes of audio connection.
    let separate = live[.left] != nil || live[.right] != nil
    if separate { live[.combined] = nil }
    var slots = Dictionary(uniqueKeysWithValues: Part.allCases.map { ($0.icon, $0) })
    if !snapshot.contains(where: { $0.icon == Part.left.icon || $0.icon == Part.right.icon }) {
      slots["headphones"] = .combined
    }
    var items: [Part: PowerItem] = [:]
    var result = [PowerItem]()
    var insertion: Int?
    for item in snapshot {
      guard let part = slots[item.icon] else {
        result.append(item)
        continue
      }
      guard items[part] == nil else { return snapshot }
      if insertion == nil { insertion = result.count }
      items[part] = item
    }
    if separate { items[.combined] = nil }
    if live[.combined] != nil {
      items[.left] = nil
      items[.right] = nil
    }
    let ordered = Part.allCases.compactMap { live[$0] ?? items[$0] }
    result.insert(contentsOf: ordered, at: insertion ?? result.count)
    return result
  }
}
