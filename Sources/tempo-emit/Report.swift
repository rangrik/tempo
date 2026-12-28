import Foundation
import TempoCore

/// What one hook call says.
struct Report {
    enum Moment { case prompt, asks, asksLate, toolsFinished, ended, closed }

    var event: Event
    var moment: Moment
    /// The subagent it is about. Nil for the conversation itself.
    var agent: String?
    /// The actions that just finished, worded as in the request to approve them.
    var finished: [String] = []
    /// What a project's thread just told the person: how it ends, and how it starts. It speaks through a tool, so its closing message may be empty.
    var said: (text: String, opening: String)?

    init?(_ hook: [String: Any], from source: Source, environment: [String: String]) {
        guard let session = hook["session_id"] as? String, !session.isEmpty else { return nil }
        let folder = environment["CLAUDE_PROJECT_DIR"] ?? hook["cwd"] as? String
        agent = hook["agent_id"] as? String
        let repository = folder.map(Repository.init)
        let transcript = hook["transcript_path"] as? String, app = environment["__CFBundleIdentifier"]
        let known = source == .claudeCode ? transcript.flatMap { ClaudeSession.noted(session, transcript: $0) } : nil
        event = Event(
            time: .now, source: source, session: session, kind: .working, folder: folder, project: repository?.name,
            title: (known?.name ?? hook["session_title"] as? String).flatMap { CleanText.line($0, limit: 120) },
            transcript: transcript, app: app, task: repository?.task,
            link: source == .codex && app == "com.openai.codex" ? "codex://threads/\(session)" : known?.link)

        switch hook["hook_event_name"] as? String {
        case "UserPromptSubmit":
            moment = .prompt
            event.text = (hook["prompt"] as? String).flatMap { CleanText.line(CleanText.typed($0), limit: 120) }
            // A Claude project starts each of its threads with a message that opens with the project's id.
            event.projectID = (hook["prompt"] as? String)?.prefixMatch(of: /<wake[^>]*>\s*<project id="(chan_\w+)"/).map { String($0.1) }
            event.answered = Self.answered(hook)
        case "PermissionRequest":
            moment = .asks
            let action = Action(hook)
            event.kind = .needsPermission
            event.reason = action.isQuestion ? .question : .permission
            event.text = action.text
        case "Notification":
            moment = .asksLate
            event.kind = .needsPermission
            let isQuestion = hook["notification_type"] as? String != "permission_prompt"
            event.reason = isQuestion ? .question : .permission
            // For a permission the message only says that there is one.
            if isQuestion { event.text = (hook["message"] as? String).flatMap { CleanText.line($0, limit: 200) } }
        case "PostToolBatch":
            moment = .toolsFinished
            let calls = hook["tool_calls"] as? [[String: Any]] ?? []
            let post = agent == nil ? calls.last { $0["tool_name"] as? String == "mcp__hearthbot__post_message" } : nil
            if let words = (post?["tool_input"] as? [String: Any])?["text"] as? String, let text = CleanText.ending(words, limit: 600) {
                said = (text, CleanText.line(words, limit: 200) ?? "")
            }
        case "PostToolUse":
            moment = .toolsFinished
            finished = [Action(hook).text].compactMap(\.self)
        case "Stop":
            moment = .ended
            event.kind = .turnEnded
            event.text = (hook["last_assistant_message"] as? String).flatMap { CleanText.ending($0, limit: 600) }
            event.opening = (hook["last_assistant_message"] as? String).flatMap { CleanText.line($0, limit: 200) }
            // A shell or a monitor may be a server that never ends, so those don't count.
            let tasks = hook["background_tasks"] as? [[String: Any]] ?? []
            if tasks.contains(where: { !["shell", "monitor"].contains($0["type"] as? String) }) { event.stillRunning = true }
        case "Interrupt":
            moment = .ended
            event.kind = .turnEnded
            // Codex has no `source`: there it is always the person.
            if hook["source"] as? String ?? "user" == "user" { event.stoppedByPerson = true }
        case "StopFailure":
            moment = .ended
            event.kind = .failed
            event.text = (hook["last_assistant_message"] as? String ?? hook["error"] as? String).flatMap { CleanText.line($0, limit: 200) }
        case "SessionEnd":
            moment = .closed
            event.kind = .closed
        default:
            return nil
        }
    }

    /// A project also starts turns by itself. It then quotes what the person wrote, with the time, if it is about that.
    private static func answered(_ hook: [String: Any]) -> Date? {
        let prompt = hook["prompt"] as? String ?? ""
        let isTheirs = !CleanText.typed(prompt).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || (hook["attachments"] as? [Any])?.isEmpty == false
            || prompt.contains(/<message\b(?=[^>]*\btrigger="true")(?=[^>]*\bfrom="human")/)
        if isTheirs { return .now }
        return prompt.matches(of: /<cited\b(?=[^>]*\bauthor="user")[^>]*\bat="([^"]+)"/).compactMap { try? Date(String($0.1), strategy: .iso8601) }.max()
    }
}

/// A tool call as the app asks about it: "Approve npm publish?"
private struct Action {
    var text: String?
    var isQuestion = false

    init(_ hook: [String: Any]) {
        let tool = hook["tool_name"] as? String ?? "a tool"
        let input = hook["tool_input"] as? [String: Any] ?? [:]
        let command = input["command"] as? String
        let words: String
        switch tool {
        case "AskUserQuestion":
            isQuestion = true
            words = (input["questions"] as? [[String: Any]])?.first?["question"] as? String ?? ""
        case "ExitPlanMode":
            words = "the plan"
        case "apply_patch":
            let file = command?.firstMatch(of: /\*\*\* (?:Add|Update|Delete) File: (.+)/).map { String($0.1) }
            words = "changes to " + (file.map { ($0 as NSString).lastPathComponent } ?? "files")
        case _ where tool.hasPrefix("mcp__"):
            // The arguments may hold anything, so only the names are kept.
            let names = tool.dropFirst(5).split(separator: "__", maxSplits: 1)
            words = names.reversed().joined(separator: " in ")
        default:
            if let command { words = command }
            else if let file = input["file_path"] as? String { words = (tool == "Read" ? "reading " : "changes to ") + (file as NSString).lastPathComponent }
            else if let url = input["url"] as? String { words = "opening " + url }
            else { words = "using " + tool }
        }
        text = CleanText.line(words, limit: isQuestion ? 200 : 120)
    }
}
