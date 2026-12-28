import Foundation
import Security

/// Finds a newer version of the running app, and puts it in the app's place.
public struct Updater: Sendable {
    public enum Problem: LocalizedError {
        case notOurs, wrongVersion, needsNewerMac(String), cantReplace

        public var errorDescription: String? {
            switch self {
            case .notOurs: "The download wasn't signed by Tempo's maker, so it was thrown away."
            case .wrongVersion: "The download wasn't the version it should be, so it was thrown away."
            case .needsNewerMac(let version): "The new version needs macOS \(version) or later."
            case .cantReplace: "It can't change the folder it is in. Drag Tempo to your Applications folder, open it there, and try again."
            }
        }
    }

    /// Where the person put the app.
    public let place: URL
    private let version: String
    private let feed: URL
    /// What macOS itself asks of a newer version of this app: the same name, signed by the same maker.
    private let requirement: String

    /// Nil for a copy built without a maker's certificate: no download could prove it has the same maker.
    /// A trial run can name its own feed. Only then may the download lack Apple's notarization, which takes a real release.
    public init?(trial: URL? = nil) {
        guard let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              let requirement = Self.requirement(of: Bundle.main.bundleURL) else { return nil }
        self.version = version
        self.requirement = trial == nil ? "(\(requirement)) and notarized" : requirement
        feed = trial ?? URL(string: "https://api.github.com/repos/rangrik/tempo/releases/latest")!
        place = Self.original(of: Bundle.main.bundleURL)
    }

    /// The newest version, if it is newer than this one.
    public func newer() async throws -> Release? {
        let (answer, response) = try await URLSession.shared.data(for: URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData))
        // Nothing has been released yet.
        if (response as? HTTPURLResponse)?.statusCode == 404 { return nil }
        guard let release = try Release(answer), release.isNewer(than: version) else { return nil }
        return release
    }

    /// Until its last line, nothing has changed. After it, the app has to be opened again.
    public func install(_ release: Release) async throws {
        let files = FileManager.default
        // On the app's own disk, so that the swap is one step and can't stop halfway.
        guard let folder = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: place, create: true) else { throw Problem.cantReplace }
        defer { try? files.removeItem(at: folder) }
        let (zip, _) = try await URLSession.shared.download(from: release.zip)
        defer { try? files.removeItem(at: zip) }
        let app = folder.appending(path: "Tempo.app", directoryHint: .isDirectory)
        let unzip = try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-x", "-k", zip.path, folder.path])
        unzip.waitUntilExit()
        try Self.check(app, meets: requirement)

        let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))
        guard info?["CFBundleShortVersionString"] as? String == release.version else { throw Problem.wrongVersion }
        let needs = info?["LSMinimumSystemVersion"] as? String ?? "0", mac = ProcessInfo.processInfo.operatingSystemVersion
        guard "\(mac.majorVersion).\(mac.minorVersion)".compare(needs, options: .numeric) != .orderedAscending else { throw Problem.needsNewerMac(needs) }
        // The old copy's download mark must not carry over, or macOS would go on running Tempo from a temporary copy.
        do { _ = try files.replaceItemAt(place, withItemAt: app, options: .usingNewMetadataOnly) } catch { throw Problem.cantReplace }
    }

    /// Throws unless every file in the app is as its maker signed it, and that maker is the one asked for.
    static func check(_ app: URL, meets requirement: String) throws {
        var code: SecStaticCode?, asked: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecRequirementCreateWithString(requirement as CFString, [], &asked) == errSecSuccess, let asked,
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, asked) == errSecSuccess else { throw Problem.notOurs }
    }

    static func requirement(of app: URL) -> String? {
        var code: SecStaticCode?, asked: SecRequirement?, text: CFString?, info: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] != nil,
              SecCodeCopyDesignatedRequirement(code, [], &asked) == errSecSuccess, let asked,
              SecRequirementCopyString(asked, [], &text) == errSecSuccess else { return nil }
        return text as String?
    }

    /// macOS may run a downloaded app from a read-only copy. Only this call, which has no header, tells where the real one is.
    private static func original(of app: URL) -> URL {
        typealias Ask = @convention(c) (CFURL, UnsafeMutableRawPointer?) -> Unmanaged<CFURL>?
        guard app.path.contains("/AppTranslocation/"),
              let ask = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SecTranslocateCreateOriginalPathForURL") else { return app }
        return unsafeBitCast(ask, to: Ask.self)(app as CFURL, nil)?.takeRetainedValue() as URL? ?? app
    }
}
