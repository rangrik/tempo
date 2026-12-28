import ApplicationServices
import Foundation
import TempoCore

/// The list of chats in the Claude app's main window.
struct ClaudeSidebar {
    private let root: AXUIElement

    init?(in window: AXUIElement) {
        guard let sidebar = Self.find(in: window, depth: 0) else { return nil }
        root = sidebar
    }

    private static func find(in element: AXUIElement, depth: Int) -> AXUIElement? {
        switch element.text("AXSubrole") {
        case "AXLandmarkComplementary": return element
        // The conversation. Never read.
        case "AXLandmarkMain": return nil
        default: break
        }
        guard depth < 28 else { return nil }
        for child in element.children { if let found = find(in: child, depth: depth + 1) { return found } }
        return nil
    }

    /// Only regular chats: Claude Code sessions, in the same list, report through their own hooks.
    func chats() -> [FoundRow] {
        var found: [FoundRow] = []
        func look(_ element: AXUIElement) {
            guard element.text("AXRole") == "AXLink" else { return element.children.forEach(look) }
            guard let url = element.value("AXURL") as? URL, let id = url.path().wholeMatch(of: /\/chat\/([0-9a-f-]{36})/)?.1,
                  let label = element.text("AXDescription"), let title = Self.words(in: element),
                  let row = Self.row(id: String(id), title: title, label: label), !found.contains(where: { $0.row.key == row.key }) else { return }
            found.append((row, element))
        }
        look(root)
        return found
    }

    /// The projects that are pinned, with a status for each. Both sides of the app list them.
    func projects() -> [(row: ProjectRow, element: AXUIElement)] {
        var found: [(row: ProjectRow, element: AXUIElement)] = []
        func look(_ element: AXUIElement, in boxes: [[String]]) {
            let label = element.text("AXDescription") ?? ""
            switch element.text("AXRole") {
            case "AXLink":
                guard let url = element.value("AXURL") as? URL, let id = url.path().wholeMatch(of: /\/code\/project\/(chan_\w+)/)?.1, let name = Self.words(in: element) else { return }
                add(name, label, id: String(id), element)
            // The Code side draws buttons without links. A session's button is one box higher.
            case "AXButton":
                guard boxes.count > 1, boxes[boxes.count - 1] == ["relative"], boxes[boxes.count - 2].contains("df-drag-shiftable"), let name = Self.menuName(beside: element) else { return }
                add(name, label, id: nil, element)
            default:
                let boxes = Array(boxes.suffix(1)) + [element.value("AXDOMClassList") as? [String] ?? []]
                element.children.forEach { look($0, in: boxes) }
            }
        }
        func add(_ name: String, _ label: String, id: String?, _ element: AXUIElement) {
            guard label.hasPrefix(name), let clean = CleanText.line(name, limit: 80) else { return }
            found.append((ProjectRow(id: id, name: clean, words: label.dropFirst(name.count).trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))), element))
        }
        look(root, in: [])
        return found
    }

    /// The row's own label runs name and status together. Its menu, "More options for Tempo", has the name alone.
    private static func menuName(beside button: AXUIElement) -> String? {
        func menu(_ element: AXUIElement) -> String? {
            if element.text("AXRole") == "AXPopUpButton" { return element.text("AXDescription") }
            return element.children.lazy.compactMap(menu).first
        }
        guard let parent = button.value("AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID(),
              let label = menu(parent as! AXUIElement), let start = label.range(of: "More options for ") else { return nil }
        return String(label[start.upperBound...])
    }

    /// The label is the title, then what the chat is doing. The title alone is what the row shows.
    static func row(id: String, title: String, label: String) -> ChatRow? {
        guard label.hasPrefix(title), let clean = CleanText.line(title, limit: 120) else { return nil }
        let words = label.dropFirst(title.count).trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
        return ChatApp.claude.status(words).map { ChatRow(key: id, title: clean, status: $0) }
    }

    private static func words(in element: AXUIElement) -> String? {
        if element.text("AXRole") == "AXStaticText" { return element.text("AXValue") }
        for child in element.children { if let words = words(in: child) { return words } }
        return nil
    }
}
