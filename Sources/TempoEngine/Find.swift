import Foundation
import TempoCore

extension Engine {
    /// Find draws no more rows than this. The rest are a few more letters away.
    static let findsAtMost = 50

    /// Every agent in the reports, past ones too, that has all the typed words. The newest first.
    public static func found(from reports: [MachineReport], on machine: Machine.ID, matching query: String, now: Date) -> Found {
        let marks = Dictionary(shown(from: reports, on: machine, now: now).map { ($0.item.id, $0.mark) }) { first, _ in first }
        let hasOtherMacs = reports.contains { $0.machine.id != machine }
        let tags = macTags(in: reports)
        // A chat that an app only listed has no real time, so it comes after everything that has one.
        let all = chats(in: reports, on: machine).sorted { a, b in
            (a.item.wasHeard ? 1 : 0, a.item.lastHeard, a.item.id) > (b.item.wasHeard ? 1 : 0, b.item.lastHeard, b.item.id)
        }
        // A task has its own heading once two agents share it, and keeps it however few are left in sight.
        let shared = Set(Dictionary(grouping: all.compactMap { taskHeading($0.item) }, by: Words.plain).filter { $0.value.count > 1 }.keys)

        let words = Words.plain(query).split(separator: " ")
        let matches = all.filter { chat in
            let (item, report) = (chat.item, chat.report)
            let place = report.machine.id == machine ? "this Mac" : report.machine.name
            let text = Words.plain([item.title, item.doing, item.project, item.task ?? "", item.source.name, place].joined(separator: " "))
            return words.allSatisfy(text.contains)
        }

        var groups: [Rail.Group] = []
        for chat in matches.prefix(findsAtMost) {
            let (item, report) = (chat.item, chat.report)
            let heading = taskHeading(item).flatMap { shared.contains(Words.plain($0)) ? $0 : nil }
            let name = heading ?? item.project
            // Under a project alone, the row names the task itself.
            let task = heading == nil ? item.task.map { " · \($0)" } ?? "" : ""
            let mark = marks[item.id] ?? .past
            let place = !hasOtherMacs ? "" : report.machine.id == machine ? " · this Mac" : " · \(tags[report.machine.id] ?? report.machine.name)"
            let time = item.wasHeard ? Words.time(now.timeIntervalSince(item.lastHeard)) : ""
            let row = Rail.Row(id: item.id, mark: mark, title: item.title, line: item.source.name + place + task, time: time)
            // "tempo" the folder and "Tempo" the ChatGPT project are one project.
            if let at = groups.firstIndex(where: { Words.plain($0.name) == Words.plain(name) }) {
                groups[at].marks.append(mark)
                groups[at].rows.append(row)
            } else {
                groups.append(Rail.Group(name: name, marks: [mark], rows: [row]))
            }
        }
        return Found(groups: groups, summary: summary(matches.count, of: all.count, isNarrowed: !words.isEmpty))
    }

    /// "Tempo · pairing"
    private static func taskHeading(_ item: Item) -> String? {
        item.task.map { "\(item.project) · \($0)" }
    }

    private static func summary(_ count: Int, of total: Int, isNarrowed: Bool) -> String {
        let agents = total == 1 ? "1 agent" : "\(total) agents"
        if total == 0 { return "No agents yet" }
        if count == 0 { return "None of \(agents) match" }
        if count > findsAtMost { return "The newest \(findsAtMost) of \(count)\(isNarrowed ? " that match" : " agents")" }
        return isNarrowed ? "\(count) of \(agents)" : "\(agents), the newest first"
    }
}

extension Item {
    /// False for a chat that an app only listed: its one line says it is closed, and its time is when Tempo first saw it.
    var wasHeard: Bool { state != .cleared || since != lastHeard }
}
