import Foundation
import Network

/// Listens on one address and port until it is closed.
struct Door: Sendable {
    let guests: AsyncThrowingStream<Channel, any Error>
    let close: @Sendable () -> Void
}

/// One encrypted connection that carries whole messages. It opens only if both ends hold the same key.
final class Channel: Sendable {
    // Shared key plus a fresh one each time, so a key that leaks later opens nothing recorded before.
    private static let cipher = tls_ciphersuite_t(rawValue: 0xCCAC)! // ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256
    private static let queue = DispatchQueue(label: "tempo.sync")
    private static let largest = 16 << 20

    private let connection: NWConnection

    private init(_ connection: NWConnection) {
        self.connection = connection
    }

    static func dial(_ address: UInt32, port: UInt16, key: Data) async throws -> Channel {
        let channel = Channel(NWConnection(host: .init(Tailnet.text(address)), port: .init(rawValue: port)!, using: parameters(key: key)))
        try await channel.open()
        return channel
    }

    /// Returns once the port is ours.
    static func listen(on address: UInt32, port: UInt16, key: Data) async throws -> Door {
        // A door just closed can hold its port for a moment.
        for _ in 0..<5 {
            do { return try await openDoor(on: address, port: port, key: key) } catch NWError.posix(.EADDRINUSE) {
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        return try await openDoor(on: address, port: port, key: key)
    }

    private static func openDoor(on address: UInt32, port: UInt16, key: Data) async throws -> Door {
        let parameters = parameters(key: key)
        // Only this address, so nothing on the local Wi-Fi can even connect.
        parameters.requiredLocalEndpoint = .hostPort(host: .init(Tailnet.text(address)), port: .init(rawValue: port)!)
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters)
        let (channels, found) = AsyncThrowingStream.makeStream(of: Channel.self)
        listener.newConnectionHandler = { connection in
            Task {
                let channel = Channel(connection)
                guard (try? await channel.open()) != nil else { return }
                // The door closed while this one was still coming in.
                if case .terminated = found.yield(channel) { channel.close() }
            }
        }
        try await settle { done in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: done(.success(()))
                case .failed(let error), .waiting(let error):
                    listener.cancel()
                    done(.failure(error))
                    found.finish(throwing: error)
                case .cancelled: done(.failure(CancellationError()))
                default: break
                }
            }
            listener.start(queue: queue)
        }
        return Door(guests: channels) {
            listener.cancel()
            found.finish()
        }
    }

    func send(_ message: Data) async throws {
        let length = withUnsafeBytes(of: UInt32(message.count).bigEndian) { Data($0) }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            connection.send(content: length + message, completion: .contentProcessed { error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            })
        }
    }

    /// With a limit, the channel closes if nothing comes by then.
    func receive(within limit: Duration? = nil) async throws -> Data {
        let late = limit.map { limit in Task { try await Task.sleep(for: limit); close() } }
        defer { late?.cancel() }
        let length = try await read(4).reduce(0) { $0 << 8 | Int($1) }
        guard length > 0, length <= Self.largest else { throw NWError.posix(.EMSGSIZE) }
        return try await read(length)
    }

    func close() {
        connection.cancel()
    }

    private func read(_ count: Int) async throws -> Data {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                    if let data, data.count == count { done.resume(returning: data) } else { done.resume(throwing: error ?? .posix(.ECONNRESET)) }
                }
            }
        } onCancel: { close() }
    }

    private func open() async throws {
        let late = Task { [connection] in
            try await Task.sleep(for: .seconds(10))
            connection.cancel()
        }
        defer { late.cancel() }
        do {
            try await withTaskCancellationHandler {
                try await Self.settle { done in
                    connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready: done(.success(()))
                        // It would wait for the network to change. The caller tries again instead.
                        case .failed(let error), .waiting(let error): done(.failure(error))
                        case .cancelled: done(.failure(NWError.posix(.ETIMEDOUT)))
                        default: break
                        }
                    }
                    connection.start(queue: Self.queue)
                }
            } onCancel: { close() }
            let tls = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata
            guard let tls, sec_protocol_metadata_get_negotiated_tls_ciphersuite(tls.securityProtocolMetadata) == Self.cipher else {
                throw NWError.tls(errSSLNegotiation)
            }
        } catch {
            close()
            throw error
        }
    }

    /// States keep coming, but only the first outcome counts.
    private static func settle(_ start: (@escaping @Sendable (Result<Void, any Error>) -> Void) -> Void) async throws {
        let (outcomes, outcome) = AsyncThrowingStream.makeStream(of: Void.self)
        start { result in
            if case .failure(let error) = result { outcome.finish(throwing: error) } else { outcome.yield(); outcome.finish() }
        }
        for try await _ in outcomes { return }
        throw CancellationError()
    }

    private static func parameters(key: Data) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        func dispatch(_ data: Data) -> __DispatchData { data.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData }
        sec_protocol_options_add_pre_shared_key(options, dispatch(key), dispatch(Data("tempo".utf8)))
        sec_protocol_options_append_tls_ciphersuite(options, cipher)
        // Shared keys need 1.2 here: Apple's 1.3 has no way to add one.
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)

        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 10
        tcp.noDelay = true
        // Notices within half a minute that the other Mac went to sleep or left.
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 15
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 3
        tcp.connectionDropTime = 30
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.preferNoProxies = true
        return parameters
    }
}
