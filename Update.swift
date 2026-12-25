import AppKit
import Darwin

// Run from the Studio source directory after build.sh. Only replace a copy
// whose app and widget extension already use this Mac's signing identity.
let identifier = "local.uebersicht.Power"
let destination = URL(fileURLWithPath: "/Applications/Make macOS Yours.app", isDirectory: true)
let previousName = URL(fileURLWithPath: "/Applications/Sky widgets.app", isDirectory: true)
let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let source = project.appendingPathComponent("build/Make macOS Yours.app")
let fm = FileManager.default

struct UpdateError: LocalizedError {
  let message: String
  var errorDescription: String? { message }
  init(_ message: String) { self.message = message }
}

func run(_ tool: String, _ args: [String]) throws {
  let task = Process()
  task.executableURL = URL(fileURLWithPath: tool)
  task.arguments = args
  try task.run()
  task.waitUntilExit()
  guard task.terminationStatus == 0 else { throw UpdateError("Command failed: \(tool)") }
}

func verifiedVersion(_ url: URL) throws -> Int {
  let data = try Data(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
  guard
    try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
    let info = try PropertyListSerialization.propertyList(from: data, format: nil)
      as? [String: Any],
    info["CFBundleIdentifier"] as? String == identifier,
    info["CFBundleExecutable"] as? String == "PowerHost",
    let version = info["CFBundleVersion"] as? String, let number = Int(version)
  else { throw UpdateError("Could not verify the bundle at \(url.path).") }
  try run("/bin/bash", [project.appendingPathComponent("signing.sh").path, "verify", url.path])
  return number
}

func instances() -> [NSRunningApplication] {
  NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter {
    !$0.isTerminated
  }
}

func waitFor(_ condition: () -> Bool) -> Bool {
  let deadline = Date().addingTimeInterval(12)
  while !condition() {
    if Date() >= deadline { return false }
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
  }
  return true
}

// A renamed bundle must still start at login. Only change the path in our own
// existing background job. Never create or enable a job during an update.
func relocateLogin(from original: URL, to renamed: URL) throws {
  let label = identifier + ".login"
  let file = fm.homeDirectoryForCurrentUser.appendingPathComponent(
    "Library/LaunchAgents/\(label).plist")
  guard fm.fileExists(atPath: file.path),
    try fm.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType == .typeRegular
  else { return }
  let originalData = try Data(contentsOf: file)
  var format = PropertyListSerialization.PropertyListFormat.xml
  let executable = "Contents/MacOS/PowerHost"
  guard
    var job = try PropertyListSerialization.propertyList(from: originalData, format: &format)
      as? [String: Any],
    job["Label"] as? String == label,
    job["AssociatedBundleIdentifiers"] as? [String] == [identifier],
    job["ProgramArguments"] as? [String] == [
      original.appendingPathComponent(executable).path, "--studio-background",
    ]
  else { return }
  job["ProgramArguments"] = [
    renamed.appendingPathComponent(executable).path, "--studio-background",
  ]
  let updated = try PropertyListSerialization.data(
    fromPropertyList: job, format: format, options: 0)
  guard try Data(contentsOf: file) == originalData else {
    throw UpdateError("Login settings changed during the update.")
  }
  try updated.write(to: file, options: .atomic)
}

func launch(at location: URL, background: Bool) throws {
  guard instances().isEmpty else { throw UpdateError("Make macOS Yours is already running.") }
  try run(
    "/usr/bin/open",
    background ? ["-g", location.path, "--args", "--studio-background"] : [location.path])
  guard
    waitFor({
      let apps = instances()
      return apps.count == 1 && apps[0].bundleURL == location && apps[0].isFinishedLaunching
    })
  else { throw UpdateError("Could not confirm that Make macOS Yours started.") }
}

func update() throws {
  let dir = fm.homeDirectoryForCurrentUser.appendingPathComponent(
    "Library/Application Support/\(identifier)")
  try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  let lock = open(
    dir.appendingPathComponent("update.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600
  )
  guard lock >= 0 else { throw UpdateError("Cannot access the Make macOS Yours folder.") }
  defer { close(lock) }
  guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
    throw UpdateError("An update is already in progress.")
  }

  let original = fm.fileExists(atPath: destination.path) ? destination : previousName
  var installed = original
  let old = try verifiedVersion(original)
  let next = try verifiedVersion(source)
  guard next > old else {
    throw UpdateError("Build \(next) must be newer than the installed build \(old).")
  }
  let staged = source.deletingLastPathComponent().appendingPathComponent(
    "Studio-\(old)-\(UUID().uuidString).bundle")
  try fm.copyItem(at: source, to: staged)
  var hasBackup = false
  defer {
    if !hasBackup {
      do { try fm.removeItem(at: staged) } catch { print(error.localizedDescription) }
    }
  }
  guard try verifiedVersion(staged) == next else {
    throw UpdateError("The build changed while it was being copied.")
  }
  let active = instances()
  guard active.count <= 1, active.allSatisfy({ $0.bundleURL == original }) else {
    throw UpdateError("A different copy of Make macOS Yours is running.")
  }
  let background = active.first?.activationPolicy != .regular || active.first?.isHidden == true
  if let app = active.first {
    // A normal quit lets the editor save changes or cancel the update.
    guard app.terminate(), waitFor({ app.isTerminated && instances().isEmpty }) else {
      throw UpdateError("Make macOS Yours is still running. Update postponed.")
    }
  }

  func swap() throws {
    guard instances().isEmpty else { throw UpdateError("Make macOS Yours was relaunched.") }
    guard renamex_np(staged.path, installed.path, UInt32(RENAME_SWAP)) == 0 else {
      throw UpdateError("Could not replace the app: \(String(cString: strerror(errno)))")
    }
    hasBackup.toggle()
  }
  func move(to target: URL) throws {
    guard renamex_np(installed.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
      throw UpdateError("Could not rename the app: \(String(cString: strerror(errno)))")
    }
    installed = target
  }
  var loginMigrated = false
  do {
    try swap()
    if original != destination {
      try move(to: destination)
      try relocateLogin(from: original, to: destination)
      loginMigrated = true
    }
    guard try verifiedVersion(destination) == next else {
      throw UpdateError("The installed build number changed unexpectedly.")
    }
    if !active.isEmpty { try launch(at: installed, background: background) }
  } catch {
    if instances().isEmpty {
      if installed != original { try move(to: original) }
      if hasBackup { try swap() }
      if loginMigrated { try relocateLogin(from: destination, to: original) }
      if !active.isEmpty { try launch(at: installed, background: background) }
    } else if hasBackup {
      print("Previous version saved to \(staged.path)")
    }
    throw error
  }
  print(
    "Updated Make macOS Yours from build \(old) to \(next). Previous version saved to \(staged.path)"
  )
}

do { try update() } catch {
  FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
  exit(1)
}
