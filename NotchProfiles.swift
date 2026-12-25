import AppKit
import Combine
import UniformTypeIdentifiers

struct NotchProfile: Identifiable, Codable, Equatable {
  let id: UUID
  let name: String
  let preferences: NotchPreferences
}

@MainActor final class NotchProfiles: ObservableObject {
  // Only the name and settings travel between Macs. Local identities never come from a file.
  private struct Document: Codable {
    let version: Int
    let name: String
    let preferences: NotchPreferences
  }

  private enum Failure: LocalizedError {
    case invalidName, duplicateName, invalidSettings, invalidFile, unknownVersion
    case libraryUnavailable, writeFailed, missingProfile, readFailed, exportFailed

    var errorDescription: String? {
      switch self {
      case .invalidName:
        studioText(
          "Введите название профиля в одну строку, от 1 до 48 символов.",
          "Enter a profile name of 1–48 characters on one line.")
      case .duplicateName:
        studioText(
          "Профиль с таким названием уже есть. Выберите другое название.",
          "A profile with that name already exists. Choose another name.")
      case .invalidSettings:
        studioText(
          "Проверьте параметры чёлки. Одно из значений вне допустимого диапазона.",
          "Check your notch settings. A value is out of range.")
      case .invalidFile:
        studioText(
          "Выберите файл JSON, экспортированный из раздела «Чёлка».",
          "Choose a JSON file exported from Notch settings.")
      case .unknownVersion:
        studioText(
          "Эта версия приложения не поддерживает формат профиля.",
          "This version of the app does not support the profile format.")
      case .libraryUnavailable:
        studioText(
          "Не удалось прочитать сохранённые профили. Исходные данные оставлены без изменений.",
          "Could not read saved profiles. The original data has been left unchanged.")
      case .writeFailed:
        studioText("Не удалось сохранить профили на Mac.", "Could not save profiles on this Mac.")
      case .missingProfile:
        studioText("Профиль уже изменён или удалён.", "The profile has changed or been removed.")
      case .readFailed:
        studioText(
          "Не удалось открыть файл профиля. Проверьте доступ к файлу.",
          "Could not open the profile. Check file access.")
      case .exportFailed:
        studioText(
          "Не удалось сохранить файл. Выберите другую папку.",
          "Could not save the file. Choose another folder.")
      }
    }
  }

