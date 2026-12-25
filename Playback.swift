import AppKit
import Combine
import ImageIO

// One complete snapshot. MediaRemoteAdapter reports times in microseconds.
// The clock only advances in the visible SwiftUI timeline, never by polling.
struct PlaybackTrack: Sendable {
  let id: String
  let title: String
  let artist: String
  let source: String
  let bundleID: String
  let pid: pid_t?
  let isPlaying: Bool
  let duration: Double
  let canSeek: Bool
  let canGoPrevious: Bool
  let canGoNext: Bool
  let playCommand: Int?
  var canToggle: Bool { playCommand != nil }
  private var elapsed: Double
  private var sampleTime: Date
  private let rate: Double

  init?(_ info: [String: Any], now: Date = Date()) {
    func text(_ key: String) -> String {
      (info[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    func seconds(_ key: String) -> Double? {
      guard let n = info[key] as? Double, n.isFinite, n >= 0 else { return nil }
      return n / 1_000_000
    }
    let parent = text("parentApplicationBundleIdentifier")
    let app = parent.isEmpty ? text("bundleIdentifier") : parent
    guard !app.isEmpty, let playing = info["playing"] as? Bool else { return nil }
    bundleID = app
    pid = (info["processIdentifier"] as? Int).flatMap { $0 > 0 ? pid_t(exactly: $0) : nil }
    let label = text("title")
    artist = text("artist")
    let item = text("contentItemIdentifier")
    id = [
      app, text("bundleIdentifier"), item.isEmpty ? text("uniqueIdentifier") : item,
      label, artist, text("album"),
    ].joined(separator: "\u{1F}")
    source =
      NSRunningApplication.runningApplications(withBundleIdentifier: app).first?.localizedName
      ?? app.components(separatedBy: ".").last ?? app
    title = label.isEmpty ? source : label
    isPlaying = playing
    let length = seconds("durationMicros") ?? 0
    duration = length <= 31_536_000 ? length : 0
    let position = seconds("elapsedTimeMicros")
    elapsed = min(position ?? 0, duration > 0 ? duration : 31_536_000)
    let timestamp = seconds("timestampEpochMicros") ?? 0
    sampleTime = timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : now
    let speed = info["playbackRate"] as? Double ?? 1
    rate = playing && position != nil ? (speed > 0 && speed <= 32 ? speed : 1) : 0

    let commands = info["supportedCommands"] as? [[String: Any]] ?? []
    func supports(_ code: Int) -> Bool {
      commands.isEmpty
        || commands.contains {
          ($0["id"] as? Int) == code && ($0["enabled"] as? Bool) != false
        }
    }
    let direct = playing ? 1 : 0
    playCommand = supports(2) ? 2 : (supports(direct) ? direct : nil)
    let locked = (info["prohibitsSkip"] as? Bool) == true
    canGoPrevious = !locked && supports(5)
    canGoNext = !locked && supports(4)
    // SeekToPlaybackPosition, distinct from next/previous and ±15s.
    canSeek = !locked && duration > 0 && position != nil && supports(24)
  }

  func position(at date: Date) -> Double {
    let value = elapsed + max(0, date.timeIntervalSince(sampleTime)) * rate
    return min(duration > 0 ? duration : 31_536_000, max(0, value))
  }

  mutating func move(to seconds: Double, at date: Date) {
    elapsed = min(duration, max(0, seconds))
    sampleTime = date
  }
}

struct PlaybackSnapshot: Sendable {
  let track: PlaybackTrack
  let cover: CGImage?
  let palette: ArtworkPalette?
  let updatesCover: Bool

  init?(_ payload: [String: Any], updatesCover: Bool = true) {
    self.updatesCover = updatesCover
    guard let track = PlaybackTrack(payload) else { return nil }
    self.track = track
    // Decode only a Retina-sized thumbnail off the main thread. Never open a
    // URL from a remote page or write the metadata to a cache.
    guard let encoded = payload["artworkData"] as? String,
      let data = Data(base64Encoded: encoded),
      let image = CGImageSourceCreateWithData(data as CFData, nil)
    else {
      cover = nil
      palette = nil
      return
    }
    let thumbnail = CGImageSourceCreateThumbnailAtIndex(
      image, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 224,
        kCGImageSourceShouldCacheImmediately: true,
      ] as CFDictionary)
    cover = thumbnail
    // Derive colors once per received image on the adapter queue. No image
    // work occurs on the audio queue or in the 25 Hz SwiftUI meter.
    palette = thumbnail.flatMap(ArtworkPalette.extract(from:))
  }
}

// The adapter sends a full snapshot for each new item, then patches.
// Discard the original encoded image after decoding its thumbnail once.
struct PlaybackStream {
  private var fields = [String: Any]()
  mutating func apply(_ payload: [String: Any], diff: Bool) -> PlaybackSnapshot? {
    if !diff { fields.removeAll() }
    for (key, value) in payload {
      fields[key] = value is NSNull ? nil : value
    }
    defer { fields.removeValue(forKey: "artworkData") }
    return PlaybackSnapshot(fields, updatesCover: !diff || payload["artworkData"] != nil)
  }
}

private enum PlaybackAdapter {
  static func process(_ arguments: [String], output: Pipe? = nil) -> Process? {
    guard let resources = Bundle.main.resourceURL, let frameworks = Bundle.main.privateFrameworksURL
    else { return nil }
    let script = resources.appendingPathComponent("mediaremote-adapter.pl")
    let framework = frameworks.appendingPathComponent("MediaRemoteAdapter.framework")
    guard FileManager.default.fileExists(atPath: script.path),
      FileManager.default.fileExists(atPath: framework.path)
    else { return nil }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
    process.arguments = [script.path, framework.path] + arguments
    process.environment = ["PATH": "/usr/bin:/bin"]
    process.standardInput = FileHandle.nullDevice
    if let output {
      process.standardOutput = output
    } else {
      process.standardOutput = FileHandle.nullDevice
    }
    process.standardError = FileHandle.nullDevice
    return process
  }

  // One event stream serves both compact and expanded playback. The cap
  // bounds memory even if a source emits a malformed or oversized image.
  static func read(_ file: FileHandle, receive: (PlaybackSnapshot?) -> Void) {
    var state = PlaybackStream()
    var line = Data()
    var skipping = false
    while true {
      let chunk = autoreleasepool { file.availableData }
      guard !chunk.isEmpty else { return }
      var start = chunk.startIndex
      while start < chunk.endIndex {
        let end = chunk[start...].firstIndex(of: 10) ?? chunk.endIndex
        if line.count + end - start > 16 * 1024 * 1024 { skipping = true }
        if !skipping { line.append(chunk[start..<end]) }
        if end < chunk.endIndex {
          autoreleasepool {
            let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any]
            if !skipping, event?["type"] as? String == "data",
              let payload = event?["payload"] as? [String: Any]
            {
              receive(state.apply(payload, diff: event?["diff"] as? Bool == true))
            } else {
              state = PlaybackStream()
              receive(nil)
            }
          }
          line = Data()
          skipping = false
        }
        start = end + 1
      }
    }
  }

  static func run(_ args: [String], output: Bool = false) -> Data? {
    let pipe = output ? Pipe() : nil
    guard let process = process(args, output: pipe) else { return nil }
    do { try process.run() } catch { return nil }
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [weak process] in
      if let process, process.isRunning { process.terminate() }
    }
    let data = pipe?.fileHandleForReading.readDataToEndOfFile() ?? Data()
    process.waitUntilExit()
    return process.terminationStatus == 0 ? data : nil
  }

