#if STUDIO_TESTS
  import AppKit

  @MainActor enum StudioUpdateChecks {
    static func run() throws {
      let domain = "UpdateChecks-" + UUID().uuidString
      let defaults = UserDefaults(suiteName: domain)!
      defer { defaults.removePersistentDomain(forName: domain) }
      let name = "Make-macOS-Yours-1.1.1-arm64.dmg"
      let json = """
        {"tag_name":"v1.1.1","draft":false,"prerelease":false,"assets":[
          {"name":"\(name)","state":"uploaded","size":12000,
          "digest":"sha256:\(String(repeating:"0",count:64))",
          "browser_download_url":"https://github.com/sigmnate/make-macos-yours/releases/download/v1.1.1/\(name)"}]}
        """
      let fixture = try GitHubUpdate.parse(Data(json.utf8))
      func finish(_ model: StudioUpdates) {
        let limit = Date().addingTimeInterval(2)
        while model.busy && Date() < limit {
          RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        precondition(!model.busy)
      }
      var requests = 0
      let updates = StudioUpdates(defaults: defaults, version: "1.1.0") {
        requests += 1
        return fixture
      }
      precondition(updates.automatic && updates.status == .idle)
      updates.automatic = false
      updates.open()
      updates.check()
      finish(updates)
      precondition(updates.status == .available && updates.release == fixture && requests == 1)
      precondition(!updates.allowTermination(approved: false, background: false))
      let newer = StudioUpdates(defaults: defaults, version: "1.2.0") { fixture }
      precondition(!newer.automatic)
      newer.check()
      finish(newer)
      precondition(newer.status == .current && newer.release == nil)
      let offline = StudioUpdates(defaults: defaults, version: "1.1.0") {
        throw URLError(.notConnectedToInternet)
      }
      offline.check()
      finish(offline)
      guard case .failed = offline.status else { preconditionFailure("Expected a network error") }
      precondition(offline.release == nil && offline.checked == nil)
      print(
        "PASS update preference, duplicate checks, available, newer, offline and cancelled quit")

      let fm = FileManager.default
      let stage = UpdateStage(id: UUID(), version: "1.1.1")
      let root = stage.directory
      try fm.createDirectory(at: root, withIntermediateDirectories: false)
      defer { stage.discard() }
      let installed = root.appendingPathComponent("Applications/Editor.app", isDirectory: true)
      try fm.createDirectory(at: installed, withIntermediateDirectories: true)
      try fm.createDirectory(at: stage.candidate, withIntermediateDirectories: false)
      let prefs = root.appendingPathComponent("settings")
      let marker = installed.appendingPathComponent("old")
      try Data("kept".utf8).write(to: prefs)
      try Data().write(to: marker)
      try UpdateStage.checkLocation(installed)
      let rolledBack = try stage.swap(
        at: installed,
        launch: {
          precondition(!fm.fileExists(atPath: marker.path))
          return false
        }, isRunning: { false })
      precondition(!rolledBack && fm.fileExists(atPath: marker.path))
      let success = try stage.swap(at: installed, launch: { true }, isRunning: { false })
      let settings = try Data(contentsOf: prefs)
      precondition(success && !fm.fileExists(atPath: marker.path) && settings == Data("kept".utf8))
      print("PASS app replacement, rollback on failed launch and preservation of external settings")
    }
  }
#endif
