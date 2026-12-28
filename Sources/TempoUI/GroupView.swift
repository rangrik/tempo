import SwiftUI
import TempoCore

/// One project in Find. A long one folds to a line of marks and its first row.
struct GroupView: View {
    let group: Rail.Group
    let isBusy: Bool
    @Binding var isUnfolded: Bool
    /// The row that Return opens, in Find.
    var marked: Item.ID?
    let act: (RailAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isBusy && group.rows.count > 1 {
                Press(corner: Theme.rowCorner) { isUnfolded.toggle() } label: { heading }
                    .accessibilityValue(isUnfolded ? "unfolded" : "folded")
            } else {
                heading
            }
            ForEach(isBusy && !isUnfolded ? Array(group.rows.prefix(1)) : group.rows) { row in
                RowView(row: row, isMarked: row.id == marked, act: act) { RowFace(row: row, hidesTime: $0) }
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(group.name).lineLimit(1)
                if isBusy && group.rows.count > 1 { Chevron(isDown: isUnfolded) }
                Spacer(minLength: 8)
                Text(group.marks.count, format: .number)
            }
            .font(Theme.label)
            .foregroundStyle(Theme.soft)
            .padding(EdgeInsets(top: 8, leading: 10, bottom: 2, trailing: 10))
            // Past work is in the count, and a row of grey ticks would say no more.
            let marks = group.marks.filter { $0 != .past }
            if isBusy, !marks.isEmpty {
                // Fits 13 to a line; the rest wrap.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 16, maximum: 16), spacing: 5)], alignment: .leading, spacing: 5) {
                    ForEach(Array(marks.enumerated()), id: \.offset) { MarkView(mark: $1, size: 16) }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(group.name), \(tally)")
        .accessibilityAddTraits(.isHeader)
    }

    /// "1 needs you, 4 working"
    private var tally: String {
        Rail.Mark.allCases.compactMap { mark in
            let count = group.marks.count { $0 == mark }
            return count == 0 ? nil : "\(count) \(mark == .needsYou && count > 1 ? "need you" : mark.name)"
        }.joined(separator: ", ")
    }
}

struct Chevron: View {
    let isDown: Bool

    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 9, weight: .heavy)).rotationEffect(.degrees(isDown ? 90 : 0)).accessibilityHidden(true)
    }
}

/// One agent to press, in Find and in the rail. Its face is drawn by whoever lists it.
struct RowView<Face: View>: View {
    let row: Rail.Row
    var isMarked = false
    var corner = Theme.rowCorner
    let act: (RailAction) -> Void
    /// True while the check button is where the time was.
    @ViewBuilder let face: (Bool) -> Face
    @State private var isHovered = false

    var body: some View {
        // Work that is going fine has nothing to handle, and neither has work that is over.
        let isWaiting = row.mark != .working && row.mark != .past
        let handledLabel = row.mark == .done ? "Mark as seen" : "Mark as handled"
        Press(corner: corner) { act(.open(row.id)) } label: { face(isHovered && isWaiting) }
            .background { if isMarked { Theme.box(corner).fill(Theme.ink.opacity(0.07)) } }
            .onDeleteCommand { if isWaiting { act(.handled(row.id)) } }
            .overlay(alignment: .trailing) {
                if isHovered && isWaiting { CheckButton(label: handledLabel) { act(.handled(row.id)) }.accessibilityHidden(true) }
            }
            .onHoverAnywhere { isHovered = $0 }
            .contextMenu { ItemMenu(id: row.id, canOpen: true, isWaiting: isWaiting, project: row.canMute ? row.project : nil, act: act) }
            .spokenLabel(row.place, row.result ?? row.title, row.mark.name, row.line, row.time)
            .accessibilityHint("Opens it")
            .accessibilityActions {
                if isWaiting {
                    Button("Not now") { act(.notNow(row.id)) }
                    Button(handledLabel) { act(.handled(row.id)) }
                }
                if row.canMute { Button("Mute \(row.project)") { act(.mute(row.project)) } }
            }
    }
}

/// One agent, in Find and in the rail: its title, then where it is and who runs it.
struct RowFace: View {
    let row: Rail.Row
    /// False under a heading of the stack's card, which has the mark.
    var hasMark = true
    /// The rail's times line up with its question card's.
    var edge: CGFloat = 10
    var hidesTime = false

    var body: some View {
        HStack(spacing: 10) {
            if hasMark { MarkView(mark: row.mark, size: 20, moves: true) }
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).font(Theme.title)
                HStack(spacing: 4) {
                    AppIcon(app: row.app)
                    // Its dashed mark alone doesn't say what is up. Under the stack's heading, that does.
                    Text(hasMark && row.mark == .goneQuiet ? "\(row.small) · \(row.mark.name)" : row.small)
                }
                .font(Theme.small).foregroundStyle(Theme.soft)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.time).font(Theme.tiny).foregroundStyle(Theme.soft).fixedSize().opacity(hidesTime ? 0 : 1)
        }
        .padding(.leading, hasMark ? 10 : TwoLines.indent)
        .padding(.trailing, edge)
        .padding(.vertical, 4)
        .frame(minHeight: Theme.target)
    }
}

