import Foundation
import Testing
@testable import FormosaWeather

struct ObservationTests {
    private let now = Date(timeIntervalSince1970: 1_798_785_000) // 2027-01-01 14:30 +08:00

    @Test func choosesClosestFreshStationWithValidTemperature() throws {
        let observation = try parse([
            station("MISSING", latitude: 25.028, date: "2027-01-01T14:25:00+08:00", temperature: "-99"),
            station("STALE", latitude: 25.029, date: "2027-01-01T13:50:00+08:00", temperature: 12),
            station("FUTURE", latitude: 25.030, date: "2027-01-01T15:00:00+08:00", temperature: 14),
            station("NEAR", latitude: 25.031, date: "2027-01-01T06:25:00Z", temperature: "12.5"),
            station("FARTHER", latitude: 25.04, date: "2027-01-01T14:29:00+08:00", temperature: 12)
        ])
        #expect(observation.stationID == "NEAR")
        #expect(observation.temperature == 12.5)
        #expect(observation.date == now.addingTimeInterval(-300))
        #expect(observation.windSpeed == 0)
        #expect(observation.humidity == nil)
        #expect(observation.symbol == WeatherSymbol.unknown)
    }

    @Test func hourlyFallbackUsesItsOwnFreshnessWindow() throws {
        let stations = [
            station("TOO-FAR", latitude: 25.3, date: "2027-01-01T14:00:00+08:00", temperature: 15),
            station("HOURLY", latitude: 25.032, date: "2027-01-01T13:30:00+08:00", temperature: 0)
        ]
        let observation = try parse(stations, dataset: .hourly)
        #expect(observation.stationID == "HOURLY")
        #expect(observation.temperature == 0)
        #expect(throws: WeatherError.noObservation) {
            try parse(stations, dataset: .tenMinute)
        }
    }

    @Test func mapsWeatherDescriptionsToDistinctCloudyAndOvercastSymbols() {
        #expect(WeatherSymbol.name(for: "晴") == "sun.max")
        #expect(WeatherSymbol.name(for: "晴時多雲") == "cloud.sun")
        #expect(WeatherSymbol.name(for: "多雲時晴") == "cloud.sun")
        #expect(WeatherSymbol.name(for: "多雲") == WeatherSymbol.cloudy)
        #expect(WeatherSymbol.name(for: "多雲時陰") == WeatherSymbol.cloudy)
        #expect(WeatherSymbol.name(for: "陰") == "cloud")
        #expect(WeatherSymbol.name(for: "陰時多雲") == "cloud")
        #expect(WeatherSymbol.name(for: nil) == WeatherSymbol.unknown)
    }

    @Test func computesApparentTemperatureFromStationMetricsAndReturnsNilWhenIncomplete() throws {
        let complete = Observation(
            stationID: "466920", stationName: "臺北", date: now, distance: 1_000,
            temperature: 20.0, weather: "晴", humidity: 50, windSpeed: 2.0, dataset: .tenMinute
        )
        let apparent = try #require(complete.apparentTemperature)
        #expect(abs(apparent - 18.44) < 0.05)

        let missingHumidity = Observation(
            stationID: "466920", stationName: "臺北", date: now, distance: 1_000,
            temperature: 20.0, weather: "晴", humidity: nil, windSpeed: 2.0, dataset: .tenMinute
        )
        #expect(missingHumidity.apparentTemperature == nil)

        let missingWind = Observation(
            stationID: "466920", stationName: "臺北", date: now, distance: 1_000,
            temperature: 20.0, weather: "晴", humidity: 50, windSpeed: nil, dataset: .tenMinute
        )
        #expect(missingWind.apparentTemperature == nil)
    }

    private func parse(
        _ stations: [[String: Any]], dataset: ObservationDataset = .tenMinute
    ) throws -> Observation {
        let data = try JSONSerialization.data(withJSONObject: [
            "success": "true", "records": ["Station": stations]
        ])
        return try CWAClient.parse(data, dataset: dataset, now: now)
    }

    private func station(_ id: String, latitude: Double, date: String, temperature: Any) -> [String: Any] {
        [
            "StationId": id, "StationName": id, "ObsTime": ["DateTime": date],
            "GeoInfo": ["Coordinates": [[
                "CoordinateName": "WGS84", "StationLatitude": latitude, "StationLongitude": "121.526401"
            ]]],
            "WeatherElement": [
                "AirTemperature": temperature, "Weather": "未知現象",
                "RelativeHumidity": "-99", "WindSpeed": "0"
            ]
        ]
    }
}
