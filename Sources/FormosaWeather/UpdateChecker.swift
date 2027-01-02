import Foundation

struct AppVersion: Comparable, Equatable, Sendable {
    let components: [Int]

    init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
            ? String(trimmed.dropFirst())
            : trimmed
        let mainPart = stripped.split(separator: "-", maxSplits: 1).first.map(String.init) ?? ""
        let parts = mainPart.split(separator: ".")
        guard !parts.isEmpty else { return nil }
        var values: [Int] = []
        values.reserveCapacity(parts.count)
        for part in parts {
            guard let number = Int(part), number >= 0 else { return nil }
            values.append(number)
        }
        self.components = values
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        return false
    }

    static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }
}

struct UpdateRelease: Equatable, Sendable {
    let tagName: String
    let version: AppVersion
    let url: URL
}

enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate
    case available(UpdateRelease)
    case failed(String)
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let latestReleaseEndpoint = URL(string: "https://api.github.com/repos/bingxyz/formosa-weather/releases/latest")!
    static let releasesPageURL = URL(string: "https://github.com/bingxyz/formosa-weather/releases")!
    private static let autoCheckKey = "automaticallyChecksForUpdates"

    @Published private(set) var status: UpdateStatus = .idle
    @Published var automaticallyChecksForUpdates: Bool {
        didSet {
            defaults.set(automaticallyChecksForUpdates, forKey: Self.autoCheckKey)
            if !automaticallyChecksForUpdates {
                checkTask?.cancel()
                checkTask = nil
                status = .idle
            } else if !oldValue {
                checkForUpdates(userInitiated: false)
            }
        }
    }

    let currentVersionString: String
    let currentVersion: AppVersion?
    private let defaults: UserDefaults
    private var checkTask: Task<Void, Never>?

    var availableRelease: UpdateRelease? {
        guard automaticallyChecksForUpdates else { return nil }
        if case let .available(release) = status { return release }
        return nil
    }

    init(
        currentVersionString: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0",
        defaults: UserDefaults = .standard
    ) {
        self.currentVersionString = currentVersionString
        self.currentVersion = AppVersion(currentVersionString)
        self.defaults = defaults
        self.automaticallyChecksForUpdates = defaults.object(forKey: Self.autoCheckKey) as? Bool ?? true
    }

    func checkForUpdates(userInitiated: Bool, completion: (@MainActor (UpdateStatus) -> Void)? = nil) {
        guard userInitiated || automaticallyChecksForUpdates else { return }
        guard status != .checking else { return }
        let previousAvailable = availableRelease
        status = .checking

        checkTask?.cancel()
        checkTask = Task {
            let result = await fetchLatestStatus(userInitiated: userInitiated, previousAvailable: previousAvailable)
            guard !Task.isCancelled else { return }
            if !userInitiated && !self.automaticallyChecksForUpdates {
                self.status = .idle
                return
            }
            self.status = result
            completion?(result)
        }
    }

    private func fetchLatestStatus(userInitiated: Bool, previousAvailable: UpdateRelease?) async -> UpdateStatus {
        var request = URLRequest(url: Self.latestReleaseEndpoint)
        request.timeoutInterval = 10
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("FormosaWeather/\(currentVersionString)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return fallbackStatus(userInitiated: userInitiated, previousAvailable: previousAvailable, message: "無法連線至 GitHub。")
            }
            guard http.statusCode == 200 else {
                let message = http.statusCode == 404
                    ? "找不到公開的發布版本。"
                    : "檢查更新失敗（HTTP \(http.statusCode)）。"
                return fallbackStatus(userInitiated: userInitiated, previousAvailable: previousAvailable, message: message)
            }
            guard let release = Self.parseLatestRelease(data) else {
                return fallbackStatus(userInitiated: userInitiated, previousAvailable: previousAvailable, message: "無法解析版本資訊。")
            }
            if let currentVersion, release.version > currentVersion {
                return .available(release)
            }
            return userInitiated ? .upToDate : .idle
        } catch {
            return fallbackStatus(userInitiated: userInitiated, previousAvailable: previousAvailable, message: "無法連線至 GitHub，請稍後再試。")
        }
    }

    private func fallbackStatus(userInitiated: Bool, previousAvailable: UpdateRelease?, message: String) -> UpdateStatus {
        if userInitiated { return .failed(message) }
        if let previousAvailable { return .available(previousAvailable) }
        return .idle
    }

    static func parseLatestRelease(_ data: Data) -> UpdateRelease? {
        guard let payload = try? JSONDecoder().decode(GitHubReleasePayload.self, from: data),
              !payload.draft,
              let version = AppVersion(payload.tagName),
              let url = URL(string: payload.htmlURL),
              url.scheme == "https" else {
            return nil
        }
        return UpdateRelease(tagName: payload.tagName, version: version, url: url)
    }
}

private struct GitHubReleasePayload: Decodable {
    let tagName: String
    let htmlURL: String
    let draft: Bool

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case draft
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tagName = try container.decode(String.self, forKey: .tagName)
        htmlURL = try container.decode(String.self, forKey: .htmlURL)
        draft = try container.decodeIfPresent(Bool.self, forKey: .draft) ?? false
    }
}
