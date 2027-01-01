import Foundation
import Testing
@testable import FormosaWeather

struct ForecastTests {
    @Test func readsOfficialTemperaturesAndLeavesGapsInTheChart() throws {
        let data = Data("""
        {"success":"true","records":{"Locations":[{"Location":[
          {"Geocode":"63000030","WeatherElement":[{"ElementName":"溫度","Time":[
            {"DataTime":"2027-01-02T04:00:00+08:00","ElementValue":[{"Temperature":16}]},
            {"DataTime":"2027-01-01T23:00:00+08:00","ElementValue":[{"Temperature":"14"}]},
            {"DataTime":"2027-01-02T00:00:00+08:00","ElementValue":[{"Temperature":"-99"}]},
            {"DataTime":"2027-01-02T01:00:00+08:00","ElementValue":[{"Temperature":"15"}]},
            {"DataTime":"2027-01-01T22:00:00+08:00","ElementValue":[{"Temperature":"13"}]}
          ]}]}
        ]}]}}
        """.utf8)

        let forecast = try CWAClient.parseShortForecast(data, geocode: "63000030")
        let start = try #require(ISO8601DateFormatter().date(from: "2027-01-01T22:00:00+08:00"))
        let segments = forecast.temperatureSegments(from: start, through: start.addingTimeInterval(6 * 3_600))
        #expect(segments.map { $0.compactMap(\.celsius) } == [[13, 14], [15], [16]])
        #expect(throws: WeatherError.noForecast) {
            try CWAClient.parseShortForecast(data, geocode: "63000040")
        }
    }

    @Test func keepsRainIntervalsAcrossMidnightAndPreservesZeroAndMissing() throws {
        let data = Data("""
        {"success":"true","records":{"Locations":[{"Location":[
          {"Geocode":"63000030","WeatherElement":[{"ElementName":"3小時降雨機率","Time":[
            {"StartTime":"2027-01-01T21:00:00+08:00","EndTime":"2027-01-02T00:00:00+08:00","ElementValue":[{"ProbabilityOfPrecipitation":"0"}]},
            {"StartTime":"2027-01-02T00:00:00+08:00","EndTime":"2027-01-02T03:00:00+08:00","ElementValue":[{"ProbabilityOfPrecipitation":"-99"}]},
            {"StartTime":"2027-01-02T03:00:00+08:00","EndTime":"2027-01-02T06:00:00+08:00","ElementValue":[{"ProbabilityOfPrecipitation":"45"}]}
          ]}]}
        ]}]}}
        """.utf8)
        let forecast = try CWAClient.parseShortForecast(data, geocode: "63000030")
        let clock = ISO8601DateFormatter()
        let start = try #require(clock.date(from: "2027-01-01T22:00:00+08:00"))
        let end = try #require(clock.date(from: "2027-01-02T03:00:00+08:00"))
        let intervals = forecast.rainIntervals(from: start, through: end)
        #expect(intervals.map(\.percent) == [0, nil])
        #expect(intervals.first.map { WeatherTime.hour($0.start) } == "21:00")
        #expect(intervals.first.map { WeatherTime.hour($0.end) } == "00:00")
        #expect(forecast.temperatures.isEmpty)
    }

    @Test @MainActor func shortTimelineIncludesTaipeiMidnightAcrossTheNewYear() throws {
        let clock = ISO8601DateFormatter()
        let start = try #require(clock.date(from: "2026-12-31T20:15:00+08:00"))
        let end = start.addingTimeInterval(12 * 3_600)
        let ticks = ForecastPanel.timeTicks(from: start, through: end, step: 3)
        #expect(ticks.map(WeatherTime.hour) == ["21:00", "00:00", "03:00", "06:00"])
        #expect(WeatherTime.calendar.component(.year, from: ticks[1]) == 2027)
    }

    @Test func forecastRefreshUsesTaipeiPublicationTimes() throws {
        let clock = ISO8601DateFormatter()
        let before = try #require(clock.date(from: "2027-01-01T11:39:00+08:00"))
        let atRefresh = try #require(clock.date(from: "2027-01-01T11:40:00+08:00"))
        let nextRefresh = try #require(clock.date(from: "2027-01-01T17:40:00+08:00"))
        #expect(WeatherTime.nextForecastRefresh(after: before) == atRefresh)
        #expect(WeatherTime.nextForecastRefresh(after: atRefresh) == nextRefresh)
    }

    @Test func selectedDayConnectsThreeHourStepsAndLeavesPastOrOutOfRangeEmpty() throws {
        let clock = ISO8601DateFormatter()
        let today = try #require(clock.date(from: "2027-01-01T19:00:00+08:00"))
        let tomorrow = try #require(clock.date(from: "2027-01-02T00:00:00+08:00"))
        let dayFour = try #require(clock.date(from: "2027-01-04T00:00:00+08:00"))

        let forecast = ShortForecast(
            temperatures: [
                .init(date: try #require(clock.date(from: "2027-01-01T20:00:00+08:00")), celsius: 14),
                .init(date: try #require(clock.date(from: "2027-01-01T21:00:00+08:00")), celsius: 13),
                .init(date: try #require(clock.date(from: "2027-01-02T00:00:00+08:00")), celsius: 12),
                .init(date: try #require(clock.date(from: "2027-01-02T03:00:00+08:00")), celsius: 11),
                .init(date: try #require(clock.date(from: "2027-01-02T06:00:00+08:00")), celsius: nil),
                .init(date: try #require(clock.date(from: "2027-01-02T09:00:00+08:00")), celsius: 15),
                .init(date: try #require(clock.date(from: "2027-01-02T12:00:00+08:00")), celsius: 18)
            ],
            rain: []
        )

        let todaySegments = forecast.dayTemperatureSegments(for: today)
        #expect(todaySegments.map { $0.compactMap(\.celsius) } == [[14, 13, 12]])

        let tomorrowSegments = forecast.dayTemperatureSegments(for: tomorrow)
        #expect(tomorrowSegments.map { $0.compactMap(\.celsius) } == [[12, 11], [15, 18]])

        #expect(forecast.hasCoverage(on: tomorrow))
        #expect(!forecast.hasCoverage(on: dayFour))
    }

    @Test @MainActor func nearestTemperatureMatchesClosestPointWithinGapLimit() throws {
        let clock = ISO8601DateFormatter()
        let p1 = ForecastTemperature(date: try #require(clock.date(from: "2027-01-01T19:00:00+08:00")), celsius: 14)
        let p2 = ForecastTemperature(date: try #require(clock.date(from: "2027-01-01T20:00:00+08:00")), celsius: 13)
        let p3 = ForecastTemperature(date: try #require(clock.date(from: "2027-01-01T23:00:00+08:00")), celsius: 12)

        let targetNearP2 = try #require(clock.date(from: "2027-01-01T19:40:00+08:00"))
        #expect(ForecastPanel.nearestTemperature(to: targetNearP2, in: [p1, p2, p3])?.celsius == 13)

        let targetFarPast = try #require(clock.date(from: "2027-01-01T10:00:00+08:00"))
        #expect(ForecastPanel.nearestTemperature(to: targetFarPast, in: [p1, p2, p3]) == nil)
    }

    @Test func parsesApparentTemperaturesAndSplitsOnMissingValues() throws {
        let data = Data("""
        {"success":"true","records":{"Locations":[{"Location":[
          {"Geocode":"63000030","WeatherElement":[
            {"ElementName":"溫度","Time":[
              {"DataTime":"2027-01-01T18:00:00+08:00","ElementValue":[{"Temperature":"14"}]}
            ]},
            {"ElementName":"體感溫度","Time":[
              {"DataTime":"2027-01-01T18:00:00+08:00","ElementValue":[{"ApparentTemperature":"11"}]},
              {"DataTime":"2027-01-01T21:00:00+08:00","ElementValue":[{"ApparentTemperature":"10"}]},
              {"DataTime":"2027-01-02T00:00:00+08:00","ElementValue":[{"ApparentTemperature":"-99"}]},
              {"DataTime":"2027-01-02T03:00:00+08:00","ElementValue":[{"ApparentTemperature":"9"}]}
            ]}
          ]}
        ]}]}}
        """.utf8)

        let forecast = try CWAClient.parseShortForecast(data, geocode: "63000030")
        let clock = ISO8601DateFormatter()
        let start = try #require(clock.date(from: "2027-01-01T18:00:00+08:00"))
        let end = try #require(clock.date(from: "2027-01-02T06:00:00+08:00"))
        let segments = forecast.apparentTemperatureSegments(from: start, through: end)
        #expect(segments.map { $0.compactMap(\.celsius) } == [[11, 10], [9]])
    }

    @Test func computesDailyPeakRainFromShortForecastIntervals() throws {
        let clock = ISO8601DateFormatter()
        let day = try #require(clock.date(from: "2027-01-05T00:00:00+08:00"))
        let nextDay = try #require(clock.date(from: "2027-01-06T00:00:00+08:00"))
        let forecast = ShortForecast(
            temperatures: [],
            rain: [
                .init(
                    start: try #require(clock.date(from: "2027-01-05T00:00:00+08:00")),
                    end: try #require(clock.date(from: "2027-01-05T03:00:00+08:00")),
                    percent: 10
                ),
                .init(
                    start: try #require(clock.date(from: "2027-01-05T12:00:00+08:00")),
                    end: try #require(clock.date(from: "2027-01-05T15:00:00+08:00")),
                    percent: 20
                ),
                .init(
                    start: try #require(clock.date(from: "2027-01-05T15:00:00+08:00")),
                    end: try #require(clock.date(from: "2027-01-05T18:00:00+08:00")),
                    percent: nil
                )
            ]
        )
        #expect(forecast.dayPeakRain(for: day) == 20)
        #expect(forecast.dayPeakRain(for: nextDay) == nil)
    }
}
