import Foundation

/// A dotted version number such as "0.2.0". Missing parts count as zero, so 1.0 equals 1.0.0.
struct AppVersion: Comparable, CustomStringConvertible {
    /// The version of this copy of Tuck. Nil when it runs outside an app bundle.
    static let running = AppVersion(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")

    private let parts: [Int]
    let description: String

    /// Accepts release tags too ("v0.2.0"). Nil for anything that is not plain numbers and dots.
    init?(_ text: String) {
        let number = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let fields = number.split(separator: ".", omittingEmptySubsequences: false)
        let parts = fields.compactMap { field in field.allSatisfy { ("0"..."9").contains($0) } ? Int(field) : nil }
        guard parts.count == fields.count else { return nil }
        self.parts = parts
        description = number
    }

    private static func compare(_ a: AppVersion, _ b: AppVersion) -> Int {
        for index in 0..<max(a.parts.count, b.parts.count) {
            let left = index < a.parts.count ? a.parts[index] : 0
            let right = index < b.parts.count ? b.parts[index] : 0
            if left != right { return left < right ? -1 : 1 }
        }
        return 0
    }

    static func == (a: AppVersion, b: AppVersion) -> Bool { compare(a, b) == 0 }
    static func < (a: AppVersion, b: AppVersion) -> Bool { compare(a, b) < 0 }

    /// Whether to offer this version as an update. `left` is the newest version the user rolled back from.
    func isUpdate(from running: AppVersion, left: AppVersion?) -> Bool {
        self > running && left.map { self > $0 } ?? true
    }
}

/// A published release with a download that Tuck can use.
struct Release: Equatable {
    let version: AppVersion
    let page: URL
    let zip: URL

    /// The first version signed with Tuck's release key. Older ones would be refused, and could not update themselves.
    private static let oldestRollback = AppVersion("0.3.0")!

    private struct Payload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let html_url: URL
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]
    }

    /// Reads GitHub's description of a release. Nil if it has no `Tuck-<version>.zip` attached.
    init?(json: Data) {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: json) else { return nil }
        self.init(payload)
    }

    /// Reads GitHub's list of releases, leaving out the ones Tuck cannot use. Nil if it is not such a list.
    static func list(json: Data) -> [Release]? {
        guard let payloads = try? JSONDecoder().decode([Payload].self, from: json) else { return nil }
        return payloads.filter { $0.draft != true && $0.prerelease != true }.compactMap { Release($0) }
    }

    /// The release to roll back to. `running` itself does not have to be in the list: it may have been withdrawn.
    static func previous(to running: AppVersion, in releases: [Release]) -> Release? {
        releases.filter { $0.version < running && $0.version >= oldestRollback }.max { $0.version < $1.version }
    }

    private init?(_ payload: Payload) {
        guard let version = AppVersion(payload.tag_name),
              let asset = payload.assets.first(where: { $0.name == "Tuck-\(version).zip" }),
              asset.browser_download_url.scheme == "https", payload.html_url.scheme == "https" else { return nil }
        self.version = version
        page = payload.html_url
        zip = asset.browser_download_url
    }
}
