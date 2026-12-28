import Foundation
import TempoCore

/// One chat in an app's sidebar, as the app describes it to screen readers.
struct ChatRow: Equatable {
    enum Status { case working, needsApproval, needsAnswer, failed, unread, idle }

    /// The app's own name for the row. In ChatGPT it lasts until the row is drawn anew.
    var key: String
    var title: String
    var project: String?
    var status: Status
}

/// Turns the sidebar, read again and again, into events. Every chat the app lists is known from its first sight:
/// one line says it exists, and more follow when the app says it is busy, waiting or unread.
struct ChatLog {
    struct Chat {
        var session: String
        var title: String
        var status: ChatRow.Status = .idle
        /// It said why it needs the person, who hasn't answered yet.
        var asked: Reason?
        /// Its last line left something for the person to see.
        var isOpen = false
        /// What it said it belongs to and is about. The app's sidebar says neither for most chats.
        var project: String?
        var task: String?
    }

    private let app: ChatApp
    private(set) var chats: [String: Chat] = [:]
    /// Not in the sidebar now, such as in a folded project or after a restart.
    private var away: [Chat] = []
    /// Some chat was working at its last sight, in this run or the one before.
    var hasWork: Bool { (chats.values + away).contains { $0.status == .working } }

    /// Picks up the chats an earlier run knew.
    init(_ app: ChatApp, resuming events: [Event] = []) {
        self.app = app
        var last: [String: (title: String?, event: Event)] = [:]
        for event in events where event.source == app.source { last[event.session] = (event.title ?? last[event.session]?.title, event) }
        away = last.compactMap { session, seen in
            guard let title = seen.title else { return nil }
            let status: ChatRow.Status = switch seen.event.kind {
            case .working: .working
            case .needsPermission: seen.event.reason == .permission ? .needsApproval : .needsAnswer
            case .failed: .failed
            case .turnEnded, .closed: .idle
            }
            // Only a chat's own report has words. The sidebar's "needs input" has none.
            let asked = seen.event.kind == .needsPermission && seen.event.text != nil ? seen.event.reason : nil
            let project = seen.event.project == app.name ? nil : seen.event.project
            return Chat(session: session, title: title, status: status, asked: asked, isOpen: seen.event.kind != .closed, project: project, task: seen.event.task)
        }
    }

    private func isSame(_ chat: Chat, _ row: ChatRow) -> Bool {
        app.hasChatIDs ? chat.session == row.key : chat.title == row.title
    }

    /// Two ChatGPT chats can share a title. The one in the same state is the likelier one.
    private func place(of row: ChatRow, named title: String?) -> Int? {
        let same = away.indices.filter { title == nil ? isSame(away[$0], row) : away[$0].title == title }
        return same.first { away[$0].status == row.status } ?? same.first { away[$0].isOpen } ?? same.first
    }

    /// `isInFront`: the person is looking at the app, so a chat that ends unmarked has been seen.
    /// `asks`: what chats in this app said they need since the last call. They don't say which chat they are.
    mutating func update(_ rows: [ChatRow], asks: [Event] = [], isInFront: Bool, now: Date) -> [Event] {
        let old = chats
        // Certain only when one chat was busy. With two, or none in sight, nobody can tell which one asked.
        let busy = Set(old.filter { $0.value.status == .working }.keys).union(rows.filter { $0.status == .working }.map(\.key))
        let ask = busy.count == 1 ? asks.last : nil
        let gone = old.filter { chat in !rows.contains { $0.key == chat.key } }.values
        away += gone
        chats = [:]
        // A new chat gets its real name a moment later, in a new row. While the window is minimized it may end by then too.
        let left = gone.filter { $0.status == .working }
        let new = rows.filter { row in old[row.key] == nil && !away.contains { isSame($0, row) } }
        let arrived = new.contains { $0.status != .idle } ? new.filter { $0.status != .idle } : new
        let renamed = !app.hasChatIDs && left.count == 1 && arrived.count == 1 && !rows.contains { $0.title == left[0].title } ? (from: left[0].title, to: arrived[0].key) : nil
        var firsts = 0

        return rows.compactMap { row in
            let known = old[row.key] ?? place(of: row, named: renamed?.to == row.key ? renamed!.from : nil).map { away.remove(at: $0) }
            var chat = known ?? Chat(session: app.hasChatIDs ? row.key : UUID().uuidString, title: row.title)
            defer { chats[row.key] = chat }
            let before = chat
            chat.title = row.title
            chat.status = row.status
            let isNews = known == nil || row.title != before.title

            if let ask, busy.contains(row.key) { (chat.project, chat.task) = (ask.project ?? chat.project, ask.task ?? chat.task) }
            // A project the person made in the app is surer than a chat's own word for it.
            var event = Event(time: now, source: app.source, session: chat.session, kind: .working, project: row.project ?? chat.project ?? app.name, title: row.title, app: app.bundleID, task: chat.task)
            if row.status == .working, before.status != .working { chat.asked = nil }
            // Finished work only has to be seen. For anything else, seeing it is not an answer.
            let isSeen = chat.asked == .review && row.status == .idle && (isInFront || before.status == .unread)
            switch row.status {
            case _ where ask != nil && busy.contains(row.key):
                chat.asked = ask!.reason
                (event.kind, event.reason, event.text) = (.needsPermission, ask!.reason, ask!.text)
            case _ where chat.asked != nil && row.status != .working && !isSeen: return nil
            case .idle where !chat.isOpen:
                guard isNews else { return nil }
                event.kind = .closed
                // The app doesn't say when it was last used. Its place in the list is all there is, so that is kept.
                if known == nil { (event.time, firsts) = (now - Double(firsts) / 1000, firsts + 1) }
            case .idle:
                // A chat that is open when it ends gets no mark. It counts as seen once the app is in front.
                let isSeen = isInFront || before.status == .unread || before.status == .failed
                guard isSeen || before.status != .idle else { return nil }
                event.kind = isSeen ? .closed : .turnEnded
            case _ where row.status == before.status && !isNews: return nil
            case .working: break
            case .needsApproval: (event.kind, event.reason) = (.needsPermission, .permission)
            case .needsAnswer: (event.kind, event.reason) = (.needsPermission, .question)
            case .failed: event.kind = .failed
            case .unread: event.kind = .turnEnded
            }
            chat.isOpen = event.kind != .closed
            return event
        }
    }
}
