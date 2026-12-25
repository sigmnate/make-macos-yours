import Accelerate
import AppKit
import Combine
import CoreMedia
import ScreenCaptureKit
import os

// One short stereo analysis window. There is no audio file, playback engine or network path.
private final class NotchSpectrum {
  static let silence = [CGFloat](repeating: 0, count: 5)
  private static let count = 2048
  private static let hop = count / 2
  private let fft: vDSP.DiscreteFourierTransform<Float>
  private let window: [Float]
  private let rotated: [Float]
  private let bins: [Range<Int>]
  private let release: CGFloat
  private let normalization: Float
  private var left = [Float](repeating: 0, count: count)
  private var right = [Float](repeating: 0, count: count)
  private var inputR = [Float](repeating: 0, count: count)
  private var inputI = [Float](repeating: 0, count: count)
  private var real = [Float](repeating: 0, count: count)
  private var imag = [Float](repeating: 0, count: count)
  private var cursor = 0
  private var envelope = silence

  init(rate: Double) throws {
    fft = try vDSP.DiscreteFourierTransform(
      previous: nil, count: Self.count, direction: .forward, transformType: .complexComplex,
      ofType: Float.self)
    let weights = vDSP.window(
      ofType: Float.self, usingSequence: .hanningDenormalized, count: Self.count,
      isHalfWindow: false)
    window = weights
    rotated = Array(weights.suffix(Self.hop) + weights.prefix(Self.hop))
    normalization = 1 / (2 * Float(Self.count) * vDSP.sumOfSquares(weights))
    release = exp(-Double(Self.hop) / (rate * 0.13))
    let edges = [30.0, 140, 400, 1_250, 4_300, 18_000].map {
      min(Self.hop, max(1, Int(ceil($0 * Double(Self.count) / rate))))
    }
    bins = zip(edges, edges.dropFirst()).map { $0..<$1 }
  }

  // Input may be stereo planar, stereo interleaved or mono. Consume all samples, even if
  // the callback spans a hop boundary. Only the latest spectrum leaves the audio queue.
  func consume(
    _ a: UnsafePointer<Float>, _ b: UnsafePointer<Float>, stride: Int, frames: Int
  ) -> [CGFloat]? {
    var updated = false
    for i in 0..<frames {
      let l = a[i * stride]
      let r = b[i * stride]
      left[cursor] = l.isFinite ? max(-1, min(1, l)) : 0
      right[cursor] = r.isFinite ? max(-1, min(1, r)) : 0
      cursor += 1
      if cursor == Self.count { cursor = 0 }
      if cursor == Self.hop || cursor == 0 {
        analyze()
        updated = true
      }
    }
    return updated ? envelope : nil
  }

  private func analyze() {
    // Rotate the Hann window instead of shifting samples at each half-window boundary.
    let weights = cursor == 0 ? window : rotated
    vDSP.multiply(left, weights, result: &inputR)
    vDSP.multiply(right, weights, result: &inputI)
    fft.transform(
      inputReal: inputR, inputImaginary: inputI, outputReal: &real, outputImaginary: &imag)
    for (index, range) in bins.enumerated() {
      // Packing L + iR in one complex FFT and summing mirrored powers preserves both
      // channels, including out-of-phase stereo signals that would cancel in mono.
      var power: Float = 0
      for k in range {
        let j = Self.count - k
        power += real[k] * real[k] + imag[k] * imag[k]
        power += real[j] * real[j] + imag[j] * imag[j]
      }
      let db = 10 * log10(max(1e-10, power * normalization))
      let target = max(0, min(1, CGFloat((db + 60) / 56)))
      let level = max(target, envelope[index] * release)
      envelope[index] = level < 0.005 ? 0 : level
    }
  }
}

private final class NotchAudioOutput: NSObject, SCStreamOutput, SCStreamDelegate {
  struct Reading {
    var values = NotchSpectrum.silence
    var timestamp: ContinuousClock.Instant?
    var failed = false
  }

  let queue = DispatchQueue(label: "studio.notch.spectrum", qos: .userInitiated)
  let latest = OSAllocatedUnfairLock(initialState: Reading())
  // Only the serial sample queue touches the FFT buffers.
  private var spectrum: NotchSpectrum?
  private var sampleRate = 0.0
  private var received: ContinuousClock.Instant?

  func stream(_ stream: SCStream, didStopWithError error: Error) {
    latest.withLock { $0.failed = true }
  }

