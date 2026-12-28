import Foundation

public enum ItemState: String, Codable, Sendable, CaseIterable {
    case needsYou = "needs_you"
    case goneQuiet = "gone_quiet"
    case done
    case working
    case cleared
}

public enum Confidence: String, Codable, Sendable {
    /// The tool said so, Tempo read it from the closing message, or only time has passed.
    case reported, inferred, timed
}

/// One conversation with an agent, as one Mac sees it. Both Macs may see a chat that an app syncs.
public struct Item: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var source: Source
    public var machine: Machine.ID
    public var project: String
    public var title: String
    public var doing: String
    public var state: ItemState
    public var reason: Reason?
    public var ask: String?
    /// When it entered this state.
    public var since: Date
    public var lastHeard: Date
    public var confidence: Confidence
    /// Bundle id of the app it runs in, on its own Mac.
    public var app: String?
    /// Where it can be opened. An https one works on any Mac, another kind only on its own.
    public var link: URL?
    /// Chats in one project with the same task are one piece of work. Nil: the chat is one by itself.
    public var task: String?
    /// When this Mac last saw it start work. Nil if it only saw the result.
    public var turn: Date?
    /// The Claude project it is a thread of, or is.
    public var projectID: String?
    /// What its last turn came back with, in the agent's own first words. Nil if it ended without a word.
    public var result: String?

    public init(
        id: String, source: Source, machine: Machine.ID, project: String, title: String, doing: String = "",
        state: ItemState, reason: Reason? = nil, ask: String? = nil, since: Date, lastHeard: Date,
        confidence: Confidence = .reported, app: String? = nil, link: URL? = nil, task: String? = nil, turn: Date? = nil,
        projectID: String? = nil, result: String? = nil
    ) {
        self.id = id
        self.source = source
        self.machine = machine
        self.project = project
        self.title = title
        self.doing = doing
        self.state = state
        self.reason = reason
        self.ask = ask
        self.since = since
        self.lastHeard = lastHeard
        self.confidence = confidence
        self.app = app
        self.link = link
        self.task = task
        self.turn = turn
        self.projectID = projectID
        self.result = result
    }
}

/// What the person did about an item, or about a whole project. Any Mac may write it; the newest `changed` wins.
public struct Marks: Codable, Sendable, Equatable {
    public var changed: Date
    public var handled: Date?
    public var opened: Date?
    public var notAQuestion: Date?
    public var kept: Date?
    public var snoozedUntil: Date?
    /// Only on a project's marks: since when it is muted.
    public var muted: Date?

    public init(changed: Date, handled: Date? = nil, opened: Date? = nil, notAQuestion: Date? = nil, kept: Date? = nil, snoozedUntil: Date? = nil, muted: Date? = nil) {
        self.changed = changed
        self.handled = handled
        self.opened = opened
        self.notAQuestion = notAQuestion
        self.kept = kept
        self.snoozedUntil = snoozedUntil
        self.muted = muted
    }
}

public struct Machine: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Everything one Mac tells the other. Sent whole, on change and once a minute, so it is also the heartbeat.
public struct MachineReport: Codable, Sendable, Equatable {
    public var machine: Machine
    public var sent: Date
    public var items: [Item]
    /// By item. A project's are under "project:" and its name.
    public var marks: [Item.ID: Marks]
    /// When the person last touched this Mac, so that only the Mac in use speaks up.
    public var used: Date?
    /// When this Mac last read Claude's projects in the app's sidebar. Nil if it follows none.
    public var projectsSeen: Date?

    public init(machine: Machine, sent: Date, items: [Item], marks: [Item.ID: Marks], used: Date? = nil, projectsSeen: Date? = nil) {
        self.machine = machine
        self.sent = sent
        self.items = items
        self.marks = marks
        self.used = used
        self.projectsSeen = projectsSeen
    }
}
