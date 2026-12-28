import Foundation
import TempoCore
import TempoEngine

/// A copy of a Tempo folder at one moment, for looking at the design with real agents. Reads its log and its saved state, nothing else.
struct Replay {
    private var reports: [MachineReport]
    private let machine: Machine.ID
    private let now: Date

    init(folder: URL, at time: String?) {
        let home = Home(folder: folder), now = time.flatMap { try? Date($0, strategy: .iso8601) } ?? .now
        let events = Log.events(in: (try? Data(contentsOf: home.log)) ?? Data()).filter { $0.time <= now }
        let state = SavedState.load(from: home)
        let mac = Machine(id: "replay", name: "This Mac")
        // No transcript can be checked for that moment, so each session counts as heard at its last line.
        let heard = Dictionary(events.map { ($0.session, $0.time) }) { $1 }
        let items = Engine.items(from: events, in: .init(now: now, machine: mac, transcriptChanged: heard, sleeps: state.sleeps))
        reports = [MachineReport(machine: mac, sent: now, items: items, marks: state.marks.filter { $0.value.changed <= now })] + state.others.values
        (machine, self.now) = (mac.id, now)
    }

    var rail: Rail { Engine.rail(from: reports, on: machine, now: now) }

    /// A press changes what this copy shows, and nothing on disk.
    mutating func press(_ action: RailAction) {
        switch action {
        case .mute(let project), .unmute(let project):
            let key = Engine.muteKey(project)
            reports[0].marks[key] = Engine.marks(muting: action == .mute(project), old: reports[0].marks[key], now: now)
        case .handled(let id), .notNow(let id), .bringBack(let id), .notAQuestion(let id):
            guard let item = reports[0].items.first(where: { $0.id == id }) else { return }
            reports[0].marks[id] = Engine.marks(after: action, on: item, old: reports[0].marks[id], now: now) ?? reports[0].marks[id]
        default: break
        }
    }

    func found(matching typed: String) -> Found { Engine.found(from: reports, on: machine, matching: typed, now: now) }
}
