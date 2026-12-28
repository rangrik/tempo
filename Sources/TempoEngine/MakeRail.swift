import Foundation
import TempoCore

extension Engine {
    /// More agents than this and the rail folds each state to one line.
    static let busyAbove = 8

    /// This Mac's report and the other Macs' to what is shown.
    public static func rail(from reports: [MachineReport], on machine: Machine.ID, now: Date) -> Rail {
        let everything = shown(from: reports, on: machine, now: now), all = everything.filter { !$0.isMuted }
        // Finished work is news for an hour. Left unseen, it would pile up over everything that still moves.
        func isEarlier(_ one: Shown) -> Bool { one.putOffUntil == nil && one.mark == .done && now.timeIntervalSince(one.since) > newsFor }
        let here = all.filter { $0.putOffUntil == nil && !isEarlier($0) }
        // "tempo" the folder and "Tempo" on the other Mac are one project, under the name seen first.
        let names = everything.reduce(into: [String: String]()) { names, one in
            names[Words.plain(one.item.project)] = names[Words.plain(one.item.project)] ?? one.item.project
        }
        func row(_ one: Shown) -> Rail.Row { self.row(one, in: names[Words.plain(one.item.project)] ?? one.item.project, now: now) }

        func count(_ isCounted: (Rail.Mark) -> Bool) -> Int { here.count { isCounted($0.mark) } }
        let counts = Rail.Counts(needsYou: count(\.needsYou), goneQuiet: count { $0 == .goneQuiet }, done: count { $0 == .done }, working: count { $0 == .working })
        let tags = macTags(in: reports)
        let silentMacs = reports.compactMap { report -> Rail.SilentMac? in
            let agents = here.count { $0.isMacSilent && $0.item.machine == report.machine.id }
            // A Mac with nothing to show can sleep without a word about it.
            if agents == 0 { return nil }
            return Rail.SilentMac(id: report.machine.id, name: tags[report.machine.id] ?? report.machine.name, silentFor: Words.time(now.timeIntervalSince(report.sent)), agents: agents)
        }.sorted { $0.name < $1.name }

        // From the marks too, not only the chats: a muted project with nothing left to show must still be there to bring back.
        let mutedKeys = Set(marks(in: reports).filter { $0.value.muted != nil }.keys)
        let projects = Set(everything.filter { !$0.item.isLoose }.map { muteKey($0.item.project) }).union(mutedKeys.filter { $0.hasPrefix(muteKey("")) }).map { key in
            let plain = String(key.dropFirst(muteKey("").count)), name = names[plain] ?? plain
            let chats = everything.filter { !$0.item.isLoose && Words.plain($0.item.project) == plain }
            let waiting = chats.count { $0.mark.needsYou && $0.putOffUntil == nil }
            // Open goes to what comes first on the card, and to a chat this Mac can show before one it can't.
            let opens = (chats.first(where: \.canOpen) ?? chats.first)?.item.id
            return Rail.Row(id: key, mark: .past, project: name, title: name, line: Rail.Counts(needsYou: waiting).needsYouLabel ?? "", time: "", canMute: !mutedKeys.contains(key), opens: opens)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }

        let first = here.first { $0.mark.needsYou }
        let asked = here.filter(\.hadQuestion).map(\.item.project)
        let unsure = unseenProjects(in: reports, now: now).map { "Claude unseen for \($0)" }
            ?? (asked.isEmpty ? nil : "\(asked.count == 1 ? asked[0] : "\(asked.count) projects") had a question")
        return Rail(
            card: first.map { card($0, row: row($0), now: now) }, rows: here.map(row),
            earlier: all.filter(isEarlier).map(row), later: all.filter { $0.putOffUntil != nil }.map(row), projects: projects,
            // Working agents share one line, so they count once.
            counts: counts, silentMacs: silentMacs, isBusy: here.count - max(0, counts.working - 1) > busyAbove,
            summary: summary(here.count, counts, silentMacs.count, unsure), unsure: unsure)
    }

    /// How long it is since a Mac read Claude's projects. Nil while one still can, or when none follows any.
    public static func unseenProjects(in reports: [MachineReport], now: Date) -> String? {
        guard let seen = reports.compactMap(\.projectsSeen).max(), now.timeIntervalSince(seen) > silentAfter else { return nil }
        return Words.time(now.timeIntervalSince(seen))
    }

    private static func summary(_ total: Int, _ counts: Rail.Counts, _ silentMacs: Int, _ unsure: String?) -> String {
        guard total > 0 else { return unsure ?? "No agents to show" }
        let news = counts.needsYouLabel ?? (silentMacs == 0 ? unsure ?? "none need you" : silentMacs == 1 ? "1 Mac silent" : "\(silentMacs) Macs silent")
        return "\(total) \(total == 1 ? "agent" : "agents") · \(news)"
    }

    private static func card(_ one: Shown, row: Rail.Row, now: Date) -> Rail.Card {
        let item = one.item
        let style: Rail.Card.Style = one.isOld(at: now) ? .stillNeeded : item.confidence == .inferred ? .guessed : .reported
        // A plain ask needs no word for what it is.
        let kind = switch style {
        case .stillNeeded: ["Still need this?"]
        case .guessed: ["Looks like a question"]
        case .reported: one.mark == .stopped ? ["Stopped"] : []
        }
        let mac = one.isOnThisMac ? [] : ["on \(one.macName)"]
        return Rail.Card(
            id: item.id, style: style, label: row.place, waited: row.time, ask: row.title, detail: (kind + [([row.line] + mac).joined(separator: " ")]).joined(separator: " · "),
            note: (kind + mac).joined(separator: " · "), app: row.app, canOpen: one.canOpen)
    }

    private static func row(_ one: Shown, in project: String, now: Date) -> Rail.Row {
        let item = one.item
        let isAsk = one.mark.needsYou || one.putOffUntil != nil
        // An agent that needs the person but gave no words: its chat's title says more than a stock line would.
        let isWordless = one.mark.needsYou && one.putOffUntil == nil && item.ask == nil
        // Its mark and its time say how it is doing. The words are for which work it is, or what it asks.
        let title = if let until = one.putOffUntil {
            "Back in \(Words.time(until.timeIntervalSince(now)))"
        } else {
            one.mark.needsYou && !isWordless ? Words.ask(item) : item.title
        }
        let result = one.mark == .done && one.putOffUntil == nil ? item.result : nil
        // An ask or a result is the main line, so its chat is named above it, by the title its row had.
        let namesChat = isAsk || result != nil
        // An app's name is no place. Nor is a project's own name, under the row that stands for all of it.
        var place = item.isLoose || item.isWholeProject && !namesChat ? [] : [project]
        if one.hadQuestion {
            place = ["Had a question"]
        } else if isWordless {
            // The title is the main line, so the small one says what is wanted of the person.
            let want = Words.want(item.reason)
            place.append(place.isEmpty ? want.prefix(1).uppercased() + want.dropFirst() : want)
        } else if namesChat {
            if !item.isWholeProject { place.append(item.title) }
        } else if let task = item.task {
            place.append(task)
        }
        return Rail.Row(
            id: item.id, mark: one.mark, project: item.isLoose ? item.title : project, place: place.joined(separator: " · "),
            title: title, line: item.source.name, time: Words.time(now.timeIntervalSince(one.since)), result: result,
            app: item.source.appID ?? item.app, canMute: !item.isLoose)
    }
}
