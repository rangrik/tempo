import TempoCore
import TempoEngine
import UserNotifications

/// Notifications, with "Not now" on those about one agent, and "Open" where that works.
final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    var act: (RailAction) -> Void = { _ in }
    // Outside an app bundle, as in `swift run`, asking for the center crashes.
    private let center = Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()

    override init() {
        super.init()
        center?.delegate = self
        let open = UNNotificationAction(identifier: "open", title: "Open", options: .foreground)
        let notNow = UNNotificationAction(identifier: "notNow", title: "Not now")
        center?.setNotificationCategories([
            UNNotificationCategory(identifier: "agent", actions: [open, notNow], intentIdentifiers: []),
            UNNotificationCategory(identifier: "elsewhere", actions: [notNow], intentIdentifiers: []),
        ])
    }

    func show(_ alert: Engine.Alert) {
        let content = UNMutableNotificationContent()
        content.body = alert.text
        if let item = alert.item {
            content.categoryIdentifier = alert.canOpen ? "agent" : "elsewhere"
            content.userInfo = ["item": item]
        }
        // The same agent's next alert replaces its last one.
        let request = UNNotificationRequest(identifier: alert.item ?? "several", content: content, trigger: nil)
        Task {
            // macOS asks the person only once: in setup, or here for those who skipped that.
            if await askPermission() { try? await center?.add(request) }
        }
    }

    func askPermission() async -> Bool { (try? await center?.requestAuthorization(options: [.alert])) == true }
    var isAllowed: Bool { get async { await center?.notificationSettings().authorizationStatus == .authorized } }
    var wasRefused: Bool { get async { await center?.notificationSettings().authorizationStatus == .denied } }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let item = response.notification.request.content.userInfo["item"] as? String
        let choice = response.actionIdentifier
        await MainActor.run {
            switch (item, choice) {
            case (let item?, "notNow"): act(.notNow(item))
            case (let item?, "open"), (let item?, UNNotificationDefaultActionIdentifier): act(.open(item))
            case (nil, UNNotificationDefaultActionIdentifier): act(.expand)
            default: break
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
