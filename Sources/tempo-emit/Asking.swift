import Foundation
import TempoCore

/// A small MCP server on standard input and output: `tempo-emit mcp claude_chat`.
/// It gives a chat one tool, to say that it waits for the person or has results. The app works out which chat that was.
struct Asking {
    var source: Source
    var home: Home

    private static let reasons: [(name: String, reason: Reason, meaning: String)] = [
        ("question", .question, "you asked something and can't go on without the answer"),
        ("approval", .permission, "you want a yes before you do something"),
        ("blocked", .error, "something failed or is missing, and only they can fix it"),
        ("done", .review, "you finished work that took a while, and the results are ready"),
    ]

    /// When to call, said twice: an app shows the model the server's words, the tool's, or both.
    private static let rule = """
        Tempo is the person's own status board on this computer. It shows them which of their chats wait for them. \
        Regular chats only: a coding agent that works in a folder, such as Claude Code or Codex, never calls notify_human, \
        because Tempo already hears from it. \
        In a regular chat, whenever your reply leaves the person something to do or to look at, call notify_human once, \
        just before you write that reply: \(reasons.map { "\"\($0.name)\" when \($0.meaning)" }.joined(separator: "; ")). \
        A reply that ends on a question to them counts. Don't call it for a quick answer that needs nothing from them. \
        When you can tell, say with it which project this chat belongs to and which task it is about. \
        Then write your reply as usual, without a word about Tempo.
        """

    private static var tool: [String: Any] { [
        "name": "notify_human",
        "title": "Tell Tempo this chat needs the person, or has results",
        "description": rule,
        "inputSchema": [
            "type": "object",
            "properties": [
                "category": ["type": "string", "enum": reasons.map(\.name)],
                "reason": ["type": "string", "description": "One short line the person reads on the board, such as the question itself or what is ready. No secrets."],
                "project": ["type": "string", "description": "The project this chat belongs to, by the short name the person uses for it, such as the product or the repository. Leave it out if it belongs to none."],
                "task": ["type": "string", "description": "The piece of work this chat is about, in two to five words."],
            ],
            "required": ["category", "reason"],
        ],
        "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false],
    ] }

    func run() {
        while let line = readLine() {
            guard let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  let method = message["method"] as? String, let id = message["id"] else { continue }
            let params = message["params"] as? [String: Any] ?? [:]
            switch method {
            case "initialize":
                let known = ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"]
                let asked = params["protocolVersion"] as? String ?? ""
                answer(id, ["protocolVersion": known.contains(asked) ? asked : known.last!, "capabilities": ["tools": [:]], "serverInfo": ["name": "tempo", "version": "1"], "instructions": Self.rule])
            case "ping": answer(id, [:])
            case "tools/list": answer(id, ["tools": [Self.tool]])
            case "tools/call": answer(id, note(params["arguments"] as? [String: Any] ?? [:]))
            default: send(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Tempo has no \(method)."]])
            }
        }
    }

    private func note(_ input: [String: Any]) -> [String: Any] {
        guard let reason = Self.reasons.first(where: { $0.name == input["category"] as? String })?.reason,
              let text = (input["reason"] as? String).flatMap({ CleanText.line($0, limit: 200) }) else {
            return ["content": [["type": "text", "text": "Give a category (\(Self.reasons.map(\.name).joined(separator: ", "))) and a one-line reason."]], "isError": true]
        }
        func said(_ name: String, _ limit: Int) -> String? { (input[name] as? String).flatMap { CleanText.line($0, limit: limit) } }
        try? Log.append(Event(time: .now, source: source, session: "", kind: .needsPermission, reason: reason, text: text, project: said("project", 40), task: said("task", 60)), to: home.asks)
        return ["content": [["type": "text", "text": "Noted."]]]
    }

    private func answer(_ id: Any, _ result: [String: Any]) { send(["jsonrpc": "2.0", "id": id, "result": result]) }

    private func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]) else { return }
        FileHandle.standardOutput.write(data + Data("\n".utf8))
    }
}
