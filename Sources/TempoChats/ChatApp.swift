import AppKit
import ApplicationServices
import TempoCore

/// A desktop app whose chats Tempo can follow through macOS Accessibility.
/// Reads the sidebar's titles and status, never a message.
public enum ChatApp: CaseIterable, Sendable {
    case chatGPT, claude

    public static var installed: [ChatApp] { allCases.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil } }
    /// Whether the person has let Tempo use Accessibility.
    public static var isAllowed: Bool { AXIsProcessTrusted() }
    /// Shows the system's own question, which leads to System Settings.
    public static func askPermission() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    public var name: String { self == .chatGPT ? "ChatGPT" : "Claude" }
    public var source: Source { self == .chatGPT ? .chatGPT : .claudeChat }
    var bundleID: String { self == .chatGPT ? "com.openai.codex" : "com.anthropic.claudefordesktop" }
    /// Whether a row's key is the chat's own id, so it lasts through new names, new rows and restarts.
    var hasChatIDs: Bool { self == .claude }

    /// The app's own words, less the chat's title. Nil for words nobody has seen, so that Tempo never guesses.
    func status(_ words: String) -> ChatRow.Status? {
        switch self {
        // "Working" and "Unread" were seen in use; the others come from the app's text.
        case .chatGPT:
            switch words {
            case "Working": .working
            case "Awaiting approval", "Needs approval": .needsApproval
            case "Needs input", "Awaiting response": .needsAnswer
            case "Chat failed", "Error": .failed
            case "Unread": .unread
            default: nil
            }
        // "Waiting" was seen on a row that wasn't a regular chat. A chat with an artifact says so in the same label.
        case .claude:
            switch words.lowercased().replacing("includes an artifact", with: "").trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) {
            case "": .idle
            case "running": .working
            case "unread response": .unread
            case let words where words.hasPrefix("waiting") || words.hasPrefix("awaiting"): .needsAnswer
            default: nil
            }
        }
    }
}

