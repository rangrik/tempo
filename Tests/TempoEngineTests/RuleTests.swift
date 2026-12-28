import Foundation
import Testing
import TempoCore
@testable import TempoEngine

// Seam: an agent's own words to a status. Catches missed questions and false alarms.
@Test(arguments: [
    ("Done. Should I push it?", "Should I push it?"),
    ("Two ways to do this. Let me know which you like.", "Let me know which you like."),
    ("Which layout do you want?\n\n1. Rail\n2. Strip\n3. Pill", "Which layout do you want?"),
    ("Before I go on:\n- **Keep the old name?**", "Keep the old name?"),
    ("Is it wrong? No. I checked it. All tests pass.", nil),
    ("The cache should invalidate itself now.", nil),
    ("Fixed in https://example.com/a?b=1 and merged.", nil),
    ("Merged.\n```\nlet a = b ? c : d\nwhat?\n```", nil),
] as [(String, String?)])
func question(message: String, expected: String?) {
    #expect(Question.find(in: message) == expected)
}

// Seam: the clock against silence. Catches a slept Mac or an open approval reported as a stall.
@Test func silenceRules() {
    func state(_ events: [Event], heard: [String: Date] = [:], sleeps: [DateInterval] = []) -> ItemState? {
        report(events, heard: heard, sleeps: sleeps).items.first?.state
    }
    let old = line(60, "a", .working, "Go")
    #expect(state([old]) == .goneQuiet)
    #expect(state([old], heard: ["a": ago(9)]) == .working)
    #expect(state([old], sleeps: [.init(start: ago(55), end: ago(8))]) == .working)
    #expect(state([old], sleeps: [.init(start: ago(40), end: ago(8))]) == .goneQuiet)
    #expect(state([old, line(59, "a", .needsPermission, "git push")]) == .needsYou)
    #expect(state([old, line(59, "a", .needsPermission, "git push"), line(1, "a", .working)]) == .working)
    #expect(state([old, line(59, "a", .turnEnded, "Ship it?"), line(58, "a", .closed)]) == .needsYou)
    #expect(state([old, line(59, "a", .turnEnded, "Shipped."), line(58, "a", .closed)]) == .cleared)
}

// Seam: a press and the log that goes on after it. Catches a press that hides the next question.
@Test func pressesCountOnlyForTheirState() throws {
    let first = line(20, "a", .turnEnded, "Ship it?")
    let item = try #require(report([first]).items.first)
    func after(_ action: (Item.ID) -> RailAction, _ events: [Event] = [first], at time: Date = now) throws -> Rail {
        let marks = try #require(Engine.marks(after: action(item.id), on: item, old: nil, now: ago(10)))
        return rail(report(events, at: time, marks: [item.id: marks]), at: time)
    }
    let next = [first, line(5, "a", .working, "Yes"), line(1, "a", .turnEnded, "Tag it too?")]

    #expect(try after(RailAction.handled).counts == .init())
    #expect(try after(RailAction.handled, next).card?.ask == "Tag it too?")
    #expect(try after(RailAction.notAQuestion).counts == .init(done: 1))
    let putOff = try after(RailAction.notNow)
    #expect(putOff.card == nil && putOff.summary == "No agents to show")
    #expect(putOff.later.map(\.title) == ["Back in 1h"])
    #expect(try after(RailAction.notNow, next).card?.ask == "Tag it too?")
    #expect(try after(RailAction.notNow, at: now + 3 * 3600).card?.ask == "Ship it?")

    let later = now + 4 * Engine.day
    #expect(rail(report([first], at: later), at: later).card?.style == .stillNeeded)
    #expect(try after(RailAction.keep, at: later).card?.style == .guessed)
}

// Seam: what leaves this Mac. Catches a private title or prompt on the other one.
@Test func privateFoldersGiveNothingAway() throws {
    let log = [line(3, "a", .working, "Secret plan", in: "Secret", folder: "/Users/p/Work/Secret/app"), line(1, "a", .needsPermission, "open secret.txt", in: "Other", title: "Secret", folder: "/tmp")]
    let sent = try JSONEncoder().encode(report(log, privateFolders: ["/Users/p/work/secret/"]))
    #expect(!String(decoding: sent, as: UTF8.self).lowercased().contains("secret"))
    #expect(report(log, privateFolders: ["/Users/p/Work/Sec"]).items.first?.title == "Secret")
}

