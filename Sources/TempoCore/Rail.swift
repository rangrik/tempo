import Foundation

/// Everything the rail, the pill and the menu bar show. The engine makes it, the UI draws it,
/// and neither knows about the other.
public struct Rail: Sendable, Equatable {
    /// The oldest thing that needs the person. It is the first of `rows` too.
    public var card: Card?
    /// Every agent that isn't put off: what needs the person, then quiet, just finished and working.
    public var rows: [Row]
    /// Finished a while ago and still not seen. No longer news, so it waits in one line.
    public var earlier: [Row]
    /// Put off with "Not now".
    public var later: [Row]
    /// Each project as one row, to mute it or bring it back. `canMute` is false on a muted one: nothing of it shows or alerts.
    public var projects: [Row]
    public var counts: Counts
    public var silentMacs: [SilentMac]
    /// Many agents: each state folds to one line.
    public var isBusy: Bool
    /// "6 agents · 2 need you"
    public var summary: String
    /// Why Tempo can't promise that nothing needs the person: "Atlas had a question". Nil when it can.
    public var unsure: String?

    public init(card: Card? = nil, rows: [Row] = [], earlier: [Row] = [], later: [Row] = [], projects: [Row] = [], counts: Counts = Counts(), silentMacs: [SilentMac] = [], isBusy: Bool = false, summary: String = "No agents to show", unsure: String? = nil) {
        self.card = card
        self.rows = rows
        self.earlier = earlier
        self.later = later
        self.projects = projects
        self.counts = counts
        self.silentMacs = silentMacs
        self.isBusy = isBusy
        self.summary = summary
        self.unsure = unsure
    }

    public enum Mark: Sendable, Equatable, CaseIterable {
        case needsYou, stopped, goneQuiet, done, working
        /// Nothing is waiting: seen, handled or closed. Only Find lists these.
        case past
    }

    public struct Counts: Sendable, Equatable {
        public var needsYou, goneQuiet, done, working: Int

        public init(needsYou: Int = 0, goneQuiet: Int = 0, done: Int = 0, working: Int = 0) {
            self.needsYou = needsYou
            self.goneQuiet = goneQuiet
            self.done = done
            self.working = working
        }

        /// "2 need you", for the pill and the menu bar. Nil when nothing does.
        public var needsYouLabel: String? {
            needsYou == 0 ? nil : needsYou == 1 ? "1 needs you" : "\(needsYou) need you"
        }
    }

    public struct Card: Sendable, Equatable, Identifiable {
        public enum Style: Sendable { case reported, guessed, stillNeeded }

        public var id: Item.ID
        public var style: Style
        /// "Tempo · Build menu bar widget"
        public var label: String
        /// "6m"
        public var waited: String
        public var ask: String
        /// "Looks like a question · Claude Code on MacBook Pro"
        public var detail: String
        /// `detail` without the agent's name, for when its app's icon says it: "Looks like a question"
        public var note: String
        /// Bundle id of the agent's own app.
        public var app: String?
        public var canOpen: Bool

        public init(id: Item.ID, style: Style, label: String, waited: String, ask: String, detail: String, note: String = "", app: String? = nil, canOpen: Bool = true) {
            self.id = id
            self.style = style
            self.label = label
            self.waited = waited
            self.ask = ask
            self.detail = detail
            self.note = note
            self.app = app
            self.canOpen = canOpen
        }
    }

    /// A heading in Find, with what is under it.
    public struct Group: Sendable, Equatable, Identifiable {
        public var name: String
        /// One mark for each agent.
        public var marks: [Mark]
        public var rows: [Row]
        public var id: String { name }

        public init(name: String, marks: [Mark], rows: [Row]) {
            self.name = name
            self.marks = marks
            self.rows = rows
        }
    }

    public struct Row: Sendable, Equatable, Identifiable {
        public var id: Item.ID
        public var mark: Mark
        /// Its name in a short list: "ledger", or its title when it is in no project. Empty in Find, whose headings say it.
        public var project: String
        /// "ledger · totals-page", or above an ask or a result its chat: "ledger · Monthly totals page". Empty in Find, and for a chat in no project.
        public var place: String
        /// The chat's title, or what it asks: "Approve git push?"
        public var title: String
        /// In the rail, the agent: "Claude Code". In Find, "Codex · MacBook Pro".
        public var line: String
        /// "11m"
        public var time: String
        /// What finished work came back with: "All 14 icons are in place." Nil if it said nothing.
        public var result: String?
        /// Bundle id of the agent's own app. Its icon, where this Mac has it, stands for the agent's name.
        public var app: String?
        /// `project` is a real project, which the person can mute.
        public var canMute: Bool
        /// On a project's own row: the chat that its Open goes to.
        public var opens: Item.ID?

        public init(id: Item.ID, mark: Mark, project: String = "", place: String = "", title: String, line: String, time: String, result: String? = nil, app: String? = nil, canMute: Bool = false, opens: Item.ID? = nil) {
            self.id = id
            self.mark = mark
            self.project = project
            self.place = place
            self.title = title
            self.line = line
            self.time = time
            self.result = result
            self.app = app
            self.canMute = canMute
            self.opens = opens
        }
    }

    public struct SilentMac: Sendable, Equatable, Identifiable {
        public var id: Machine.ID
        public var name: String
        /// "5m"
        public var silentFor: String
        /// How many of the agents shown are on it.
        public var agents: Int

        public init(id: Machine.ID, name: String, silentFor: String, agents: Int = 0) {
            self.id = id
            self.name = name
            self.silentFor = silentFor
            self.agents = agents
        }
    }
}

/// What the person worked on in the last two weeks, past work too, for finding one of them.
/// A group is a project, or a task that several agents share.
public struct Found: Sendable, Equatable {
    public var groups: [Rail.Group]
    /// "3 of 48 tasks"
    public var summary: String

    public init(groups: [Rail.Group] = [], summary: String = "") {
        self.groups = groups
        self.summary = summary
    }
}

/// What the person can do in the rail. The app carries it out.
public enum RailAction: Sendable, Equatable {
    case open(Item.ID)
    case notNow(Item.ID)
    case handled(Item.ID)
    case notAQuestion(Item.ID)
    case keep(Item.ID)
    case bringBack(Item.ID)
    /// A whole project, by its name.
    case mute(String)
    case unmute(String)
    case undo
    case collapse
    case expand
    case showConnect
    case showDisconnect
    /// Make the change that the panel shows.
    case connect
    case disconnect
    case closePanel
    /// Answers to the offer to follow the chats in the ChatGPT and Claude apps.
    case followChats
    case skipChats
    case showFind
    /// What the person has typed so far.
    case find(String)
    case closeFind
    /// Install the new version and open Tempo again.
    case update
}
