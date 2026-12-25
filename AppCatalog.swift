import AppKit
import Combine

struct LauncherItem: Identifiable, Hashable, Sendable {
  let id: String
  let url: URL
  let title: String
  let category: String
  private let search: String
  private let modified: Date?

  init(
    id: String, url: URL, title: String, category: String, names: [String] = [],
    modified: Date? = nil
  ) {
    self.id = id
    self.url = url
    self.title = title
    self.category = category
    self.modified = modified
    search = Self.fold(
      ([title, url.deletingPathExtension().lastPathComponent] + names)
        .map { $0.lowercased().hasSuffix(".app") ? String($0.dropLast(4)) : $0 }
        .joined(separator: " "))
  }

  private static func fold(_ value: String) -> String {
    value.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
  }

  func matches(_ query: String) -> Bool {
    var value = Self.fold(query).trimmingCharacters(in: .whitespacesAndNewlines)
    if value.hasSuffix(".app") { value.removeLast(4) }
    return value.split(whereSeparator: { $0.isWhitespace }).allSatisfy { search.contains($0) }
  }

  @MainActor private static let cache: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.countLimit = 160
    return cache
  }()

  @MainActor var icon: NSImage {
    let key = "\(url.path):\(modified?.timeIntervalSince1970 ?? 0)" as NSString
    if let icon = Self.cache.object(forKey: key) { return icon }
    let icon = NSWorkspace.shared.icon(forFile: url.path)
    Self.cache.setObject(icon, forKey: key)
    return icon
  }
}

@MainActor final class AppCatalog: ObservableObject {
  static let shared = AppCatalog()
  nonisolated static let categories = [
    studioText("Продуктивность", "Productivity"), studioText("Утилиты", "Utilities"),
    studioText("Общение", "Social"),
    studioText("Развлечения", "Entertainment"), studioText("Креативность", "Creativity"),
    studioText("Информация и чтение", "Information & Reading"), studioText("Другое", "Other"),
  ]
  @Published private(set) var items: [LauncherItem] = []
  @Published private(set) var recent: [LauncherItem] = []
  private var byID = [String: LauncherItem]()
  private var history = [String]()
  private var activation: AnyCancellable?
  private var scan: Task<Void, Never>?
  private var lastScan: ContinuousClock.Instant?

  private init() {
    let workspace = NSWorkspace.shared
    activation = workspace.notificationCenter.publisher(
      for: NSWorkspace.didActivateApplicationNotification
    )
    .sink { [weak self] note in
      guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
      else { return }
      Task { @MainActor in self?.activate(app) }
    }
    // Activation history starts here and is deliberately never written to disk.
    for app in workspace.runningApplications.filter({ $0.activationPolicy == .regular }).sorted(
      by: {
        ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast)
      })
    { activate(app) }
    if let front = workspace.frontmostApplication { activate(front) }
    refresh()
  }

  private func activate(_ app: NSRunningApplication) {
    guard app.activationPolicy == .regular, app.processIdentifier != getpid(),
      let path = app.bundleURL?.path
    else { return }
    let id = app.bundleIdentifier.flatMap { $0.isEmpty ? nil : $0 } ?? path
    guard id != ApplicationIndex.studioID, history.first != id else { return }
    history.removeAll { $0 == id }
    history.insert(id, at: 0)
    if history.count > 32 { history.removeLast() }
    updateRecent()
  }

  private func updateRecent() {
    let next = Array(history.lazy.compactMap { self.byID[$0] }.prefix(7))
    if recent != next { recent = next }
  }

  func refresh() {
    guard scan == nil else { return }
    if let lastScan, lastScan.duration(to: .now) < .seconds(3) { return }
    scan = Task { [weak self] in
      let result = await Task.detached(priority: .utility) { ApplicationIndex.read() }.value
      guard let self else { return }
      self.lastScan = .now
      self.scan = nil
      if self.items != result {
        self.byID = Dictionary(uniqueKeysWithValues: result.map { ($0.id, $0) })
        self.items = result
        self.updateRecent()
      }
    }
  }
}

enum ApplicationIndex {
  static let studioID = "local.uebersicht.Power"
  private static let roots = [
    URL(fileURLWithPath: "/System/Applications", isDirectory: true),
    URL(fileURLWithPath: "/Applications", isDirectory: true),
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Applications", isDirectory: true),
  ]