// Seam: alerts across many ticks. Catches repeats, early ones, and a burst on the first run.
@Test func alertsAreRareAndSaidOnce() {
    var memory: Engine.AlertMemory?
    func said(_ events: [Event], at minutes: Double) -> [String] {
        let time = ago(minutes)
        let due = Engine.alerts(from: [report(events.filter { $0.time <= time }, at: time)], on: here.id, memory: memory, now: time)
        memory = due.memory
        return due.alerts.map(\.text)
    }
    let log = [
        line(90, "old", .needsPermission, "rm old"),
        line(50, "a", .needsPermission, "npm publish", in: "ledger"),
        line(40, "b", .turnEnded, "Ship it?"),
        line(30, "c", .working, "Go", title: "Long build"),
        line(10, "d", .failed, "Rate limit reached", in: "ledger"), line(10, "e", .failed, "Rate limit reached"), line(10, "f", .failed, "Rate limit reached", in: "atlas-web"),
        line(9, "g", .failed, "Rate limit reached"),
    ]
    #expect(said(log, at: 60) == [])
    #expect(said(log, at: 49.9) == [])
    #expect(said(log, at: 49.8) == ["ledger: Approve npm publish?"])
    #expect(said(log, at: 49.7) == [])
    #expect(said(log, at: 39.5) == [])
    #expect(said(log, at: 39) == ["Tempo: Ship it?"])
    #expect(said(log, at: 20) == ["Tempo: Long build went quiet. Last heard 10m ago."])
    #expect(said(log, at: 10) == ["3 agents need a look: ledger, Tempo and atlas-web"])
    #expect(said(log, at: 9) == [])
    #expect(said(log, at: 8) == ["Tempo: Claude Code session stopped. Rate limit reached"])
}

// Seam: a branch to a row's name. Catches a thread called by the made-up name of its worktree instead of its title.
@Test func aMadeUpBranchIsNoTask() {
    func place(_ branch: String, _ kind: Event.Kind = .working, _ words: String? = "npm test") -> String? {
        var event = line(1, "s", kind, words, title: "Fix login")
        event.task = branch
        return rail(report([event])).rows.first?.place
    }
    #expect(place("claude/jovial-knuth-819f35") == "Tempo")
    #expect(place("claude/fix-login") == "Tempo · claude/fix-login")
    // When it asks, it keeps the name its row had.
    #expect(place("claude/fix-login", .needsPermission) == "Tempo · Fix login")
    // With no words of its own, its title is the main line, so the small one says what it wants.
    #expect(place("claude/fix-login", .needsPermission, nil) == "Tempo · wants your OK")
}

// Seam: a project's own row and its mute to what shows and speaks. Catches a muted ask that still shows or alerts, a mute
// that can't be lifted because nothing of the project is left to show, and Open going to another project's chat.
@Test func aMutedProjectIsOutOfSightUntilBroughtBack() {
    let asks = line(6, "a", .needsPermission, "git push", in: "ledger"), works = line(2, "b", .working)
    func reports(_ isMuted: Bool, _ events: [Event] = [asks, works]) -> [MachineReport] {
        [report(events, marks: [Engine.muteKey("Ledger"): Engine.marks(muting: isMuted, old: nil, now: ago(1))])]
    }
    let muted = Engine.rail(from: reports(true), on: here.id, now: now)
    #expect(muted.rows.map(\.project) == ["Tempo"] && muted.card == nil && muted.counts.needsYou == 0)
    #expect(muted.projects.map { "\($0.title) \($0.canMute) \($0.line)" } == ["ledger false 1 needs you", "Tempo true "])
    #expect(Engine.rail(from: reports(true, [works]), on: here.id, now: now).projects.map(\.title) == ["ledger", "Tempo"])
    let back = Engine.rail(from: reports(false), on: here.id, now: now)
    #expect(back.card?.ask == "Approve git push?" && back.projects.map(\.opens) == back.rows.map(\.id))
    let memory = Engine.AlertMemory(began: ago(60))
    #expect(Engine.alerts(from: reports(true), on: here.id, memory: memory, now: now).alerts.isEmpty)
    #expect(Engine.alerts(from: reports(false), on: here.id, memory: memory, now: now).alerts.map(\.text) == ["ledger: Approve git push?"])
}

