import Foundation
import TempoCore

/// Adds Tempo's hooks to Claude Code's and Codex's settings, and takes them out again.
public struct HookSettings: Sendable {
    /// Holds `.claude` and `.codex`. Tests pass a temporary folder.
    public var userFolder: URL
    public var home: Home
    /// The copy of `tempo-emit` that came with the app.
    public var program: URL

    public init(userFolder: URL, home: Home, program: URL? = nil) {
        self.userFolder = userFolder
        self.home = home
        let inApp = Bundle.main.bundleURL.appending(path: "Contents/Helpers/tempo-emit")
        let besideApp = Bundle.main.bundleURL.appending(path: "tempo-emit")
        self.program = program ?? (FileManager.default.fileExists(atPath: inApp.path) ? inApp : besideApp)
    }

    /// Reads only. Shows what `apply` would write.
    public func plan(to purpose: ConnectPlan.Purpose = .connect) async throws -> ConnectPlan {
        let isLeaving = purpose == .disconnect
        let files = try Tool.all.map { tool in
            let path = file(of: tool)
            guard FileManager.default.fileExists(atPath: path.deletingLastPathComponent().path) else {
                return ConnectPlan.File(path: path.path, tool: tool.source, before: nil, after: "", added: "", problem: "\(tool.name) isn't set up on this Mac.")
            }
            let before = try read(path)
            let entries = isLeaving ? [] : tool.entries(running: command(for: tool))
            guard let edit = Edit(before, adding: entries, takingOut: { isOurs($0) || !isLeaving && isFromWebVersion($0) }) else {
                return .init(path: path.path, tool: tool.source, before: before, after: before ?? "", added: "", problem: "Tempo can't read this file as JSON hooks, so it leaves it alone.")
            }
            return .init(
                path: path.path, tool: tool.source, before: before, after: edit.after, added: edit.added,
                removed: edit.removed, note: try note(for: tool, edit: edit, isLeaving: isLeaving))
        }
        let usable = files.filter { $0.problem == nil }
        let chats = try chatTool(isLeaving: isLeaving)
        // The chats' tool is an extra, unless chats are all this Mac has.
        let counted = usable.isEmpty ? [chats].compactMap(\.self).filter { $0.problem == nil } : usable
        let hasEntries = counted.allSatisfy { isLeaving ? $0.removed != nil : $0.added.isEmpty }
        // The chats' tool comes first, because it is short and leaves the person a step.
        return ConnectPlan(purpose: purpose, files: [chats].compactMap(\.self) + files, isConnected: hasEntries && FileManager.default.isExecutableFile(atPath: home.emitter.path))
    }

    /// Writes exactly what `plan` shows, after copying each file. Returns the copies. Call only from the person's click.
    public func apply(_ plan: ConnectPlan) async throws -> [URL] {
        let changes = plan.files.filter { $0.problem == nil && $0.after != $0.before }
        let known = Tool.all.map { file(of: $0).path } + [chatFile.path]
        guard changes.allSatisfy({ known.contains($0.path) }) else { throw Trouble.unknownFile }
        // The program goes in first and never comes out, because an open agent may still call it.
        if plan.purpose == .connect { try install() }
        return try write(changes.map { (URL(filePath: $0.path), $0.before, $0.after) })
    }

    /// Brings the hook program up to this app's version, or back if it is gone. Does nothing on a Mac that isn't connected.
    /// Call it when the app opens.
    public func updateProgram() throws {
        let isUsed = (Tool.all.map(file) + [chatFile]).contains { (try? read($0))?.contains(home.emitter.path) == true }
        if isUsed { try install() }
    }

    // MARK: What goes in

    private struct Tool {
        var source: Source
        var name: String
        var path: String
        var events: [(name: String, matcher: String?, inBackground: Bool)]

