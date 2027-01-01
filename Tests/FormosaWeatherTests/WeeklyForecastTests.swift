import Foundation
import Testing
@testable import FormosaWeather

struct WeeklyForecastTests {
    @Test func groupsTaipeiDayAndOvernightPeriodsWithoutInventingRain() throws {
        let previous = ["2026-12-31T18:00:00+08:00", "2027-01-01T06:00:00+08:00"]
        let firstNight = ["2027-01-01T18:00:00+08:00", "2027-01-02T06:00:00+08:00"]
        let nextDay = ["2027-01-02T06:00:00+08:00", "2027-01-02T18:00:00+08:00"]
        let nextNight = ["2027-01-02T18:00:00+08:00", "2027-01-03T06:00:00+08:00"]

        func value(_ times: [String], _ field: String, _ value: String) -> [String: Any] {
            ["StartTime": times[0], "EndTime": times[1], "ElementValue": [[field: value]]]
        }
        let elements: [[String: Any]] = [
            ["ElementName": "最高溫度", "Time": [
                value(previous, "MaxTemperature", "40"), value(firstNight, "MaxTemperature", "13"),
                value(nextDay, "MaxTemperature", "20"), value(nextNight, "MaxTemperature", "18")
            ]],
            ["ElementName": "最低溫度", "Time": [
                value(previous, "MinTemperature", "-5"), value(firstNight, "MinTemperature", "12"),
                value(nextDay, "MinTemperature", "16"), value(nextNight, "MinTemperature", "14")
            ]],
            ["ElementName": "12小時降雨機率", "Time": [
                value(firstNight, "ProbabilityOfPrecipitation", "-"), value(nextDay, "ProbabilityOfPrecipitation", "0"),
                value(nextNight, "ProbabilityOfPrecipitation", "60")
            ]],
            ["ElementName": "天氣現象", "Time": [
                value(firstNight, "Weather", "陰"), value(nextDay, "Weather", "晴"), value(nextNight, "Weather", "短暫雨")
            ]]
        ]
        let data = try JSONSerialization.data(withJSONObject: [
            "success": "true", "records": ["Locations": [["Location": [["Geocode": "63000030", "WeatherElement": elements]]]]]
        ])
        let forecast = try CWAClient.parseWeeklyForecast(data, geocode: "63000030")
        let now = try #require(ISO8601DateFormatter().date(from: "2027-01-01T01:00:00+08:00"))
        let displayed = forecast.days(startingAt: now)
        #expect(displayed.count == 7)
        #expect(displayed[0].high == 13 && displayed[0].low == 12 && displayed[0].weather == "陰")
        #expect(displayed[0].peakRain == nil)
        #expect(displayed[1].high == 20 && displayed[1].low == 14 && displayed[1].weather == "晴")
        #expect(displayed[1].peakRain == 60)
        #expect(displayed[1].periods.count == 2)
        #expect(displayed[1].periods.map(\.weather) == ["晴", "短暫雨"])
        #expect(forecast.day(for: displayed[1].date)?.periods.map(\.rain) == [0, 60])
        #expect(!displayed[2].hasCoverage)
        #expect(throws: WeatherError.noForecast) {
            try CWAClient.parseWeeklyForecast(data, geocode: "63000031")
        }
    }

    @Test func preservesZeroAndDropsIntervalsOutsideTheirForecastDay() throws {
        let clock = ISO8601DateFormatter()
        let start = try #require(clock.date(from: "2027-01-01T18:00:00+08:00"))
        let end = try #require(clock.date(from: "2027-01-02T06:00:00+08:00"))
        let invalidEnd = end.addingTimeInterval(3_600)
        let forecast = WeeklyForecast(periods: [
            .init(start: start, end: end, rain: 0),
            .init(start: start.addingTimeInterval(-3_600), end: invalidEnd, high: 99, rain: 100)
        ])
        let day = try #require(forecast.days(startingAt: start).first)
        #expect(day.peakRain == 0)
        #expect(day.high == nil)
    }
}
