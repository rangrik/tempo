import TempoCore

/// The six states on the design canvas, for previews, screenshots and `Tempo --sample <name>`.
public enum Sample: String, CaseIterable, Sendable {
    case typical, guessed, calm, silent, busy, collapsed, find

    /// Find, with made-up agents on two Macs. Narrowed by title, agent and project only.
    public static func found(matching typed: String) -> Found {
        func row(_ id: String, _ mark: Rail.Mark, _ title: String, _ line: String, _ time: String) -> Rail.Row { .init(id: id, mark: mark, title: title, line: line, time: time) }
        let all = [
            ("Tempo · find-agents", [row("f1", .working, "Build the Find list", "Claude Code · this Mac", "1m"), row("f2", .done, "Review the Find list", "Codex · MacBook Pro", "9m")]),
            ("Tempo", [row("build", .needsYou, "Build menu bar widget", "Claude Code · this Mac", "6m"), row("design", .past, "Design always-on widget", "Claude thread · this Mac", "2d")]),
            ("ledger", [row("totals", .working, "Monthly totals page", "Claude Code · MacBook Pro", "11m"), row("copy", .past, "Wording for the invoice email", "ChatGPT · this Mac", "3h"), row("pinned", .goneQuiet, "Yearly report", "pinned chat · this Mac", "19h")]),
            ("atlas-web", [row("icons", .past, "Map page icons", "Codex · MacBook Pro", "1d"), row("names", .past, "Names for the map page", "Claude · this Mac", "")]),
        ]
        let groups = all.compactMap { name, rows -> Rail.Group? in
            let left = rows.filter { typed.isEmpty || "\(name) \($0.title) \($0.line)".localizedCaseInsensitiveContains(typed) }
            return left.isEmpty ? nil : .init(name: name, marks: left.map(\.mark), rows: left)
        }
        let count = groups.reduce(0) { $0 + $1.rows.count }
        return Found(groups: groups, summary: count == 0 ? "None of 9 agents match" : typed.isEmpty ? "9 agents, the newest first" : "\(count) of 9 agents")
    }

    public var rail: Rail {
        /// An ask or a result is named by its chat. Anything else is its title, under its project.
        /// Each agent's own app, as the engine names it.
        func app(_ agent: String) -> String { agent == "Codex" || agent == "ChatGPT" ? "com.openai.codex" : "com.anthropic.claudefordesktop" }
        func row(_ id: String, _ mark: Rail.Mark, _ project: String, _ title: String, _ agent: String, _ time: String, asks ask: String? = nil, cameBack result: String? = nil) -> Rail.Row {
            .init(id: id, mark: mark, project: project, place: ask == nil && result == nil ? project : "\(project) · \(title)", title: ask ?? title, line: agent, time: time, result: result, app: app(agent), canMute: true)
        }
        /// A chat in no project has only its title.
        func chat(_ id: String, _ mark: Rail.Mark, _ title: String, _ agent: String, _ time: String) -> Rail.Row {
            .init(id: id, mark: mark, project: title, title: title, line: agent, time: time, app: app(agent))
        }
        let asks = row("build", .needsYou, "Tempo", "Build menu bar widget", "Claude Code", "6m", asks: "Pick a widget layout so the build can start.")
        let failed = row("routes", .stopped, "atlas-web", "Route search tests", "Codex", "31m", asks: "Rate limit reached")
        let pinned = row("pinned", .goneQuiet, "ledger", "Yearly report", "pinned chat", "19h")
        let icons = row("icons", .done, "atlas-web", "Map page icons", "Codex", "12m", cameBack: "All 14 icons are in place and the map page builds.")
        let design = row("design", .working, "Tempo", "Design always-on widget", "Claude thread", "4m")
        let build = row("build", .working, "Tempo", "Build menu bar widget", "Claude Code", "2m")
        let totals = row("totals", .working, "ledger", "Monthly totals page", "Claude Code", "11m")
        let routes = row("routes", .working, "atlas-web", "Route search tests", "Codex", "31m")
        let names = chat("names", .working, "Names for the map page", "Claude", "1m")
        let email = row("email", .done, "ledger", "Invoice email wording", "ChatGPT", "3h")
        let earlier = [email, chat("story", .done, "Lighthouse keeper story", "ChatGPT", "1d")]
        func quiet(_ row: Rail.Row) -> Rail.Row {
            var row = row
            (row.mark, row.time) = (.goneQuiet, "5m")
            return row
        }
        func card(_ row: Rail.Row, _ style: Rail.Card.Style = .reported, kind: String = "") -> Rail.Card {
            .init(id: row.id, style: style, label: row.place, waited: row.time, ask: row.title, detail: (kind.isEmpty ? "" : kind + " · ") + row.line, note: kind, app: row.app)
        }
        /// The rows as the engine orders them, with the counts they add up to.
        func rail(_ rows: [Rail.Row], card: Rail.Card? = nil, earlier: [Rail.Row] = [], silentMacs: [Rail.SilentMac] = []) -> Rail {
            func count(_ marks: Rail.Mark...) -> Int { rows.count { marks.contains($0.mark) } }
            let counts = Rail.Counts(needsYou: count(.needsYou, .stopped), goneQuiet: count(.goneQuiet), done: count(.done), working: count(.working))
            let news = counts.needsYouLabel ?? (silentMacs.isEmpty ? "none need you" : "1 Mac silent")
            let projects = ["atlas-web", "ledger", "Tempo"].map { Rail.Row(id: "project:" + $0, mark: .past, project: $0, title: $0, line: "", time: "", canMute: true, opens: $0) }
            return Rail(card: card, rows: rows, earlier: earlier, projects: projects, counts: counts, silentMacs: silentMacs, isBusy: rows.count > 8, summary: "\(rows.count) agents · \(news)")
        }

        switch self {
        case .typical, .collapsed, .find:
            return rail([asks, failed, pinned, icons, design, totals, names], card: card(asks), earlier: earlier)
        case .guessed:
            let guess = row("totals", .needsYou, "ledger", "Monthly totals page", "Claude Code", "3m", asks: "Should refunds count in the totals?")
            return rail([guess, failed, pinned, icons, design, build], card: card(guess, .guessed, kind: "Looks like a question"))
        case .calm:
            return rail([pinned, icons, design, build, totals, routes], earlier: earlier)
        case .silent:
            return rail([quiet(build), quiet(totals), quiet(routes), pinned, icons, design], silentMacs: [.init(id: "m1", name: "MacBook Pro", silentFor: "5m", agents: 3)])
        case .busy:
            func many(_ count: Int, _ row: Rail.Row) -> [Rail.Row] {
                (0..<count).map { var one = row; one.id += "-\($0)"; return one }
            }
            let push = row("push", .needsYou, "ledger", "Monthly totals page", "Claude Code", "2m", asks: "Approve git push?")
            let review = row("review", .needsYou, "ledger", "Tax export", "Codex", "1m", asks: "Ready for your review.")
            let shots = row("shots", .done, "atlas-web", "Store screenshots", "Claude Code", "25m", cameBack: "Six screenshots are in the store folder, in both sizes.")
            let notes = chat("notes", .done, "Release notes draft", "ChatGPT", "40m")
            let rows = [asks, push, review, failed] + [icons, shots, notes] + [pinned] + many(2, quiet(design)) + many(4, design) + many(3, totals) + many(2, routes)
            return rail(rows, card: card(asks), earlier: many(3, email))
        }
    }
}
