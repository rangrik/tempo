import AppKit
import TempoCore

/// Takes the person to a conversation: its link, or the app it runs in.
enum Opener {
    /// These show the very conversation when given its link. Any other app, such as a terminal, is only brought forward.
    private static let linked = ["com.anthropic.claudefordesktop", "com.openai.codex"]

    /// Returns what went wrong, or nil.
    static func open(_ item: Item, onThisMac: Bool, macName: String?) async -> String? {
        let app = onThisMac ? item.app : nil
        if let link = item.link, onThisMac || link.scheme == "https", app.map(linked.contains) ?? true {
            guard let link = checked(link) else { return "That link doesn't look right, so it wasn't opened." }
            return NSWorkspace.shared.open(link) ? nil : "That link didn't open."
        }
        guard onThisMac else { return "This one is on \(macName ?? "your other Mac"). Open it there." }
        guard let app else { return "Tempo doesn't know which app this one is in." }
        guard let place = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return "That app isn't on this Mac any more." }
        do {
            try await NSWorkspace.shared.openApplication(at: place, configuration: .init())
            return nil
        } catch { return "That app didn't open." }
    }

    /// The Claude app shows its own pages, where it is installed. A link may have come from another Mac, so only known kinds pass.
    private static func checked(_ link: URL) -> URL? {
        let hasClaude = NSWorkspace.shared.urlForApplication(withBundleIdentifier: linked[0]) != nil
        switch (link.scheme, link.host()) {
        case ("https", "claude.ai") where hasClaude:
            return URL(string: "claude://claude.ai" + link.path().replacing(/^\/code\//, with: "/epitaxy/"))
        case ("https", _), ("claude", "claude.ai"), ("codex", "threads"): return link
        default: return nil
        }
    }
}
