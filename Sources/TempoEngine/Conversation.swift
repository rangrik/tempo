import Foundation
import TempoCore

/// One session's events, added oldest first.
struct Conversation {
    let id: Item.ID
    let source: Source
    let session: String
    /// The event that put it in its current state.
    private var current: Event?
    private var isClosed = false
    /// The Claude app stopped saying that its question waits, but nobody is known to have answered.
    private var mayAsk = false
    private var lastHeard: Date
    private var title: String?
    private var firstPrompt: String?
    private var lastPrompt = ""
    private var project: String?
    private var folders: [String] = []
    private var app: String?
    private var task: String?
    private var link: String?
    private var projectID: String?
    private var turn: Date?
    private var ending: String?
    /// How the last turn that said something left things, until the person writes.
    private var rest: Event?
    private var isInTurn = false

    init(id: Item.ID, first: Event) {
        self.id = id
        source = first.source
        session = first.session
        lastHeard = first.time
    }

    // Made once: building this pattern for every log line was most of the cost of reading the log.
    private nonisolated(unsafe) static let madeUpBranch = /claude\/[a-z]+-[a-z]+-[0-9a-f]{6}/

    mutating func add(_ event: Event) {
        var event = event
        lastHeard = event.time
        title = event.title ?? title
        project = event.project ?? project
        app = event.app ?? app
        // "claude/jovial-knuth-819f35" is a name Claude made up for a worktree. It says nothing of the work.
        if let branch = event.task, branch.wholeMatch(of: Self.madeUpBranch) == nil { task = branch }
        link = event.link ?? link
        projectID = event.projectID ?? projectID
        if let folder = event.folder, !folders.contains(folder) { folders.append(folder) }
        if event.kind == .working, let prompt = event.text, !prompt.isEmpty {
            firstPrompt = firstPrompt ?? prompt
            lastPrompt = prompt
        }
        // Older lines have no `answered`, but only the person's own words as text.
        if event.kind == .working, let rest, let answered = event.answered ?? event.text.map({ _ in event.time }), answered > rest.time { self.rest = nil }
        let isSilent = source == .claudeCode && event.kind == .turnEnded && event.text == nil && event.stoppedByPerson != true && event.stillRunning != true
        // A project starts turns of its own, and most end without a word. The person still owes what they owed before.
        if isSilent, let rest {
            event = rest
        } else if event.kind == .turnEnded || event.kind == .needsPermission && !isInTurn {
            rest = event
            if event.kind == .turnEnded { ending = event.text }
        }
        if event.kind != .needsPermission { isInTurn = event.kind == .working }
        if event.kind == .closed {
            isClosed = true
            mayAsk = event.reason != nil
        } else if isClosed || !isRepeat(event) {
            isClosed = false
            current = event
            if event.kind == .working { turn = event.time }
        }
    }

    // A new ask is a new state, or having handled the last one would hide it.
    private func isRepeat(_ event: Event) -> Bool {
        guard let current, current.kind == event.kind else { return false }
        return event.kind == .working || (current.text == event.text && current.reason == event.reason)
    }

    func item(in surroundings: Engine.Surroundings) -> Item {
        // The Claude app names a chat as its page does.
        let link = link ?? (source == .claudeChat ? "https://claude.ai/chat/\(session.lowercased())" : nil)
        var item = Item(
            id: id, source: source, machine: surroundings.machine.id,
            project: project ?? folders.first.map { ($0 as NSString).lastPathComponent } ?? "Other",
            title: Words.short(title ?? firstPrompt ?? "\(source.name) session", 80), doing: Words.short(lastPrompt, 35),
            state: .cleared, since: current?.time ?? lastHeard,
            lastHeard: max(lastHeard, surroundings.transcriptChanged[session] ?? .distantPast),
            app: app, link: link.flatMap(URL.init), task: task, turn: turn, projectID: projectID)
        settle(&item)
        if item.state == .working {
            let quietAt = Self.quietAt(after: item.lastHeard, allowing: source.mayBeSilentFor, sleeps: surroundings.sleeps)
            if quietAt <= surroundings.now {
                item.state = .goneQuiet
                item.confidence = .timed
                item.since = quietAt
            }
        }
        if folders.contains(where: { Self.isPrivate($0, in: surroundings.privateFolders) }) {
            item.project = "Private"
            item.title = "Private"
            item.doing = ""
            item.ask = nil
            item.result = nil
            item.task = nil
            item.projectID = nil
        }
        return item
    }

