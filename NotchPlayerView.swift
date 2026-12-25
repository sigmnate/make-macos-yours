import AppKit
import SwiftUI

struct NotchPlayerView: View {
  @ObservedObject var player: NotchPlayback
  let tint: Color

  var body: some View {
    Group {
      if let track = player.track {
        HStack(spacing: 15) {
          cover
          VStack(spacing: 0) {
            HStack(spacing: 9) {
              metadata(track)
              transport(track)
            }
            .frame(height: 40)
            Spacer(minLength: 4)
            NotchScrubber(track: track, player: player, tint: tint)
              .id(track.id)
          }
          .frame(height: 80)
        }
      } else {
        Label(studioText("Ничего не играет", "Nothing playing"), systemImage: "music.note")
          .font(.system(size: 14, weight: .medium))
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity)
    .frame(height: 100)
    .foregroundStyle(.white)
    .environment(\.colorScheme, .dark)
  }

  private var cover: some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    return ZStack {
      Color(white: 0.09)
      if let art = player.artwork, art.size.width > 0, art.size.height > 0 {
        Image(nsImage: art).resizable().interpolation(.high).scaledToFill()
      } else {
        LinearGradient(
          colors: [tint.opacity(0.32), tint.opacity(0.06)],
          startPoint: .topLeading, endPoint: .bottomTrailing)
        Image(systemName: "music.note").font(.system(size: 30, weight: .medium))
          .foregroundStyle(.white.opacity(0.88))
      }
    }
    .frame(width: 80, height: 80)
    .clipShape(shape)
    .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.75))
    .accessibilityHidden(true)
  }

  private func metadata(_ track: PlaybackTrack) -> some View {
    let title = track.title.isEmpty ? studioText("Без названия", "Untitled") : track.title
    return VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.system(size: 15, weight: .semibold))
      if !track.artist.isEmpty {
        Text(track.artist).font(.system(size: 12, weight: .medium)).foregroundStyle(
          .white.opacity(0.66))
      }
    }
    .lineLimit(1)
    .truncationMode(.tail)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
    .help([title, track.artist].filter { !$0.isEmpty }.joined(separator: " — "))
  }

  private func transport(_ track: PlaybackTrack) -> some View {
    HStack(spacing: 4) {
      control(
        "backward.fill", studioText("Предыдущий трек", "Previous track"),
        enabled: track.canGoPrevious
      ) {
        player.previous()
      }
      control(
        track.isPlaying ? "pause.fill" : "play.fill",
        track.isPlaying ? studioText("Пауза", "Pause") : studioText("Воспроизвести", "Play"),
        enabled: track.canToggle, primary: true
      ) { player.togglePlayPause() }
      control("forward.fill", studioText("Следующий трек", "Next track"), enabled: track.canGoNext)
      { player.next() }
    }
    .fixedSize()
  }

  private func control(
    _ symbol: String, _ label: String, enabled: Bool, primary: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: primary ? 16 : 15, weight: .semibold))
        .foregroundStyle(primary ? Color.black : .white)
        .offset(x: symbol == "play.fill" ? 1 : 0)
        .frame(width: primary ? 36 : 30, height: 36)
        .background(primary ? Color.white : .clear, in: Circle())
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!enabled)
    .opacity(enabled ? 1 : 0.70)
    .help(label)
    .accessibilityLabel(label)
    .accessibilityIdentifier("notch.player." + symbol)
  }
}

private struct NotchScrubber: View {
  let track: PlaybackTrack
  let player: NotchPlayback
  let tint: Color
  @EditorState private var draft: Double?
  @EditorState private var hovered = false
  @GestureState private var dragging = false
  @FocusState private var focused: Bool

