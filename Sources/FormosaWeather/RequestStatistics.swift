import Foundation

struct RequestEvent: Sendable, Equatable {
    enum Category: String, CaseIterable, Identifiable, Codable, Sendable {
        case tenMinuteObservation
        case hourlyObservation
        case shortForecast
        case weeklyForecast
        case weatherAdvisory
        case radarEcho
        case earthquake

        var id: String { rawValue }

        var title: String {
            switch self {
            case .tenMinuteObservation: "10 分鐘綜觀站"
            case .hourlyObservation: "逐時氣象站"
            case .shortForecast: "短期預報"
            case .weeklyForecast: "七日預報"
            case .weatherAdvisory: "天氣特報"
            case .radarEcho: "氣象影像"
            case .earthquake: "地震報告"
            }
        }

        var subtitle: String {
            switch self {
            case .tenMinuteObservation: "O-A0003-001"
            case .hourlyObservation: "O-A0001-001"
            case .shortForecast: "鄉鎮市區預報"
            case .weeklyForecast: "鄉鎮市區預報"
            case .weatherAdvisory: "W-C0033-002/004/005"
            case .radarEcho: "雷達 / 雨量 / 衛星"
            case .earthquake: "E-A0015 / E-A0016"
            }
        }

        var recordDisplayName: String { title }
    }

    enum Outcome: Codable, Sendable, Equatable {
        case success(statusCode: Int)
        case cacheHit
        case httpError(statusCode: Int)
        case timeout
        case offline
        case failed

        var isNetworkRequest: Bool {
            if case .cacheHit = self { return false }
            return true
        }

        var isSuccess: Bool {
            if case .success = self { return true }
            return false
        }

        var isFailure: Bool {
            switch self {
            case .httpError, .timeout, .offline, .failed: true
            case .success, .cacheHit: false
            }
        }

        var badgeText: String {
            switch self {
            case .success(let code): "\(code)"
            case .cacheHit: "快取"
            case .httpError(let code): "\(code)"
            case .timeout: "逾時"
            case .offline: "斷網"
            case .failed: "失敗"
            }
        }
    }

    let timestamp: Date
    let category: Category
    let datasetCode: String
    let outcome: Outcome
    let durationMs: Int
    let bytes: Int?
}

@MainActor
final class RequestStatistics: ObservableObject {
    enum Scope: String, CaseIterable, Identifiable {
        case session
        case today

        var id: String { rawValue }

        var title: String {
            switch self {
            case .session: "本次啟動"
            case .today: "今日"
            }
        }
    }

    struct Record: Identifiable, Codable, Sendable, Equatable {
        let id: UUID
        let timestamp: Date
        let category: RequestEvent.Category
        let datasetCode: String
        let outcome: RequestEvent.Outcome
        let durationMs: Int
        let bytes: Int?

        init(
            id: UUID = UUID(),
            timestamp: Date,
            category: RequestEvent.Category,
            datasetCode: String,
            outcome: RequestEvent.Outcome,
            durationMs: Int,
            bytes: Int?
        ) {
            self.id = id
            self.timestamp = timestamp
            self.category = category
            self.datasetCode = datasetCode
            self.outcome = outcome
            self.durationMs = durationMs
            self.bytes = bytes
        }
    }

    struct Bucket: Codable, Sendable, Equatable {
        var networkRequestCount = 0
        var successCount = 0
        var cacheHitCount = 0
        var failureCount = 0
        var totalBytes = 0
        var categoryCounts: [RequestEvent.Category: Int] = [:]
        var recentRecords: [Record] = []

        var cacheHitRate: Double {
            let total = networkRequestCount + cacheHitCount
            guard total > 0 else { return 0 }
            return Double(cacheHitCount) / Double(total)
        }

        mutating func append(_ event: RequestEvent, maxRecords: Int) {
            if event.outcome.isNetworkRequest {
                networkRequestCount += 1
                categoryCounts[event.category, default: 0] += 1
            }
            if event.outcome.isSuccess {
                successCount += 1
            } else if event.outcome == .cacheHit {
                cacheHitCount += 1
            } else if event.outcome.isFailure {
                failureCount += 1
            }
            if let bytes = event.bytes, bytes > 0 {
                totalBytes += bytes
            }

            let entry = Record(
                timestamp: event.timestamp,
                category: event.category,
                datasetCode: event.datasetCode,
                outcome: event.outcome,
                durationMs: max(0, event.durationMs),
                bytes: event.bytes
            )
            recentRecords.insert(entry, at: 0)
            if recentRecords.count > maxRecords {
                recentRecords.removeLast(recentRecords.count - maxRecords)
            }
        }
    }

