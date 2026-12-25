import AppKit
import SwiftUI

#if !SPARKLE
  @MainActor final class StudioUpdates: ObservableObject {
    static let shared = StudioUpdates()
    static let preference = "studio.checkForUpdates"
    static let interval: Duration = .seconds(6 * 60 * 60)
    enum Status: Equatable {
      case idle, checking, current, available
      case downloading(Double)
      case restarting
      case failed(String)
    }
    let version: String
    @Published private(set) var status = Status.idle
    @Published private(set) var release: GitHubUpdate?
    @Published private(set) var checked: Date?
    @Published var showing = false
    @Published var automatic: Bool {
      didSet {
        defaults.set(automatic, forKey: Self.preference)
        schedule()
      }
    }
    var busy: Bool {
      switch status {
      case .checking, .downloading, .restarting: true
      default: false
      }
    }
    private let defaults: UserDefaults
    private let latest: () async throws -> GitHubUpdate
    private var scheduleTask: Task<Void, Never>?
    private var operation: Task<Void, Never>?
    private var pending: UpdateStage?

    init(
      defaults: UserDefaults = .standard,
      version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
        as? String ?? "",
      latest: @escaping () async throws -> GitHubUpdate = GitHubUpdate.latest
    ) {
      self.defaults = defaults
      self.version = version
      self.latest = latest
      automatic = defaults.object(forKey: Self.preference) as? Bool ?? true
    }

    func start() {
      if CommandLine.arguments.contains(UpdateStage.failedFlag) {
        status = .failed(InstallIssue.restart.localizedDescription)
        showing = true
      }
      schedule()
    }

    private func schedule() {
      scheduleTask?.cancel()
      guard automatic else { return }
      scheduleTask = Task { [weak self] in
        do {
          try await Task.sleep(for: .seconds(5))
          while !Task.isCancelled {
            guard self != nil else { return }
            if self?.showing == false { self?.check() }
            try await Task.sleep(for: Self.interval)
          }
        } catch {}
      }
    }

    func open() {
      showing = true
      if status == .idle { check() }
    }

    func check() {
      guard !busy else { return }
      status = .checking
      operation = Task {
        do {
          let result = try await latest()
          try Task.checkCancellation()
          checked = Date()
          release = GitHubUpdate.isNewer(result.version, than: version) ? result : nil
          status = release == nil ? .current : .available
        } catch {
          release = nil
          status = .failed(
            studioText(
              "Не удалось проверить обновления на GitHub. Попробуйте позже.",
              "Couldn’t check GitHub for updates. Try again later."))
        }
        operation = nil
      }
    }

    func install() {
      guard !busy, let release else { return }
      showing = true
      status = .downloading(0)
      let installed = Bundle.main.bundleURL
      operation = Task { [self] in
        do {
          let stage = try await UpdateStage.prepare(release, installed: installed) {
            [weak self] n in
            Task { @MainActor in
              if case .downloading(let previous) = self?.status, n > previous {
                self?.status = .downloading(n)
              }
            }
          }
          guard !Task.isCancelled else {
            stage.discard()
            throw CancellationError()
          }
          pending = stage
          status = .restarting
          showing = false
          operation = nil
          NSApp.terminate(nil)
        } catch {
          operation = nil
          if Task.isCancelled {
            status = .available
          } else {
            self.release = nil
            status = .failed(error.localizedDescription)
          }
        }
      }
    }

    func cancelDownload() {
      if case .downloading = status { operation?.cancel() }
    }

    // An unsaved draft or an open editing sheet can veto the restart.
    func allowTermination(approved: Bool, background: Bool) -> Bool {
      guard let pending else {
        if approved { operation?.cancel() }
        return approved
      }
      self.pending = nil
      guard approved else {
        pending.discard()
        status = .available
        return false
      }
      do {
        try pending.handOff(background: background)
        return true
      } catch {
        pending.discard()
        status = .failed(InstallIssue.restart.localizedDescription)
        showing = true
        return false
      }
    }
  }

  struct UpdateTools: View {
    @ObservedObject var updates = StudioUpdates.shared
    let gallery: Bool

    var body: some View {
      if gallery, let release = updates.release, !updates.busy {
        Button(studioText("Обновить", "Update")) { updates.install() }
          .buttonStyle(.borderedProminent)
          .help(studioText("Установить версию ", "Install version ") + release.version)
          .accessibilityIdentifier("updates.quick")
      }
      Button {
        updates.open()
      } label: {
        Group {
          if case .downloading(let progress) = updates.status {
            ProgressView(value: progress).progressViewStyle(.circular).controlSize(.small)
          } else {
            Image(
              systemName: updates.release == nil ? "arrow.down.circle" : "arrow.down.circle.fill"
            )
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(updates.release == nil ? Color.secondary : Color.accentColor)
          }
        }.frame(width: 27, height: 30).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(studioText("Обновления", "Updates"))
      .accessibilityIdentifier("updates.open")
      .help(studioText("Обновления Make macOS Yours", "Make macOS Yours Updates"))
      .popover(isPresented: $updates.showing, arrowEdge: .bottom) {
        UpdatePanel(updates: updates)
      }
    }
  }

  struct UpdatePanel: View {
    @ObservedObject var updates: StudioUpdates

    var body: some View {
      VStack(alignment: .leading, spacing: 14) {
        HStack(spacing: 11) {
          Image(nsImage: NSApplication.shared.applicationIconImage)
            .resizable().frame(width: 44, height: 44)
          VStack(alignment: .leading, spacing: 3) {
            Text("Make macOS Yours").font(.headline)
            Text(studioText("Установлена версия ", "Installed version ") + updates.version)
              .foregroundStyle(.secondary).font(.callout).monospacedDigit()
          }
          Spacer()
          Button {
            updates.showing = false
          } label: {
            Image(systemName: "xmark.circle.fill").font(.system(size: 16))
          }.buttonStyle(.plain).foregroundStyle(.secondary)
            .accessibilityLabel(studioText("Закрыть", "Close"))
        }
        Divider()
        status
        Toggle(
          studioText("Проверять автоматически", "Check automatically"), isOn: $updates.automatic
        )
        .toggleStyle(.switch).controlSize(.small)
        .accessibilityIdentifier("updates.automatic")
        Text(
          updates.automatic
            ? studioText(
              "При запуске и каждые 6 часов. Установка только по вашему нажатию.",
              "At launch and every 6 hours. You choose when to install.")
            : studioText(
              "Студия обращается к GitHub только по вашему запросу.",
              "The editor checks GitHub only when you ask.")
        )
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true).padding(.top, -8)
        HStack {
          Link(
            studioText("Что нового", "Release notes"),
            destination: URL(
              string: "https://github.com/sigmnate/make-macos-yours/releases/latest")!)
          Spacer()
          if case .downloading = updates.status {
            Button(studioText("Отмена", "Cancel")) { updates.cancelDownload() }
          } else if let release = updates.release, !updates.busy {
            Button(studioText("Обновить до ", "Update to ") + release.version) {
              updates.install()
            }.buttonStyle(.borderedProminent).accessibilityIdentifier("updates.install")
          } else {
            Button(studioText("Проверить сейчас", "Check Now")) { updates.check() }
              .disabled(updates.busy).accessibilityIdentifier("updates.check")
          }
        }
      }
      .padding(18).frame(width: 350, alignment: .leading)
    }

    @ViewBuilder private var status: some View {
      switch updates.status {
      case .idle, .checking, .restarting:
        HStack {
          ProgressView().controlSize(.small)
          Text(
            updates.status == .restarting
              ? studioText("Перезапускаем Студию…", "Restarting the editor…")
              : studioText("Проверяем GitHub…", "Checking GitHub…"))
        }
      case .current:
        VStack(alignment: .leading, spacing: 4) {
          Label(studioText("Обновлений нет", "You’re up to date"), systemImage: "checkmark.circle")
            .fontWeight(.medium)
          if let date = updates.checked {
            Text(
              studioText("Проверено ", "Checked ")
                + date.formatted(date: .abbreviated, time: .shortened)
            )
            .foregroundStyle(.secondary).font(.caption)
          }
        }
      case .available:
        if let release = updates.release {
          VStack(alignment: .leading, spacing: 5) {
            Text(
              studioText("Доступна версия ", "Version ") + release.version
                + studioText("", " is available")
            ).fontWeight(.semibold)
            Text(
              ByteCountFormatter.string(fromByteCount: release.size, countStyle: .file)
                + studioText(
                  ". После установки Студия откроется снова.",
                  ". The editor will reopen after installation.")
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
        }
      case .downloading(let value):
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text(
              value == 1
                ? studioText("Проверяем подпись…", "Verifying signatures…")
                : studioText("Загружаем обновление…", "Downloading update…"))
            Spacer()
            Text(value, format: .percent.precision(.fractionLength(0))).monospacedDigit()
          }
          ProgressView(value: value)
        }
      case .failed(let message):
        Label(message, systemImage: "exclamationmark.triangle")
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
#endif
