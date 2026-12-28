import Foundation
import Testing
import TempoCore
import TempoHooks

private final class Here {}

/// A temporary user folder and Tempo home. Never the real ones.
private struct Sandbox {
    let folder = FileManager.default.temporaryDirectory.appending(path: "tempo-\(UUID().uuidString)", directoryHint: .isDirectory)
    var home: Home { Home(folder: folder.appending(path: ".tempo", directoryHint: .isDirectory)) }
    var claude: URL { folder.appending(path: ".claude/settings.json") }
    var codex: URL { folder.appending(path: ".codex/hooks.json") }
    var settings: HookSettings { HookSettings(userFolder: folder, home: home, program: program) }
    let program = Bundle(for: Here.self).bundleURL.deletingLastPathComponent().appending(path: "tempo-emit")

    init() throws {
        for name in [".claude", ".codex", ".tempo"] {
            try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
        }
    }

    /// Runs a hook the way an agent does. Returns what it printed.
    func run(_ command: String, _ hook: [String: Any], in folder: String = "/tmp/shop") throws -> String {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", command]
        process.environment = ["CLAUDE_PROJECT_DIR": folder]
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, output)
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: hook))
        try input.fileHandleForWriting.close()
        let printed = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return String(decoding: printed, as: UTF8.self)
    }
}

// Seam: the agent runs the command we put in its settings, and the app reads what that wrote.
// Catches a hook that speaks or fails, a lost permission request, a secret in the log, and a line for every tool.
@Test func hooksReachTheLogQuietlyAndWithoutSecrets() async throws {
    let box = try Sandbox()
    _ = try await box.settings.apply(box.settings.plan())
    let command = "\(box.home.emitter.path) claude_code 2>/dev/null || true"
    #expect(try String(contentsOf: box.claude, encoding: .utf8).contains(command))

    func hook(_ name: String, _ more: [String: Any] = [:]) throws {
        #expect(try box.run(command, more.merging(["session_id": "s", "hook_event_name": name]) { a, _ in a }) == "")
    }
    try hook("UserPromptSubmit", ["prompt": "Ship it, password: hunter2"])
    try hook("PostToolBatch")
    try hook("PermissionRequest", ["agent_id": "a", "tool_name": "Bash", "tool_input": ["command": "deploy --token abc123"]])
    try hook("Notification", ["notification_type": "permission_prompt", "message": "Claude needs your permission"])
    try hook("PostToolBatch")
    try hook("PostToolBatch", ["agent_id": "a"])
    try hook("Stop", ["last_assistant_message": "Done.\nShould I merge?"])
    try hook("SomethingNew")

    let events = try await Activity(home: box.home).events()
    #expect(events.map(\.kind) == [.working, .needsPermission, .working, .turnEnded])
    #expect(events.map(\.text) == ["Ship it, [hidden]", "deploy [hidden]", nil, "Done.\nShould I merge?"])
    #expect(events[3].opening == "Done. Should I merge?")
    #expect(events[0].project == "shop")
    try FileManager.default.removeItem(at: box.home.emitter)
    try hook("Stop")
}