    private struct DailySnapshot: Codable {
        let dayKey: String
        let bucket: Bucket
    }

    static let maxRecentRecords = 30
    private static let dailyStorageKey = "requestStatistics.daily.v1"

    private let defaults: UserDefaults?
    private var todayKey: String

    @Published private(set) var startedAt: Date
    @Published private(set) var session = Bucket()
    @Published private(set) var today = Bucket()

    init(startedAt: Date = .now, defaults: UserDefaults? = .standard) {
        self.startedAt = startedAt
        self.defaults = defaults
        let currentDayKey = Self.taipeiDayKey(for: startedAt)
        self.todayKey = currentDayKey
        if let defaults, let snapshot = Self.loadDailySnapshot(from: defaults), snapshot.dayKey == currentDayKey {
            self.today = snapshot.bucket
        }
    }

    // Convenience accessors for session scope
    var networkRequestCount: Int { session.networkRequestCount }
    var successCount: Int { session.successCount }
    var cacheHitCount: Int { session.cacheHitCount }
    var failureCount: Int { session.failureCount }
    var totalBytes: Int { session.totalBytes }
    var cacheHitRate: Double { session.cacheHitRate }
    var categoryCounts: [RequestEvent.Category: Int] { session.categoryCounts }
    var recentRecords: [Record] { session.recentRecords }

    func bucket(for scope: Scope, at now: Date = .now) -> Bucket {
        switch scope {
        case .session:
            return session
        case .today:
            return Self.taipeiDayKey(for: now) == todayKey ? today : Bucket()
        }
    }

    func todayNetworkRequestCount(at now: Date = .now) -> Int {
        bucket(for: .today, at: now).networkRequestCount
    }

    func record(_ event: RequestEvent) {
        rolloverDailyIfNeeded(at: event.timestamp)
        session.append(event, maxRecords: Self.maxRecentRecords)
        today.append(event, maxRecords: Self.maxRecentRecords)
        persistDaily()
    }

    func reset(scope: Scope = .session, at now: Date = .now) {
        switch scope {
        case .session:
            startedAt = now
            session = Bucket()
        case .today:
            todayKey = Self.taipeiDayKey(for: now)
            today = Bucket()
            persistDaily()
        }
    }

    private func rolloverDailyIfNeeded(at date: Date) {
        let key = Self.taipeiDayKey(for: date)
        guard key != todayKey else { return }
        todayKey = key
        today = Bucket()
    }

    private func persistDaily() {
        guard let defaults else { return }
        let snapshot = DailySnapshot(dayKey: todayKey, bucket: today)
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Self.dailyStorageKey)
        }
    }

    private static func loadDailySnapshot(from defaults: UserDefaults) -> DailySnapshot? {
        guard let data = defaults.data(forKey: dailyStorageKey) else { return nil }
        return try? JSONDecoder().decode(DailySnapshot.self, from: data)
    }

    static func taipeiDayKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func formatBytes(_ bytes: Int) -> String {
        guard bytes > 0 else { return "0 B" }
        if bytes < 1_024 {
            return "\(bytes) B"
        }
        let kilobytes = Double(bytes) / 1_024.0
        if kilobytes < 1_024 {
            return "\(kilobytes.formatted(.number.precision(.fractionLength(kilobytes >= 100 ? 0 : 1)))) KB"
        }
        let megabytes = kilobytes / 1_024.0
        return "\(megabytes.formatted(.number.precision(.fractionLength(2)))) MB"
    }

    static func formatDuration(_ ms: Int) -> String {
        if ms >= 1_000 {
            let seconds = Double(ms) / 1_000.0
            return "\(seconds.formatted(.number.precision(.fractionLength(seconds >= 10 ? 0 : 1)))) s"
        }
        return "\(ms) ms"
    }
}
