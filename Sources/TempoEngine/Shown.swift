import Foundation
import TempoCore

/// An item as the person should see it now: after their own presses, and with its Mac heard or not.
struct Shown {
    var item: Item
    var mark: Rail.Mark
    /// When it entered this state. For a quiet one, when it was last heard.
    var since: Date
    var putOffUntil: Date?
    var keptAt: Date?
    var macName: String
    var isOnThisMac: Bool
    var isMacSilent: Bool
    /// Its project is muted: out of the rail, and no alert.
    var isMuted = false
    /// A Claude project that asked something, was looked at, and works on. Whether it was answered can't be seen.
    var hadQuestion = false

    /// An app can only be brought forward on its own Mac. A web link opens anywhere.
    /// Claude's projects are the person's own, so any Mac's Claude app has them.
    var canOpen: Bool { item.link?.scheme == "https" || item.isWholeProject || isOnThisMac && (item.app != nil || item.link != nil) }

    /// Waiting for more than 3 days, and not yet asked about.
    func isOld(at now: Date) -> Bool { keptAt == nil && now.timeIntervalSince(since) > Engine.oldAfter }

    // One the person chose to keep goes behind newer questions instead of blocking them.
    static func comesFirst(_ a: Shown, _ b: Shown) -> Bool {
        // The longest wait comes first. Finished work is news, so there the newest does.
        let (a, b) = a.mark == .done && b.mark == .done ? (b, a) : (a, b)
        return (a.mark.rank, a.keptAt ?? a.since, a.item.id) < (b.mark.rank, b.keptAt ?? b.since, b.item.id)
    }
}

extension Item {
    /// The row for a Claude project, not for one of its threads.
    var isWholeProject: Bool { source == .claudeThread && title == project }

    var isBusy: Bool { state == .working || state == .goneQuiet }

    /// In no project, so it is filed under its app. That name says nothing of the work.
    var isLoose: Bool { Words.plain(project) == Words.plain(source.app) }

    /// What to call it in a few words: its project, or its own title when it has none.
    var name: String { isLoose ? title : project }

    /// When its Mac last saw its state change.
    var changed: Date { state == .cleared ? lastHeard : state == .goneQuiet ? turn ?? lastHeard : since }

    /// Whether this is a thread of that project. The Claude app doesn't always give a project's id, and then the name must do.
    func isThread(of whole: Item) -> Bool {
        guard !isWholeProject, source == .claudeCode || source == .claudeThread else { return false }
        if let projectID, let id = whole.projectID { return projectID == id }
        return Words.plain(project) == Words.plain(whole.project) && (projectID != nil || link?.scheme == "https")
    }

    /// Whether these say all that a project's own row would.
    func isCovered(by all: [Item]) -> Bool {
        let threads = all.filter { $0.isThread(of: self) }
        // Two projects of one name, and no telling which one this is.
        if projectID == nil, Set(threads.compactMap(\.projectID)).count > 1 { return false }
        if state == .working, reason != nil { return false }
        guard state == .needsYou else { return threads.contains { $0.state == state || $0.state == .needsYou && state == .done } }
        // "2 threads waiting on you" needs two, or one that Tempo can't hear would be lost.
        let count = ask?.prefixMatch(of: /\d+/).flatMap { Int($0.output) } ?? 1
        return threads.count { $0.state == .needsYou && $0.reason != .error } >= count
    }
}

extension Rail.Mark {
    var rank: Int { Self.allCases.firstIndex(of: self)! }
    var needsYou: Bool { self == .needsYou || self == .stopped }
}

extension Engine {
    static let oldAfter = 3 * day
    static let silentAfter = 2 * minute
    /// How long "Not now" puts something off.
    static let snooze = 120 * minute
    /// How long finished work is news. Unseen after that, it waits in one line.
    static let newsFor = 60 * minute

    /// Each item's and each project's marks, as the Mac that pressed last left them.
    static func marks(in reports: [MachineReport]) -> [Item.ID: Marks] {
        reports.reduce(into: [:]) { all, report in
            all.merge(report.marks) { $0.changed >= $1.changed ? $0 : $1 }
        }
    }

    /// Everything not cleared, in the design's order, with what is put off or muted among it.
    static func shown(from reports: [MachineReport], on machine: Machine.ID, now: Date) -> [Shown] {
        let marks = marks(in: reports)
        let tags = macTags(in: reports)
        let all = chats(in: reports, on: machine), items = all.map(\.item)
        return all.compactMap { chat in
            // A project's own row is for threads Tempo can't hear, such as those in the cloud. One it can hear says more itself.
            if chat.item.isWholeProject, chat.item.isCovered(by: items) { return nil }
            // A press on either Mac counts, whichever name each has for the chat.
            let pressed = chat.copies.compactMap { marks[$0.item.id] }.max { $0.changed < $1.changed }
            // Silent only if no Mac that can still be heard says the same.
            let isSilent = chat.copies.filter { $0.item.state == chat.item.state }.allSatisfy { $0.report.machine.id != machine && now.timeIntervalSince($0.report.sent) > silentAfter }
            var one = show(chat.item, marks: pressed, on: tags[chat.report.machine.id] ?? "", isOnThisMac: chat.report.machine.id == machine, isMacSilent: isSilent, now: now)
            one?.isMuted = !chat.item.isLoose && marks[muteKey(chat.item.project)]?.muted != nil
            return one
        }.sorted(by: Shown.comesFirst)
    }

    /// A short name for each Mac. "M1 · Ana's MacBook Pro" is "M1", unless the other Mac has the same chip.
    public static func macTags(in reports: [MachineReport]) -> [Machine.ID: String] {
        let macs = reports.map(\.machine)
        let chips = macs.map { $0.name.components(separatedBy: " · ")[0] }
        let names = Set(chips).count == macs.count ? chips : macs.map(\.name)
        return Dictionary(zip(macs.map(\.id), names)) { first, _ in first }
    }