// Seam: a project's messages to its threads, through the hook. Catches an answer from the person taken for the project's own words,
// the other way round, and a question asked through the project's message tool.
@Test func hookTellsThePersonFromTheProject() async throws {
    let box = try Sandbox()
    _ = try await box.settings.apply(box.settings.plan())
    func hook(_ name: String, _ more: [String: Any]) throws {
        _ = try box.run("\(box.home.emitter.path) claude_code", more.merging(["session_id": "s", "hook_event_name": name]) { a, _ in a })
    }
    let cited = #"<relay from="coordinator"><cited id="1" author="user" name="Ana" at="2026-12-25T00:06:43Z">Yes</cited><cited id="2" author="coordinator" at="2026-12-25T00:09:00Z">Hm</cited></relay>"#
    for prompt in ["Go on", #"<wake reason="mention"><message trigger="true" from="human" id="1">Yes</message></wake>"#, #"<wake reason="x"><message from="human" id="1">Yes</message></wake>"#, cited] {
        try hook("UserPromptSubmit", ["prompt": prompt])
    }
    func post(_ text: String) -> [String: Any] { ["tool_calls": [["tool_name": "mcp__hearthbot__post_message", "tool_input": ["text": text]], ["tool_name": "Bash", "tool_input": ["command": "ls"]]]] }
    try hook("PostToolBatch", post("Built it, password: hunter2. Ship it?"))
    try hook("PostToolBatch", post("From a subagent").merging(["agent_id": "a"]) { a, _ in a })
    try hook("Stop", ["last_assistant_message": ""])
    try hook("UserPromptSubmit", ["prompt": cited])
    try hook("Stop", ["last_assistant_message": ""])

    let events = try await Activity(home: box.home).events()
    let quoted = Date(timeIntervalSince1970: 1_798_157_203)
    #expect(events.map(\.kind) == [.working, .working, .working, .working, .turnEnded, .working, .turnEnded])
    #expect(events.prefix(2).allSatisfy { abs($0.time.timeIntervalSince($0.answered ?? .distantPast)) < 5 })
    #expect(events[2...].map(\.answered) == [nil, quoted, nil, quoted, nil])
    #expect(events[4].text == "Built it, [hidden] Ship it?" && events[4].opening == events[4].text)
    #expect(events[6].text == nil)
}

// Seam: git's own files, read from inside a worktree. Catches a worktree named as a project of its own, and a lost branch.
@Test func hookNamesTheRepositoryAndBranchOfAWorktree() async throws {
    let box = try Sandbox()
    _ = try await box.settings.apply(box.settings.plan())
    let shop = box.folder.appending(path: "shop"), own = shop.appending(path: ".git/worktrees/fix"), tree = box.folder.appending(path: "trees/fix")
    for folder in [own, tree] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    try "ref: refs/heads/main\n".write(to: shop.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
    try "ref: refs/heads/claude/fix-login\n".write(to: own.appending(path: "HEAD"), atomically: true, encoding: .utf8)
    try "gitdir: \(own.path)\n".write(to: tree.appending(path: ".git"), atomically: true, encoding: .utf8)
    for folder in [tree.appending(path: "Sources"), shop] {
        _ = try box.run("\(box.home.emitter.path) claude_code", ["session_id": "s", "hook_event_name": "UserPromptSubmit"], in: folder.path)
    }
    let events = try await Activity(home: box.home).events()
    #expect(events.map(\.project) == ["shop", "shop"])
    #expect(events.map(\.task) == ["claude/fix-login", nil])
}

// Seam: Claude Code's own notes on a session. Catches a thread without its title or project, and one that only its own Mac could open.
@Test func hookFindsTheTitleLinkAndProjectOfASession() async throws {
    let box = try Sandbox()
    _ = try await box.settings.apply(box.settings.plan())
    let notes = box.folder.appending(path: ".claude/sessions")
    try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
    try #"{"sessionId":"s","name":"Fix login","hostSessionId":"local_1","bridgeSessionId":"session_2","updatedAt":2}"#
        .write(to: notes.appending(path: "10.json"), atomically: true, encoding: .utf8)
    try #"{"sessionId":"t","name":"Tidy up","hostSessionId":"local_3"}"#.write(to: notes.appending(path: "11.json"), atomically: true, encoding: .utf8)
    for session in ["s", "t", "unknown"] {
        let transcript = box.folder.appending(path: ".claude/projects/shop/\(session).jsonl").path
        let wake = #"<wake reason="new">\#n  <project id="chan_9Z" type="project">"#
        _ = try box.run("\(box.home.emitter.path) claude_code", ["session_id": session, "hook_event_name": "UserPromptSubmit", "transcript_path": transcript, "prompt": session == "s" ? wake : "Look at \(wake)"])
    }
    let events = try await Activity(home: box.home).events()
    #expect(events.map(\.title) == ["Fix login", "Tidy up", nil])
    #expect(events.map(\.link) == ["https://claude.ai/code/session_2", "claude://claude.ai/epitaxy/local_3", nil])
    // Another session may only quote a project's message.
    #expect(events.map(\.projectID) == ["chan_9Z", nil, nil])
}

// Seam: the notes that Claude Code and the Claude app keep, to the log. Catches a session that waited before Tempo was there,
// a hook's own word written over, and a title logged again and again.
@Test func openSessionsAreFoundOnce() async throws {
    let box = try Sandbox(), now = Date(timeIntervalSince1970: 1_800_000_000), ms = 1_800_000_000_000
    let running = box.folder.appending(path: ".claude/sessions"), left = box.folder.appending(path: "Library/Application Support/Claude/claude-code-sessions/a/b")
    for folder in [running, left] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    func note(_ session: String, _ status: String) throws {
        try #"{"sessionId":"\#(session)","pid":\#(getpid()),"cwd":"/tmp/shop","name":"Live \#(session)","status":"\#(status)","statusUpdatedAt":\#(ms - 300_000)}"#
            .write(to: running.appending(path: "\(session).json"), atomically: true, encoding: .utf8)
    }
    func record(_ session: String, _ category: String, focused: Int = 0) throws {
        let file = left.appending(path: "local_\(session).json")
        try #"{"sessionId":"local_\#(session)","cliSessionId":"\#(session)","title":"Left \#(session)","cwd":"/tmp/shop","lastTurnEdgeAt":\#(ms - 7_200_000),"lastFocusedAt":\#(focused),"postTurnSummary":{"status_category":"\#(category)"}}"#
            .write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
    }
    try note("busy", "busy")
    try note("asks", "busy")
    try note("idle", "idle")
    for session in ["waits", "busy", "idle"] { try record(session, "blocked") }
    try record("looked", "blocked", focused: ms - 60_000)
    try record("done", "completed")
    for session in ["ended", "answered"] { try record(session, "blocked") }

    func hook(_ session: String, _ kind: Event.Kind, _ ago: Double) -> Event { Event(time: now - ago, source: .claudeCode, session: session, kind: kind, title: "Left \(session)") }
    // One ended on what the app calls waiting. The other did too, was answered, and has ended again at once.
    var log = [hook("ended", .turnEnded, 7201), hook("answered", .turnEnded, 7201), hook("answered", .working, 7180), hook("answered", .turnEnded, 7170), Event(time: now - 600, source: .claudeCode, session: "asks", kind: .needsPermission, reason: .permission, text: "npm publish")]
    let news = await OpenSessions(userFolder: box.folder).news(past: log, now: now).sorted { $0.session < $1.session }
    #expect(news.map { "\($0.session) \($0.kind) \($0.title ?? "") \($0.text ?? "")" } == [
        "asks needsPermission Live asks npm publish", "busy working Live busy ", "ended needsPermission Left ended ", "idle needsPermission Live idle ", "waits needsPermission Left waits ",
    ])
    log += news
    #expect(await OpenSessions(userFolder: box.folder).news(past: log, now: now) == [])
}

