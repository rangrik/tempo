import Foundation

public enum Source: String, Codable, Sendable, CaseIterable {
    case claudeCode = "claude_code"
    case codex
    case chatGPT = "chatgpt"
    /// A regular chat in the Claude app.
    case claudeChat = "claude_chat"
    case claudeThread = "claude_thread"
    case pinned
}

public enum Reason: String, Codable, Sendable {
    case permission, question, error, review
}

/// One line of the log that hooks write and the engine reads.
/// Anything that can append a line like this can show up in Tempo.
public struct Event: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case working
        case needsPermission = "needs_permission"
        case turnEnded = "turn_ended"
        case failed
        case closed
    }

    public var time: Date
    public var source: Source
    public var session: String
    public var kind: Kind
    /// Why it needs the person. On a Claude project that no longer says it waits: what it asked may still be open.
    public var reason: Reason?
    /// The prompt, the action to approve, the closing message or the error. Already cut short and free of secrets.
    public var text: String?
    /// How the closing message starts, on one line: most often what came of the turn. Only with `turnEnded`.
    public var opening: String?
    /// The person stopped this turn by hand, so they already know.
    public var stoppedByPerson: Bool?
    /// The turn ended but work it started is still running.
    public var stillRunning: Bool?
    public var folder: String?
    public var project: String?
    public var title: String?
    /// Checked for its modified time only. Never opened.
    public var transcript: String?
    /// Bundle id of the app the agent runs in.
    public var app: String?
    /// The piece of work it is part of, when the tool can tell: a coding agent's branch.
    public var task: String?
    /// Where it can be opened. An https one works on any Mac, another kind only on this one.
    public var link: String?
    /// The Claude project it is a thread of. The project's own lines have it too, and give its name.
    public var projectID: String?
    /// When the person last wrote to it. Only with `working`, and not when a program started the turn.
    public var answered: Date?

    public init(
        time: Date, source: Source, session: String, kind: Kind, reason: Reason? = nil, text: String? = nil,
        stoppedByPerson: Bool? = nil, stillRunning: Bool? = nil, folder: String? = nil, project: String? = nil,
        title: String? = nil, transcript: String? = nil, app: String? = nil, task: String? = nil, link: String? = nil,
        projectID: String? = nil, answered: Date? = nil, opening: String? = nil
    ) {
        self.time = time
        self.source = source
        self.session = session
        self.kind = kind
        self.reason = reason
        self.text = text
        self.stoppedByPerson = stoppedByPerson
        self.stillRunning = stillRunning
        self.folder = folder
        self.project = project
        self.title = title
        self.transcript = transcript
        self.app = app
        self.task = task
        self.link = link
        self.projectID = projectID
        self.answered = answered
        self.opening = opening
    }
}
