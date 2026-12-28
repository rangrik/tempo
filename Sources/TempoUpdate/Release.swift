import Foundation

/// A version of Tempo that can be downloaded.
public struct Release: Sendable, Equatable {
    public let version: String
    let zip: URL

    /// From GitHub's answer about its newest release. Nil when that has no app to download.
    init?(_ answer: Data) throws {
        struct Answer: Decodable {
            struct Asset: Decodable { var name: String, browser_download_url: URL }
            var tag_name: String, assets: [Asset]
        }
        let answer = try JSONDecoder().decode(Answer.self, from: answer)
        let version = String(answer.tag_name.trimmingPrefix("v"))
        guard let zip = answer.assets.first(where: { $0.name == "Tempo-\(version).zip" }) else { return nil }
        (self.version, self.zip) = (version, zip.browser_download_url)
    }

    /// 0.10 comes after 0.9.
    func isNewer(than current: String) -> Bool { current.compare(version, options: .numeric) == .orderedAscending }
}