  static func read(in directories: [URL] = roots) -> [LauncherItem] {
    var seen = Set<String>()
    var items = [LauncherItem]()
    for root in directories {
      // Safari is a hidden system-managed symlink into the app cryptex.
      if root.path == "/Applications",
        let safari = item(at: root.appendingPathComponent("Safari.app")),
        safari.id == "com.apple.Safari", seen.insert(safari.id.lowercased()).inserted
      {
        items.append(safari)
      }
      guard
        let files = FileManager.default.enumerator(
          at: root,
          includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
          options: [.skipsHiddenFiles, .skipsPackageDescendants],
          errorHandler: { _, _ in true })
      else { continue }
      for case let url as URL in files where url.pathExtension.lowercased() == "app" {
        files.skipDescendants()
        guard let item = item(at: url), seen.insert(item.id.lowercased()).inserted else { continue }
        items.append(item)
      }
    }
    return items.sorted {
      let result = $0.title.localizedStandardCompare($1.title)
      return result == .orderedSame ? $0.id < $1.id : result == .orderedAscending
    }
  }

  private static func item(at url: URL) -> LauncherItem? {
    guard let bundle = Bundle(url: url), let info = bundle.infoDictionary,
      bundle.executableURL != nil, info["LSBackgroundOnly"] as? Bool != true,
      (info["CFBundlePackageType"] as? String ?? "APPL") == "APPL"
    else { return nil }
    let id = bundle.bundleIdentifier.flatMap { $0.isEmpty ? nil : $0 } ?? url.path
    guard id != studioID else { return nil }
    let keys = ["CFBundleDisplayName", "CFBundleName"]
    var names = keys.compactMap { info[$0] as? String }
    let fallback = FileManager.default.displayName(atPath: url.path)
    names.append(fallback)
    var title = fallback
    // A process can have English bundle preferences even when Finder is Russian.
    // Bundle loads both .strings and modern .loctable resources without loading code.
    if #available(macOS 15.4, *) {
      func name(_ language: String) -> String? {
        for key in keys {
          let value = bundle.localizedString(
            forKey: key, value: nil, table: "InfoPlist",
            localizations: [Locale.Language(identifier: language)])
          if value != key && !value.isEmpty { return value }
        }
        return nil
      }
      let russian = name("ru")
      let english = name("en")
      if let russian { names.append(russian) }
      if let english { names.append(english) }
      let language = Locale.preferredLanguages.first ?? "ru"
      if language.hasPrefix("ru") {
        title = russian ?? fallback
      } else if language.hasPrefix("en") {
        title = english ?? fallback
      }
    } else {
      title = keys.compactMap { bundle.localizedInfoDictionary?[$0] as? String }.first ?? fallback
    }
    if title.lowercased().hasSuffix(".app") { title.removeLast(4) }
    if title.isEmpty { title = url.deletingPathExtension().lastPathComponent }
    let kind = info["LSApplicationCategoryType"] as? String ?? ""
    return LauncherItem(
      id: id, url: url, title: title,
      category: category(for: id, kind: kind, url: url), names: names,
      modified: try? url.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate)
  }

  private static func category(for id: String, kind: String, url: URL) -> String {
    let names = AppCatalog.categories
    if url.deletingLastPathComponent().lastPathComponent == "Utilities" { return names[1] }
    switch id.lowercased() {
    case "com.apple.journal", "com.openai.chat", "com.openai.codex", "com.microsoft.vscode",
      "com.google.antigravity", "notion.id":
      return names[0]
    case "com.apple.clock", "com.apple.calculator", "com.apple.findmy", "com.apple.home",
      "com.apple.passwords", "com.apple.screencontinuity", "com.apple.campo":
      return names[1]
    case "com.apple.mobilephone", "com.apple.mail", "com.apple.addressbook",
      "com.hnc.discord", "org.telegram.telegram", "ru.keepcoder.telegram",
      "com.tinyspeck.slackmacgap",
      "us.zoom.xos", "com.microsoft.teams2", "net.whatsapp.whatsapp":
      return names[2]
    case "com.apple.podcasts", "com.apple.music", "com.apple.tv", "com.apple.quicktimeplayerx",
      "com.spotify.client", "org.videolan.vlc":
      return names[3]
    case "com.apple.photobooth", "com.apple.generativeplaygroundapp", "com.apple.freeform",
      "com.apple.voicememos", "com.figma.desktop":
      return names[4]
    case "com.apple.stocks", "com.apple.weather", "com.apple.safari", "com.apple.maps",
      "com.google.chrome", "org.mozilla.firefox", "com.microsoft.edgemac":
      return names[5]
    default: break
    }
    let value = kind.split(separator: ".").last.map(String.init) ?? ""
    switch value {
    case "productivity", "business", "developer-tools", "finance": return names[0]
    case "utilities": return names[1]
    case "social-networking": return names[2]
    case "music", "entertainment", "sports": return names[3]
    case "video", "photography", "graphics-design": return names[4]
    case "books", "education", "news", "reference", "weather", "travel", "medical": return names[5]
    default: return names[value.hasSuffix("games") ? 3 : 6]
    }
  }
}
