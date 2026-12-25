import Foundation
import Security

// The installed app, not release metadata or a display name, identifies the signer.
// Validate a read-only image and revalidate the private, staged copy before swapping.
enum UpdateTrust {
  private static let identifier = "local.uebersicht.Power"
  private static let flags = SecCSFlags(
    rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode
      | kSecCSRestrictSymlinks)

  private enum Failure: LocalizedError {
    case signature, version, compatibility
    var errorDescription: String? {
      switch self {
      case .signature:
        studioText(
          "Не удалось подтвердить подпись приложения и виджета.",
          "Couldn’t verify the app and widget signatures.")
      case .version:
        studioText(
          "Версия приложения не соответствует обновлению.",
          "The app version doesn’t match the update.")
      case .compatibility:
        studioText(
          "Обновление несовместимо с этим Mac.",
          "This update is incompatible with this Mac.")
      }
    }
  }

  struct Release: Equatable {
    let version: String
    let build: UInt

    init?(version: String, build: String) {
      guard let number = UInt(build), number > 0, String(number) == build else { return nil }
      self.version = version
      self.build = number
    }

    func supersedes(_ previous: Self, requested: String) -> Bool {
      version == requested && build > previous.build
        && GitHubUpdate.isNewer(version, than: previous.version)
    }
  }

  private struct Verified {
    let leaf: Data
    let requirement: SecRequirement
    let designation: Data
    let release: Release
  }

  static func isRunningBuild(at app: URL) -> Bool {
    (try? verify(app, widget: false)) != nil
  }

  static func validate(installed: URL, candidate: URL, version: String) throws {
    let host = try verify(installed, widget: false)
    let widget = try verify(installed, widget: true)
    guard host.leaf == widget.leaf else { throw Failure.signature }
    let next = try verify(candidate, widget: false, matching: host)
    let extensionUpdate = try verify(candidate, widget: true, matching: widget)
    guard host.release == widget.release, next.release == extensionUpdate.release,
      next.release.supersedes(host.release, requested: version)
    else { throw Failure.version }
  }

  private static func verify(_ app: URL, widget: Bool, matching installed: Verified? = nil) throws
    -> Verified
  {
    let id = widget ? identifier + ".ChargeWidget" : identifier
    let name = widget ? "ChargeWidget" : "PowerHost"
    let folder = widget ? app.appendingPathComponent("Contents/PlugIns/ChargeWidget.appex") : app
    let executable = folder.appendingPathComponent("Contents/MacOS/" + name)
    guard app.isFileURL, folder.pathExtension == (widget ? "appex" : "app"),
      !widget || isDirectory(app.appendingPathComponent("Contents/PlugIns")),
      isDirectory(folder), isDirectory(folder.appendingPathComponent("Contents")),
      isDirectory(folder.appendingPathComponent("Contents/MacOS")),
      isFile(folder.appendingPathComponent("Contents/Info.plist")), isFile(executable),
      FileManager.default.isExecutableFile(atPath: executable.path)
    else { throw Failure.signature }

    var code: SecStaticCode?
    var details: CFDictionary?
    var requirement: SecRequirement?
    var designation: CFData?
    guard SecStaticCodeCreateWithPath(folder as CFURL, [], &code) == errSecSuccess, let code,
      SecStaticCodeCheckValidity(code, flags, installed?.requirement) == errSecSuccess,
      SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess, let requirement,
      SecRequirementCopyData(requirement, [], &designation) == errSecSuccess, let designation,
      SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &details)
        == errSecSuccess,
      let info = details as? [String: Any], info[kSecCodeInfoIdentifier as String] as? String == id,
      let certificate = (info[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first,
      let main = info[kSecCodeInfoMainExecutable as String] as? URL,
      main.resolvingSymlinksInPath().path == executable.resolvingSymlinksInPath().path,
      let plist = info[kSecCodeInfoPList as String] as? [String: Any],
      plist["CFBundleIdentifier"] as? String == id, plist["CFBundleExecutable"] as? String == name,
      plist["CFBundlePackageType"] as? String == (widget ? "XPC!" : "APPL")
    else { throw Failure.signature }
    // A different app on disk must not become the trust anchor for the running host.
    if !widget, installed == nil, Bundle.main.bundleIdentifier == identifier {
      guard let hash = info[kSecCodeInfoUnique as String] as? Data, matchesRunningCode(hash) else {
        throw Failure.signature
      }
    }
    // Compare the actual certificate as well as the requirement macOS uses
    // for continuity. Merely satisfying the old rule need not preserve it.
    let leaf = SecCertificateCopyData(certificate) as Data
    if let installed {
      guard installed.leaf == leaf, installed.designation == (designation as Data) else {
        throw Failure.signature
      }
    }
    guard
      let architectures = CFBundleCopyExecutableArchitecturesForURL(executable as CFURL)
        as? [Int32],
      architectures.contains(CPU_TYPE_ARM64),
      let minimum = plist["LSMinimumSystemVersion"] as? String,
      let os = minimumOS(minimum), ProcessInfo.processInfo.isOperatingSystemAtLeast(os)
    else { throw Failure.compatibility }
    guard let version = plist["CFBundleShortVersionString"] as? String,
      let raw = plist["CFBundleVersion"] as? String,
      let release = Release(version: version, build: raw)
    else { throw Failure.version }
    return Verified(
      leaf: leaf, requirement: requirement, designation: designation as Data,
      release: release)
  }

  private static func matchesRunningCode(_ hash: Data) -> Bool {
    let hex = hash.map { String(format: "%02x", $0) }.joined()
    var pinned: SecRequirement?
    var running: SecCode?
    guard
      SecRequirementCreateWithString("cdhash H\"\(hex)\"" as CFString, [], &pinned)
        == errSecSuccess,
      let pinned, SecCodeCopySelf([], &running) == errSecSuccess, let running
    else { return false }
    return SecCodeCheckValidity(running, [], pinned) == errSecSuccess
  }

  private static func isDirectory(_ url: URL) -> Bool {
    (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType)
      == .typeDirectory
  }

  private static func isFile(_ url: URL) -> Bool {
    (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType)
      == .typeRegular
  }

  static func minimumOS(_ value: String) -> OperatingSystemVersion? {
    let fields = value.split(separator: ".", omittingEmptySubsequences: false)
    let numbers = fields.compactMap { Int($0) }
    guard (2...3).contains(fields.count), numbers.count == fields.count,
      numbers.allSatisfy({ $0 >= 0 }), numbers.map({ String($0) }).joined(separator: ".") == value
    else { return nil }
    return OperatingSystemVersion(
      majorVersion: numbers[0], minorVersion: numbers[1],
      patchVersion: numbers.count == 3 ? numbers[2] : 0)
  }
}
