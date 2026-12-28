import Foundation

/// The parts of GitHub's "latest release" response needed to offer an update.
public struct AppRelease: Decodable, Sendable {
    public struct Asset: Decodable, Sendable {
        public let name: String
        public let browser_download_url: URL
        public let digest: String?
    }
    public let tag_name: String
    public let assets: [Asset]

    public var version: String { tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name }

    /// The disk image and its SHA-256, only if both are present and the image is served by GitHub.
    public var diskImage: (url: URL, sha256: String)? {
        guard let asset = assets.first(where: { $0.name == "Worklight-\(version).dmg" }),
              asset.browser_download_url.scheme == "https",
              asset.browser_download_url.host == "github.com",
              let digest = asset.digest, digest.hasPrefix("sha256:") else { return nil }
        let hash = digest.dropFirst("sha256:".count).lowercased()
        guard hash.count == 64 else { return nil }
        return (asset.browser_download_url, hash)
    }

    public func isNewer(than current: String) -> Bool {
        guard let new = Self.components(version), let old = Self.components(current) else { return false }
        for i in 0..<max(new.count, old.count) {
            let a = i < new.count ? new[i] : 0, b = i < old.count ? old[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func components(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.contains(where: { $0 == nil }) ? nil : parts.compactMap { $0 }
    }
}
