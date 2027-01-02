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

    @Test func parsesExtendedStationMetricsAndFiltersSentinels() throws {
        let richStation: [String: Any] = [
            "StationId": "466920",
            "StationName": "臺北",
            "ObsTime": ["DateTime": "2027-01-01T14:25:00+08:00"],
            "GeoInfo": ["Coordinates": [[
                "CoordinateName": "WGS84", "StationLatitude": 25.03, "StationLongitude": 121.526401
            ]]],
            "WeatherElement": [
                "AirTemperature": 18.4,
                "Weather": "多雲有雨",
                "RelativeHumidity": 82,
                "WindSpeed": 3.5,
                "WindDirection": 45,
                "GustInfo": ["PeakGustSpeed": 8.2],
                "Now": ["Precipitation": 12.5],
                "DailyExtreme": [
                    "DailyHigh": [
                        "TemperatureInfo": [
                            "AirTemperature": 21.3,
                            "Occurred_at": ["DateTime": "2027-01-01T12:10:00+08:00"]
                        ]
                    ],
                    "DailyLow": [
                        "TemperatureInfo": [
                            "AirTemperature": 14.8,
                            "Occurred_at": ["DateTime": "2027-01-01T05:20:00+08:00"]
                        ]
                    ]
                ],
                "UVIndex": 6.2
            ]
        ]

        let observation = try parse([richStation])
        #expect(observation.windDirection == 45)
        #expect(observation.windDirectionLabel == "東北")
        #expect(observation.gustSpeed == 8.2)
        #expect(observation.precipitation == .amount(12.5))
        #expect(observation.precipitation?.hasRainfall == true)
        #expect(observation.dailyHigh?.temperature == 21.3)
        #expect(observation.dailyHigh?.occurredAt != nil)
        #expect(observation.dailyLow?.temperature == 14.8)
        #expect(observation.uvIndex == 6.2)
        #expect(observation.uvLevel == "高量")

        let traceAndSentinelStation: [String: Any] = [
            "StationId": "466920",
            "StationName": "臺北",
            "ObsTime": ["DateTime": "2027-01-01T14:25:00+08:00"],
            "GeoInfo": ["Coordinates": [[
                "CoordinateName": "WGS84", "StationLatitude": 25.03, "StationLongitude": 121.526401
            ]]],
            "WeatherElement": [
                "AirTemperature": 18.4,
                "Weather": "陰",
                "RelativeHumidity": 80,
                "WindSpeed": 0,
                "WindDirection": 90,
                "GustInfo": ["PeakGustSpeed": -99],
                "Now": ["Precipitation": "T"],
                "DailyExtreme": [
                    "DailyHigh": ["TemperatureInfo": ["AirTemperature": -99]],
                    "DailyLow": ["TemperatureInfo": ["AirTemperature": -99]]
                ],
                "UVIndex": -99
            ]
        ]
        let traceObservation = try parse([traceAndSentinelStation])
        #expect(traceObservation.windDirectionLabel == nil) // calm wind hides direction
        #expect(traceObservation.gustSpeed == nil)
        #expect(traceObservation.precipitation == .trace)
        #expect(traceObservation.precipitation?.hasRainfall == true)
        #expect(traceObservation.dailyHigh == nil)
        #expect(traceObservation.dailyLow == nil)
        #expect(traceObservation.uvIndex == nil)
    }

    @Test func mapsWindDirectionAndUVLevels() {
        func make(direction: Double?, speed: Double = 2.0, uv: Double? = nil) -> Observation {
            Observation(
                stationID: "1", stationName: "測試", date: now, distance: 100,
                temperature: 20, weather: "晴", humidity: 50, windSpeed: speed,
                windDirection: direction, uvIndex: uv, dataset: .tenMinute
            )
        }
        #expect(make(direction: 0).windDirectionLabel == "北")
        #expect(make(direction: 350).windDirectionLabel == "北")
        #expect(make(direction: 90).windDirectionLabel == "東")
        #expect(make(direction: 225).windDirectionLabel == "西南")
        #expect(make(direction: 90, speed: 0).windDirectionLabel == nil)
        #expect(make(direction: -99).windDirectionLabel == nil)
        #expect(make(direction: nil, uv: 2).uvLevel == "低量")
        #expect(make(direction: nil, uv: 5).uvLevel == "中量")
        #expect(make(direction: nil, uv: 7).uvLevel == "高量")
        #expect(make(direction: nil, uv: 9).uvLevel == "過量")
        #expect(make(direction: nil, uv: 11).uvLevel == "危險")
    }

    @Test func fallsBackToNearbyPlainStationForUVWhenPrimaryStationLacksUV() throws {
        let primaryAuto: [String: Any] = [
            "StationId": "CAAH60",
            "StationName": "大安森林",
            "ObsTime": ["DateTime": "2027-01-01T14:25:00+08:00"],
            "GeoInfo": [
                "StationAltitude": "10",
                "Coordinates": [[
                    "CoordinateName": "WGS84", "StationLatitude": 25.029, "StationLongitude": 121.527
                ]]
            ],
            "WeatherElement": [
                "AirTemperature": 18.0, "Weather": "晴", "RelativeHumidity": 60, "WindSpeed": 1.2, "UVIndex": -99
            ]
        ]
        // Closer than taipeiStation, but at 830m altitude — must be excluded for plain primary station.
        let mountainStation: [String: Any] = [
            "StationId": "466910",
            "StationName": "鞍部",
            "ObsTime": ["DateTime": "2027-01-01T14:20:00+08:00"],
            "GeoInfo": [
                "StationAltitude": "837.6",
                "Coordinates": [[
                    "CoordinateName": "WGS84", "StationLatitude": 25.038, "StationLongitude": 121.527
                ]]
            ],
            "WeatherElement": [
                "AirTemperature": 12.0, "Weather": "晴", "RelativeHumidity": 70, "WindSpeed": 3.0, "UVIndex": 9
            ]
        ]
        let taipeiStation: [String: Any] = [
            "StationId": "466920",
            "StationName": "臺北",
            "ObsTime": ["DateTime": "2027-01-01T14:20:00+08:00"],
            "GeoInfo": [
                "StationAltitude": "6.3",
                "Coordinates": [[
                    "CoordinateName": "WGS84", "StationLatitude": 25.048, "StationLongitude": 121.527
                ]]
            ],
            "WeatherElement": [
                "AirTemperature": 18.2, "Weather": "晴", "RelativeHumidity": 62, "WindSpeed": 1.5, "UVIndex": 5
            ]
        ]
        // Beyond 25 km — must be excluded when it is the only UV station.
        let farStation: [String: Any] = [
            "StationId": "466940",
            "StationName": "基隆",
            "ObsTime": ["DateTime": "2027-01-01T14:20:00+08:00"],
            "GeoInfo": [
                "StationAltitude": "26.7",
                "Coordinates": [[
                    "CoordinateName": "WGS84", "StationLatitude": 25.30, "StationLongitude": 121.74
                ]]
            ],
            "WeatherElement": [
                "AirTemperature": 16.0, "Weather": "陰", "RelativeHumidity": 75, "WindSpeed": 2.0, "UVIndex": 2
            ]
        ]

        let resolved = try parse([primaryAuto, mountainStation, taipeiStation, farStation])
        #expect(resolved.stationID == "CAAH60")
        #expect(resolved.uvIndex == 5)
        #expect(resolved.uvSource?.stationName == "臺北")

        let noNearbyUV = try parse([primaryAuto, mountainStation, farStation])
        #expect(noNearbyUV.stationID == "CAAH60")
        #expect(noNearbyUV.uvIndex == nil)
        #expect(noNearbyUV.uvSource == nil)
    }

    @Test func parsesDetailedStationFieldsAndComputesDewPointBeaufortAndSolarTimes() throws {
        let detailed: [String: Any] = [
            "StationId": "466920",
            "StationName": "臺北",
            "ObsTime": ["DateTime": "2027-01-01T14:20:00+08:00"],
            "GeoInfo": [
                "StationAltitude": "6.3",
                "CountyName": "臺北市",
                "TownName": "中正區",
                "Coordinates": [[
                    "CoordinateName": "WGS84", "StationLatitude": 25.037, "StationLongitude": 121.515
                ]]
            ],
            "WeatherElement": [
                "AirTemperature": 18.5,
                "Weather": "晴",
                "RelativeHumidity": 58,
                "WindSpeed": 2.3,
                "WindDirection": 46.0,
                "AirPressure": "1024.3",
                "VisibilityDescription": "16-20",
                "SunshineDuration": "3.4",
                "GustInfo": [
                    "PeakGustSpeed": "6.8",
                    "Occurred_at": [
                        "WindDirection": "50.0",
                        "DateTime": "2027-01-01T13:42:00+08:00"
                    ]
                ]
            ]
        ]

        let obs = try parse([detailed])
        #expect(obs.airPressure == 1024.3)
        #expect(obs.visibility == "16-20")
        #expect(obs.sunshineDuration == 3.4)
        #expect(obs.altitude == 6.3)
        #expect(obs.administrativeArea == "臺北市中正區")
        #expect(obs.gustDirection == 50.0)
        #expect(obs.gustDirectionLabel == "東北")
        #expect(obs.gustOccurredAt != nil)
        #expect(obs.beaufortScale == 2)
        let dewPoint = try #require(obs.dewPoint)
        #expect(abs(dewPoint - 10.1) < 0.2)

        let solar = try #require(SolarTimes.calculate(
            for: now,
            latitude: WeatherRegion.daan.latitude,
            longitude: WeatherRegion.daan.longitude
        ))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei")!
        let sunriseHour = calendar.component(.hour, from: solar.sunrise)
        let sunsetHour = calendar.component(.hour, from: solar.sunset)
        #expect(sunriseHour == 6)
        #expect(sunsetHour == 17)
        let progress = try #require(solar.daylightProgress(at: now))
        #expect((0.5...0.9).contains(progress))
        let status = solar.statusText(
            at: now,
            latitude: WeatherRegion.daan.latitude,
            longitude: WeatherRegion.daan.longitude
        )
        #expect(status.hasPrefix("距日落 "))
        #expect(!SolarTimes.isNight(
            at: now,
            latitude: WeatherRegion.daan.latitude,
            longitude: WeatherRegion.daan.longitude
        ))
        let night = try #require(ISO8601DateFormatter().date(from: "2027-01-01T20:00:00+08:00"))
        #expect(SolarTimes.isNight(
            at: night,
            latitude: WeatherRegion.daan.latitude,
            longitude: WeatherRegion.daan.longitude
        ))
        #expect(WeatherSymbol.name(for: "晴", isNight: true) == "moon.stars")
        #expect(WeatherSymbol.name(for: "晴時多雲", isNight: true) == "cloud.moon")
        #expect(WeatherSymbol.name(for: "陰", isNight: true) == "cloud")
        #expect(WeatherSymbol.name(for: "陰有雨", isNight: true) == "cloud.rain")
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
