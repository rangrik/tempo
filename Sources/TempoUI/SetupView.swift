import SwiftUI
import TempoCore

/// The first thing a new person sees: what Tempo does, one button, then only what they have to do themselves.
public struct SetupView: View {
    @Bindable private var model: SetupModel
    @State private var isCopied = false
    @State private var showsLines = false

    public init(model: SetupModel) { self.model = model }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PanelHeader(summary: "", symbol: "xmark", label: "Close") { model.act(.close) }
            VStack(alignment: .leading, spacing: 16) {
                switch model.page {
                case .move: move
                case .turnOn: turnOn
                case .finish: finish
                }
                if let problem = model.problem { Text(problem).font(Theme.label).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(EdgeInsets(top: 4, leading: 10, bottom: 12, trailing: 10))
        }
        .padding(Theme.panelPadding + Theme.line)
        .frame(width: Theme.connectWidth)
        .outlined(corner: Theme.panelCorner)
        .foregroundStyle(Theme.ink)
        .padding(.bottom, Theme.shadow)
        .environment(\.colorScheme, .light)
        .onChange(of: model.problem) { if let problem = model.problem { AccessibilityNotification.Announcement(problem).post() } }
    }

    @ViewBuilder private var move: some View {
        heading("First, a home for Tempo", "Tempo moves itself to your Applications folder and opens again. From there it can start on its own when you log in.")
        buttons("Move Tempo", .move, "Not now", .stay)
    }

    @ViewBuilder private var turnOn: some View {
        heading("See which AI needs you", "Tempo sits in a corner of your screen and shows which of your chats and agents are waiting for you.")
        let changes = model.plan.files.filter { $0.problem == nil && $0.before != $0.after }
        // The Claude app's own file is about its chats, which have their own row.
        let agents = Set(model.plan.files.filter { $0.problem == nil && $0.tool != .claudeChat }.map(\.toolName)).sorted().formatted(.list(type: .and))
        if agents.isEmpty, model.chatApps.isEmpty, changes.isEmpty {
            Text("Tempo can't find Claude, ChatGPT, Claude Code or Codex on this Mac. Once you have one of them, open Tempo again.").font(Theme.title).fixedSize(horizontal: false, vertical: true)
            Press("Close") { model.act(.close) }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if !agents.isEmpty { point("terminal.fill", agents, "Tempo hears when they start, finish or need you.") }
                if !model.chatApps.isEmpty { point("bubble.left.fill", "Your chats in \(model.chatApps)", "Their titles and status, never your messages.") }
                Toggle(isOn: $model.opensAtLogin) {
                    words("Open Tempo when I log in", model.canOpenAtLogin ? "So it's there without you thinking of it." : "Tempo has to be in your Applications folder for this.")
                }
                .toggleStyle(Switch())
                .disabled(!model.canOpenAtLogin)
                .padding(12)
                .background(Theme.box(Theme.cardCorner).fill(Theme.card))
            }
            if !changes.isEmpty || model.plan.files.contains(where: { $0.isUnreadable }) { exactLines(changes) }
            buttons("Turn on Tempo", .turnOn, "Not now", .close)
        }
    }

    /// The button under it writes these, so they are one press away and a file Tempo can't change is always named.
    private func exactLines(_ changes: [ConnectPlan.File]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if !changes.isEmpty { Text("Tempo adds a few lines to their settings, and keeps a copy of each file first.") }
                ForEach(model.plan.files.filter(\.isUnreadable)) { Text("\($0.shortPath): \($0.problem ?? "")") }
            }
            .font(Theme.small).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
            if !changes.isEmpty {
                Press(action: { showsLines.toggle() }) { Text(showsLines ? "Hide details" : "Show details").font(Theme.label).underline().frame(minHeight: 28) }
            }
            if showsLines { lines(changes) }
        }
    }

    private func lines(_ changes: [ConnectPlan.File]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(changes) { file in
                    Text(file.shortPath).bold()
                    if let removed = file.removed, !removed.isEmpty { Text("Comes out:\n\(removed)") }
                    Text(file.added)
                    if file.tool == .claudeCode, let note = file.note { Text(note) }
                }
            }
            .font(Theme.code)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
        .fadesWhenCut()
        .frame(height: 160)
        .background(Theme.box(Theme.rowCorner).fill(Theme.off.opacity(0.3)))
    }

    @ViewBuilder private var finish: some View {
        let left = model.left
        if left.isEmpty {
            heading("Tempo is ready", "It's in the corner of your screen. Start a chat or an agent, and it shows up there. For Tempo's menu, click the metronome at the top of your screen.")
        } else {
            heading("Tempo is on", left.count == 1 ? "One thing is left, and only you can do it." : "\(left.count) small things are left that only you can do.")
        }
        VStack(alignment: .leading, spacing: 12) {
            ForEach(model.steps, id: \.self) { step in
                // One at a time: only the first that is left opens up.
                row(!left.contains(step), step.title, step == left.first ? step.explanation(chatApps: model.chatApps) : nil)
                if step == left.first { controls(step) }
            }
        }
        Press(left.isEmpty ? "Show me" : "Finish later", kind: left.isEmpty ? .primary : .secondary, padding: 18) { model.act(.close) }
    }

    private func controls(_ step: SetupModel.Step) -> some View {
        HStack(spacing: 8) {
            if let title = step.button { Press(step == .claude && isCopied ? "Copied" : title, kind: .primary) {
                    model.act(.start(step))
                    isCopied = step == .claude
                } }
            Press(step.isSeen ? "Skip" : "I've done this") { model.act(.settle(step)) }
        }
        .padding(.leading, 30)
    }

    // MARK: Parts

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Theme.heading).accessibilityAddTraits(.isHeader)
            Text(text).font(Theme.title).foregroundStyle(Theme.soft).lineSpacing(2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func words(_ title: String, _ text: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.question)
            if let text { Text(text).font(Theme.small).foregroundStyle(Theme.soft).lineSpacing(2) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13)).frame(width: 20, height: 20).accessibilityHidden(true)
            words(title, text)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ isDone: Bool, _ title: String, _ text: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isDone ? "checkmark" : "circle.fill")
                .font(.system(size: 9, weight: .black))
                .foregroundStyle(isDone ? Theme.ink : .clear)
                .frame(width: 20, height: 20)
                .background(Box(corner: 10, fill: isDone ? Theme.done : Theme.panel))
                .accessibilityLabel(isDone ? "Done" : "To do")
            words(title, text)
        }
        .accessibilityElement(children: .combine)
    }

    private func buttons(_ title: String, _ action: SetupModel.Action, _ other: String, _ otherAction: SetupModel.Action) -> some View {
        HStack(spacing: 8) {
            Press(title, kind: .primary, padding: 18) { model.act(action) }
            Press(other) { model.act(otherAction) }
        }
        .disabled(model.isBusy)
        .opacity(model.isBusy ? 0.5 : 1)
    }
}