  static func current() -> PlaybackTrack? {
    guard
      let data = run(["get", "--micros", "--allow-missing-title", "--no-artwork"], output: true),
      let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return PlaybackTrack(dict)
  }
}

@MainActor final class NotchPlayback: ObservableObject {
  @Published private(set) var track: PlaybackTrack?
  @Published private(set) var artwork: NSImage?
  @Published private(set) var palette: ArtworkPalette?
  @Published private(set) var showingPlayer = false
  @Published private(set) var loading = false
  @Published private(set) var seekUnavailable = false
  @Published private(set) var isScrubbing = false
  var scrubbingChanged: ((Bool) -> Void)?
  var activityChanged: (() -> Void)?
  private var reconnect: Task<Void, Never>?
  private var retryDelay = 1
  private var stream: Process?
  private var userChosePage = false
  private var seekRevision: UInt = 0
  private var pendingPosition: Double?
  private let commands = DispatchQueue(label: "studio.notch.media.commands", qos: .userInitiated)

  func start() {
    guard stream == nil, reconnect == nil else { return }
    let pipe = Pipe()
    guard
      let process = PlaybackAdapter.process(
        ["stream", "--micros", "--allow-missing-title", "--debounce=70"], output: pipe)
    else { return }
    do { try process.run() } catch { return }
    stream = process
    // Avoid briefly offering a timer or shortcut under the pointer before
    // the first Now Playing event. An unavailable service never blocks the UI.
    loading = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
      guard let self, self.stream === process, self.loading else { return }
      self.loading = false
    }
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      PlaybackAdapter.read(pipe.fileHandleForReading) { snapshot in
        DispatchQueue.main.async { [weak self] in
          guard let self, self.stream === process else { return }
          self.retryDelay = 1
          self.update(snapshot)
        }
      }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.stream === process else { return }
        self.stream = nil
        self.update(nil)
        // A media service restart must not leave a permanent blank notch.
        let delay = self.retryDelay
        self.retryDelay = min(60, delay * 2)
        self.reconnect = Task { [weak self] in
          do { try await Task.sleep(for: .seconds(delay)) } catch { return }
          self?.reconnect = nil
          self?.start()
        }
      }
    }
  }

  func resetPage() {
    userChosePage = false
    showingPlayer = track?.isPlaying == true
  }

  func stop() {
    reconnect?.cancel()
    reconnect = nil
    retryDelay = 1
    guard stream != nil || track != nil || loading else { return }
    let process = stream
    stream = nil
    if let process, process.isRunning { process.terminate() }
    update(nil)
  }

  func update(_ snapshot: PlaybackSnapshot?) {
    let old = track
    defer {
      if old?.isPlaying != track?.isPlaying || old?.pid != track?.pid
        || old?.id != track?.id
      {
        activityChanged?()
      }
    }
    if loading { loading = false }
    guard let snapshot else {
      setScrubbing(false)
      showingPlayer = false
      userChosePage = false
      seekUnavailable = false
      track = nil
      artwork = nil
      palette = nil
      seekRevision &+= 1
      pendingPosition = nil
      return
    }
    let next = snapshot.track
    let changed = track?.id != next.id
    if changed {
      seekUnavailable = false
      setScrubbing(false)
      pendingPosition = nil
      seekRevision &+= 1
    }
    if let position = pendingPosition {
      // Late artist/artwork updates can carry the position before our seek.
      if abs(next.position(at: Date()) - position) < 2 { pendingPosition = nil }
    }
    if pendingPosition == nil { track = next }
    if changed || snapshot.updatesCover {
      artwork = snapshot.cover.map { NSImage(cgImage: $0, size: .zero) }
      if palette != snapshot.palette { palette = snapshot.palette }
    }
    if next.isPlaying && !userChosePage && !showingPlayer { showingPlayer = true }
  }

  func switchPage() {
    guard track != nil else { return }
    userChosePage = true
    showingPlayer.toggle()
  }

  func setScrubbing(_ active: Bool) {
    guard isScrubbing != active else { return }
    isScrubbing = active
    scrubbingChanged?(active)
  }

  func seek(to seconds: Double, trackID: String) {
    guard var current = track, current.id == trackID, current.canSeek, seconds.isFinite else {
      return
    }
    let value = min(max(0, seconds), current.duration)
    let previous = current
    seekUnavailable = false
    current.move(to: value, at: Date())
    track = current
    seekRevision &+= 1
    let revision = seekRevision
    pendingPosition = value
    sendSeek(value, previous: previous, revision: revision, retry: false)
  }

  private func sendSeek(_ value: Double, previous: PlaybackTrack, revision: UInt, retry: Bool) {
    commands.async { [weak self] in
      // Recheck the active source after dragging. The global transport can
      // switch players before the next stream notification reaches us.
      if let live = PlaybackAdapter.current(), live.id == previous.id, live.canSeek {
        _ = PlaybackAdapter.run(["seek", String(Int64((value * 1_000_000).rounded()))])
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) { [weak self] in
        guard let self, self.seekRevision == revision, self.pendingPosition != nil else { return }
        self.checkSeek(value, previous: previous, revision: revision, retry: retry)
      }
    }
  }

  private func checkSeek(_ value: Double, previous: PlaybackTrack, revision: UInt, retry: Bool) {
    commands.async { [weak self] in
      let live = PlaybackAdapter.current()
      DispatchQueue.main.async { [weak self] in
        guard let self, self.seekRevision == revision, self.pendingPosition != nil else { return }
        let now = Date()
        // Some players report a seek command as received without moving.
        // Retry once only while still on the original, unmodified timeline.
        if !retry, let live, live.id == previous.id, live.canSeek,
          live.isPlaying == previous.isPlaying,
          abs(live.position(at: now) - previous.position(at: now)) < 1.25,
          abs(live.position(at: now) - value) > 2
        {
          self.sendSeek(value, previous: previous, revision: revision, retry: true)
          return
        }
        self.pendingPosition = nil
        let actual = live?.id == previous.id ? live : nil
        let expected = self.track?.position(at: now) ?? value
        self.track = actual ?? previous
        if actual == nil || abs((actual?.position(at: now) ?? 0) - expected) > 2 {
          self.seekUnavailable = true
          DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.seekRevision == revision else { return }
            self.seekUnavailable = false
          }
        }
      }
    }
  }

  func previous() { if track?.canGoPrevious == true { send(5) } }
  func next() { if track?.canGoNext == true { send(4) } }
  func togglePlayPause() { if let code = track?.playCommand { send(code) } }
  private func send(_ code: Int) {
    guard let id = track?.id else { return }
    commands.async {
      guard PlaybackAdapter.current()?.id == id else { return }
      _ = PlaybackAdapter.run(["send", String(code)])
    }
  }
}
