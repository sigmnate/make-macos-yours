import Combine
import Foundation

// Changes take effect at the next Aqua login. Do not bootstrap or unload the
// agent here, since either could affect the user's current Studio session.
struct StudioLoginAgent {
  static let backgroundFlag = "--studio-background"
  private static let label = "local.uebersicht.Power.login"
  let directory: URL
  let executable: URL
  var file: URL { directory.appendingPathComponent(Self.label + ".plist") }

  private var job: [String: Any] {
    [
      "Label": Self.label,
      "AssociatedBundleIdentifiers": ["local.uebersicht.Power"],
      "ProgramArguments": [executable.path, Self.backgroundFlag],
      "LimitLoadToSessionType": "Aqua",
      "RunAtLoad": true,
    ]
  }

  enum Failure: LocalizedError {
    case conflict, missing
    var errorDescription: String? {
      switch self {
      case .conflict:
        return studioText(
          "Файл автозапуска уже занят. Файл оставлен без изменений.",
          "Another item uses this login file. It was left unchanged.")
      case .missing:
        return studioText(
          "Не удалось найти приложение для автозапуска.", "Couldn’t find the app to open at login.")
      }
    }
  }

  func installed() throws -> Bool {
    let attributes: [FileAttributeKey: Any]
    do {
      attributes = try FileManager.default.attributesOfItem(atPath: file.path)
    } catch let error as CocoaError
      where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
    {
      return false
    }
    guard attributes[.type] as? FileAttributeType == .typeRegular else { throw Failure.conflict }
    let data = try Data(contentsOf: file)
    guard
      let existing = try? PropertyListSerialization.propertyList(from: data, format: nil)
        as? NSDictionary,
      existing.isEqual(to: job)
    else { throw Failure.conflict }
    return true
  }

  func set(_ enabled: Bool) throws {
    let fm = FileManager.default
    guard try installed() != enabled else { return }
    if !enabled {
      try fm.removeItem(at: file)
      return
    }
    guard fm.isExecutableFile(atPath: executable.path) else { throw Failure.missing }
    let data = try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    // Publish only a complete plist. A hard link cannot overwrite a competing file.
    let temporary = directory.appendingPathComponent("." + UUID().uuidString + ".tmp")
    try data.write(to: temporary, options: .withoutOverwriting)
    defer { try? fm.removeItem(at: temporary) }
    try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: temporary.path)
    try fm.linkItem(at: temporary, to: file)
  }
}

@MainActor final class SwitchLogin: ObservableObject {
  static let shared = SwitchLogin()
  @Published private(set) var enabled = false
  @Published private(set) var error = ""
  private let agent: StudioLoginAgent

  init(
    agent: StudioLoginAgent = StudioLoginAgent(
      directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        "Library/LaunchAgents"),
      executable: Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]))
  ) {
    self.agent = agent
    refresh()
  }

  func set(_ enabled: Bool) {
    do {
      try agent.set(enabled)
      refresh()
    } catch {
      refresh()
      self.error = error.localizedDescription
    }
  }

  func refresh() {
    do {
      enabled = try agent.installed()
      error = ""
    } catch {
      enabled = false
      self.error = error.localizedDescription
    }
  }
}
