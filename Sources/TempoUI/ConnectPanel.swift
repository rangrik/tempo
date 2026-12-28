import SwiftUI
import TempoCore

/// Shows the exact change to each settings file before the button that makes it.
struct ConnectPanel: View {
    let plan: ConnectPlan
    let act: (RailAction) -> Void

    var body: some View {
        let hasChanges = plan.files.contains { $0.problem == nil && $0.before != $0.after }
        VStack(alignment: .leading, spacing: 4) {
            PanelHeader(summary: title, symbol: "xmark", label: "Close") { act(.closePanel) }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(intro(hasChanges)).font(Theme.small).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                    ForEach(plan.files) { FileChange(file: $0, isDisconnecting: isDisconnecting) }
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fadesWhenCut()
            HStack(spacing: 8) {
                if hasChanges {
                    Press(isDisconnecting ? "Disconnect" : plan.isConnected ? "Update" : "Turn on", kind: .primary, padding: 18) { act(isDisconnecting ? .disconnect : .connect) }
                }
                if plan.isConnected, !isDisconnecting {
                    Press("Disconnect…") { act(.showDisconnect) }
                }
                Press(hasChanges ? "Not now" : "Close") { act(.closePanel) }
            }
            .padding(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
        }
    }

    private var isDisconnecting: Bool { plan.purpose == .disconnect }

    private var title: String {
        isDisconnecting ? "Disconnect this Mac" : plan.isConnected ? "This Mac is connected" : "Set up Tempo"
    }

    private func intro(_ hasChanges: Bool) -> String {
        if plan.files.isEmpty { return "Tempo found no Claude Code or Codex settings on this Mac." }
        if isDisconnecting, hasChanges { return "Tempo takes its own lines out of the files below, and nothing else. It copies each file first." }
        if hasChanges {
            let old = plan.files.contains { $0.removed != nil } ? " Older Tempo lines come out, shown in red." : ""
            return "To hear from your agents, Tempo changes the files below, and nothing else. It copies each file first.\(old)"
        }
        return plan.isConnected ? "Your agents tell Tempo what they are doing. You can take Tempo's lines out again at any time." : "There is nothing Tempo can change here."
    }
}

private struct FileChange: View {
    let file: ConnectPlan.File
    let isDisconnecting: Bool
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(file.toolName).font(Theme.title)
                Text(file.shortPath).font(Theme.small).foregroundStyle(Theme.soft).textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let problem = file.problem {
                Text(problem).font(Theme.label)
            } else if file.before == file.after {
                Text(isDisconnecting ? "None of Tempo's lines are in this file." : "Tempo's lines are in this file.").font(Theme.label)
            } else {
                // First, because what goes in is long enough to push it out of sight.
                if let removed = file.removed, !removed.isEmpty { lines("Comes out", removed, Theme.stopped) }
                if !file.added.isEmpty { lines("Goes in", file.added, Theme.done) }
            }
            if let note = file.note { Text(note).font(Theme.small).foregroundStyle(Theme.soft) }
            if file.tool == .claudeChat, file.problem == nil, !isDisconnecting { toPaste }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var toPaste: some View {
        Text("One step is yours, once: Claude keeps its instructions with your account, where Tempo can't reach. In the Claude app, open Settings, Your Claude, Instructions and paste this in. Until then, chats won't tell Tempo anything.").font(Theme.small).foregroundStyle(Theme.soft)
        lines("Paste into Claude", ClaudeText.instruction, Theme.done)
        Press(isCopied ? "Copied" : "Copy the text") {
            NSPasteboard.general.clearContents()
            isCopied = NSPasteboard.general.setString(ClaudeText.instruction, forType: .string)
        }
    }

    private func lines(_ label: String, _ text: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Theme.tiny)
            Text(text).font(Theme.code).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(Theme.box(Theme.rowCorner).fill(tint.opacity(0.4)))
    }
}

public enum ClaudeText {
    /// Claude keeps a person's instructions with their account, where Tempo can't write. A chat that isn't told won't look for the tool.
    public static let instruction = "I use Tempo, a status board on my Mac. It gives you a tool named notify_human. Whenever your reply leaves me something to do (you ask me a question, want my go-ahead, or are blocked), or you have finished work that took a while and the results are ready, find that tool and call it once, before you reply, with the fitting category and one line that says what, and the project and task this chat is about when you can tell. Then reply or ask exactly as you would have without it, your question card included. If you can't find the tool, carry on without a word. Don't call it for quick answers that need nothing from me, and don't mention it."
}