/// One agent in the rail that asks nothing: what it came back with if it said, or else its title.
struct AgentRow: View {
    let row: Rail.Row
    /// False under a heading of the stack's card, which has the mark.
    var hasMark = true
    /// News stands on green. Old news and the stack's rows don't.
    var hasBox = false
    let act: (RailAction) -> Void

    var body: some View {
        let isResult = row.result != nil, isBoxed = isResult && hasBox
        RowView(row: row, corner: isBoxed ? Theme.cardCorner : Theme.rowCorner, act: act) { hidesTime in
            if isResult {
                TwoLines(result: row, hasMark: hasMark, hidesTime: hidesTime).padding(.vertical, isBoxed ? 3 : 0)
            } else {
                RowFace(row: row, hasMark: hasMark, edge: TwoLines.edge, hidesTime: hidesTime)
            }
        }
        .background { if isBoxed { Box(corner: Theme.cardCorner, fill: Theme.result) } }
    }
}

/// What is out of the way, as one quiet line of words: agents at work, work finished a while ago or put off, and the projects.
/// A press opens one of them under the line.
struct Footer: View {
    enum Kind { case working, earlier, later, projects }

    let rail: Rail
    /// Headline keeps agents that only work down here. The stack's card lists them itself.
    let hasWorking: Bool
    @Binding var open: Kind?
    let act: (RailAction) -> Void

    var body: some View {
        // A mute must not be forgotten, so the word for the projects says when there is one.
        let muted = rail.projects.count { !$0.canMute }
        let words: [(kind: Kind, name: String, count: Int)] = [
            (.working, "Working", hasWorking ? rail.working.count : 0), (.earlier, "Earlier", rail.earlier.count),
            (.later, "Put off", rail.later.count), (.projects, muted == 0 ? "Projects" : "Muted", muted == 0 ? rail.projects.count : muted),
        ].filter { $0.count > 0 }
        if !words.isEmpty {
            HStack(spacing: 2) {
                ForEach(words, id: \.kind) { word in
                    let isOpen = open == word.kind
                    Press(corner: Theme.rowCorner) { open = isOpen ? nil : word.kind } label: {
                        HStack(spacing: 5) {
                            Text(word.name).font(Theme.label)
                            // How many projects there are is nothing to know.
                            if word.name != "Projects" { Text(word.count, format: .number).font(Theme.small) }
                        }
                        .foregroundStyle(isOpen ? Theme.ink : Theme.soft)
                        .padding(.horizontal, 9)
                        .frame(minHeight: 32)
                        .background { if isOpen { Theme.box(Theme.rowCorner).fill(Theme.ink.opacity(0.07)) } }
                        .frame(minHeight: Theme.target)
                    }
                    .accessibilityLabel("\(word.name), \(word.count)")
                    .accessibilityValue(isOpen ? "unfolded" : "folded")
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 1)
            switch words.contains(where: { $0.kind == open }) ? open : nil {
            case .working: ForEach(rail.working) { AgentRow(row: $0, act: act) }
            case .earlier: ForEach(rail.earlier) { AgentRow(row: $0, act: act) }
            case .later: ForEach(rail.later) { LaterRow(row: $0, act: act) }
            case .projects: ForEach(rail.projects) { ProjectRow(row: $0, act: act) }
            case nil: EmptyView()
            }
        }
    }
}

/// One thing that was put off, with the button that brings it back.
struct LaterRow: View {
    let row: Rail.Row
    let act: (RailAction) -> Void

    var body: some View {
        HStack(spacing: 0) {
            // Its words say when it comes back, so it shows no time.
            TwoLines(mark: row.mark, app: row.app, top: row.place, main: row.title)
                .accessibilityElement(children: .ignore).spokenLabel(row.place, row.title, row.line)
            Press("Bring back", padding: 10) { act(.bringBack(row.id)) }
                .accessibilityLabel("Bring back \(row.place)")
        }
        .padding(.vertical, 2)
    }
}

/// One project, with the buttons that open it and that mute it or bring it back.
struct ProjectRow: View {
    let row: Rail.Row
    let act: (RailAction) -> Void

    var body: some View {
        let isMuted = !row.canMute
        // "Muted · 2 need you": what waits there is said, and stays out of the way.
        let note = [isMuted ? "Muted" : "", row.line].filter { !$0.isEmpty }.joined(separator: " · ")
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).font(Theme.title).foregroundStyle(isMuted ? Theme.soft : Theme.ink)
                if !note.isEmpty { Text(note).font(Theme.small).foregroundStyle(Theme.soft) }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore).spokenLabel(row.title, note)
            if let chat = row.opens {
                Press("Open", padding: 10) { act(.open(chat)) }.accessibilityLabel("Open \(row.title)")
            }
            Press(isMuted ? "Unmute" : "Mute", padding: 10) { act(isMuted ? .unmute(row.project) : .mute(row.project)) }
                .accessibilityLabel("\(isMuted ? "Unmute" : "Mute") \(row.title)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 2)
    }
}
