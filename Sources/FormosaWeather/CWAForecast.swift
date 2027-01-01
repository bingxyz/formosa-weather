import Foundation

extension CWAClient {
    func shortForecast(key: String) async throws -> ShortForecast {
        let data = try await responseData(dataset: "F-D0047-061", key: key, filters: [
            URLQueryItem(name: "LocationName", value: "大安區"),
            URLQueryItem(name: "ElementName", value: "溫度")
        ])
        return try Self.parseShortForecast(data, geocode: "63000030")
    }

    static func parseShortForecast(_ data: Data, geocode: String) throws -> ShortForecast {
        guard let response = try? JSONDecoder().decode(ForecastResponse.self, from: data),
              response.success == "true" else { throw WeatherError.invalidResponse }
        guard let location = response.records.groups.lazy.flatMap(\.locations).first(where: { $0.geocode == geocode })
        else { throw WeatherError.noForecast }

        let clock = ISO8601DateFormatter()
        let fractionalClock = ISO8601DateFormatter()
        fractionalClock.formatOptions.insert(.withFractionalSeconds)
        var temperatures: [Date: ForecastTemperature] = [:]
        for element in location.elements where element.name == "溫度" {
            for time in element.times {
                guard let timestamp = time.date,
                      let date = clock.date(from: timestamp) ?? fractionalClock.date(from: timestamp)
                else { continue }
                let celsius = time.values.lazy.compactMap { $0.temperature?.value }.first
                if temperatures[date]?.celsius == nil {
                    temperatures[date] = ForecastTemperature(date: date, celsius: celsius)
                }
            }
        }
        guard temperatures.values.contains(where: { $0.celsius != nil }) else { throw WeatherError.noForecast }
        return ShortForecast(temperatures: temperatures.values.sorted { $0.date < $1.date })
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
        let values: [Value]
        enum CodingKeys: String, CodingKey { case date = "DataTime", values = "ElementValue" }
    }

    struct Value: Decodable {
        let temperature: FieldNumber?
        enum CodingKeys: String, CodingKey { case temperature = "Temperature" }
    }
}