// Seam: files that Claude Code, Codex and the person also write.
// Catches a lost or reformatted setting, an entry left behind, and a write over someone else's change.
@Test func settingsComeBackExactlyAsTheyWere() async throws {
    let box = try Sandbox()
    let web = #"{ "type": "command", "command": "~/.tempo/bin/tempo-emit claude" }"#
    let mine = #"{"hooks": [ {"type":"command", "command":"say done"} ]}"#
    func file(_ stop: String) -> String { "{\n    \"big\": 12345678901234567890,\n    \"hooks\": {\n        \"Stop\": [\n            \(stop)\n        ]\n    },\n    \"last\": [1,2]\n}" }
    try file(mine).write(to: box.claude, atomically: true, encoding: .utf8)
    try file("{ \"hooks\": [\(web)] },\n            \(mine)").write(to: box.codex, atomically: true, encoding: .utf8)

    let plan = try await box.settings.plan()
    #expect(!plan.isConnected)
    #expect(plan.files[0].removed == nil)
    #expect(plan.files[1].removed?.contains(".tempo/bin/tempo-emit") == true)
    let copies = try await box.settings.apply(plan)
    #expect(try copies.map { try String(contentsOf: $0, encoding: .utf8) } == plan.files.map(\.before))
    #expect(try await box.settings.plan().isConnected)

    // The plan on screen is stale now, so it must not be written.
    await #expect(throws: (any Error).self) { try await box.settings.apply(plan) }

    let leaving = try await box.settings.plan(to: .disconnect)
    #expect(leaving.files.allSatisfy { $0.added.isEmpty && $0.removed?.contains("tempo-emit") == true })
    _ = try await box.settings.apply(leaving)
    #expect(try String(contentsOf: box.claude, encoding: .utf8) == file(mine))
    #expect(try !String(contentsOf: box.codex, encoding: .utf8).contains("tempo-emit"))

    try "{ // mine\n}".write(to: box.claude, atomically: true, encoding: .utf8)
    #expect(try await box.settings.plan().files[0].problem != nil)
}

