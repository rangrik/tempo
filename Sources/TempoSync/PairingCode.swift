import CryptoKit
import Foundation

/// 16 characters that say where the other Mac is and prove the person typed them.
struct PairingCode: Equatable {
    // No I, L, O or U, which are easy to misread.
    private static let letters = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let ports: ClosedRange<UInt16> = 47610...47613

    let address: UInt32
    let port: UInt16
    /// 22 bits of address, 2 of port and 56 random ones.
    private let bits: [UInt8]

    init(address: UInt32, port: UInt16, in net: Tailnet) {
        let place = (address & (1 << Tailnet.hostBits - 1)) << 2 | UInt32(port - Self.ports.lowerBound)
        var bits = [16, 8, 0].map { UInt8(truncatingIfNeeded: place >> $0) }
        bits += (0..<7).map { _ in UInt8.random(in: .min ... .max) }
        self.init(bits: bits, in: net)
    }

    init?(_ text: String, in net: Tailnet) {
        let swaps: [Character: Character] = ["O": "0", "I": "1", "L": "1"]
        let values = text.uppercased().filter { $0.isLetter || $0.isNumber }.map { Self.letters.firstIndex(of: swaps[$0] ?? $0) }
        guard values.count == 16, !values.contains(nil) else { return nil }
        self.init(bits: Self.regroup(values.compactMap(\.self), from: 5, to: 8).map { UInt8($0) }, in: net)
    }

    private init(bits: [UInt8], in net: Tailnet) {
        self.bits = bits
        let place = bits[..<3].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        address = net.base | place >> 2
        port = Self.ports.lowerBound + UInt16(place & 3)
    }

    /// "7K2M-94QT-XB3D-H8WE"
    var text: String {
        let all = Self.regroup(bits.map { Int($0) }, from: 8, to: 5).map { Self.letters[$0] }
        return stride(from: 0, to: 16, by: 4).map { String(all[$0..<$0 + 4]) }.joined(separator: "-")
    }

    var key: Data {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: .init(data: bits), info: Data("tempo pairing".utf8), outputByteCount: 32).withUnsafeBytes { Data($0) }
    }

    private static func regroup(_ values: [Int], from: Int, to: Int) -> [Int] {
        var held = 0, size = 0, out: [Int] = []
        for value in values {
            held = held << from | value
            size += from
            while size >= to {
                size -= to
                out.append(held >> size)
                held &= 1 << size - 1
            }
        }
        return out
    }
}