        // In the background where nothing can follow at once. The rest must reach the log in order, or before the agent exits.
        static let all = [
            Tool(source: .claudeCode, name: "Claude Code", path: ".claude/settings.json", events: [
                ("UserPromptSubmit", nil, true), ("PermissionRequest", nil, false),
                ("Notification", "permission_prompt|elicitation_dialog|elicitation_url_dialog", true),
                ("PostToolBatch", nil, true), ("Stop", nil, false), ("StopFailure", nil, false), ("Interrupt", nil, false), ("SessionEnd", nil, false),
            ]),
            Tool(source: .codex, name: "Codex", path: ".codex/hooks.json", events: [
                ("UserPromptSubmit", nil, true), ("PermissionRequest", nil, false), ("PostToolUse", nil, true),
                ("Stop", nil, false), ("Interrupt", nil, false), ("SessionEnd", nil, false),
            ]),
        ]

        func entries(running command: String) -> [(event: String, group: JSONText.Node)] {
            events.map { event in
                var hook = JSONText.Node.object([("type", .scalar("\"command\"")), ("command", .scalar(JSONText.Node.string(command)))])
                if event.inBackground { hook["async"] = .scalar("true") }
                hook["timeout"] = .scalar("3")
                var group = JSONText.Node.object([("hooks", .array([hook]))])
                if let matcher = event.matcher { group = .object([("matcher", .scalar(JSONText.Node.string(matcher)))] + group.members!) }
                return (event.name, group)
            }
        }
    }