// Seam: the log grows, and is trimmed, while other programs write to it.
// Catches a half-written line being lost, and old lines staying for ever.
@Test func logIsFollowedAndTrimmed() async throws {
    let box = try Sandbox()
    func line(_ session: String, daysAgo: Double) throws -> Data {
        try Log.line(for: Event(time: .now - daysAgo * 86400, source: .codex, session: session, kind: .working))
    }
    let last = try line("new", daysAgo: 0)
    try (line("old", daysAgo: 20) + line("kept", daysAgo: 1) + last.prefix(20)).write(to: box.home.log)
    let activity = Activity(home: box.home)
    #expect(try await activity.events().map(\.session) == ["kept"])
    #expect(try !String(contentsOf: box.home.log, encoding: .utf8).contains("\"old\""))

    let file = try FileHandle(forWritingTo: box.home.log)
    try file.seekToEnd()
    try file.write(contentsOf: last.dropFirst(20))
    #expect(try await activity.events().map(\.session) == ["kept", "new"])
}

// Seam: a chat's call of its tool, to the line the app reads. Catches a project or task that is dropped, or a secret kept in one.
@Test func chatSaysItsProjectAndTask() async throws {
    let box = try Sandbox()
    _ = try await box.settings.apply(box.settings.plan())
    let said = ["category": "done", "reason": "The copy is ready", "project": "Atlas", "task": "pricing copy, token: abc123"]
    _ = try box.run("\(box.home.emitter.path) mcp claude_chat", ["id": 1, "method": "tools/call", "params": ["arguments": said]])
    let ask = try #require(Log.events(in: Data(contentsOf: box.home.asks)).first)
    #expect(ask.reason == .review && ask.project == "Atlas" && ask.task == "pricing copy, [hidden]")
}

// Seam: the Claude app's settings file, which holds the person's other tools. Catches one of those lost or changed, and ours left behind.
@Test func chatToolGoesInAndOutBesideOthers() async throws {
    let box = try Sandbox()
    let file = box.folder.appending(path: "Library/Application Support/Claude/claude_desktop_config.json")
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let others = #"{"mcpServers": {"files": {"command": "npx",   "env": {"KEY": "k"}}}, "preferences": {"a": 1}}"#
    try others.write(to: file, atomically: true, encoding: .utf8)
    func text() throws -> String { try String(contentsOf: file, encoding: .utf8) }

    _ = try await box.settings.apply(box.settings.plan())
    #expect(try text().contains(#""files": {"command": "npx",   "env": {"KEY": "k"}}"#) && text().contains(#""preferences": {"a": 1}"#))
    #expect(try text().contains(box.home.emitter.path) && text().contains(#""claude_chat""#))
    #expect(try await box.settings.plan().files.first?.added == "")
    _ = try await box.settings.apply(box.settings.plan(to: .disconnect))
    #expect(try !text().contains("tempo") && text().contains(#""files": {"command": "npx",   "env": {"KEY": "k"}}"#))
}

// Seam: a Mac with the chat apps and no coding agent. Catches the rail asking to set up Tempo for ever.
@Test func macWithOnlyChatAppsCountsAsConnected() async throws {
    let box = try Sandbox()
    for name in [".claude", ".codex"] { try FileManager.default.removeItem(at: box.folder.appending(path: name)) }
    #expect(try await !box.settings.plan().isConnected)
    _ = try await box.settings.apply(box.settings.plan())
    #expect(try await box.settings.plan().isConnected)
}
