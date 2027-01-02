import Foundation

struct RequestEvent: Sendable, Equatable {
    enum Category: String, CaseIterable, Identifiable, Sendable {
        case tenMinuteObservation
        case hourlyObservation
        case shortForecast
        case weeklyForecast

        var id: String { rawValue }

        var title: String {
            switch self {
            case .tenMinuteObservation: "10 分鐘綜觀站"
            case .hourlyObservation: "逐時氣象站"
            case .shortForecast: "短期預報"
            case .weeklyForecast: "七日預報"
            }
        }

        var subtitle: String {
            switch self {
            case .tenMinuteObservation: "O-A0003-001"
            case .hourlyObservation: "O-A0001-001"
            case .shortForecast: "鄉鎮市區預報"
            case .weeklyForecast: "鄉鎮市區預報"
            }
        }

        var recordDisplayName: String { title }
    }

    enum Outcome: Sendable, Equatable {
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
    struct Record: Identifiable, Sendable, Equatable {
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

    static let maxRecentRecords = 30

    @Published private(set) var startedAt: Date
    @Published private(set) var networkRequestCount = 0
    @Published private(set) var successCount = 0
    @Published private(set) var cacheHitCount = 0
    @Published private(set) var failureCount = 0
    @Published private(set) var totalBytes = 0
    @Published private(set) var categoryCounts: [RequestEvent.Category: Int] = [:]
    @Published private(set) var recentRecords: [Record] = []

    init(startedAt: Date = .now) {
        self.startedAt = startedAt
    }

    var cacheHitRate: Double {
        let total = networkRequestCount + cacheHitCount
        guard total > 0 else { return 0 }
        return Double(cacheHitCount) / Double(total)
    }

    func record(_ event: RequestEvent) {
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
        if recentRecords.count > Self.maxRecentRecords {
            recentRecords.removeLast(recentRecords.count - Self.maxRecentRecords)
        }
    }

    func reset(at now: Date = .now) {
        startedAt = now
        networkRequestCount = 0
        successCount = 0
        cacheHitCount = 0
        failureCount = 0
        totalBytes = 0
        categoryCounts.removeAll()
        recentRecords.removeAll()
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
