import Foundation
import Testing
@testable import FormosaWeather

@MainActor
struct RequestStatisticsTests {
    private let baseTime = Date(timeIntervalSince1970: 1_798_866_000)

    @Test func aggregatesCountsCacheHitRateTrafficAndResets() {
        let stats = RequestStatistics(startedAt: baseTime)
        #expect(stats.cacheHitRate == 0)

        stats.record(RequestEvent(
            timestamp: baseTime,
            category: .tenMinuteObservation,
            datasetCode: "O-A0003-001",
            outcome: .success(statusCode: 200),
            durationMs: 320,
            bytes: 180_000
        ))
        stats.record(RequestEvent(
            timestamp: baseTime.addingTimeInterval(5),
            category: .tenMinuteObservation,
            datasetCode: "O-A0003-001",
            outcome: .cacheHit,
            durationMs: 0,
            bytes: nil
        ))
        stats.record(RequestEvent(
            timestamp: baseTime.addingTimeInterval(10),
            category: .shortForecast,
            datasetCode: "F-D0047-061",
            outcome: .timeout,
            durationMs: 15_000,
            bytes: nil
        ))

        #expect(stats.networkRequestCount == 2)
        #expect(stats.successCount == 1)
        #expect(stats.cacheHitCount == 1)
        #expect(stats.failureCount == 1)
        #expect(stats.totalBytes == 180_000)
        #expect(abs(stats.cacheHitRate - (1.0 / 3.0)) < 0.001)
        #expect(stats.categoryCounts[.tenMinuteObservation] == 1)
        #expect(stats.categoryCounts[.shortForecast] == 1)
        #expect(stats.recentRecords.first?.outcome == .timeout)

        let later = baseTime.addingTimeInterval(600)
        stats.reset(at: later)
        #expect(stats.startedAt == later)
        #expect(stats.networkRequestCount == 0)
        #expect(stats.cacheHitCount == 0)
        #expect(stats.totalBytes == 0)
        #expect(stats.recentRecords.isEmpty)
        #expect(stats.categoryCounts.isEmpty)
    }

    @Test func retainsOnlyLatestThirtyRecords() {
        let stats = RequestStatistics(startedAt: baseTime)
        for index in 0..<45 {
            stats.record(RequestEvent(
                timestamp: baseTime.addingTimeInterval(Double(index)),
                category: .weeklyForecast,
                datasetCode: "F-D0047-063",
                outcome: .success(statusCode: 200),
                durationMs: index,
                bytes: 1_024
            ))
        }
        #expect(stats.networkRequestCount == 45)
        #expect(stats.recentRecords.count == RequestStatistics.maxRecentRecords)
        #expect(stats.recentRecords.first?.durationMs == 44)
        #expect(stats.recentRecords.last?.durationMs == 15)
    }

    @Test func formatsBytesAndDurations() {
        #expect(RequestStatistics.formatBytes(0) == "0 B")
        #expect(RequestStatistics.formatBytes(512) == "512 B")
        #expect(RequestStatistics.formatBytes(186 * 1_024) == "186 KB")
        #expect(RequestStatistics.formatBytes(2 * 1_024 * 1_024) == "2.00 MB")
        #expect(RequestStatistics.formatDuration(298) == "298 ms")
        #expect(RequestStatistics.formatDuration(10_000) == "10 s")
    }
}
