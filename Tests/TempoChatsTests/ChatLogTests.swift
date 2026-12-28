import Foundation
import Testing
import TempoCore
@testable import TempoChats

// Seam: the sidebar as read, to events. Catches a chat listed twice, a finish made up or missed, one left open for good, and a chat that exists but can't be found.
@Test func sidebarToEvents() {
    let now = Date(timeIntervalSince1970: 1_797_973_200)
    var log = ChatLog(.chatGPT)
    var all: [Event] = []
    func read(_ rows: [(String, String, ChatRow.Status)], inFront: Bool = false) -> [Event.Kind] {
        let new = log.update(rows.map { ChatRow(key: $0.0, title: $0.1, status: $0.2) }, isInFront: inFront, now: now)
        all += new
        return new.map(\.kind)
    }

    // Chats from before Tempo count from first sight: one to find later, one that is already unread.
    #expect(read([("a", "Old", .idle), ("u", "Tax letter", .unread)]) == [.closed, .turnEnded])
    #expect(read([("a", "Old", .idle), ("b", "Write a story", .working)]) == [.working])
    // Its real name comes in a new row, and is still the same chat.
    #expect(read([("a", "Old", .idle), ("c", "Clock story", .working)]) == [.working])
    #expect(read([("a", "Old", .idle)]) == [])
    #expect(read([("a", "Old", .idle), ("d", "Clock story", .unread)]) == [.turnEnded])
    #expect(read([("a", "Old", .idle), ("d", "Clock story", .idle)]) == [.closed])
    // Its next turn is the same chat.
    #expect(read([("a", "Old", .idle), ("d", "Clock story", .working)]) == [.working])
    #expect(Set(all.map(\.session)).count == 3)

    // Named and ended while the window was minimized.
    #expect(read([("a", "Old", .idle), ("d", "Clock story", .idle)], inFront: true) == [.closed])
    #expect(read([("a", "Old", .idle), ("e", "Write a poem", .working)]) == [.working])
    #expect(read([("a", "Old", .idle), ("f", "Sea poem", .idle)]) == [.turnEnded])
    #expect(read([("a", "Old", .idle), ("f", "Sea poem", .idle)], inFront: true) == [.closed])
    #expect(read([("a", "Old", .idle), ("d", "Clock story", .working)]) == [.working])
    #expect(Set(all.map(\.session)).count == 4)

    // Open while it ends: done, until the person comes back to the app.
    #expect(read([("a", "Old", .needsAnswer)]) == [.needsPermission])
    #expect(read([("a", "Old", .idle)]) == [.turnEnded])
    log = ChatLog(.chatGPT, resuming: all)
    #expect(read([("z", "Old", .idle)]) == [])
    #expect(read([("z", "Old", .idle)], inFront: true) == [.closed])
    // After a restart, nothing is listed a second time.
    log = ChatLog(.chatGPT, resuming: all)
    #expect(read([("y", "Old", .idle), ("x", "Clock story", .idle)], inFront: true) == [.closed])
    #expect(Set(all.map(\.session)).count == 4)
}

// Seam: a row in the Claude app, to its status. Catches a title taken for a status, and a finish made up from words Tempo doesn't know.
@Test func claudeRows() {
    func row(_ title: String, _ label: String) -> ChatRow? { ClaudeSidebar.row(id: "a", title: title, label: label) }
    #expect(row("Marathon running", "Marathon running")?.status == .idle)
    #expect(row("Tax letter", "Tax letter, Unread response")?.status == .unread)
    #expect(row("Tax letter", "Tax letter Includes an artifact")?.status == .idle)
    #expect(row("Tax letter", "Tax letter Includes an artifact, Running")?.status == .working)
    #expect(row("Tax letter", "Tax letter Something new") == nil)

    // Two chats with one name stay apart, and a new name or a restart changes nothing.
    var log = ChatLog(.claude)
    let now = Date(timeIntervalSince1970: 1_797_973_200)
    func rows(_ a: ChatRow.Status, _ b: ChatRow.Status, name: String = "New chat") -> [ChatRow] {
        [ChatRow(key: "a", title: name, status: a), ChatRow(key: "b", title: "New chat", status: b)]
    }
    let first = log.update(rows(.working, .working), isInFront: false, now: now)
    #expect(first.map(\.session) == ["a", "b"])
    log = ChatLog(.claude, resuming: first)
    let next = log.update(rows(.unread, .working, name: "Tax letter"), isInFront: false, now: now)
    #expect(next.map(\.session) == ["a"] && next.map(\.kind) == [.turnEnded])
}