  func stream(
    _ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard type == .audio, buffer.isValid, buffer.dataReadiness == .ready,
      let format = buffer.formatDescription,
      let pcm = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
      pcm.mFormatID == kAudioFormatLinearPCM, pcm.mBitsPerChannel == 32,
      pcm.mFormatFlags & kAudioFormatFlagIsFloat != 0,
      pcm.mFormatFlags & kAudioFormatFlagIsBigEndian == 0,
      (32_000...96_000).contains(pcm.mSampleRate), (1...2).contains(pcm.mChannelsPerFrame),
      (1...16_384).contains(buffer.numSamples)
    else { return }
    do {
      let now = ContinuousClock.now
      if pcm.mSampleRate != sampleRate || (received ?? now).duration(to: now) >= .milliseconds(250)
      {
        spectrum = try NotchSpectrum(rate: pcm.mSampleRate)
        sampleRate = pcm.mSampleRate
      }
      received = now
      let frames = buffer.numSamples
      let channels = Int(pcm.mChannelsPerFrame)
      let planar = pcm.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
      let stride = planar ? 1 : channels
      guard pcm.mBytesPerFrame == stride * MemoryLayout<Float>.stride else { return }
      try buffer.withAudioBufferList(flags: .audioBufferListAssure16ByteAlignment) { list, _ in
        guard list.count == (planar ? channels : 1),
          list.allSatisfy({
            $0.mNumberChannels == stride && $0.mData != nil
              && $0.mDataByteSize >= frames * Int(pcm.mBytesPerFrame)
          }),
          let left = list[0].mData?.assumingMemoryBound(to: Float.self),
          let last = list[list.count - 1].mData?.assumingMemoryBound(to: Float.self)
        else { return }
        let right = planar ? last : left.advanced(by: channels - 1)
        if let result = spectrum?.consume(left, right, stride: stride, frames: frames) {
          latest.withLock {
            $0.values = result
            $0.timestamp = .now
          }
        }
      }
    } catch {
      latest.withLock { $0.failed = true }
    }
  }
}

@MainActor final class NotchAudio: ObservableObject {
  @Published private(set) var levels = NotchSpectrum.silence
  @Published private(set) var available = false

  private struct Target: Equatable {
    let bundleID: String
    let pid: pid_t?

    func application(in content: SCShareableContent) -> SCRunningApplication? {
      let matches = content.applications.filter {
        $0.bundleIdentifier == bundleID && $0.processID > 0 && $0.processID != getpid()
      }
      if let pid {
        if let app = matches.first(where: { $0.processID == pid }) { return app }
        // MediaRemote can identify the WebKit GPU helper. Never capture the shared
        // helper itself. Require an unambiguous match for the provided parent bundle.
        guard
          NSRunningApplication(processIdentifier: pid)?.bundleIdentifier?
            .hasPrefix("com.apple.WebKit.") == true
        else { return nil }
      }
      return matches.count == 1 ? matches.first : nil
    }
  }

  private var target: Target?
  private var task: Task<Void, Never>?

  func start(bundleID: String, pid: pid_t?) {
    guard !bundleID.isEmpty, !bundleID.hasPrefix("com.apple.WebKit."),
      pid.map({ $0 > 0 && $0 != getpid() }) ?? true, CGPreflightScreenCaptureAccess()
    else {
      stop()
      return
    }
    let request = Target(bundleID: bundleID, pid: pid)
    guard target != request else { return }
    stop()
    let previous = task
    target = request
    task = Task { [weak self] in
      // Old callbacks write to their own mailbox. Tear down the old stream before
      // starting another, even if the target changed during startCapture().
      await previous?.value
      guard !Task.isCancelled else { return }
      defer { if !Task.isCancelled { self?.reset() } }
      do {
        guard CGPreflightScreenCaptureAccess() else { return }
        let content = try await SCShareableContent.excludingDesktopWindows(
          true, onScreenWindowsOnly: false)
        guard !Task.isCancelled, let app = request.application(in: content),
          let owner = NSRunningApplication(processIdentifier: app.processID),
          owner.bundleIdentifier == request.bundleID, !owner.isTerminated,
          let display = content.displays.first
        else { return }
        let filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
        if #available(macOS 15.2, *) {
          guard filter.includedApplications.count == 1,
            filter.includedApplications.first?.processID == app.processID,
            filter.includedApplications.first?.bundleIdentifier == request.bundleID
          else { return }
        } else if filter.style != .application {
          return
        }
        guard CGPreflightScreenCaptureAccess(), !Task.isCancelled else { return }
        let config = SCStreamConfiguration()
        // Only .audio is registered. Keep compositor work minimal on systems that
        // still configure a visual surface even when there is no video consumer.
        config.width = 16
        config.height = 16
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        config.showsCursor = false
        config.queueDepth = 3
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        if #available(macOS 15, *) { config.captureMicrophone = false }
        let output = NotchAudioOutput()
        let stream = SCStream(filter: filter, configuration: config, delegate: output)
        try stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: output.queue)
        defer { try? stream.removeStreamOutput(output, type: .audio) }
        try await stream.startCapture()
        let began = ContinuousClock.now
        while !Task.isCancelled {
          let current = output.latest.withLock { $0 }
          let age = (current.timestamp ?? began).duration(to: .now)
          // A player can announce a track well before it decodes the first sample.
          // Clear the UI promptly on a gap but leave time for buffering to recover.
          if current.failed || owner.isTerminated || age > .seconds(15) { break }
          let fresh = current.timestamp != nil && age < .milliseconds(250)
          self?.publish(fresh ? current.values : NotchSpectrum.silence, usable: fresh)
          do { try await Task.sleep(for: .milliseconds(age > .seconds(1) ? 180 : 40)) } catch {
            break
          }
        }
        if !Task.isCancelled { self?.reset() }
        try? await stream.stopCapture()
      } catch {
        // No alternate display capture or system mix when the application is unavailable.
      }
    }
  }

  func stop() {
    task?.cancel()
    reset()
  }

  private func reset() {
    target = nil
    publish(NotchSpectrum.silence, usable: false)
  }

  private func publish(_ values: [CGFloat], usable: Bool) {
    if levels != values { levels = values }
    if available != usable { available = usable }
  }

  isolated deinit { task?.cancel() }
}

