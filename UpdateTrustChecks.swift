#if STUDIO_TESTS
  import Foundation

  enum UpdateTrustChecks {
    static func run() throws {
      for invalid in ["14.", ".14", "14.0.", "14.0.1.2", "14.-1", "14.0-beta", "0xE.1"] {
        precondition(UpdateTrust.minimumOS(invalid) == nil)
      }
      precondition(UpdateTrust.minimumOS("14.0")?.patchVersion == 0)
      precondition(UpdateTrust.minimumOS("15.3.2")?.patchVersion == 2)
      typealias Release = UpdateTrust.Release
      for invalid in ["", "0", "-7", "+10", "7a", "1.5", "041", String(UInt.max) + "0"] {
        precondition(Release(version: "1.0.0", build: invalid) == nil)
      }
      let old = Release(version: "1.0.9", build: "47")!
      let next = Release(version: "1.0.10", build: "48")!
      precondition(next.supersedes(old, requested: "1.0.10"))
      precondition(!next.supersedes(old, requested: "1.0.11"))
      precondition(!next.supersedes(next, requested: "1.0.10"))
      for (version, build) in [
        ("1.0.9", "48"), ("1.0.8", "49"), ("1.0.11", "47"), ("1.0.12", "46"),
      ] {
        let candidate = Release(version: version, build: build)!
        precondition(!candidate.supersedes(old, requested: version))
      }
      print("PASS update version and build monotonicity, release pinning and minimum macOS")

      let fm = FileManager.default
      let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      let fake = temp.appendingPathComponent("Unverified.app")
      try fm.createDirectory(
        at: fake.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
      defer { try? fm.removeItem(at: temp) }
      let file = fake.appendingPathComponent("Contents/MacOS/PowerHost")
      try Data("unverified".utf8).write(to: file)
      try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
      try Data("<plist><dict/></plist>".utf8).write(
        to: fake.appendingPathComponent("Contents/Info.plist"))
      let link = temp.appendingPathComponent("Link.app")
      try fm.createSymbolicLink(at: link, withDestinationURL: fake)
      for source in [fake, link] {
        do {
          try UpdateTrust.validate(installed: source, candidate: fake, version: "1.0.1")
          preconditionFailure("Accepted an unsigned trust anchor")
        } catch {}
      }
      print("PASS rejecting unsigned or linked update trust anchors")
    }
  }
#endif
