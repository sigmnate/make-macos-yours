import CryptoKit
import Foundation
import os

struct GitHubUpdate: Sendable, Equatable {
  let version: String
  let size: Int64
  let digest: String
  let url: URL

  private static let repository = "sigmnate/make-macos-yours"
  private static let endpoint = URL(
    string: "https://api.github.com/repos/\(repository)/releases/latest")!

  private init(version: String, size: Int64, digest: String, url: URL) {
    self.version = version
    self.size = size
    self.digest = digest
    self.url = url
  }

  static func latest() async throws -> GitHubUpdate {
    try parse(await GitHubTransfer().fetch(endpoint))
  }

  static func isNewer(_ candidate: String, than installed: String) -> Bool {
    guard let next = components(candidate), let current = components(installed) else {
      return false
    }
    return current.lexicographicallyPrecedes(next)
  }

  private static func components(_ version: String) -> [UInt]? {
    guard version.utf8.count <= 62 else { return nil }
    let fields = version.split(separator: ".", omittingEmptySubsequences: false)
    guard fields.count == 3 else { return nil }
    let values = fields.compactMap { UInt($0) }
    guard values.count == 3, values.map({ String($0) }).joined(separator: ".") == version else {
      return nil
    }
    return values
  }

  static func parse(_ data: Data) throws -> Self {
    struct Release: Decodable {
      struct Asset: Decodable {
        let name, state, browserDownloadUrl: String
        let digest: String?
        let size: Int64
      }
      let tagName: String
      let draft, prerelease: Bool
      let assets: [Asset]
    }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let release = try? decoder.decode(Release.self, from: data),
      !release.draft, !release.prerelease, release.tagName.hasPrefix("v")
    else { throw UpdateRequestError.metadata }
    let version = String(release.tagName.dropFirst())
    let name = "Make-macOS-Yours-\(version)-arm64.dmg"
    let expected = "https://github.com/\(repository)/releases/download/v\(version)/\(name)"
    let matches = release.assets.filter { $0.name == name }
    guard components(version) != nil, matches.count == 1, let asset = matches.first,
      asset.state == "uploaded", (1...256 * 1024 * 1024).contains(asset.size),
      asset.browserDownloadUrl == expected, let url = URL(string: expected),
      let digest = asset.digest, digest.hasPrefix("sha256:"), digest.utf8.count == 71,
      digest.utf8.dropFirst(7).allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
    else { throw UpdateRequestError.metadata }
    return Self(version: version, size: asset.size, digest: String(digest.dropFirst(7)), url: url)
  }

  // Never use a response-supplied path or overwrite a previous download.
  func download(to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
    try Task.checkCancellation()
    guard destination.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }
    let fd = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    do {
      let transfer = GitHubTransfer(update: self, file: file, progress: progress)
      _ = try await transfer.fetch(url)
      try file.close()
      try Task.checkCancellation()
      progress(1)
    } catch {
      try? file.close()
      try? FileManager.default.removeItem(at: destination)
      throw error
    }
  }

  func matches(length: Int64, hash: SHA256.Digest) -> Bool {
    length == size && hash.map { String(format: "%02x", $0) }.joined() == digest
  }

  static func allowsCDN(_ url: URL) -> Bool {
    url.scheme == "https" && url.host == "release-assets.githubusercontent.com"
      && url.user == nil && url.password == nil && url.port == nil
      && url.path.hasPrefix("/github-production-release-asset/")
  }
}

private enum UpdateRequestError: LocalizedError {
  case metadata, integrity

  var errorDescription: String? {
    switch self {
    case .metadata:
      studioText(
        "Не удалось проверить данные релиза на GitHub.",
        "Couldn’t verify the release information from GitHub.")
    case .integrity:
      studioText(
        "Размер или SHA-256 образа не совпадает с релизом.",
        "The disk image size or SHA-256 doesn’t match the release.")
    }
  }
}

// One task per session. Only the serial delegate queue mutates the transfer
// state after resume(). Cancellation touches the URLSessionTask alone.
private final class GitHubTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  private let update: GitHubUpdate?
  private let file: FileHandle?
  private let progress: @Sendable (Double) -> Void
  private var limit: Int64 { update?.size ?? 1_048_576 }
  private var received: Int64 = 0
  private var percent: Int64 = 0
  private var hasher = SHA256()
  private var metadata = Data()
  private var failure: Error?
  private var completion: CheckedContinuation<Data, Error>?

  init(
    update: GitHubUpdate? = nil, file: FileHandle? = nil,
    progress: @escaping @Sendable (Double) -> Void = { _ in }
  ) {
    self.update = update
    self.file = file
    self.progress = progress
  }

  func fetch(_ url: URL) async throws -> Data {
    try Task.checkCancellation()
    let config = URLSessionConfiguration.ephemeral
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.urlCache = nil
    config.httpShouldSetCookies = false
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.timeoutIntervalForRequest = update == nil ? 10 : 30
    config.timeoutIntervalForResource = update == nil ? 20 : 300
    let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var request = URLRequest(url: url)
    request.setValue("Make-macOS-Yours", forHTTPHeaderField: "User-Agent")
    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    // Cancellation can arrive before the continuation exists. Publish the task
    // only once its completion can be delivered, then honor any earlier cancel.
    let active = OSAllocatedUnfairLock<URLSessionTask?>(initialState: nil)
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        completion = continuation
        let task = session.dataTask(with: request)
        active.withLock { $0 = task }
        task.resume()
        if Task.isCancelled { task.cancel() }
      }
    } onCancel: {
      active.withLock { $0 }?.cancel()
    }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    guard update != nil, let url = request.url, GitHubUpdate.allowsCDN(url) else {
      completionHandler(nil)
      return
    }
    completionHandler(request)
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
  ) {
    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
      failure = URLError(.badServerResponse)
      completionHandler(.cancel)
      return
    }
    let length = http.expectedContentLength
    guard length < 0 || (update == nil ? length <= limit : length == limit) else {
      failure = update == nil ? UpdateRequestError.metadata : UpdateRequestError.integrity
      completionHandler(.cancel)
      return
    }
    completionHandler(.allow)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    guard failure == nil else { return }
    received += Int64(data.count)
    guard received <= limit else {
      failure = update == nil ? UpdateRequestError.metadata : UpdateRequestError.integrity
      dataTask.cancel()
      return
    }
    guard let file else {
      metadata.append(data)
      return
    }
    do {
      try file.write(contentsOf: data)
      hasher.update(data: data)
      let next = received * 100 / limit
      if next > percent && next < 100 {
        percent = next
        progress(Double(received) / Double(limit))
      }
    } catch {
      failure = error
      dataTask.cancel()
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard let completion else { return }
    self.completion = nil
    if let error = failure ?? error {
      completion.resume(throwing: error)
      return
    }
    if let update {
      guard update.matches(length: received, hash: hasher.finalize()) else {
        completion.resume(throwing: UpdateRequestError.integrity)
        return
      }
    }
    completion.resume(returning: metadata)
  }
}