/// Follows one app's chats.
public actor ChatFollower {
    public nonisolated let app: ChatApp
    private var log: ChatLog?
    private var projects: ProjectLog?
    /// When each chat was last in the sidebar and busy, so that a long answer doesn't count as silence.
    public private(set) var heard: [String: Date] = [:]
    private var askedUntil = Date.distantPast
    /// A line for the rail while the app doesn't show its chats and one may have changed.
    public private(set) var unseen: String?
    private var seenAt: Date?
    /// When the app last showed its projects. Nil if it never listed any.
    public private(set) var projectsSeenAt: Date?
    private var unseenSince: Date?

    public init(_ app: ChatApp) { self.app = app }

    /// What changed since the last call. `past` is the log so far, for the first one.
    public func news(past: [Event], home: Home) -> [Event] {
        let now = Date.now
        // Read even when the sidebar can't be: an ask must not wait for a chat that comes into sight later.
        let asks = asks(in: home, now: now)
        let (rows, projectRows) = rows()
        var log = log ?? ChatLog(app, resuming: past), projects = projects ?? ProjectLog(resuming: app == .claude ? past : [])
        defer { (self.log, self.projects) = (log, projects) }
        var events = projects.update(projectRows.map(\.row), now: now)
        if projectRows.isEmpty {
            projectsSeenAt = projectsSeenAt ?? past.last { $0.source == .claudeThread }?.time
        } else {
            projectsSeenAt = now
            for session in projects.working { heard[session] = now }
        }

        if rows.isEmpty {
            seenAt = seenAt ?? past.last { $0.source == app.source }?.time
            unseenSince = unseenSince ?? now
            // Ten seconds, so one slow answer from the app doesn't count.
            let isUnseen = AXIsProcessTrusted() && now.timeIntervalSince(unseenSince!) >= 10
            unseen = !isUnseen ? nil : words(on: log, showsProjects: !projectRows.isEmpty)
            return events
        }
        (unseen, unseenSince, seenAt) = (nil, nil, now)
        let isInFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == app.bundleID
        events += log.update(rows.map(\.row), asks: asks, isInFront: isInFront, now: now)
        for chat in log.chats.values where chat.status == .working { heard[chat.session] = now }
        return events
    }

    /// The app lists its chats only while its window is open on them. Until then the last look is all there is.
    private func words(on log: ChatLog, showsProjects: Bool) -> String? {
        if let seenAt, log.hasWork { return "\(app.name) isn't showing its chats, so they are as of \(seenAt.formatted(date: .omitted, time: .shortened))." }
        return seenAt == nil && showsProjects ? "Open the chat list in \(app.name) once, so Tempo can see your chats." : nil
    }

    /// What this app's chats said they need since the last call. An ask counts for a few seconds only.
    private func asks(in home: Home, now: Date) -> [Event] {
        guard let data = try? Data(contentsOf: home.asks), !data.isEmpty else { return [] }
        let all = Log.events(in: data)
        if all.allSatisfy({ $0.time < now - 60 }) { empty(home.asks, quietSince: now - 60) }
        let new = all.filter { $0.source == app.source && $0.time > max(askedUntil, now - 15) }
        askedUntil = new.map(\.time).max() ?? askedUntil
        return new
    }

    /// Under the lock the chats write with, and only if none wrote meanwhile.
    private func empty(_ file: URL, quietSince: Date) {
        guard let handle = FileHandle(forUpdatingAtPath: file.path) else { return }
        defer { try? handle.close() }
        flock(handle.fileDescriptor, LOCK_EX)
        var facts = stat()
        guard fstat(handle.fileDescriptor, &facts) == 0, Double(facts.st_mtimespec.tv_sec) < quietSince.timeIntervalSince1970 else { return }
        try? handle.truncate(atOffset: 0)
    }

    /// Goes to the chat, once the app itself is open. False if the app can't be told which one.
    public func show(_ session: String) -> Bool {
        // Its link has already done so.
        if app.hasChatIDs { return true }
        guard let key = log?.chats.first(where: { $0.value.session == session })?.key,
              let row = rows().chats.first(where: { $0.row.key == key }) else { return false }
        return row.element.press()
    }

    /// Goes to a project in the Claude app, once the app itself is open.
    public func showProject(_ name: String) -> Bool {
        rows().projects.first { $0.row.name.lowercased() == name.lowercased() }?.element.press() ?? false
    }

    /// Lets the Claude app stop describing its pages.
    public func stop() {
        guard app == .claude, AXIsProcessTrusted() else { return }
        element()?.set("AXManualAccessibility", false)
    }

    private func element() -> AXUIElement? {
        guard let process = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).first else { return nil }
        let element = AXUIElementCreateApplication(process.processIdentifier)
        // A busy app must not hold Tempo up.
        AXUIElementSetMessagingTimeout(element, 1)
        return element
    }

    /// The main window, or else one that is on screen: once restored from the Dock, a window isn't "main" until it is clicked.
    /// A minimized window can still be read, but it stands still, so it doesn't count.
    private func window(of element: AXUIElement) -> AXUIElement? {
        if let main = element.value("AXMainWindow"), CFGetTypeID(main) == AXUIElementGetTypeID() { return (main as! AXUIElement) }
        return (element.value("AXWindows") as? [AXUIElement])?.first { $0.value("AXMinimized") as? Bool != true }
    }

    private func rows() -> (chats: [FoundRow], projects: [(row: ProjectRow, element: AXUIElement)]) {
        guard AXIsProcessTrusted(), let element = element(), let root = window(of: element) else { return ([], []) }
        switch app {
        case .chatGPT: return (ChatGPTSidebar(in: root)?.chats() ?? [], [])
        case .claude:
            if let sidebar = ClaudeSidebar(in: root) { return (sidebar.chats(), sidebar.projects()) }
            // The app describes its pages only once something asks for it.
            element.set("AXManualAccessibility", true)
            return ([], [])
        }
    }
}

typealias FoundRow = (row: ChatRow, element: AXUIElement)

extension AXUIElement {
    /// The ChatGPT app answers "done" to a press on a row that takes none, so that is checked first.
    func press() -> Bool {
        var actions: CFArray?
        guard AXUIElementCopyActionNames(self, &actions) == .success, (actions as? [String])?.contains(kAXPressAction) == true else { return false }
        return AXUIElementPerformAction(self, kAXPressAction as CFString) == .success
    }

    func value(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success ? value : nil
    }

    func text(_ name: String) -> String? {
        value(name).flatMap { $0 as? String }.flatMap { $0.isEmpty ? nil : $0 }
    }

    var children: [AXUIElement] { value("AXChildren") as? [AXUIElement] ?? [] }

    func set(_ name: String, _ value: Bool) {
        AXUIElementSetAttributeValue(self, name as CFString, value ? kCFBooleanTrue : kCFBooleanFalse)
    }
}