#if STUDIO_TESTS
  extension NotchAudio {
    // Offline numeric fixtures only. Never instantiate a stream or inspect running apps.
    static func runChecks() {
      let rate = 48_000.0
      func meter() -> NotchSpectrum {
        guard let dsp = try? NotchSpectrum(rate: rate) else {
          preconditionFailure("Could not create DFT")
        }
        return dsp
      }
      func feed(_ dsp: NotchSpectrum, _ samples: [Float], inverse: Bool = false) -> [CGFloat]? {
        let other = inverse ? samples.map { -$0 } : samples
        return samples.withUnsafeBufferPointer { a in
          other.withUnsafeBufferPointer { b in
            dsp.consume(a.baseAddress!, b.baseAddress!, stride: 1, frames: samples.count)
          }
        }
      }
      let silent = [Float](repeating: 0, count: 2048)
      let empty = meter()
      precondition(feed(empty, silent) == NotchSpectrum.silence)
      precondition(feed(empty, [Float](repeating: .nan, count: 2048)) == NotchSpectrum.silence)

      for (index, hz) in [93.75, 250.0, 750, 2_250, 9_000].enumerated() {
        let samples = (0..<4096).map { Float(0.25 * sin(2 * Double.pi * hz * Double($0) / rate)) }
        let response = feed(meter(), samples, inverse: true)!
        precondition(response.count == 5 && response.allSatisfy { (0...1).contains($0) })
        precondition(response[index] > 0.7 && response.firstIndex(of: response.max()!) == index)
        let interleaved = samples.flatMap { [$0, -$0] }
        let stereo = interleaved.withUnsafeBufferPointer { data in
          meter().consume(
            data.baseAddress!, data.baseAddress! + 1, stride: 2, frames: samples.count)
        }
        precondition(stereo == response)
      }
      print("PASS five distinct notch audio bands, stereo phase, silence and invalid samples")

      let broadband = meter()
      var impulse = silent
      impulse[0] = 1
      let first = feed(broadband, impulse)!
      let next = feed(broadband, silent)!
      precondition(first.allSatisfy { $0 > 0 })
      precondition(zip(first, next).allSatisfy { $0 > $1 && $1 > 0 })
      precondition(feed(broadband, [Float](repeating: 0, count: 48_000)) == NotchSpectrum.silence)
      var seed: UInt32 = 123
      let noise = (0..<4096).map { _ -> Float in
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Float(seed) / Float(UInt32.max) - 0.5
      }
      let contiguous = feed(meter(), noise)!
      let chunks = meter()
      var split: [CGFloat]?
      for offset in stride(from: 0, to: noise.count, by: 480) {
        if let result = feed(chunks, Array(noise[offset..<min(offset + 480, noise.count)])) {
          split = result
        }
      }
      precondition(split == contiguous && contiguous.allSatisfy { $0 > 0 && $0 <= 1 })
      print("PASS notch audio boundary impulse, release to zero and irregular PCM callbacks")
    }
  }
#endif
