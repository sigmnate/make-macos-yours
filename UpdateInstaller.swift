import AppKit
import Darwin

enum InstallIssue: LocalizedError {
  case location, image, busy, restart
  var errorDescription: String? {
    switch self {
    case .location:
      studioText(
        "Перенесите приложение в доступную для записи папку «Программы» и откройте оттуда.",
        "Move the app to a writable Applications folder and open it from there.")
    case .image:
      studioText("Не удалось открыть образ обновления.", "Couldn’t open the update disk image.")
    case .busy:
      studioText(
        "Завершите другие копии приложения.", "Quit other copies of the app and try again.")
    case .restart:
      studioText(
        "Не удалось установить обновление. Повторите попытку из Студии.",
        "Couldn’t install the update. Try again from the editor.")
    }
  }
}

// Never install in place on the mounted DMG. Keep the candidate and, after
// the swap, the previous installation in a private directory on this volume.
struct UpdateStage: Sendable {
  static let handoffFlag = "--studio-complete-update"
  static let failedFlag = "--studio-update-failed"
  private static let identifier = "local.uebersicht.Power"
  let id: UUID
  let version: String
  var directory: URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(
      "MakeMacOSYours-\(id.uuidString)", isDirectory: true)
  }
  var candidate: URL {
    directory.appendingPathComponent("Make macOS Yours.app", isDirectory: true)
  }

  func discard() {
    try? FileManager.default.removeItem(at: directory)
  }

  static func checkLocation(_ installed: URL) throws {
    let fm = FileManager.default
    let parent = installed.deletingLastPathComponent()
    let metadata = try installed.resourceValues(forKeys: [.isSymbolicLinkKey, .volumeIsReadOnlyKey])
    let volume = try fm.attributesOfItem(atPath: installed.path)[.systemNumber] as? NSNumber
    guard installed.pathExtension == "app", parent.lastPathComponent == "Applications",
      !installed.path.contains("/AppTranslocation/"),
      fm.isWritableFile(atPath: parent.path), fm.isWritableFile(atPath: installed.path),
      metadata.isSymbolicLink == false, metadata.volumeIsReadOnly != true, let volume,
      try fm.attributesOfItem(atPath: fm.temporaryDirectory.resolvingSymlinksInPath().path)[
        .systemNumber] as? NSNumber == volume
    else { throw InstallIssue.location }
  }

  static func prepare(
    _ release: GitHubUpdate, installed: URL, progress: @escaping @Sendable (Double) -> Void
  ) async throws -> Self {
    try checkLocation(installed)
    let stage = Self(id: UUID(), version: release.version)
    let fm = FileManager.default
    try fm.createDirectory(
      at: stage.directory, withIntermediateDirectories: false,
      attributes: [.posixPermissions: 0o700])
    do {
      let image = stage.directory.appendingPathComponent("release.dmg")
      try await release.download(to: image, progress: progress)
      try Task.checkCancellation()
      try stage.extract(image, installed: installed)
      try fm.removeItem(at: image)
      try Task.checkCancellation()
      return stage
    } catch {
      stage.discard()
      throw error
    }
  }

  private func extract(_ image: URL, installed: URL) throws {
    func diskImage(_ arguments: [String]) throws {
      let task = Process()
      task.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
      task.arguments = arguments
      task.standardInput = FileHandle.nullDevice
      task.standardOutput = FileHandle.nullDevice
      try task.run()
      task.waitUntilExit()
      guard task.terminationStatus == 0 else { throw InstallIssue.image }
    }
    let volume = directory.appendingPathComponent("Disk", isDirectory: true)
    try diskImage([
      "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", volume.path, image.path,
    ])
    defer { try? diskImage(["detach", volume.path]) }
    let source = volume.appendingPathComponent(candidate.lastPathComponent, isDirectory: true)
    try UpdateTrust.validate(installed: installed, candidate: source, version: version)
    try Task.checkCancellation()
    try FileManager.default.copyItem(at: source, to: candidate)
    try UpdateTrust.validate(installed: installed, candidate: candidate, version: version)
  }

  // Called only after the editor has accepted the normal termination request.
  // The child never receives a filesystem path, shell command or download URL.
  func handOff(background: Bool) throws {
    let task = Process()
    guard let executable = Bundle.main.executableURL else { throw InstallIssue.restart }
    task.executableURL = executable
    task.arguments = [
      Self.handoffFlag, String(getpid()), id.uuidString, version,
      background ? "background" : "editor",
    ]
    task.standardInput = FileHandle.nullDevice
    try task.run()
  }

  private static func wait(_ seconds: Double, until ready: () -> Bool) -> Bool {
    let deadline = ProcessInfo.processInfo.systemUptime + seconds
    while !ready() {
      if ProcessInfo.processInfo.systemUptime >= deadline { return false }
      RunLoop.current.run(until: Date().addingTimeInterval(0.06))
    }
    return true
  }

  private static func running(_ installed: URL) -> NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first {
      !$0.isTerminated && $0.processIdentifier != getpid()
        && $0.bundleURL?.standardizedFileURL == installed.standardizedFileURL
    }
  }

  @MainActor static func complete(_ arguments: [String]) -> Bool {
    guard arguments.count == 5, arguments[0] == handoffFlag,
      let parent = pid_t(arguments[1]), parent > 1,
      getppid() == parent || getppid() == 1,
      let uuid = UUID(uuidString: arguments[2]),
      ["background", "editor"].contains(arguments[4])
    else { return false }
    let stage = Self(id: uuid, version: arguments[3])
    let installed = Bundle.main.bundleURL
    let fm = FileManager.default
    guard let attributes = try? fm.attributesOfItem(atPath: stage.directory.path),
      attributes[.type] as? FileAttributeType == .typeDirectory,
      (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
      (attributes[.posixPermissions] as? NSNumber)?.intValue == 0o700,
      fm.fileExists(atPath: stage.candidate.path),
      wait(20, until: { kill(parent, 0) != 0 && errno == ESRCH })
    else { return false }

    func launch(failed: Bool) -> Bool {
      let config = NSWorkspace.OpenConfiguration()
      config.createsNewApplicationInstance = true
      let background = !failed && arguments[4] == "background"
      config.activates = !background
      config.arguments = failed ? [failedFlag] : (background ? ["--studio-background"] : [])
      var done = false
      var launched: NSRunningApplication?
      NSWorkspace.shared.openApplication(at: installed, configuration: config) { app, _ in
        launched = app
        done = true
      }
      guard wait(15, until: { done }), let launched else { return false }
      return wait(12) { launched.isFinishedLaunching || launched.isTerminated }
        && !launched.isTerminated && launched.isFinishedLaunching
    }

    do {
      try checkLocation(installed)
      let support = fm.homeDirectoryForCurrentUser.appendingPathComponent(
        "Library/Application Support/\(identifier)")
      try fm.createDirectory(at: support, withIntermediateDirectories: true)
      let lock = open(
        support.appendingPathComponent("update.lock").path,
        O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
      guard lock >= 0 else { throw InstallIssue.restart }
      defer { close(lock) }
      guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { return false }
      try UpdateTrust.validate(
        installed: installed, candidate: stage.candidate, version: stage.version)
      guard running(installed) == nil else { throw InstallIssue.busy }
      let success = try stage.swap(
        at: installed,
        launch: {
          // The previous app is now at candidate. Verify the new location before opening it.
          guard
            (try? UpdateTrust.validate(
              installed: stage.candidate, candidate: installed, version: stage.version)) != nil
          else { return false }
          return launch(failed: false)
        }, isRunning: { running(installed) != nil })
      if !success, UpdateTrust.isRunningBuild(at: installed) { _ = launch(failed: true) }
      stage.discard()
      return success
    } catch {
      // If the swap could not be reversed, retain the entire staging folder.
      if running(installed) == nil, UpdateTrust.isRunningBuild(at: installed) {
        _ = launch(failed: true)
      }
      return false
    }
  }

  func swap(at installed: URL, launch: () -> Bool, isRunning: () -> Bool) throws -> Bool {
    func exchange() throws {
      guard renamex_np(candidate.path, installed.path, UInt32(RENAME_SWAP)) == 0
      else { throw InstallIssue.restart }
    }
    try exchange()
    if launch() { return true }
    guard !isRunning() else { throw InstallIssue.busy }
    try exchange()
    return false
  }
}
