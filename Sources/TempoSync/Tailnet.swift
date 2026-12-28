import Foundation

/// Tailscale's private network. Its addresses all fall in one block, so the last 22 bits name a Mac.
struct Tailnet: Sendable {
    static let hostBits: UInt32 = 22
    var base: UInt32
    /// This Mac's address, or nil while Tailscale is off.
    var mine: @Sendable () -> UInt32?

    private static let block: UInt32 = 100 << 24 | 64 << 16
    static let tailscale = Tailnet(base: block) {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            // Some internet providers use the same block, but never on a tunnel.
            guard let entry, entry.pointee.ifa_flags & UInt32(IFF_POINTOPOINT) != 0,
                  let raw = entry.pointee.ifa_addr, raw.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let address = raw.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            if address >> hostBits == block >> hostBits { return address }
        }
        return nil
    }

    static func text(_ address: UInt32) -> String {
        [24, 16, 8, 0].map { String(address >> $0 & 0xFF) }.joined(separator: ".")
    }
}
