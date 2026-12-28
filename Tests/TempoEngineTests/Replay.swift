import Foundation
import TempoCore
@testable import TempoEngine

let now = Date(timeIntervalSince1970: 1_797_973_200)
let here = Machine(id: "m4", name: "Mac mini")
let away = Machine(id: "m1", name: "MacBook Pro")

func ago(_ minutes: Double) -> Date { now - minutes * 60 }

/// One line of a made-up log.
func line(_ minutes: Double, _ session: String, _ kind: Event.Kind, _ text: String? = nil, in project: String = "Tempo", from source: Source = .claudeCode, reason: Reason? = nil, title: String? = nil, folder: String? = nil) -> Event {
    Event(time: ago(minutes), source: source, session: session, kind: kind, reason: reason, text: text, folder: folder, project: project, title: title, app: "com.apple.Terminal")
}

func report(_ events: [Event], of machine: Machine = here, at time: Date = now, heard: [String: Date] = [:], sleeps: [DateInterval] = [], privateFolders: [String] = [], marks: [Item.ID: Marks] = [:]) -> MachineReport {
    let items = Engine.items(from: events, in: .init(now: time, machine: machine, transcriptChanged: heard, sleeps: sleeps, privateFolders: privateFolders))
    return MachineReport(machine: machine, sent: time, items: items, marks: marks)
}

func rail(_ reports: MachineReport..., at time: Date = now) -> Rail {
    Engine.rail(from: reports, on: here.id, now: time)
}

extension Rail {
    /// "ledger: goneQuiet Yearly report · pinned chat | 19h"
    var lines: [String] {
        rows.map { "\($0.place): \($0.mark) \($0.result ?? $0.title) · \($0.line) | \($0.time)" }
    }
}
