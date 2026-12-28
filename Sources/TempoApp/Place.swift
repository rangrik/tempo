import AppKit

/// Where this copy of Tempo lives. macOS runs a downloaded app from a hidden, temporary copy until it is moved,
/// and opening at login can't last from there.
struct Place {
    private let app = Self.original(of: Bundle.main.bundleURL)
    /// The Applications folder. A trial run passes its own.
    let applications: URL

    var isSettled: Bool {
        // `swift run` has no app to move.
        Bundle.main.bundleIdentifier == nil || app == Bundle.main.bundleURL.standardizedFileURL && isInApplications
    }

    private var isInApplications: Bool {
        [applications, .homeDirectory.appending(path: "Applications")].contains { $0.standardizedFileURL.path == app.deletingLastPathComponent().path }
    }

    /// Puts Tempo in Applications, opens it there, and quits this copy. The old one goes to the Trash.
    func settle() async throws {
        let files = FileManager.default
        let new = isInApplications ? app : applications.appending(path: app.lastPathComponent)
        if new != app {
            // Copied beside its place first, so a failed copy leaves an older Tempo there as it was.
            let fresh = applications.appending(path: ".Tempo-\(UUID().uuidString).app")
            do { try files.copyItem(at: Bundle.main.bundleURL, to: fresh) } catch {
                try? files.removeItem(at: fresh)
                throw error
            }
            if files.fileExists(atPath: new.path) { try files.trashItem(at: new, resultingItemURL: nil) }
            try files.moveItem(at: fresh, to: new)
        }
        // macOS has checked this app already: it is running. With the download mark left on, it would run from a temporary copy again.
        for case let file as URL in [new] + (files.enumerator(at: new, includingPropertiesForKeys: nil)?.allObjects ?? []) {
            removexattr(file.path, "com.apple.quarantine", XATTR_NOFOLLOW)
        }
        let how = NSWorkspace.OpenConfiguration()
        how.createsNewApplicationInstance = true
        how.environment = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("TEMPO_") }
        _ = try await NSWorkspace.shared.openApplication(at: new, configuration: how)
        if new != app { try? files.trashItem(at: app, resultingItemURL: nil) }
        NSApp.terminate(nil)
    }

    /// Security's own answer, which its headers leave out.
    private static func original(of url: URL) -> URL {
        typealias Find = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard let find = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SecTranslocateCreateOriginalPathForURL") else { return url.standardizedFileURL }
        let found = unsafeBitCast(find, to: Find.self)(url as CFURL, nil)?.takeRetainedValue()
        return ((found as URL?) ?? url).standardizedFileURL
    }
}
