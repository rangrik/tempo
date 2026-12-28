import AppKit
import TempoUI
import TempoUpdate

/// Offers a new version when there is one. A click installs it and opens Tempo again.
final class Updates {
    private let model: RailModel
    private let updater: Updater
    private var release: Release?

    init?(model: RailModel) {
        // `TEMPO_RELEASES` stands in for GitHub in a trial run. The download still has to have the same maker.
        guard let updater = Updater(trial: ProcessInfo.processInfo.environment["TEMPO_RELEASES"].flatMap(URL.init(string:))) else { return nil }
        (self.model, self.updater) = (model, updater)
        Task {
            while true {
                // Right after login there may be no network yet.
                let next: Duration = await look() ? .seconds(6 * 3600) : .seconds(600)
                try? await Task.sleep(for: next)
            }
        }
    }

    /// False if GitHub couldn't be asked.
    private func look() async -> Bool {
        do {
            guard let newer = try await updater.newer(), newer != release, model.update != .installing else { return true }
            release = newer
            model.update = .ready(newer.version)
            return true
        } catch { return false }
    }

    func install() {
        guard let release, model.update != .installing else { return }
        model.update = .installing
        Task {
            do {
                try await updater.install(release)
                try restart()
            } catch { model.update = .failed(error.localizedDescription) }
        }
    }

    /// Two copies at once would both write Tempo's files, so the new one opens when this one is gone.
    private func restart() throws {
        let trial = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("TEMPO_") }.flatMap { ["--env", "\($0.key)=\($0.value)"] }
        try Process.run(URL(filePath: "/bin/sh"), arguments: ["-c", #"while kill -0 $0 2>/dev/null; do sleep 0.1; done; exec open -n "$@""#, "\(getpid())"] + trial + [updater.place.path])
        NSApp.terminate(nil)
    }
}
