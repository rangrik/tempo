import SwiftUI

/// The icon of an agent's own app, as this Mac has it. Tempo carries no one's logo, so a Mac without the app shows the name instead.
struct AppIcon: View {
    let app: String?
    var size: CGFloat = 15

    var body: some View {
        if let image = Self.image(app) {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size).accessibilityHidden(true)
        }
    }

    @MainActor private static var known: [String: NSImage?] = [:]

    @MainActor static func image(_ app: String?) -> NSImage? {
        guard let app else { return nil }
        if let image = known[app] { return image }
        let image = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app).map { NSWorkspace.shared.icon(forFile: $0.path) }
        known[app] = image
        return image
    }
}
