import Foundation

extension CWAClient {
    func shortForecast(key: String, region: WeatherRegion) async throws -> ShortForecast {
        let data = try await responseData(dataset: region.dataset, key: key, filters: [
            URLQueryItem(name: "LocationName", value: region.district),
            URLQueryItem(name: "ElementName", value: "溫度,3小時降雨機率")
        ])
        return try Self.parseShortForecast(data, geocode: region.id)
    }

    static func parseShortForecast(_ data: Data, geocode: String) throws -> ShortForecast {
        guard let response = try? JSONDecoder().decode(ForecastResponse.self, from: data),
              response.success == "true" else { throw WeatherError.invalidResponse }
        guard let location = response.records.groups.lazy.flatMap(\.locations).first(where: { $0.geocode == geocode })
        else { throw WeatherError.noForecast }

        let clock = ISO8601DateFormatter()
        let fractionalClock = ISO8601DateFormatter()
        fractionalClock.formatOptions.insert(.withFractionalSeconds)
        func date(_ value: String?) -> Date? {
            value.flatMap { clock.date(from: $0) ?? fractionalClock.date(from: $0) }
        }

        var temperatures: [Date: ForecastTemperature] = [:]
        for element in location.elements where element.name == "溫度" {
            for time in element.times {
                guard let date = date(time.date) else { continue }
                let celsius = time.values.lazy.compactMap { $0.temperature?.value }.first
                if temperatures[date]?.celsius == nil {
                    temperatures[date] = ForecastTemperature(date: date, celsius: celsius)
                }
            }
        }
        var rain: [Date: RainProbability] = [:]
        for element in location.elements where element.name == "3小時降雨機率" {
            for time in element.times {
                guard let start = date(time.start), let end = date(time.end), start < end else { continue }
                let chance = time.values.lazy.compactMap { value in
                    value.rainProbability?.value.flatMap { (0...100).contains($0) ? Int(exactly: $0) : nil }
                }.first
                if rain[start]?.percent == nil {
                    rain[start] = RainProbability(start: start, end: end, percent: chance)
                }
            }
        }

        guard !rain.isEmpty || !temperatures.isEmpty else { throw WeatherError.noForecast }
        return ShortForecast(
            temperatures: temperatures.values.sorted { $0.date < $1.date },
            rain: rain.values.sorted { $0.start < $1.start }
        )
    }
}

private struct ForecastResponse: Decodable {
    let success: String
    let records: Records

    struct Records: Decodable {
        let groups: [Group]
        enum CodingKeys: String, CodingKey { case groups = "Locations" }
    }

    struct Group: Decodable {
        let locations: [Location]
        enum CodingKeys: String, CodingKey { case locations = "Location" }
    }

    struct Location: Decodable {
        let geocode: String
        let elements: [Element]
        enum CodingKeys: String, CodingKey { case geocode = "Geocode", elements = "WeatherElement" }
    }

    struct Element: Decodable {
        let name: String
        let times: [Time]
        enum CodingKeys: String, CodingKey { case name = "ElementName", times = "Time" }
    }

    struct Time: Decodable {
        let date: String?
        let start: String?
        let end: String?
        let values: [Value]
        enum CodingKeys: String, CodingKey {
            case date = "DataTime", start = "StartTime", end = "EndTime", values = "ElementValue"
        }
    }

    struct Value: Decodable {
        let temperature: FieldNumber?
        let rainProbability: FieldNumber?
        enum CodingKeys: String, CodingKey {
            case temperature = "Temperature", rainProbability = "ProbabilityOfPrecipitation"
        }
    }
}
