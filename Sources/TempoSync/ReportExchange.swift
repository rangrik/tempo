import Foundation
import TempoCore

/// Carries reports between the person's Macs. How is a detail in here, so it can change without touching the rest.
public protocol ReportExchange: Sendable {
    func send(_ report: MachineReport) async
    /// The newest report of each other Mac, as it arrives.
    var received: AsyncStream<MachineReport> { get }
}
