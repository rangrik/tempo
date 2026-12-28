import Foundation
import TempoCore

/// One project in the Claude app's sidebar.
struct ProjectRow: Equatable {
    /// Its id on claude.ai. The app's Code side doesn't give it.
    var id: String?
    var name: String
    /// The app's own words: "Running". Empty when nothing goes on.
    var words: String

    /// Nil for words nobody has seen, so that Tempo never guesses.
    var status: ChatRow.Status? {
        let words = words.lowercased()
        return switch words {
        case "": .idle
        case "running": .working
        case _ where words.hasPrefix("unread"): .unread
        case _ where words.contains("wait") || words.contains("need"): .needsAnswer
        default: nil
        }
    }
}

/// Turns the projects in the sidebar into events, one session for each. The app gives them for threads in the cloud too.
struct ProjectLog {
    private var known: [String: Event] = [:]

    /// Picks up what an earlier run knew.
    init(resuming events: [Event] = []) {
        for event in events where event.source == .claudeThread { known[event.session] = event }
    }

    /// The projects that work now.
    var working: [String] { known.values.filter { $0.kind == .working }.map(\.session) }

    mutating func update(_ rows: [ProjectRow], now: Date) -> [Event] {
        guard !rows.isEmpty else { return [] }
        var events: [Event] = []
        var seen = Set<String>()
        for row in rows {
            // Both sides of the app and both Macs have the name, so it is what they share.
            let session = row.name.lowercased()
            guard seen.insert(session).inserted, let status = row.status else { continue }
            let before = known[session], id = row.id ?? before?.projectID
            var event = Event(
                time: now, source: .claudeThread, session: session, kind: .closed, project: row.name, title: row.name,
                app: ChatApp.claude.bundleID, link: id.map { "https://claude.ai/code/project/\($0)" }, projectID: id)
            switch status {
            // The app stops saying that a project waits as soon as the person has looked at it, answered or not.
            // Work that begins after that may be the answer. Work that shows at once may be another thread's.
            case .working:
                event.kind = .working
                if before?.kind == .needsPermission || before?.kind == .working { event.reason = before?.reason }
            case .unread: event.kind = .turnEnded
            // Nothing ran since it asked, so nobody has answered.
            case .idle:
                if before?.kind == .needsPermission || before?.kind == .closed, before?.reason != nil { (event.reason, event.text) = (before?.reason, before?.text) }
            default: (event.kind, event.reason, event.text) = (.needsPermission, .question, CleanText.line(row.words, limit: 200))
            }
            if let before, (before.kind, before.text, before.projectID) == (event.kind, event.text, id) { continue }
            events.append(event)
        }
        // Taken out of the sidebar, so nothing more will be heard of it.
        for (session, last) in known where !seen.contains(session) && (last.kind != .closed || last.reason != nil) {
            var event = last
            (event.time, event.kind, event.reason, event.text) = (now, .closed, nil, nil)
            events.append(event)
        }
        for event in events { known[event.session] = event }
        return events
    }
}
