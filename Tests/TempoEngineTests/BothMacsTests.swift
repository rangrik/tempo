import Foundation
import Testing
import TempoCore
@testable import TempoEngine

/// What both Macs show for one chat that each of them follows. Fails if the two differ.
private func onBoth(_ mine: [Event], _ theirs: [Event], marks: [Item.ID: Marks] = [:]) -> [String] {
    let reports = [report(mine), report(theirs, of: away, marks: marks)]
    func lines(_ reports: [MachineReport], on mac: Machine) -> [String] {
        Engine.shown(from: reports, on: mac.id, now: now).map {
            "\($0.mark) \($0.item.title) | \($0.item.ask ?? "") | \(Words.time(now.timeIntervalSince($0.since))) | \($0.isOnThisMac)"
        }
    }
    let here = lines(reports, on: here)
    #expect(lines(reports.reversed(), on: away) == here)
    return here
}

// Seam: two Macs' words on one chat to one status. Catches a Mac that only lists a chat hiding the other's question,
// a wordless finish beating the chat's own words, a question that outlives its answer, and a ChatGPT chat shown twice.
@Test func bothMacsShowOneChatTheSame() {
    func chat(_ minutes: Double, _ kind: Event.Kind, _ text: String? = nil) -> Event {
        line(minutes, "c", kind, text, from: .claudeChat, reason: text == nil ? nil : .question, title: "Trip")
    }
    let asked = [chat(9, .working), chat(8, .needsPermission, "Which one?")]
    let question = ["needsYou Trip | Which one? | 8m | true"]
    #expect(onBoth(asked, [chat(1, .closed)]) == question)
    #expect(onBoth(asked, [chat(7.9, .turnEnded)]) == question)
    // Answered at the other Mac, which then sees it through.
    let answered = [chat(7.9, .turnEnded), chat(3, .working)]
    #expect(onBoth(asked, answered) == ["working Trip |  | 3m | true"])
    #expect(onBoth(asked, answered + [chat(2, .turnEnded)]) == ["done Trip |  | 2m | true"])
    #expect(onBoth(asked, answered + [chat(2, .turnEnded), chat(1, .closed)]) == [])
    // Seen there, but before this Mac's news.
    #expect(onBoth([chat(9, .working), chat(2, .turnEnded)], [chat(8, .turnEnded), chat(7, .closed)]) == ["done Trip |  | 2m | true"])

    func plan(_ session: String, _ minutes: Double) -> Event { line(minutes, session, .turnEnded, from: .chatGPT, title: "Plan") }
    #expect(onBoth([plan("x1", 5)], [plan("y9", 4.9)]) == ["done Plan |  | 5m | true"])
    #expect(onBoth([plan("x1", 5)], [plan("y9", 4.9)], marks: ["chatgpt:y9": Marks(changed: ago(1), handled: ago(1))]) == [])
    // Two of one title are two chats, and the other Mac's one is one of them.
    #expect(Engine.shown(from: [report([plan("x1", 5), plan("x2", 4)]), report([plan("y9", 4.9)], of: away)], on: here.id, now: now).count == 2)
}

// Seam: where the person is to which Mac speaks. Catches both Macs speaking at once, and neither.
@Test func onlyTheMacInUseSpeaks() {
    func speaks(_ mine: Double, _ theirs: Double?, sent: Double = 0) -> Bool {
        var reports = [report([]), report([], of: away, at: ago(sent))]
        (reports[0].used, reports[1].used) = (ago(mine), theirs.map(ago))
        return Engine.speaks(on: here.id, in: reports, now: now)
    }
    #expect(speaks(0, 3) && !speaks(3, 0))
    // At neither, with a Mac on an older Tempo, and with a Mac that fell silent.
    #expect(speaks(30, 20) && speaks(3, nil) && speaks(3, 0, sent: 5))
}

