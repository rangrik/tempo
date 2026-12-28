import Foundation
import TempoCore

extension Engine {
    static let together = 2 * minute
    /// A Mac untouched for this long may not be the one the person is at.
    static let awayAfter = 5 * minute

    /// What was already said on this Mac, so nothing is said twice.
    public struct AlertMemory: Codable, Sendable, Equatable {
        /// Anything older was there before Tempo first ran.
        var began: Date
        /// When each item entered the state it was last told about.
        var told: [Item.ID: Date] = [:]
        /// Told once that it went quiet. Forgotten when its turn ends.
        var toldQuiet: [Item.ID: Date] = [:]
        /// When each item was last told about, for the last two minutes.
        var recent: [Item.ID: Date] = [:]
        /// After one for several, the next waits.
        var holdUntil: Date?

        public init(began: Date) {
            self.began = began
        }
    }

    public struct Alert: Sendable, Equatable {
        /// Nil when it stands for several.
        public var item: Item.ID?
        public var text: String
        public var canOpen = true
    }

    /// Notifications due now. A nil memory is a first run: it takes note and says nothing.
    public static func alerts(from reports: [MachineReport], on machine: Machine.ID, memory: AlertMemory?, now: Date) -> (alerts: [Alert], memory: AlertMemory) {
        guard var memory else { return ([], AlertMemory(began: now)) }
        memory.recent = memory.recent.filter { now.timeIntervalSince($0.value) < together }
        // The log goes back 14 days, so nothing older can come up again.
        memory.told = memory.told.filter { now.timeIntervalSince($0.value) < 15 * day }
        memory.toldQuiet = memory.toldQuiet.filter { now.timeIntervalSince($0.value) < 15 * day }
        for item in chats(in: reports, on: machine).map(\.item) where item.state != .goneQuiet && item.state != .working { memory.toldQuiet[item.id] = nil }

        let open = shown(from: reports, on: machine, now: now).filter { !$0.isMuted && $0.putOffUntil == nil && ($0.mark.needsYou || $0.mark == .goneQuiet) }
        let due = open.filter { isDue($0, memory, now) }
        guard !due.isEmpty, memory.holdUntil.map({ $0 <= now }) ?? true else { return ([], memory) }
        // Kept in mind either way, so the Mac that stayed quiet doesn't say it all later.
        let speaks = speaks(on: machine, in: reports, now: now)

        let several = open.filter { one in memory.recent[one.item.id] != nil || due.contains { $0.item.id == one.item.id } }
        for one in due {
            if one.mark == .goneQuiet { memory.toldQuiet[one.item.id] = now } else { memory.told[one.item.id] = one.item.since }
            memory.recent[one.item.id] = now
        }
        if several.count >= 3 {
            memory.holdUntil = now + together
            let projects = several.map(\.item.name).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            return (speaks ? [Alert(item: nil, text: Words.short("\(several.count) agents need a look: \(Words.list(projects))", 200))] : [], memory)
        }
        return (speaks ? due.map { Alert(item: $0.item.id, text: Words.short(text($0, now), 250) + ($0.canOpen ? "" : " It's on \($0.macName)."), canOpen: $0.canOpen) } : [], memory)
    }

    /// The Mac touched last speaks. Both do when neither was touched for a while, or the other can't be heard.
    static func speaks(on machine: Machine.ID, in reports: [MachineReport], now: Date) -> Bool {
        let mine = reports.first { $0.machine.id == machine }?.used ?? .distantPast
        let theirs = reports.filter { $0.machine.id != machine && now.timeIntervalSince($0.sent) <= silentAfter }.compactMap(\.used).max() ?? .distantPast
        return mine >= theirs || now.timeIntervalSince(theirs) > awayAfter
    }

    private static func isDue(_ one: Shown, _ memory: AlertMemory, _ now: Date) -> Bool {
        let item = one.item
        guard item.since >= memory.began else { return false }
        if one.mark == .goneQuiet {
            // A Mac with its lid shut takes its agents with it. That is no stall. Nor is a project that the Claude app no longer shows.
            return !one.isMacSilent && !item.isWholeProject && memory.toldQuiet[item.id] == nil
        }
        let grace: TimeInterval = switch item.reason {
        case .permission: 10
        case .question, nil: 60
        case .error, .review: 0
        }
        return memory.told[item.id] != item.since && now.timeIntervalSince(item.since) >= grace
    }

    private static func text(_ one: Shown, _ now: Date) -> String {
        let item = one.item
        // A chat in no project goes by its title alone.
        let chat = item.isLoose ? item.title : "\(item.project): \(item.title)"
        return switch one.mark {
        case .goneQuiet: "\(chat) went quiet. Last heard \(Words.time(now.timeIntervalSince(one.since))) ago."
        case .stopped: "\(chat) stopped. \(Words.ask(item))"
        default: "\(item.name): \(Words.ask(item))"
        }
    }
}
