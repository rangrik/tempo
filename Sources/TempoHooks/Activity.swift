import AppKit
import CryptoKit
import Foundation
import IOKit
import Synchronization
import SystemConfiguration
import TempoCore

/// Follows this Mac's log and the few facts around it.
public actor Activity {
    private static let keepFor: TimeInterval = 14 * 24 * 3600

    private let home: Home
    private let sleepWatch = SleepWatch()
    private var kept: [Event] = []
    /// How far into the log we have read, and which file that was.
    private var position: UInt64 = 0
    private var fileNumber: UInt64?
    private var tidiedAt = Date.distantPast

    public init(home: Home) {
        self.home = home
    }

    /// All events of the last 14 days. Reads only what is new since the last call.
    public func events() throws -> [Event] {
        let now = Date.now
        if now.timeIntervalSince(tidiedAt) > 24 * 3600 {
            tidiedAt = now
            try tidy(before: now - Self.keepFor)
        }
        let old = now - Self.keepFor
        if kept.contains(where: { $0.time < old }) { kept.removeAll { $0.time < old } }

        guard let facts = try? FileManager.default.attributesOfItem(atPath: home.log.path) else {
            // No agent has reported yet, or someone deleted the log.
            (kept, position, fileNumber) = ([], 0, nil)
            return []
        }
        let size = facts[.size] as? UInt64 ?? 0
        let number = facts[.systemFileNumber] as? UInt64
        if number != fileNumber || size < position { (kept, position, fileNumber) = ([], 0, number) }
        guard size > position else { return kept }

        let file = try FileHandle(forReadingFrom: home.log)
        defer { try? file.close() }
        try file.seek(toOffset: position)
        let data = try file.readToEnd() ?? Data()
        // A line still being written waits for the next call.
        guard let end = data.lastIndex(of: UInt8(ascii: "\n")) else { return kept }
        let new = data[...end]
        position += UInt64(new.count)
        kept += Log.events(in: new).filter { $0.time >= old }
        return kept
    }

    /// Takes old lines out of the log, under the same lock the hook program writes with.
    private func tidy(before old: Date) throws {
        let files = FileManager.default
        let notes = (try? files.contentsOfDirectory(at: home.folder.appending(path: "waiting"), includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for note in notes where changed(note) ?? .now < old { try? files.removeItem(at: note) }

        guard let file = FileHandle(forUpdatingAtPath: home.log.path) else { return }
        defer { try? file.close() }
        flock(file.fileDescriptor, LOCK_EX)
        guard let data = try file.readToEnd(), !data.isEmpty else { return }
        let newline = UInt8(ascii: "\n")
        var start = data.startIndex
        // Lines are in the order they were written, so the old ones are all at the front.
        while start < data.endIndex {
            let end = data[start...].firstIndex(of: newline).map { $0 + 1 } ?? data.endIndex
            if let event = Log.events(in: data[start..<end]).first, event.time >= old { break }
            // A line without an end is still being written.
            if data[end - 1] != newline { break }
            start = end
        }
        guard start > data.startIndex else { return }
        try file.seek(toOffset: 0)
        try file.write(contentsOf: data[start...])
        try file.truncate(atOffset: UInt64(data.endIndex - start))
        (kept, position) = ([], 0)
    }

    /// When each session's transcript, or a subagent's, last changed. Never opens one.
    public func transcriptChanges(for sessions: Set<String>) -> [String: Date] {
        var paths: [String: String] = [:]
        for event in kept where sessions.contains(event.session) {
            if let path = event.transcript { paths[event.session] = path }
        }
        return paths.compactMapValues { path in
            let transcript = URL(filePath: (path as NSString).expandingTildeInPath)
            let subagents = transcript.deletingPathExtension().appending(path: "subagents")
            let others = (try? FileManager.default.contentsOfDirectory(at: subagents, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            return ([transcript] + others).compactMap(changed).max()
        }
    }

    private func changed(_ file: URL) -> Date? {
        try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    /// The Mac's last sleep, if it had one.
    public nonisolated func lastSleep() -> DateInterval? { sleepWatch.last }

    /// The same id every time on this Mac, and never the same on two.
    public nonisolated func thisMac() -> Machine {
        let device = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(device) }
        let hardware = IORegistryEntryCreateCFProperty(device, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
        // Hashed, because the id leaves this Mac.
        let id = SHA256.hash(data: Data("tempo \(hardware ?? ProcessInfo.processInfo.hostName)".utf8)).prefix(8)
        var chip = [UInt8](repeating: 0, count: 64), size = chip.count
        sysctlbyname("machdep.cpu.brand_string", &chip, &size, nil, 0)
        let name = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "This Mac"
        // The chip first: one person's Macs often have the same name, but for a "(2)" at the end.
        let label = String(decoding: chip.prefix { $0 != 0 }, as: UTF8.self).wholeMatch(of: /Apple (M.+)/).map { "\($0.1) · \(name)" }
        return Machine(id: id.map { String(format: "%02x", $0) }.joined(), name: label ?? name)
    }
}

/// Notes when the Mac goes to sleep and wakes up for the person. At night it also wakes by itself every few minutes,
/// and the system's own record keeps only the last of those short sleeps.
final class SleepWatch: Sendable {
    private let state = Mutex<(start: Date?, last: DateInterval?)>((nil, nil))

    init(center: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        // No queue: this runs before the observers that ask for `last` on waking.
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { [weak self] _ in
            self?.state.withLock { $0.start = $0.start ?? .now }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.state.withLock {
                if let start = $0.start { $0.last = DateInterval(start: start, end: max(start, .now)) }
                $0.start = nil
            }
        }
    }

    var last: DateInterval? { state.withLock(\.last) ?? fromSystem }

    /// For a sleep from before Tempo was opened.
    private var fromSystem: DateInterval? {
        func time(_ name: String) -> Date? {
            var value = timeval()
            var size = MemoryLayout<timeval>.size
            guard sysctlbyname(name, &value, &size, nil, 0) == 0, value.tv_sec > 0 else { return nil }
            return Date(timeIntervalSince1970: Double(value.tv_sec) + Double(value.tv_usec) / 1_000_000)
        }
        guard let start = time("kern.sleeptime"), let end = time("kern.waketime"), start < end else { return nil }
        return DateInterval(start: start, end: end)
    }
}
