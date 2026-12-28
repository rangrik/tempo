import Foundation
import TempoCore

/// Notes, as one small file each, which conversations stand still. Tools finish thousands of times a day,
/// and only the first one after a stop says something new: the agent is working again.
struct Waiting {
    private let folder: URL
    private let session: String
    private let mine: URL
    private let said: URL
    private let opening: URL

    init(home: Home, session: String, agent: String?) {
        folder = home.folder.appending(path: "waiting", directoryHint: .isDirectory)
        self.session = session.replacing("/", with: "_")
        mine = folder.appending(path: self.session + "@" + (agent ?? "").replacing("/", with: "_"))
        said = folder.appending(path: self.session + "@_said")
        opening = folder.appending(path: self.session + "@_opening")
    }

    /// The event to write to the log, if it is news.
    func settle(_ report: Report) -> Event? {
        switch report.moment {
        case .asks:
            note("ask " + (report.event.text ?? ""))
        case .asksLate:
            // The same request, already logged with more detail.
            if isAsking { return nil }
            note("ask " + (report.event.text ?? ""))
        case .ended:
            note("ended")
            if report.event.kind == .turnEnded, report.event.text == nil, let words = read(said) {
                var event = report.event
                event.text = String(words.dropFirst(5))
                event.opening = read(opening).map { String($0.dropFirst(5)) }
                return event
            }
        case .prompt, .closed:
            notes.forEach(remove)
        case .toolsFinished:
            if let words = report.said {
                note("said " + words.text, in: said)
                note("said " + words.opening, in: opening)
            }
            guard let old = read(mine) else { return nil }
            // Codex doesn't say which subagent a tool ran in, so there only the approved action itself counts.
            if report.event.source == .codex, !report.finished.contains(where: { old == "ask " + $0 }) { return nil }
            remove(mine)
            // Another of its agents may still wait for an answer.
            if isAsking { return nil }
        }
        return report.event
    }

    private var isAsking: Bool { notes.contains { read($0)?.hasPrefix("ask ") == true } }

    private var notes: [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix(session + "@") }
    }

    private func note(_ text: String, in file: URL? = nil) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? Data(text.utf8).write(to: file ?? mine)
    }

    private func read(_ note: URL) -> String? { try? String(contentsOf: note, encoding: .utf8) }
    private func remove(_ note: URL) { try? FileManager.default.removeItem(at: note) }
}