    /// One chat, from every Mac that reports it.
    struct Chat {
        /// What the Mac that knows most says, under this Mac's id for the chat.
        var item: Item
        /// This Mac's, if it has the chat: then it can be opened here.
        var report: MachineReport
        var copies: [(item: Item, report: MachineReport)]
    }

    /// What Open needs: the chat as shown, with a link that either Mac may have found, and whether an app here has it.
    public static func opening(_ id: Item.ID, in reports: [MachineReport], on machine: Machine.ID) -> (item: Item, isHere: Bool)? {
        chats(in: reports, on: machine).first { $0.item.id == id }.map { ($0.item, $0.report.machine.id == machine || $0.item.isWholeProject) }
    }

    /// Every chat once. Both Macs follow the same chats in an app, and each sees only part of what happens in one.
    static func chats(in reports: [MachineReport], on machine: Machine.ID) -> [Chat] {
        var copies: [String: [(item: Item, report: MachineReport)]] = [:]
        for report in reports {
            for item in report.items.sorted(by: { $0.lastHeard > $1.lastHeard }) {
                // The ChatGPT app gives a chat no id, so each Mac made one up. Its title is all the two share.
                var key = item.source == .chatGPT ? "\(item.source.rawValue) \(Words.plain(item.title))" : item.id
                // Two of one title on one Mac are two chats.
                while copies[key]?.contains(where: { $0.report.machine.id == report.machine.id }) == true { key += " " }
                copies[key, default: []].append((item, report))
            }
        }
        // Only the Claude app knows a project's name. Until it is known, a thread goes by its folder.
        var names: [String: String] = [:]
        for project in reports.flatMap(\.items).filter(\.isWholeProject).sorted(by: { $0.changed < $1.changed }) {
            names[Words.plain(project.project)] = project.project
            if let id = project.projectID { names[id] = project.project }
        }
        return copies.values.map { copies in
            let best = copies.max { knowsMore($1.item, than: $0.item) }!
            let mine = copies.first { $0.report.machine.id == machine }
            var item = best.item
            item.id = mine?.item.id ?? item.id
            // One side of the Claude app gives a project's id and page, the other only its name.
            item.projectID = item.projectID ?? copies.lazy.compactMap(\.item.projectID).first
            item.link = item.link ?? copies.lazy.compactMap(\.item.link).first
            item.project = item.projectID.flatMap { names[$0] } ?? names[Words.plain(item.project)] ?? item.project
            // "scratch-2026-12-27-34ab9a" is a folder the Claude app made up for a session that was given none.
            if item.project.wholeMatch(of: /scratch-\d{4}-\d\d-\d\d-[0-9a-f]{6}/) != nil { item.project = item.source.app }
            // A chat says what it is about on one Mac only.
            if item.task == nil, let named = copies.first(where: { $0.item.task != nil })?.item { (item.project, item.task) = (named.project, named.task) }
            return Chat(item: item, report: mine?.report ?? best.report, copies: copies)
        }
    }

    /// Which of two Macs' copies of one chat to believe.
    static func knowsMore(_ a: Item, than b: Item) -> Bool {
        // Both Macs read all there is to know of a project, so the newer look is right.
        if a.isWholeProject, a.state != b.state, !(a.isBusy && b.isBusy) { return a.changed > b.changed }
        // Work that began after the other's last news makes that news old.
        if let turn = a.turn, turn > b.since { return true }
        if let turn = b.turn, turn > a.since { return false }
        // The same turn, then. The one that noticed first has the truer time.
        return (weight(of: a, against: b), b.since, a.machine) > (weight(of: b, against: a), a.since, b.machine)
    }

    private static func weight(of item: Item, against other: Item) -> Int {
        switch item.state {
        // Seeing it is an answer to finished work only.
        case .needsYou: item.reason == .review ? 3 : 5
        // A Mac that only listed the chat has seen nothing. One that saw it before the other's news hasn't seen that.
        case .cleared: !item.wasHeard ? 0 : item.lastHeard >= other.since ? 4 : 1
        case .done: 3
        case .working, .goneQuiet: 2
        }
    }

    private static func show(_ item: Item, marks: Marks?, on macName: String, isOnThisMac: Bool, isMacSilent: Bool, now: Date) -> Shown? {
        var mark: Rail.Mark
        switch item.state {
        case .needsYou: mark = item.reason == .error ? .stopped : .needsYou
        case .goneQuiet: mark = .goneQuiet
        case .done: mark = .done
        case .working: mark = isMacSilent ? .goneQuiet : .working
        case .cleared: return nil
        }
        let entered = mark == .goneQuiet ? item.lastHeard : item.since
        // A press counts only for the state it was made in.
        func pressed(_ date: Date?) -> Bool { date.map { $0 >= entered } ?? false }

        if mark == .needsYou, item.confidence == .inferred, pressed(marks?.notAQuestion) { mark = .done }
        if mark != .working, pressed(marks?.handled) { return nil }
        if mark == .done, pressed(marks?.opened) || now.timeIntervalSince(entered) > oldAfter { return nil }

        let putOffUntil = marks?.snoozedUntil.flatMap { mark != .working && $0 > now && pressed($0 - snooze) ? $0 : nil }
        return Shown(
            item: item, mark: mark, since: entered, putOffUntil: putOffUntil, keptAt: marks?.kept.flatMap { pressed($0) ? $0 : nil },
            macName: macName, isOnThisMac: isOnThisMac, isMacSilent: isMacSilent,
            hadQuestion: mark == .working && item.isWholeProject && item.reason != nil && !pressed(marks?.opened))
    }
}