  static let storageKey = "studio.dynamicNotch.profiles.v1"
  private static let nameLimit = 48
  private static let byteLimit = 2_048
  private let defaults: UserDefaults
  private var lastRead: Data?
  @Published private(set) var items: [NotchProfile] = []
  @Published private(set) var loadIssue: String?

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    do { try reload() } catch { loadIssue = error.localizedDescription }
  }

  private static func checkedName(_ raw: String) throws -> String {
    let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      .precomposedStringWithCanonicalMapping
    guard (1...nameLimit).contains(name.count), name.utf8.count <= byteLimit,
      name.unicodeScalars.contains(where: {
        !$0.properties.isWhitespace && !$0.properties.isDefaultIgnorableCodePoint
      }),
      !name.unicodeScalars.contains(where: {
        $0.properties.generalCategory == .control || $0.properties.isBidiControl
          || CharacterSet.newlines.contains($0)
      })
    else { throw Failure.invalidName }
    return name
  }

  private static func nameKey(_ name: String) -> String {
    name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").folding(
      options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
  }

  private static func validate(_ p: NotchPreferences) throws {
    guard p.delay.isFinite, (0.1...0.8).contains(p.delay), (1...99).contains(p.minutes),
      (0...3).contains(p.accent), p.design == p.design.validated()
    else { throw Failure.invalidSettings }
  }

  // Re-read after a modal panel or a change made by another settings window.
  // Never replace a damaged or newer collection with an empty one.
  private func reload() throws {
    guard let raw = defaults.object(forKey: Self.storageKey) else {
      if lastRead != nil { items = [] }
      lastRead = nil
      loadIssue = nil
      return
    }
    guard let bytes = raw as? Data else { throw Failure.libraryUnavailable }
    guard bytes != lastRead else { return }
    do {
      let saved = try JSONDecoder().decode([NotchProfile].self, from: bytes)
      var names = Set<String>()
      var ids = Set<UUID>()
      for profile in saved {
        guard try Self.checkedName(profile.name) == profile.name,
          names.insert(Self.nameKey(profile.name)).inserted, ids.insert(profile.id).inserted
        else { throw Failure.libraryUnavailable }
        try Self.validate(profile.preferences)
      }
      lastRead = bytes
      items = saved
      loadIssue = nil
    } catch { throw Failure.libraryUnavailable }
  }

  private func persist(_ updated: [NotchProfile]) throws {
    guard let bytes = try? JSONEncoder().encode(updated) else { throw Failure.writeFailed }
    defaults.set(bytes, forKey: Self.storageKey)
    guard defaults.data(forKey: Self.storageKey) == bytes else { throw Failure.writeFailed }
    lastRead = bytes
    items = updated
    loadIssue = nil
  }

  func save(name: String, preferences: NotchPreferences) throws {
    try add(name, preferences, importing: false)
  }

  private func add(_ raw: String, _ preferences: NotchPreferences, importing: Bool) throws {
    let name = try Self.checkedName(raw)
    try Self.validate(preferences)
    try reload()
    let existing = Set(items.map { Self.nameKey($0.name) })
    var candidate = name
    var index = 2
    while existing.contains(Self.nameKey(candidate)) {
      guard importing else { throw Failure.duplicateName }
      let suffix = " \(index)"
      var stem = String(name.prefix(Self.nameLimit - suffix.count))
      while stem.utf8.count + suffix.utf8.count > Self.byteLimit { stem.removeLast() }
      let base = (try? Self.checkedName(stem)) ?? studioText("Профиль", "Profile")
      candidate = base + suffix
      index += 1
    }
    let created = NotchProfile(id: UUID(), name: candidate, preferences: preferences)
    try persist(items + [created])
  }

  func update(_ profile: NotchProfile, name: String, preferences: NotchPreferences) throws {
    let title = try Self.checkedName(name)
    try Self.validate(preferences)
    try reload()
    guard let index = items.firstIndex(of: profile) else { throw Failure.missingProfile }
    guard
      !items.contains(where: { $0.id != profile.id && Self.nameKey($0.name) == Self.nameKey(title) }
      )
    else {
      throw Failure.duplicateName
    }
    var next = items
    next[index] = NotchProfile(id: profile.id, name: title, preferences: preferences)
    try persist(next)
  }

  func remove(_ profile: NotchProfile) throws {
    try reload()
    guard let index = items.firstIndex(of: profile) else { throw Failure.missingProfile }
    var updated = items
    updated.remove(at: index)
    try persist(updated)
  }

  static func encoded(_ profile: NotchProfile) throws -> Data {
    let name = try checkedName(profile.name)
    try validate(profile.preferences)
    let document = Document(version: 1, name: name, preferences: profile.preferences)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(document)
  }

  func export(_ profile: NotchProfile) throws {
    let bytes = try Self.encoded(profile)
    let panel = NSSavePanel()
    panel.title = studioText("Экспорт профиля чёлки", "Export Notch Profile")
    panel.allowedContentTypes = [.json]
    let stem = profile.name.replacingOccurrences(of: "/", with: "-")
      .replacingOccurrences(of: ":", with: "-")
    panel.nameFieldStringValue =
      stem.utf8.count <= 190 && !stem.hasPrefix(".")
      ? stem + ".json" : studioText("Профиль чёлки.json", "Notch Profile.json")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do { try bytes.write(to: url, options: .atomic) } catch { throw Failure.exportFailed }
  }

  func importProfile() throws {
    let panel = NSOpenPanel()
    panel.title = studioText("Импорт профиля чёлки", "Import Notch Profile")
    panel.allowedContentTypes = [.json]
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    try importFile(at: url)
  }

  func importFile(at url: URL) throws {
    // Bound a single document before decoding it. This limit does not apply to the library.
    let limit = 65_536
    guard url.isFileURL else { throw Failure.invalidFile }
    let bytes: Data
    do {
      let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW)
      guard descriptor >= 0 else { throw Failure.readFailed }
      let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
      defer { file.closeFile() }
      var info = stat()
      guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
        info.st_size > 0, info.st_size <= limit,
        let data = try file.read(upToCount: limit + 1), data.count == info.st_size
      else {
        throw Failure.invalidFile
      }
      bytes = data
    } catch let error as Failure { throw error } catch { throw Failure.readFailed }
    guard let document = try? JSONDecoder().decode(Document.self, from: bytes) else {
      throw Failure.invalidFile
    }
    guard document.version == 1 else { throw Failure.unknownVersion }
    try add(document.name, document.preferences, importing: true)
  }
}
