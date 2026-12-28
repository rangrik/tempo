import Foundation
import TempoCore

/// Finds the Claude Code sessions no hook has told of: those at work or waiting since before Tempo was turned on.
/// Also gives a session its title as soon as it has one. Reads titles and states, never a conversation.
public struct OpenSessions: Sendable {
    private static let day: TimeInterval = 24 * 3600
    private let userFolder: URL

    public init(userFolder: URL) { self.userFolder = userFolder }

    /// What the log lacks. `past` is the log so far.
    public func news(past: [Event], now: Date) async -> [Event] {
        let last = Dictionary(past.filter { $0.source == .claudeCode }.map { ($0.session, $0) }) { $1 }
        let began = Dictionary(past.filter { $0.source == .claudeCode && $0.kind == .working }.map { ($0.session, $0.time) }) { $1 }
        let titles = Dictionary(past.compactMap { event in event.title.map { (event.session, $0) } }) { $1 }
        var open = Dictionary(running().map { ($0.session, $0) }) { $1 }
        for var one in left(since: now - 3 * Self.day) {
            if let live = open[one.session] {
                guard live.kind == .closed, one.kind != .closed else { continue }
                // One name for it, or the two would take turns.
                (one.title, one.link) = (live.title, live.link)
            }
            open[one.session] = one
        }
        return open.values.compactMap { found in
            var found = found
            guard var known = last[found.session] else { return found.kind == .closed ? nil : found }
            // A hook tells more, and at the same moment. A session that waits for a yes is busy too.
            if found.kind != .closed, known.time < found.time - 60, !(found.kind == .working && known.kind == .needsPermission) { return found }
            // The hook only says that the turn ended. The app then reads whether it ended on something the person must do.
            if found.kind == .needsPermission, known.kind == .turnEnded, known.stoppedByPerson != true, known.time < found.time + 60, began[found.session] ?? .distantPast < found.time {
                found.time = max(found.time, known.time + 0.001)
                return found
            }
            guard let title = found.title, title != titles[found.session] else { return nil }
            // The last line again, so nothing but the name changes.
            (known.title, known.link) = (title, found.link)
            return known
        }
    }

    /// Those with a process now. `closed` stands for "nothing to tell".
    private func running() -> [Event] {
        ClaudeSession.all(in: userFolder.appending(path: ".claude")).compactMap { session in
            guard let pid = session.pid, kill(pid, 0) == 0 || errno == EPERM else { return nil }
            return event(
                session.sessionId, session.status == "busy" ? .working : .closed, at: session.statusUpdatedAt, title: session.name, folder: session.cwd,
                app: session.entrypoint == "claude-desktop" ? Self.app : nil, link: session.link)
        }
    }

    private static let app = "com.anthropic.claudefordesktop"

    /// The Claude app's own note on a session, kept after its process has ended.
    private struct Record: Decodable {
        struct Summary: Decodable { var status_category: String? }
        var sessionId: String
        var cliSessionId: String?
        var title: String?
        var cwd: String?
        var isArchived: Bool?
        var bridgeSessionIds: [String]?
        var lastTurnEdgeAt: Double?
        var lastFocusedAt: Double?
        var postTurnSummary: Summary?

        /// As the app marks it: the last turn ended on something only the person can do, and they haven't looked since.
        var isWaiting: Bool { postTurnSummary?.status_category == "blocked" && lastFocusedAt ?? 0 < lastTurnEdgeAt ?? 0 }
    }

    /// Those the app has let go of since then. Older ones stay out: the person has left them for days.
    private func left(since: Date) -> [Event] {
        let notes = userFolder.appending(path: "Library/Application Support/Claude/claude-code-sessions")
        let files = FileManager.default.enumerator(at: notes, includingPropertiesForKeys: [.contentModificationDateKey])?.compactMap { $0 as? URL } ?? []
        return files.compactMap { file in
            guard file.lastPathComponent.hasPrefix("local_"), file.pathExtension == "json",
                  let changed = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, changed >= since,
                  let record = try? JSONDecoder().decode(Record.self, from: Data(contentsOf: file)),
                  let session = record.cliSessionId, record.isArchived != true, record.lastTurnEdgeAt ?? 0 >= since.timeIntervalSince1970 * 1000 else { return nil }
            var event = event(
                session, record.isWaiting ? .needsPermission : .closed, at: record.lastTurnEdgeAt, title: record.title, folder: record.cwd, app: Self.app,
                link: ClaudeSession.link(remote: record.bridgeSessionIds?.last.map { $0.replacing(/^cse_/, with: "session_") }, local: record.sessionId))
            if record.isWaiting { event.reason = .question }
            return event
        }
    }

    private func event(_ session: String, _ kind: Event.Kind, at time: Double?, title: String?, folder: String?, app: String?, link: String?) -> Event {
        let place = folder.map(Repository.init)
        let transcript = folder.map { userFolder.appending(path: ".claude/projects/\($0.replacing(/[^A-Za-z0-9]/, with: "-"))/\(session).jsonl").path }
        return Event(
            time: Date(timeIntervalSince1970: (time ?? 0) / 1000), source: .claudeCode, session: session, kind: kind, folder: folder, project: place?.name,
            title: title.flatMap { CleanText.line($0, limit: 120) }, transcript: transcript, app: app, task: place?.task, link: link)
    }
}
