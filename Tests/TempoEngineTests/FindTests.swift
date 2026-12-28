import Foundation
import Testing
import TempoCore
@testable import TempoEngine

// Seam: two Macs' reports in, one list of agents out. Catches a chat shown twice, past work left out,
// a listed-only chat dated as if it was used, a task nobody can see, and a Mac, tool or task that typing can't find.
@Test func findListsEveryAgentOnce() {
    func on(_ task: String, _ event: Event) -> Event { var event = event; event.task = task; return event }
    let m4 = Machine(id: here.id, name: "M4 Pro · Ana’s Mac"), m1 = Machine(id: away.id, name: "M1 · Ana’s Mac")
    let trip = line(50, "trip", .turnEnded, "Which one?", in: "Travel", from: .claudeChat, title: "Trip")
    let mine = report([
        on("find", line(30, "a", .working, "Go", title: "Build Find")), line(29, "a", .turnEnded, "Built."), line(28, "a", .closed),
        trip, on("visa papers", line(5, "old", .closed, in: "Travel", from: .chatGPT, title: "Visa list")),
    ], of: m4)
    let theirs = report([
        on("find", line(10, "b", .working, "Go", in: "tempo", from: .codex, title: "Review Find")),
        trip, line(2, "trip", .working, in: "Travel", from: .claudeChat, title: "Trip"),
    ], of: m1, heard: ["b": ago(1)])
    func lines(_ typed: String) -> [String] {
        Engine.found(from: [mine, theirs], on: here.id, matching: typed, now: now).groups.flatMap { group in
            group.rows.map { "\(group.name): \($0.mark) \($0.title) | \($0.line) | \($0.time)" }
        }
    }
    #expect(lines("") == [
        "tempo · find: working Review Find | Codex · M1 | 1m",
        "tempo · find: past Build Find | Claude Code · this Mac | 28m",
        "Travel: working Trip | Claude · this Mac | 2m",
        // Its task is its own, so its row says it.
        "Travel: past Visa list | ChatGPT · this Mac · visa papers | ",
    ])
    #expect(lines("m1 codex FIND") == ["tempo · find: working Review Find | Codex · M1 | 1m"])
    #expect(rail(mine, theirs).lines == ["tempo · find: working Review Find · Codex | 10m", "Travel: working Trip · Claude | 2m"])
}