// Seam: a chat with no project to the name on its row, and finished work's age to where it sits. Catches an app's name or
// a made-up folder shown as the work, and old finished work piled above what still moves.
@Test func aChatInNoProjectGoesByItsTitleAndOldNewsWaitsBelow() {
    let rail = rail(report([
        line(70, "old", .turnEnded, "Done.", in: "ChatGPT", from: .chatGPT, title: "Trip plan"),
        line(5, "new", .turnEnded, "Done.", in: "scratch-2026-12-27-34ab9a", title: "Fix login"),
        line(2, "chat", .working, in: "Claude", from: .claudeChat, title: "Names"),
    ]))
    #expect(rail.lines == ["Fix login: done Done. · Claude Code | 5m", ": working Names · Claude | 2m"])
    #expect(rail.earlier.map(\.project) == ["Trip plan"] && rail.summary == "2 agents · none need you")
}

// Seam: a turn's closing message to what its row says came back. Catches the cut end of a long message shown as its start,
// a first word shown alone, and words out of a private folder.
@Test func aFinishedTurnSaysWhatCameBack() {
    func result(_ text: String, opening: String? = nil, privateFolders: [String] = []) -> String? {
        var ended = line(5, "a", .turnEnded, text, folder: "/work/shop")
        ended.opening = opening
        return rail(report([line(9, "a", .working, "Go"), ended], privateFolders: privateFolders)).rows.first?.result
    }
    #expect(result("Done. **All 14 icons** are in place. Next I'd tidy the names.") == "Done. All 14 icons are in place.")
    #expect(result("…and the map page builds.") == nil)
    #expect(result("…tidy the names.", opening: "The icons are in place and the map page builds. Next I'd…") == "The icons are in place and the map page builds.")
    #expect(result("All icons are in place.", privateFolders: ["/work"]) == nil)
}

// Seam: turns a project starts by itself to a status. Catches a waiting thread that such a turn hides, and one that stays after the answer.
@Test func aSilentTurnLeavesThingsAsTheyWere() {
    func state(_ events: Event...) -> String {
        let item = report(events).items.first
        return "\(item!.state) \(item?.ask ?? "")"
    }
    func begins(_ minutes: Double, answered: Double? = nil) -> Event {
        var event = line(minutes, "a", .working)
        event.answered = answered.map(ago)
        return event
    }
    let asks = [line(20, "a", .working, "Go"), line(19, "a", .turnEnded, "Ship it?")], silent = line(8, "a", .turnEnded)
    var noted = line(18.9, "a", .needsPermission)
    noted.reason = .question
    #expect(state(asks[0], asks[1], begins(9), silent) == "needsYou Ship it?")
    #expect(state(asks[0], line(19, "a", .turnEnded, "I need the key."), noted, begins(9), silent) == "needsYou ")
    // An approval given within the silent turn is no longer open.
    #expect(state(asks[0], asks[1], begins(9), line(8.5, "a", .needsPermission, "git push"), begins(8.2), silent) == "needsYou Ship it?")
    #expect(state(asks[0], asks[1], begins(9), line(8, "a", .turnEnded, "Shipped.")) == "done ")
    // The person wrote, or the project passes on what they wrote: before the question, then after it.
    #expect(state(asks[0], asks[1], begins(9, answered: 9), silent) == "done ")
    #expect(state(asks[0], asks[1], begins(9, answered: 25), silent) == "needsYou Ship it?")
    #expect(state(asks[0], asks[1], begins(9, answered: 12), silent) == "done ")
}