/// The system's switch turns grey, as if off, whenever another app is in front.
private struct Switch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Press(corner: Theme.cardCorner) { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                Circle().fill(Theme.ink).frame(width: 16, height: 16).padding(5)
                    .frame(width: 46, height: 26, alignment: configuration.isOn ? .trailing : .leading)
                    .background(Box(corner: 13, fill: configuration.isOn ? Theme.done : Theme.panel))
            }
        }
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

private extension SetupModel.Step {
    var title: String {
        switch self {
        case .alerts: "Get told when something needs you"
        case .login: "Open Tempo when you log in"
        case .chats: "Let Tempo see your list of chats"
        case .codex: "Say yes to Tempo in Codex"
        case .claude: "Ask Claude to speak up"
        }
    }

    func explanation(chatApps: String) -> String {
        switch self {
        case .alerts: "One notification when a chat or an agent is stuck on you."
        case .login: "So it's there without you thinking of it. If macOS opens its Settings, switch on Tempo there."
        case .chats: "macOS asks first. In the list that opens, switch on Tempo. The permission covers every app, but Tempo only looks at \(chatApps)."
        case .codex: "Codex asks about new hooks the next time you start it. Trust the ones from Tempo. In the ChatGPT app, they are in Settings, under Hooks. This ticks itself once Tempo hears from Codex."
        case .claude: "Then a chat can tell Tempo what it needs from you. Copy the text, and in Claude open Settings, Your Claude, Instructions and paste it. Then quit Claude and open it again."
        }
    }

    var button: String? {
        switch self {
        case .alerts: "Turn on notifications"
        case .login: "Turn on"
        case .chats: "Open Settings"
        case .codex: nil
        case .claude: "Copy the text"
        }
    }
}

extension ConnectPlan.File {
    var toolName: String { tool == .codex ? "Codex" : tool == .claudeChat ? "Claude app" : "Claude Code" }
    var shortPath: String { (path as NSString).abbreviatingWithTildeInPath }
    /// There, but Tempo can't change it safely.
    fileprivate var isUnreadable: Bool { problem != nil && before != nil }
}