    private func settle(_ item: inout Item) {
        guard let current else { return }
        func needsYou(_ reason: Reason, _ ask: String?) {
            item.state = .needsYou
            item.reason = reason
            item.ask = ask.map { Words.short($0, 200) }
        }
        switch current.kind {
        case .working:
            if !isClosed { (item.state, item.reason) = (.working, current.reason) }
        case .needsPermission:
            // Nothing is left to approve or look at once the session is gone or seen. A question still wants its answer,
            // but a project's is the app's own word, and gone once the app drops it, unless nothing ran since.
            let reason = current.reason ?? .permission
            if !(isClosed && (reason == .permission || reason == .review || source == .claudeThread && !mayAsk)) {
                needsYou(reason, current.text ?? (reason == .question ? ending.flatMap(Question.find) : nil))
                if isClosed, mayAsk { item.confidence = .inferred }
            }
        case .failed:
            needsYou(.error, current.text)
        case .turnEnded:
            if current.stoppedByPerson == true { return }
            // An older line has only how the message ends. Unless that was cut, it is how it starts too.
            item.result = (current.opening ?? current.text.flatMap { $0.hasPrefix("…") ? nil : $0 }).flatMap(Words.lead)
            if source.isGuessed, let question = Question.find(in: current.text ?? "") {
                needsYou(.question, question)
                item.confidence = .inferred
            } else if !isClosed {
                item.state = current.stillRunning == true ? .working : .done
            }
        case .closed: break
        }
    }

    /// A Mac that slept gets the whole time again after it wakes.
    private static func quietAt(after heard: Date, allowing silence: TimeInterval, sleeps: [DateInterval]) -> Date {
        sleeps.sorted { $0.start < $1.start }.reduce(heard + silence) { quietAt, sleep in
            sleep.end > heard && sleep.start < quietAt ? max(quietAt, sleep.end + silence) : quietAt
        }
    }

    // Mac disks ignore case, so "Work" and "work" are one folder.
    private static func isPrivate(_ folder: String, in privateFolders: [String]) -> Bool {
        func parts(_ path: String) -> [String] { path.lowercased().split(separator: "/").map(String.init) }
        return privateFolders.contains { parts(folder).starts(with: parts($0)) }
    }
}

extension Source {
    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .chatGPT: "ChatGPT"
        case .claudeChat: "Claude"
        case .claudeThread: "Claude thread"
        case .pinned: "pinned chat"
        }
    }

    /// Bundle id of the agent's own app, whose icon stands for it. A pinned chat is in either, so its item says.
    var appID: String? {
        switch self {
        case .claudeCode, .claudeChat, .claudeThread: "com.anthropic.claudefordesktop"
        case .codex, .chatGPT: "com.openai.codex"
        case .pinned: nil
        }
    }

    /// The app that a chat in no project is filed under.
    var app: String { self == .chatGPT || self == .codex ? "ChatGPT" : "Claude" }

    var mayBeSilentFor: TimeInterval {
        switch self {
        case .claudeCode, .codex, .chatGPT, .claudeChat: 10 * Engine.minute
        case .claudeThread, .pinned: 30 * Engine.minute
        }
    }

    /// Threads say for themselves when they ask something.
    var isGuessed: Bool { self == .claudeCode || self == .codex }
}
