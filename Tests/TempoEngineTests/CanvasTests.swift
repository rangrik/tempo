import Foundation
import Testing
import TempoCore
@testable import TempoEngine

// Seam: a log in, the rail out. Catches any rule that would show the design's six states wrongly.

private let design = line(4, "design", .working, "Drawing rail states", from: .claudeThread, title: "Design always-on widget")
private let build = line(2, "build", .working, "Building the rail", title: "Build menu bar widget")
private let totals = line(11, "totals", .working, "Adding up invoices", in: "ledger", title: "Monthly totals page")
private let pinned = line(19 * 60, "pinned", .working, in: "ledger", from: .pinned, title: "Yearly report")
private let icons = line(12, "icons", .turnEnded, "All icons are in place.", in: "atlas-web", from: .codex, title: "Map page icons")
private let routes = line(31, "routes", .working, "Running the tests", in: "atlas-web", from: .codex, title: "Route search tests")
private let failed = line(31, "routes", .failed, "Rate limit reached", in: "atlas-web", from: .codex, title: "Route search tests")
private let alive = ["totals": ago(0), "routes": ago(0)]

@Test func typicalDay() {
    let asks = line(6, "build", .needsPermission, "Pick a widget layout so the build can start.", reason: .question, title: "Build menu bar widget")
    // Collapsed shows the same rail's counts.
    let rail = rail(report([design, asks, totals, pinned, icons, failed], heard: alive))
    #expect(rail.card == .init(
        id: "claude_code:build", style: .reported, label: "Tempo · Build menu bar widget", waited: "6m",
        ask: "Pick a widget layout so the build can start.", detail: "Claude Code", app: "com.anthropic.claudefordesktop"))
    // What needs the person first, the card's own row at the top, then quiet, done and working. An ask or a result is named by its chat, the rest by their title.
    #expect(rail.lines == [
        "Tempo · Build menu bar widget: needsYou Pick a widget layout so the build can start. · Claude Code | 6m",
        "atlas-web · Route search tests: stopped Rate limit reached · Codex | 31m",
        "ledger: goneQuiet Yearly report · pinned chat | 19h",
        "atlas-web · Map page icons: done All icons are in place. · Codex | 12m",
        "ledger: working Monthly totals page · Claude Code | 11m",
        "Tempo: working Design always-on widget · Claude thread | 4m",
    ])
    #expect(rail.counts == .init(needsYou: 2, goneQuiet: 1, done: 1, working: 2))
    #expect(rail.summary == "6 agents · 2 need you")
}

@Test func guessedQuestion() {
    let asks = line(3, "totals", .turnEnded, "The table is ready. Should refunds count in the totals?", in: "ledger")
    let reports = report([design, build, totals, asks, pinned, icons, failed])
    let rail = rail(reports)
    #expect(rail.card == .init(
        id: "claude_code:totals", style: .guessed, label: "ledger · Monthly totals page", waited: "3m",
        ask: "Should refunds count in the totals?", detail: "Looks like a question · Claude Code", note: "Looks like a question", app: "com.anthropic.claudefordesktop"))
}

@Test func nothingNeedsYou() {
    let rail = rail(report([design, build, totals, pinned, icons, routes], heard: alive))
    #expect(rail.card == nil)
    #expect(rail.counts == .init(goneQuiet: 1, done: 1, working: 4))
    #expect(rail.summary == "6 agents · none need you")
}

@Test func silentMac() {
    let laptop = report([line(6, "build", .working), line(6, "totals", .working, in: "ledger"), line(6, "routes", .working, in: "atlas-web", from: .codex)], of: away, at: ago(5))
    let rail = rail(report([design, pinned, icons]), laptop)
    #expect(rail.silentMacs == [.init(id: "m1", name: "MacBook Pro", silentFor: "5m", agents: 3)])
    #expect(rail.counts == .init(goneQuiet: 4, done: 1, working: 1))
    #expect(rail.summary == "6 agents · 1 Mac silent")
    #expect(rail.rows.filter { $0.project == "Tempo" }.map { "\($0.mark) \($0.time)" } == ["goneQuiet 6m", "working 4m"])
}

@Test func busyDay() {
    func many(_ count: Int, _ kind: Event.Kind, _ project: String, age: Double = 5) -> [Event] {
        (0..<count).map { line(age, "\(project)-\(kind)-\(age)-\($0)", kind, in: project) }
    }
    let log = many(1, .needsPermission, "Tempo", age: 6) + many(1, .working, "Tempo", age: 20) + many(1, .turnEnded, "Tempo") + many(4, .working, "Tempo")
        + many(2, .needsPermission, "ledger") + many(1, .working, "ledger", age: 20) + many(2, .turnEnded, "ledger") + many(3, .working, "ledger")
        + many(1, .failed, "atlas-web") + many(3, .turnEnded, "atlas-web") + many(2, .working, "atlas-web")
    let rail = rail(report(log))
    #expect(rail.isBusy)
    #expect(rail.summary == "21 agents · 4 need you")
    #expect(rail.counts == .init(needsYou: 4, goneQuiet: 2, done: 6, working: 9))
    // Every agent, so a folded state can be opened up.
    #expect(rail.rows.count == 21 && rail.rows.first?.id == rail.card?.id)
}
