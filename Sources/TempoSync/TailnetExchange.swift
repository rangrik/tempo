import CryptoKit
import Foundation
import Network
import TempoCore

/// Swaps reports with the other Mac directly over Tailscale.
/// The Mac that showed the code listens from then on, and the one where it was typed connects to it.
public actor TailnetExchange: ReportExchange {
    public enum State: Sendable, Equatable {
        case notPaired
        /// To be typed on the other Mac.
        case showingCode(String, until: Date)
        case looking
        case connected(to: String)
        case trouble(String)
    }

    public enum Problem: LocalizedError {
        case noTailscale, notACode, refused, noAnswer

        public var errorDescription: String? {
            switch self {
            case .noTailscale: "Turn on Tailscale on this Mac to share with the other one."
            case .notACode: "That isn't a Tempo code. It has 16 letters and numbers."
            case .refused: "That code didn't work. Show a new one on the other Mac."
            case .noAnswer: "The other Mac didn't answer. Check that its code is still showing and Tailscale is on there."
            }
        }
    }

    private struct Pair: Codable {
        var key: Data
        var listens: Bool
        /// Where the listening Mac is.
        var address: UInt32
        var port: UInt16
    }

    public nonisolated let received: AsyncStream<MachineReport>
    /// The newest state, then each change. For one reader.
    public nonisolated let states: AsyncStream<State>

    private static let codeLasts: TimeInterval = 600
    private let file: URL
    private let net: Tailnet
    private let deliver: AsyncStream<MachineReport>.Continuation
    private let announce: AsyncStream<State>.Continuation
    private var state: State?
    private var pair: Pair?
    private var job: Task<Void, Never>?
    private var channel: Channel?
    private var reading: Task<Void, Never>?
    private var latest: Data?

    public init(home: Home) {
        self.init(home: home, net: .tailscale)
    }

    init(home: Home, net: Tailnet) {
        self.net = net
        file = home.folder.appending(path: "other-mac.json")
        (received, deliver) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        (states, announce) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        pair = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Pair.self, from: $0) }
        Task { await self.resume() }
    }

    public func send(_ report: MachineReport) async {
        latest = try? JSONEncoder().encode(report)
        if let latest { try? await channel?.send(latest) }
    }

    // MARK: Pairing

    /// Shows a code that works once, for ten minutes. An earlier pairing stays until the new one is made.
    public func showCode() {
        stop()
        job = Task { await offerCode() }
    }

    public func stopShowingCode() {
        guard case .showingCode = state else { return }
        stop()
        resume()
    }

    /// Uses the code the other Mac shows.
    public func pair(with text: String) async throws {
        guard let code = PairingCode(text, in: net) else { throw Problem.notACode }
        guard net.mine() != nil else { throw Problem.noTailscale }
        stop()
        do {
            let host = try await Channel.dial(code.address, port: code.port, key: code.key)
            try save(Pair(key: await host.receive(within: .seconds(10)), listens: false, address: code.address, port: code.port))
            try await host.send(Data("ok".utf8))
            job = Task { await keepUp(from: host) }
        } catch {
            resume()
            guard let error = error as? NWError else { throw error }
            if case .tls = error { throw Problem.refused }
            throw Problem.noAnswer
        }
    }

    public func unpair() throws {
        stop()
        defer { resume() }
        try FileManager.default.removeItem(at: file)
        pair = nil
    }

    private func offerCode() async {
        guard let address = net.mine() else { return tell(.trouble(Problem.noTailscale.localizedDescription)) }
        for port in PairingCode.ports {
            let code = PairingCode(address: address, port: port, in: net)
            // Taken, perhaps by a second copy of Tempo.
            guard let door = try? await Channel.listen(on: address, port: port, key: code.key) else { continue }
            tell(.showingCode(code.text, until: .now + Self.codeLasts))
            let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            let guest = await withTaskGroup(of: Channel?.self) { race in
                race.addTask { await Self.welcome(door.guests, with: key) }
                race.addTask { try? await Task.sleep(for: .seconds(Self.codeLasts)); return nil }
                defer { race.cancelAll() }
                return await race.next() ?? nil
            }
            // Now, not when this returns: the code must not work twice.
            door.close()
            guard !Task.isCancelled else { return }
            if guest != nil {
                do { try save(Pair(key: key, listens: true, address: address, port: port)) } catch {
                    return tell(.trouble("The pairing couldn't be saved: \(error.localizedDescription)"))
                }
            }
            return await keepUp(from: guest)
        }
        if !Task.isCancelled { tell(.trouble("Other apps are using the ports Tempo needs.")) }
    }

    /// The first Mac to finish gets the lasting key.
    private static func welcome(_ guests: AsyncThrowingStream<Channel, any Error>, with key: Data) async -> Channel? {
        do {
            for try await guest in guests {
                if (try? await guest.send(key)) != nil, (try? await guest.receive(within: .seconds(10))) != nil { return guest }
                guest.close()
            }
        } catch {}
        return nil
    }

    private func save(_ new: Pair) throws {
        let files = FileManager.default
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard files.createFile(atPath: file.path, contents: try JSONEncoder().encode(new), attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        pair = new
    }

    // MARK: Staying connected

    private func resume() {
        guard job == nil else { return }
        job = Task { await keepUp() }
    }

    func stop() {
        job?.cancel()
        job = nil
        reading?.cancel()
        channel?.close()
        channel = nil
    }

    private func keepUp(from first: Channel? = nil) async {
        guard let pair else { return tell(.notPaired) }
        tell(.looking)
        if let first { adopt(first) }
        var wait = 2
        while !Task.isCancelled {
            do {
                guard let mine = net.mine() else { throw Problem.noTailscale }
                if pair.listens {
                    try await listen(on: mine, as: pair)
                } else {
                    if channel == nil { adopt(try await Channel.dial(pair.address, port: pair.port, key: pair.key)) }
                    wait = 2
                    await reading?.value
                }
            } catch {
                if channel == nil, !Task.isCancelled { tell(Self.state(after: error)) }
            }
            try? await Task.sleep(for: .seconds(wait))
            // Short, so a Mac that wakes up is found within seconds.
            if !pair.listens { wait = min(wait * 2, 10) }
        }
    }

    /// Ends when Tailscale goes off or gives this Mac another address.
    private func listen(on address: UInt32, as pair: Pair) async throws {
        let door = try await Channel.listen(on: address, port: pair.port, key: pair.key)
        defer { door.close() }
        if channel == nil { tell(.looking) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { for try await guest in door.guests { await self.adopt(guest) } }
            group.addTask { [net] in
                while net.mine() == address { try await Task.sleep(for: .seconds(10)) }
            }
            defer { group.cancelAll() }
            try await group.next()
        }
    }

    /// The newest connection wins: the old one may be left from before the other Mac slept.
    private func adopt(_ new: Channel) {
        guard !Task.isCancelled else { return new.close() }
        channel?.close()
        channel = new
        reading = Task { await read(new) }
        if let latest { Task { try? await new.send(latest) } }
    }

    private func read(_ channel: Channel) async {
        while let data = try? await channel.receive(), self.channel === channel {
            if let report = try? JSONDecoder().decode(MachineReport.self, from: data) {
                deliver.yield(report)
                tell(.connected(to: report.machine.name))
            } else {
                tell(.trouble("Your other Mac has a different version of Tempo. Update both."))
            }
        }
        channel.close()
        guard self.channel === channel else { return }
        self.channel = nil
        tell(.looking)
    }

    private static func state(after error: any Error) -> State {
        switch error {
        case Problem.noTailscale: .trouble(Problem.noTailscale.localizedDescription)
        case NWError.tls: .trouble("Your other Mac doesn't know this one any more. Pair them again.")
        case NWError.posix(.EADDRINUSE): .trouble("Another copy of Tempo is open on this Mac.")
        default: .looking
        }
    }

    private func tell(_ new: State) {
        guard new != state else { return }
        state = new
        announce.yield(new)
    }
}
