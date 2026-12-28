import AppKit
import SwiftUI
import TempoCore

/// Every agent the person worked with lately, narrowed as they type. Return opens the marked one.
struct FindView: View {
    let found: Found
    let act: (RailAction) -> Void
    @State private var typed = ""
    /// The row the arrow keys chose.
    @State private var marked: Item.ID?
    @State private var unfolded: Set<String> = []
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                field
                RoundButton(symbol: "xmark", fill: Theme.stopped, label: "Close Find") { act(.closeFind) }
            }
            .padding(.trailing, 8)
            Text(found.summary).font(Theme.small).foregroundStyle(Theme.soft).lineLimit(1).padding(.horizontal, 10).padding(.top, 2)
            if !found.groups.isEmpty { list }
        }
        .onAppear(perform: takeKeyboard)
        // The panel gets the keyboard a moment after Find appears, and then picks a button.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in takeKeyboard() }
        .onChange(of: typed) {
            marked = nil
            act(.find(typed))
        }
        .onChange(of: found.summary) { AccessibilityNotification.Announcement(spoken(found.summary)).post() }
    }

    /// Before anything is typed, a long project folds to a line of marks and its newest agent, as on a busy day in the rail.
    /// A window that takes the keyboard may give it to its first button. So ask a moment after it has.
    private func takeKeyboard() {
        Task {
            isTyping = false
            try? await Task.sleep(for: .milliseconds(60))
            isTyping = true
        }
    }

    private func folds(_ group: Rail.Group) -> Bool { typed.isEmpty && group.rows.count > 3 }
    /// The rows in sight, which the arrow keys walk.
    private var rows: [Rail.Row] { found.groups.flatMap { folds($0) && !unfolded.contains($0.name) ? Array($0.rows.prefix(1)) : $0.rows } }
    /// What Return opens: the arrows' choice while it is still listed, or the first.
    private var chosen: Item.ID? { rows.contains { $0.id == marked } ? marked : rows.first?.id }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.soft).accessibilityHidden(true)
            TextField("Find", text: $typed, prompt: Text("Task, project, agent or Mac").foregroundStyle(Theme.soft))
                .textFieldStyle(.plain)
                .font(Theme.title)
                .tint(Theme.ink)
                .focused($isTyping)
                .onSubmit { if let chosen { act(.open(chosen)) } }
                .onKeyPress(.downArrow) { move(by: 1) }
                .onKeyPress(.upArrow) { move(by: -1) }
                // Once to start over, twice to leave.
                .onKeyPress(.escape) {
                    if typed.isEmpty { act(.closeFind) } else { typed = "" }
                    return .handled
                }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Box(corner: Theme.buttonCorner, fill: Theme.panel))
        .padding(.leading, 2)
    }

    private var list: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(found.groups) { group in
                        GroupView(group: group, isBusy: folds(group), isUnfolded: isUnfolded(group.name), marked: chosen, act: act)
                    }
                }
            }
            .frame(maxHeight: Theme.findHeight)
            .fadesWhenCut()
            .onChange(of: marked) { if let marked { scroll.scrollTo(marked) } }
        }
    }

    private func isUnfolded(_ name: String) -> Binding<Bool> {
        Binding { unfolded.contains(name) } set: { if $0 { unfolded.insert(name) } else { unfolded.remove(name) } }
    }

    private func move(by step: Int) -> KeyPress.Result {
        let ids = rows.map(\.id)
        guard let at = chosen.flatMap(ids.firstIndex) else { return .handled }
        marked = ids[min(max(at + step, 0), ids.count - 1)]
        return .handled
    }
}