// Seam: a session on the other Mac to Open here. Catches a thread that can't be answered from here, and an Open that does nothing.
@Test func aSessionOnTheOtherMacOpensHereOnlyByWebLink() {
    func canOpen(_ link: String?) -> Bool? {
        var ask = line(1, "s", .needsPermission, "npm publish")
        ask.link = link
        return rail(report([]), report([ask], of: away)).card?.canOpen
    }
    #expect(canOpen("https://claude.ai/code/session_1") == true)
    #expect(canOpen("claude://claude.ai/epitaxy/local_1") == false)
    #expect(canOpen(nil) == false)
}

// Seam: a Claude project's status and its threads to the rows shown. Catches a thread's work shown twice, once as the project,
// and cloud work hidden because another thread is known.
@Test func projectSpeaksOnlyForThreadsTempoCannotHear() {
    func project(_ kind: Event.Kind) -> Event { Event(time: ago(2), source: .claudeThread, session: "tempo", kind: kind, project: "Tempo", title: "Tempo", projectID: "chan_1") }
    func thread(_ kind: Event.Kind) -> Event { Event(time: ago(5), source: .claudeCode, session: "s", kind: kind, project: "work", title: "Sync", projectID: "chan_1") }
    func places(_ mine: [Event], _ theirs: [Event]) -> [String] { rail(report(mine), report(theirs, of: away)).rows.map { "\($0.title): \($0.mark)" } }
    #expect(places([project(.working)], [thread(.working)]) == ["Sync: working"])
    #expect(places([project(.working)], [thread(.turnEnded)]) == ["Sync: done", "Tempo: working"])
    #expect(places([project(.turnEnded)], []) == ["Tempo: done"])
}

// Seam: two Macs' looks at one project to one row. Catches a Mac whose Claude app is hidden keeping an old status alive,
// and a project without its page or its threads because one Mac saw only its name.
@Test func bothMacsShowOneProjectTheSame() {
    func project(_ minutes: Double, _ kind: Event.Kind, id: String? = nil) -> Event {
        Event(time: ago(minutes), source: .claudeThread, session: "tempo", kind: kind, reason: kind == .needsPermission ? .question : nil, project: "Tempo", title: "Tempo", link: id.map { "https://claude.ai/code/project/\($0)" }, projectID: id)
    }
    let asked = project(10, .needsPermission)
    #expect(onBoth([asked], [asked, project(2, .closed)]) == [])
    #expect(onBoth([asked], [project(4, .turnEnded)]) == ["done Tempo |  | 4m | true"])
    #expect(onBoth([project(9, .turnEnded)], [project(3, .working)]) == ["working Tempo |  | 3m | true"])
    // The same news, seen later by the Mac that was hidden.
    #expect(onBoth([project(9, .turnEnded)], [project(1, .turnEnded)]) == ["done Tempo |  | 9m | true"])

    let thread = Event(time: ago(5), source: .claudeCode, session: "s", kind: .working, project: "work", title: "Sync", projectID: "chan_1")
    let named = [report([project(3, .working)]), report([project(4, .closed, id: "chan_1"), thread], of: away)]
    #expect(Engine.shown(from: named, on: here.id, now: now).map(\.item.title) == ["Sync"])
    #expect(Engine.shown(from: [named[0], report([project(4, .closed, id: "chan_1")], of: away)], on: here.id, now: now).first?.canOpen == true)
}

