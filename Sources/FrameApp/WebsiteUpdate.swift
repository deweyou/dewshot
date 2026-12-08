import Foundation
import FrameCore

struct WebsiteReleaseVersion: Comparable {
    let version: String
    let build: Int
    private let components: [Int]
    var displayName: String { "\(version) (\(build))" }

    init?(version: String, build: Int) {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        guard parts.count == 3, numbers.count == 3,
              zip(parts, numbers).allSatisfy({ $0.1 >= 0 && $0.0 == String($0.1) }), build > 0 else {
            return nil
        }
        self.version = version
        self.build = build
        components = numbers
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.components == rhs.components {
            return lhs.build < rhs.build
        }
        return lhs.components.lexicographicallyPrecedes(rhs.components)
    }
}

enum WebsiteUpdateResult: Equatable {
    case current
    case available(WebsiteReleaseVersion)
    case noPublishedRelease
}

enum WebsiteUpdate {
    static let manifestURL = URL(string: "https://dewshot.deweyou.me/updates/latest.json")!
    private static let session = URLSession(configuration: .ephemeral)

    static func installedVersion(bundle: Bundle = .main) -> WebsiteReleaseVersion? {
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? FrameVersion.shortVersion
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? FrameVersion.build
        guard let buildNumber = Int(build) else { return nil }
        return WebsiteReleaseVersion(version: version, build: buildNumber)
    }

    static func check() async throws -> WebsiteUpdateResult {
        guard let installed = installedVersion() else {
            throw URLError(.cannotDecodeContentData)
        }
        let request = URLRequest(url: manifestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme == manifestURL.scheme, http.url?.host == manifestURL.host else {
            throw URLError(.badServerResponse)
        }
        return try evaluate(data, installed: installed)
    }

    static func evaluate(_ data: Data, installed: WebsiteReleaseVersion) throws -> WebsiteUpdateResult {
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        guard let release = manifest.release else { return .noPublishedRelease }
        guard let newest = WebsiteReleaseVersion(version: release.version, build: release.build),
              let download = URL(string: release.downloadURL), download.scheme == "https",
              download.host != nil, download.user == nil, download.password == nil else {
            throw URLError(.cannotDecodeContentData)
        }
        return installed < newest ? .available(newest) : .current
    }

    private struct Manifest: Decodable {
        let release: Release?

        private enum CodingKeys: String, CodingKey { case release }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            release = try values.decode(Release?.self, forKey: .release)
        }
    }

    private struct Release: Decodable {
        let version: String
        let build: Int
        let downloadURL: String
    }
}