// Seam: what a chat says it needs, to the chat it came from. Catches an ask pinned on the wrong chat, wiped when the reply ends,
// or left after the answer, and a chat's own project and task lost on its next line or at a restart.
@Test func asksToChats() {
    let now = Date(timeIntervalSince1970: 1_797_973_200)
    let ask = Event(time: now, source: .claudeChat, session: "", kind: .needsPermission, reason: .question, text: "Postgres or SQLite?")
    var log = ChatLog(.claude)
    func read(_ a: ChatRow.Status, _ b: ChatRow.Status, asks: [Event] = []) -> [String] {
        let rows = [ChatRow(key: "a", title: "Cache", status: a), ChatRow(key: "b", title: "Tax letter", status: b)]
        return log.update(rows, asks: asks, isInFront: true, now: now).map { "\($0.session) \($0.kind.rawValue)" }
    }

    #expect(read(.working, .working) == ["a working", "b working"])
    // Two are busy, so it could be either.
    #expect(read(.working, .working, asks: [ask]) == [])
    #expect(read(.working, .idle) == ["b closed"])
    // "a" ended between two looks, and was the only one busy.
    #expect(read(.unread, .idle, asks: [ask]) == ["a needs_permission"])
    #expect(read(.idle, .idle) == [])
    log = ChatLog(.claude, resuming: [Event(time: now, source: .claudeChat, session: "a", kind: .needsPermission, reason: .question, text: ask.text, title: "Cache")])
    #expect(read(.idle, .idle) == ["b closed"])
    #expect(read(.working, .idle) == ["a working"])
    // Results only have to be seen.
    let done = Event(time: now, source: .claudeChat, session: "", kind: .needsPermission, reason: .review, text: "The report is ready")
    #expect(read(.unread, .idle, asks: [done]) == ["a needs_permission"])
    #expect(read(.idle, .idle) == ["a closed"])

    // What it said about itself stays with the chat. A project made in the app comes first.
    var said = done, last: [Event] = []
    (said.project, said.task) = ("Atlas", "pricing copy")
    func words(_ status: ChatRow.Status, in project: String? = nil, asks: [Event] = []) -> [String] {
        last = log.update([ChatRow(key: "a", title: "Cache", project: project, status: status)], asks: asks, isInFront: false, now: now)
        return last.map { "\($0.project ?? "") | \($0.task ?? "")" }
    }
    #expect(words(.working) == ["Claude | "])
    #expect(words(.unread, asks: [said]) == ["Atlas | pricing copy"])
    log = ChatLog(.claude, resuming: last)
    #expect(words(.working) == ["Atlas | pricing copy"])
    #expect(words(.unread, in: "Clients") == ["Clients | pricing copy"])
}

// Seam: the words beside a project to its status. Catches a project that loses its id on the app's Code side, a status Tempo
// doesn't know shown as news, and a project left as working once it's gone from the sidebar.
@Test func projectsToEvents() {
    let now = Date(timeIntervalSince1970: 1_797_973_200)
    var log = ProjectLog()
    func read(_ id: String?, _ words: String) -> [String] {
        log.update([ProjectRow(id: nil, name: "Books", words: ""), ProjectRow(id: id, name: "Atlas", words: words)], now: now).filter { $0.project == "Atlas" }.map { "\($0.kind.rawValue) \($0.projectID ?? "-") \($0.text ?? "")" }
    }
    #expect(read("chan_1", "") == ["closed chan_1 "])
    #expect(read(nil, "Running") == ["working chan_1 "])
    #expect(read("chan_1", "Running") == [] && read(nil, "Sparkling") == [])
    #expect(read(nil, "1 waiting") == ["needs_permission chan_1 1 waiting"])
    #expect(read(nil, "Unread messages") == ["turn_ended chan_1 "])
    // Looked at, and nothing has run since: still asked. Then work begins, which may be the answer.
    #expect(read(nil, "1 waiting") + read(nil, "") + read(nil, "") == ["needs_permission chan_1 1 waiting", "closed chan_1 1 waiting"])
    #expect(read(nil, "Running") + read(nil, "") == ["working chan_1 ", "closed chan_1 "])
    #expect(log.update([ProjectRow(id: nil, name: "Books", words: "")], now: now).isEmpty)
    _ = read(nil, "Running")
    #expect(log.update([ProjectRow(id: nil, name: "Books", words: "")], now: now).map(\.kind) == [.closed])
}
