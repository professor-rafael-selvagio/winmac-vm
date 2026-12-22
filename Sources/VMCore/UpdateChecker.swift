import CryptoKit
import Foundation

public struct AppReleaseInfo: Sendable, Equatable {
    public let version: String
    public let tagName: String
    public let title: String
    public let releaseNotes: String
    public let releasePageURL: URL
    public let dmgDownloadURL: URL?
    public let sha256DownloadURL: URL?

    public init(
        version: String,
        tagName: String,
        title: String,
        releaseNotes: String,
        releasePageURL: URL,
        dmgDownloadURL: URL?,
        sha256DownloadURL: URL? = nil
    ) {
        self.version = version
        self.tagName = tagName
        self.title = title
        self.releaseNotes = releaseNotes
        self.releasePageURL = releasePageURL
        self.dmgDownloadURL = dmgDownloadURL
        self.sha256DownloadURL = sha256DownloadURL
    }
}

public enum UpdateCheckResult: Sendable, Equatable {
    case upToDate(currentVersion: String)
    case updateAvailable(currentVersion: String, latest: AppReleaseInfo)
}

public enum UpdateCheckerError: Error, LocalizedError, Sendable {
    case invalidResponse
    case httpStatus(Int)
    case invalidPayload

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Resposta inválida ao consultar atualizações no GitHub."
        case .httpStatus(let code):
            return "GitHub retornou HTTP \(code) ao verificar atualizações."
        case .invalidPayload:
            return "Não foi possível interpretar os dados da última versão no GitHub."
        }
    }
}

public struct UpdateChecker: Sendable {
    public static let latestReleaseAPIURL = URL(
        string: "https://api.github.com/repos/professor-rafael-selvagio/winmac-vm/releases/latest"
    )!
    public static let fallbackVersion = "1.2.0"

    public init() {}

    public static func currentAppVersion(bundle: Bundle = .main) -> String {
        if let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !short.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return normalizeVersion(short)
        }
        return fallbackVersion
    }

    public static func normalizeVersion(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        return trimmed
    }

    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let lhs = numericComponents(of: candidate)
        let rhs = numericComponents(of: current)
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let leftVal = index < lhs.count ? lhs[index] : 0
            let rightVal = index < rhs.count ? rhs[index] : 0
            if leftVal != rightVal {
                return leftVal > rightVal
            }
        }
        return false
    }

    private static func numericComponents(of version: String) -> [Int] {
        let clean = normalizeVersion(version)
            .split(separator: "-", maxSplits: 1)
            .first
            .map(String.init) ?? ""
        return clean.split(separator: ".").map { Int($0) ?? 0 }
    }

    public static func parseLatestReleaseJSON(_ data: Data) throws -> AppReleaseInfo {
        struct GitHubAsset: Decodable {
            let name: String
            let browser_download_url: String
        }
        struct GitHubRelease: Decodable {
            let tag_name: String
            let name: String?
            let body: String?
            let html_url: String
            let assets: [GitHubAsset]?
        }

        let decoder = JSONDecoder()
        guard let release = try? decoder.decode(GitHubRelease.self, from: data),
              let pageURL = URL(string: release.html_url) else {
            throw UpdateCheckerError.invalidPayload
        }

        let dmgAssetURL = release.assets?
            .first(where: { $0.name.lowercased().hasSuffix(".dmg") })
            .flatMap { URL(string: $0.browser_download_url) }

        let sha256AssetURL = (release.assets?
            .first(where: { $0.name.lowercased().hasSuffix(".dmg.sha256") })
            ?? release.assets?.first(where: { $0.name.lowercased().hasSuffix(".sha256") }))
            .flatMap { URL(string: $0.browser_download_url) }

        let normalized = normalizeVersion(release.tag_name)
        return AppReleaseInfo(
            version: normalized,
            tagName: release.tag_name,
            title: (release.name?.isEmpty == false ? release.name! : "WinMac VM \(release.tag_name)"),
            releaseNotes: release.body ?? "",
            releasePageURL: pageURL,
            dmgDownloadURL: dmgAssetURL,
            sha256DownloadURL: sha256AssetURL
        )
    }

    public static func computeSHA256(for fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        let chunkSize = 65_536
        while true {
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty {
                break
            }
            hasher.update(data: chunk)
        }

        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func parseSHA256Checksum(_ content: String) -> String? {
        let hexChars = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
        for token in content.components(separatedBy: .whitespacesAndNewlines) where token.count == 64 {
            if token.unicodeScalars.allSatisfy({ hexChars.contains($0) }) {
                return token.lowercased()
            }
        }
        return nil
    }

    public static func verifySHA256(of fileURL: URL, expectedHex: String) throws -> Bool {
        let normalizedExpected = expectedHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalizedExpected.count == 64 else { return false }
        let actualHex = try computeSHA256(for: fileURL)
        return actualHex == normalizedExpected
    }

    public func checkForUpdates(
        currentVersion: String = UpdateChecker.currentAppVersion(),
        endpoint: URL = UpdateChecker.latestReleaseAPIURL
    ) async throws -> UpdateCheckResult {
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 12
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("WinMacVM/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateCheckerError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw UpdateCheckerError.httpStatus(http.statusCode)
        }

        let latest = try Self.parseLatestReleaseJSON(data)
        if Self.isVersion(latest.version, newerThan: currentVersion) {
            return .updateAvailable(currentVersion: currentVersion, latest: latest)
        }
        return .upToDate(currentVersion: currentVersion)
    }
}
