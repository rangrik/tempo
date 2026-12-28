import ApplicationServices
import TempoCore

/// The list of chats in the ChatGPT app's main window.
struct ChatGPTSidebar {
    private let root: AXUIElement

    init?(in window: AXUIElement) {
        guard let sidebar = Self.find(in: window, depth: 0) else { return nil }
        root = sidebar
    }

    // The conversation sits beside the sidebar, and this stops before reading it.
    private static func find(in element: AXUIElement, depth: Int) -> AXUIElement? {
        if element.text("AXDOMIdentifier") == "app-shell-sidebar" { return element }
        guard depth < 16 else { return nil }
        for child in element.children { if let found = find(in: child, depth: depth + 1) { return found } }
        return nil
    }

    func chats() -> [FoundRow] {
        var found: [FoundRow] = []
        // In its Codex mode the app lists Codex sessions, and those report through their own hooks.
        guard collect(from: root, project: nil, into: &found) else { return [] }
        return found
    }

    private func collect(from element: AXUIElement, project: String?, into found: inout [FoundRow]) -> Bool {
        var project = project
        switch element.text("AXRole") {
        case "AXButton":
            if let row = row(element, project: project) { found.append((row, element)) }
            return true
        case "AXPopUpButton":
            guard let mode = element.text("AXDescription")?.firstMatch(of: /current mode: (.+)/)?.1 else { return true }
            return mode == "ChatGPT"
        case "AXList":
            if let name = element.text("AXDescription")?.wholeMatch(of: /Chats in (.+)/)?.1 { project = String(name) }
        default: break
        }
        return element.children.allSatisfy { collect(from: $0, project: project, into: &found) }
    }

    private func row(_ button: AXUIElement, project: String?) -> ChatRow? {
        guard let title = button.text("AXDescription").flatMap({ CleanText.line($0, limit: 120) }) else { return nil }
        var key: String?, isChat = false, words: [String] = []
        func look(_ element: AXUIElement) {
            let id = element.text("AXDOMIdentifier") ?? ""
            let label = element.text("AXDescription") ?? ""
            if element.text("AXRole") == "AXButton" { isChat = isChat || label == "Archive chat"; return }
            if element.text("AXSubrole") == "AXApplicationStatus" { words.append(label) }
            if id.hasSuffix("-description") { words += element.children.compactMap { $0.text("AXValue") } } else if key == nil, !id.isEmpty { key = id }
            element.children.forEach(look)
        }
        button.children.forEach(look)
        guard isChat, let key else { return nil }
        return ChatRow(key: key, title: title, project: project, status: words.lazy.compactMap(ChatApp.chatGPT.status).first ?? .idle)
    }
}