  private var duration: Double { track.duration.isFinite ? max(0, track.duration) : 0 }
  private var enabled: Bool { track.canSeek && duration > 0 }
  private func elapsed(_ date: Date) -> Double {
    let value = draft ?? track.position(at: date)
    guard value.isFinite else { return 0 }
    return duration > 0 ? min(duration, max(0, value)) : max(0, value)
  }
  private func stamp(_ time: Double) -> String {
    let t = Int(min(359999, max(0, time)))
    if t >= 3600 { return String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) }
    return String(format: "%d:%02d", t / 60, t % 60)
  }

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 12, paused: !track.isPlaying || draft != nil)) {
      ctx in
      let time = elapsed(ctx.date)
      VStack(spacing: 0) {
        rail(time)
        HStack(spacing: 5) {
          Text(stamp(time))
          Spacer(minLength: 1)
          if player.seekUnavailable {
            Text(studioText("Перемотка недоступна", "Can’t seek"))
              .foregroundStyle(.orange).lineLimit(1).minimumScaleFactor(0.75)
          } else if !track.source.isEmpty {
            HStack(spacing: 4) {
              Image(systemName: "waveform").foregroundStyle(tint).accessibilityHidden(true)
              Text(track.source).lineLimit(1).truncationMode(.tail)
            }.foregroundStyle(.white.opacity(0.76)).layoutPriority(-1)
          }
          Spacer(minLength: 1)
          Text(duration > 0 ? stamp(duration) : "–:––")
        }
        .font(.system(size: 10.5, weight: .medium, design: .rounded).monospacedDigit())
        .foregroundStyle(.white.opacity(0.62))
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(
        studioText("Позиция воспроизведения", "Playback position")
          + (track.source.isEmpty ? "" : ", " + track.source)
      )
      .accessibilityValue(
        duration > 0 ? stamp(time) + studioText(" из ", " of ") + stamp(duration) : stamp(time)
      )
      .accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: step(5)
        case .decrement: step(-5)
        @unknown default: break
        }
      }
    }
    .frame(height: 35)
    .disabled(!enabled)
    .focusable(enabled)
    .focused($focused)
    .focusEffectDisabled()
    .onKeyPress(.leftArrow) {
      step(-5)
      return .handled
    }
    .onKeyPress(.rightArrow) {
      step(5)
      return .handled
    }
    .onKeyPress(.space) {
      guard track.canToggle else { return .ignored }
      player.togglePlayPause()
      return .handled
    }
    .onChange(of: dragging) { _, active in if !active { finish() } }
    .onChange(of: enabled) { _, allowed in if !allowed { finish() } }
    .onDisappear { finish() }
  }

  private func rail(_ time: Double) -> some View {
    GeometryReader { bounds in
      let width = max(1, bounds.size.width - 12)
      let offset = duration > 0 ? width * time / duration : 0
      let active = enabled && (hovered || draft != nil || focused)
      let height: CGFloat = active ? 6 : 4
      ZStack(alignment: .leading) {
        Capsule().fill(.white.opacity(0.24)).frame(width: width, height: height)
        Capsule().fill(tint).frame(width: offset, height: height)
        if enabled {
          Circle().fill(.white).frame(width: 12, height: 12)
            .scaleEffect(active ? 1 : 0.72).offset(x: offset - 6)
        }
      }
      .frame(width: width, height: bounds.size.height, alignment: .leading)
      .padding(.horizontal, 6)
      .contentShape(Rectangle())
      .onHover { hovered = $0 }
      .gesture(
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
          .updating($dragging) { _, state, _ in state = true }
          .onChanged { sample in
            guard enabled, player.track?.id == track.id else { return }
            if draft == nil { player.setScrubbing(true) }
            draft = duration * min(1, max(0, (sample.location.x - 6) / width))
          }
          .onEnded { sample in
            defer { finish() }
            guard draft != nil else { return }
            commit(duration * min(1, max(0, (sample.location.x - 6) / width)))
          }, including: enabled ? .all : .none)
    }
    .frame(height: 22)
  }

  private func finish() {
    guard draft != nil else { return }
    draft = nil
    player.setScrubbing(false)
  }
  private func step(_ by: Double) {
    guard draft == nil else { return }
    commit(elapsed(Date()) + by)
  }
  private func commit(_ value: Double) {
    guard enabled, let current = player.track, current.id == track.id,
      current.canSeek, current.duration.isFinite, current.duration > 0
    else { return }
    player.seek(to: min(current.duration, max(0, value)), trackID: track.id)
  }
}
