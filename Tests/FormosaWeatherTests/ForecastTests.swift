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

    @Test func forecastRefreshUsesTaipeiPublicationTimes() throws {
        let clock = ISO8601DateFormatter()
        let before = try #require(clock.date(from: "2027-01-01T11:39:00+08:00"))
        let atRefresh = try #require(clock.date(from: "2027-01-01T11:40:00+08:00"))
        let nextRefresh = try #require(clock.date(from: "2027-01-01T17:40:00+08:00"))
        #expect(WeatherTime.nextForecastRefresh(after: before) == atRefresh)
        #expect(WeatherTime.nextForecastRefresh(after: atRefresh) == nextRefresh)
    }
}