// Seam: the Claude app's count of waiting threads to the rows shown. Catches one thread counted twice, and a waiting one lost
// behind another that only shares the project's name.
@Test func projectRowStaysWhileAWaitingThreadIsMissing() {
    func project(_ words: String, id: String? = nil) -> Event {
        Event(time: ago(1), source: .claudeThread, session: "tempo", kind: .needsPermission, reason: .question, text: words, project: "Tempo", title: "Tempo", projectID: id)
    }
    func thread(_ session: String, id: String? = "chan_1", _ kind: Event.Kind = .needsPermission, link: String? = "https://claude.ai/code/session_1", from source: Source = .claudeCode) -> Event {
        Event(time: ago(2), source: source, session: session, kind: kind, reason: kind == .needsPermission ? .question : nil, text: "Go on?", project: "tempo", title: session, link: link, projectID: id)
    }
    // A thread that only works is named by its title, so the place of an ask stands for it here too.
    func places(_ mine: Event..., and theirs: [Event] = []) -> [String] { rail(report(mine), report(theirs, of: away)).rows.map { $0.mark.needsYou ? $0.place : "\($0.place) · \($0.title)" }.sorted() }
    let two = "2 threads waiting on you", one = "1 thread waiting on you"
    // The app gave no id for the project. The threads take its name, also from the other Mac.
    #expect(places(project(two), thread("a"), and: [thread("b")]) == ["Tempo · a", "Tempo · b"])
    #expect(places(project(two), thread("a"), thread("b", .working)) == ["Tempo", "Tempo · a", "Tempo · b"])
    #expect(places(project(one), thread("a", id: nil)) == ["Tempo · a"])
    // Not a thread of it: another project's, a stopped one, one from a terminal, and a chat.
    #expect(places(project(one, id: "chan_1"), thread("a", id: "chan_2")) == ["Tempo", "Tempo · a"])
    #expect(places(project(one), thread("a", .failed)) == ["Tempo", "Tempo · a"])
    #expect(places(project(one), thread("a", id: nil, link: nil)) == ["Tempo", "Tempo · a"])
    #expect(places(project(one), thread("a", id: nil, from: .claudeChat)) == ["Tempo", "Tempo · a"])
    // Two projects named Tempo, and the row could be for either.
    #expect(places(project(two), thread("a"), thread("b", id: "chan_2")) == ["Tempo", "Tempo · a", "Tempo · b"])
}

// Seam: a project's row to what Open is given. Catches a page only the other Mac found being left out, and a project that this
// Mac's Claude app has too being called "on the other Mac".
@Test func aProjectOpensOnEitherMac() {
    func project(_ minutes: Double, id: String? = nil) -> Event {
        Event(time: ago(minutes), source: .claudeThread, session: "atlas", kind: .needsPermission, reason: .question, text: "1 thread waiting on you", project: "Atlas", title: "Atlas", app: "claude", link: id.map { "https://claude.ai/code/project/\($0)" }, projectID: id)
    }
    func opening(_ mine: [Event], _ theirs: [Event]) -> String {
        let reports = [report(mine), report(theirs, of: away)]
        let opening = Engine.opening("claude_thread:atlas", in: reports, on: here.id)
        return "\(opening?.item.link?.path() ?? "no link") \(opening?.isHere ?? false) \(Engine.rail(from: reports, on: here.id, now: now).card?.canOpen ?? false)"
    }
    #expect(opening([project(2)], [project(3, id: "chan_1")]) == "/code/project/chan_1 true true")
    #expect(opening([], [project(3)]) == "no link true true")
}

// Seam: what Tempo can't see of Claude's projects, to what the rail claims. Catches "nothing needs you" while no Mac can read
// them, and a question lost because the Claude app stopped saying so once the project was looked at.
@Test func doubtIsSaid() {
    func project(_ minutes: Double, _ kind: Event.Kind, asked: Bool = false) -> Event {
        Event(time: ago(minutes), source: .claudeThread, session: "atlas", kind: kind, reason: asked ? .question : nil, text: asked && kind != .working ? "1 thread waiting on you" : nil, project: "Atlas", title: "Atlas")
    }
    let ask = project(9, .needsPermission, asked: true)
    #expect(rail(report([ask, project(5, .closed, asked: true)])).card?.style == .guessed)
    #expect(rail(report([ask, project(5, .closed)])).rows.isEmpty)

    let working = report([ask, project(5, .working, asked: true)])
    #expect(rail(working).card == nil && rail(working).unsure == "Atlas had a question")
    var opened = working
    opened.marks["claude_thread:atlas"] = Marks(changed: ago(1), opened: ago(1))
    #expect(rail(opened).unsure == nil)

    var mine = report([]), theirs = report([], of: away)
    mine.projectsSeen = ago(9 * 60)
    #expect(rail(mine, theirs).summary == "Claude unseen for 9h")
    theirs.projectsSeen = ago(1)
    #expect(rail(mine, theirs).unsure == nil)
}
