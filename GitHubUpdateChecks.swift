#if STUDIO_TESTS
  import CryptoKit
  import Foundation

  enum GitHubUpdateChecks {
    static func run() throws {
      precondition(GitHubUpdate.isNewer("1.10.0", than: "1.9.99"))
      precondition(GitHubUpdate.isNewer("1.0.11", than: "1.0.2"))
      precondition(!GitHubUpdate.isNewer("1.0.11", than: "1.0.11"))
      precondition(!GitHubUpdate.isNewer("1.99.0", than: "2.0.0"))
      for invalid in [
        "", "v2.0.0", "2.0", "2..1", "2.0.0.1", "2.01.0", "+2.0.0", "2.0.0-beta", "2.0.0+7",
        "２.0.0", "2.0.0\n",
      ] {
        precondition(!GitHubUpdate.isNewer(invalid, than: "0.0.0"))
        precondition(!GitHubUpdate.isNewer("3.0.0", than: invalid))
      }
      print("PASS numeric GitHub version ordering and rejection of non-release tags")

      let name = "Make-macOS-Yours-1.2.3-arm64.dmg"
      let url = "https://github.com/sigmnate/make-macos-yours/releases/download/v1.2.3/" + name
      let data = Data("DMG".utf8)
      let hash = SHA256.hash(data: data)
      let digest = hash.map { String(format: "%02x", $0) }.joined()
      let file: [String: Any] = [
        "name": name, "size": data.count, "state": "uploaded", "browser_download_url": url,
        "digest": "sha256:" + digest,
      ]
      func parse(_ edits: [String: Any] = [:], asset: [String: Any] = [:]) throws -> GitHubUpdate {
        let release: [String: Any] = [
          "tag_name": "v1.2.3", "draft": false, "prerelease": false,
          "assets": [file.merging(asset) { _, next in next }],
        ]
        let json = try JSONSerialization.data(
          withJSONObject: release.merging(edits) { _, next in next })
        return try GitHubUpdate.parse(json)
      }
      let update = try parse()
      precondition(update.version == "1.2.3" && update.url.absoluteString == url)
      precondition(update.matches(length: 3, hash: hash))
      precondition(!update.matches(length: 2, hash: hash))
      precondition(!update.matches(length: 3, hash: SHA256.hash(data: Data("bad".utf8))))
      let invalidReleases: [[String: Any]] = [
        ["draft": true], ["prerelease": true], ["tag_name": "1.2.3"], ["tag_name": "v1.2.4"],
        ["assets": []], ["assets": [file, file]],
      ]
      for bad in invalidReleases { precondition((try? parse(bad)) == nil) }
      let invalidAssets: [[String: Any]] = [
        ["name": "Make-macOS-Yours-1.2.3-x86_64.dmg"], ["state": "starter"], ["size": 0],
        ["size": 256 * 1024 * 1024 + 1], ["digest": NSNull()], ["digest": "sha256:abc"],
        ["digest": "sha256:" + String(repeating: "z", count: 64)],
        ["browser_download_url": url + "?source=other"],
        ["browser_download_url": url.replacingOccurrences(of: "sigmnate", with: "someone")],
      ]
      for bad in invalidAssets { precondition((try? parse(asset: bad)) == nil) }
      let cdn = "release-assets.githubusercontent.com"
      let path = "/github-production-release-asset/123/example?signature=example"
      precondition(GitHubUpdate.allowsCDN(URL(string: "https://" + cdn + path)!))
      for prefix in [
        "http://" + cdn, "https://" + cdn + ".invalid", "https://" + cdn + "@example.com",
        "https://name@" + cdn, "https://" + cdn + ":8443", "https://127.0.0.1",
      ] {
        precondition(!GitHubUpdate.allowsCDN(URL(string: prefix + path)!))
      }
      print("PASS stable release, exact GitHub asset, trusted redirects, size and SHA-256")
    }
  }
#endif