    private func command(for tool: Tool) -> String {
        let path = home.emitter.path
        let isPlain = path.wholeMatch(of: /[\w\/.@+-]+/) != nil
        let quoted = isPlain ? path : "'" + path.replacing("'", with: #"'\''"#) + "'"
        // Silent and fine even when the program is gone.
        return "\(quoted) \(tool.source.rawValue) 2>/dev/null || true"
    }

    private func isOurs(_ command: String) -> Bool { command.contains(home.emitter.path) || command.contains(home.emitter.path.replacing("'", with: #"'\''"#)) }
    private func isFromWebVersion(_ command: String) -> Bool { command.contains(".tempo/bin/tempo-emit") }

    private func note(for tool: Tool, edit: Edit, isLeaving: Bool) throws -> String? {
        if tool.source == .claudeCode {
            if isLeaving { return nil }
            if edit.isTurnedOff { return "Hooks are turned off in this file (disableAllHooks), so Tempo hears nothing until that is taken out." }
            return edit.added.isEmpty ? nil : "Needs Claude Code 2.1.335 or later. An older one shows a warning when it starts, until you update it."
        }
        let config = try read(userFolder.appending(path: ".codex/config.toml")) ?? ""
        var notes: [String] = []
        if !edit.added.isEmpty { notes.append("The next time you start Codex, it asks about new hooks. Until you trust Tempo's there, Codex skips them.") }
        if edit.movesOthers { notes.append("Codex will also ask you to trust some of your other hooks again, because they move up in the list.") }
        if !isLeaving, config.contains(/(?m)^\s*(codex_)?hooks\s*=\s*false/) { notes.append("Hooks are turned off in ~/.codex/config.toml.") }
        return notes.isEmpty ? nil : notes.joined(separator: " ")
    }

    // MARK: The chats' tool

    /// The Claude app's own settings. Its chats get one tool, to say what they need from the person.
    private var chatFile: URL { userFolder.appending(path: "Library/Application Support/Claude/claude_desktop_config.json").resolvingSymlinksInPath() }

    /// Nil on a Mac without the Claude app.
    private func chatTool(isLeaving: Bool) throws -> ConnectPlan.File? {
        guard FileManager.default.fileExists(atPath: chatFile.deletingLastPathComponent().path) else { return nil }
        let before = try read(chatFile)
        func left(_ problem: String) -> ConnectPlan.File { .init(path: chatFile.path, tool: .claudeChat, before: before, after: before ?? "", added: "", problem: problem) }
        let isBlank = before?.allSatisfy(\.isWhitespace) ?? true
        guard var file = isBlank ? JSONText(.object([])) : try? JSONText(parsing: before!), file.root.members != nil,
              var servers = Optional(file.root["mcpServers"] ?? .object([])), servers.members != nil else {
            return left("Tempo can't read this file as JSON, so it leaves it alone.")
        }
        let old = servers["tempo"]
        if let old, old["command"]?.string.map(isOurs) != true { return left("Another tool in this file is already named tempo, so Tempo leaves it alone.") }
        let new: JSONText.Node? = isLeaving ? nil : .object([
            ("command", .scalar(JSONText.Node.string(home.emitter.path))), ("args", .array([.scalar("\"mcp\""), .scalar("\"claude_chat\"")])),
        ])
        func shown(_ server: JSONText.Node) -> String { JSONText(.object([("mcpServers", .object([("tempo", server)]))])).text.trimmingCharacters(in: .newlines) }
        if old == nil ? new == nil : new.map(old!.means) ?? false { return .init(path: chatFile.path, tool: .claudeChat, before: before, after: before ?? "", added: "") }
        servers["tempo"] = new
        file.root["mcpServers"] = servers.members!.isEmpty ? nil : servers
        return .init(
            path: chatFile.path, tool: .claudeChat, before: before, after: file.text, added: new.map(shown) ?? "", removed: old.map(shown),
            note: isLeaving ? "Claude drops it the next time you quit and open the app. You can also delete Tempo's text from Claude's own settings, under Your Claude, Instructions." : "Lets a regular chat tell Tempo what it needs from you, or that results are ready, in one line. Claude picks it up the next time you quit and open the app. The first time a chat uses it, Claude asks if it may: choose to always allow it.")
    }

    // MARK: Files

    // A settings file may be a link into a dotfiles folder. The link stays and its target changes.
    private func file(of tool: Tool) -> URL { userFolder.appending(path: tool.path).resolvingSymlinksInPath() }

    private func read(_ file: URL) throws -> String? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try String(contentsOf: file, encoding: .utf8)
    }

    private func write(_ changes: [(file: URL, before: String?, after: String)]) throws -> [URL] {
        let files = FileManager.default
        for change in changes where try read(change.file) != change.before { throw Trouble.changedMeanwhile(change.file.path) }

        let time = Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)).replacing(":", with: ".")
        let folder = home.folder.appending(path: "copies/\(time)", directoryHint: .isDirectory)
        var copies: [URL] = []
        for change in changes where change.before != nil {
            // Settings can hold keys, so only this user may look.
            try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let parent = change.file.deletingLastPathComponent().lastPathComponent
            let copy = folder.appending(path: "\(parent)-\(change.file.lastPathComponent)".trimmingPrefix("."))
            try files.copyItem(at: change.file, to: copy)
            copies.append(copy)
        }
        for change in changes {
            let mode = try? files.attributesOfItem(atPath: change.file.path)[.posixPermissions]
            try Data(change.after.utf8).write(to: change.file, options: .atomic)
            try files.setAttributes([.posixPermissions: mode ?? 0o600], ofItemAtPath: change.file.path)
        }
        return copies
    }

    private func install() throws {
        guard let new = try? Data(contentsOf: program) else { throw Trouble.noProgram }
        if (try? Data(contentsOf: home.emitter)) == new { return }
        let files = FileManager.default
        try files.createDirectory(at: home.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Written whole and then moved into place, because a hook may run at any moment.
        let fresh = home.folder.appending(path: "tempo-emit.new")
        try new.write(to: fresh)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fresh.path)
        guard rename(fresh.path, home.emitter.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    enum Trouble: LocalizedError {
        case changedMeanwhile(String), unknownFile, noProgram

        var errorDescription: String? {
            switch self {
            case .changedMeanwhile(let path): "\(path) has changed since you looked. Open this again to see the new change."
            case .unknownFile: "The plan names a file that isn't a settings file."
            case .noProgram: "This copy of Tempo is missing its hook program."
            }
        }
    }
}
