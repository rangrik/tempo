import Foundation
import Testing
import TempoCore
@testable import TempoSync

private let loopback = Tailnet(base: 127 << 24) { 127 << 24 | 1 }

private func temporaryHome() -> Home {
    Home(folder: .temporaryDirectory.appending(path: "tempo-sync-\(UUID())", directoryHint: .isDirectory))
}

private func report(_ name: String) -> MachineReport {
    let item = Item(id: name, source: .codex, machine: name, project: "Tempo", title: "🚀", state: .working, since: .now, lastHeard: .now)
    return MachineReport(machine: Machine(id: name, name: name), sent: .now, items: [item], marks: [name: Marks(changed: .now)])
}

private func code(from exchange: TailnetExchange) async throws -> String {
    await exchange.showCode()
    for await state in exchange.states { if case .showingCode(let code, _) = state { return code } }
    throw CancellationError()
}

// Seam: one Mac's report to the other, across pairing and a restart of both.
// Catches a wrong or used code getting in, a report that changes on the way, and a pairing that is lost or readable by others.
@Test(.timeLimit(.minutes(1))) func pairedMacsSwapReportsAndFindEachOtherAgain() async throws {
    let homes = [temporaryHome(), temporaryHome()], stranger = temporaryHome()
    defer { homes.forEach { try? FileManager.default.removeItem(at: $0.folder) } }
    let reports = [report("m4"), report("m1")]

    func swap(_ macs: [TailnetExchange]) async {
        for (mac, report) in zip(macs, reports) { await mac.send(report) }
        for (mac, expected) in zip(macs, reports.reversed()) {
            for await got in mac.received {
                #expect(got == expected)
                break
            }
        }
    }

    do {
        let macs = homes.map { TailnetExchange(home: $0, net: loopback) }
        let shown = try await code(from: macs[0])
        let wrong = (shown.last == "0" ? "1" : "0")
        await #expect(throws: TailnetExchange.Problem.refused) { try await macs[1].pair(with: shown.dropLast() + wrong) }
        try await macs[1].pair(with: shown.lowercased())
        await swap(macs)
        await #expect(throws: TailnetExchange.Problem.self) { try await TailnetExchange(home: stranger, net: loopback).pair(with: shown) }
        for mac in macs { await mac.stop() }
    }
    for home in homes {
        let saved = try FileManager.default.attributesOfItem(atPath: home.folder.appending(path: "other-mac.json").path)
        #expect(saved[.posixPermissions] as? Int == 0o600)
    }
    await swap(homes.map { TailnetExchange(home: $0, net: loopback) })
}

// Seam: a person copies the code by eye from one Mac to the other.
@Test func codeSurvivesBeingTyped() throws {
    let code = PairingCode(address: 100 << 24 | 124 << 16 | 75 << 8 | 28, port: 47612, in: .tailscale)
    let typed = code.text.lowercased().replacing("0", with: "o").replacing("1", with: "l").replacing("-", with: " ")
    #expect(PairingCode(typed, in: .tailscale) == code)
    #expect(PairingCode(String(code.text.dropLast()), in: .tailscale) == nil)
}
