import Foundation

extension CWAClient {
    func shortForecast(key: String, region: WeatherRegion) async throws -> ShortForecast {
        let data = try await responseData(
            dataset: region.dataset,
            category: .shortForecast,
            key: key,
            filters: [
                URLQueryItem(name: "LocationName", value: region.district),
                URLQueryItem(name: "ElementName", value: "溫度,體感溫度,3小時降雨機率")
            ]
        )
        return try Self.parseShortForecast(data, geocode: region.id)
    }

    static func parseShortForecast(_ data: Data, geocode: String) throws -> ShortForecast {
        let location = try Self.forecastLocation(in: data, geocode: geocode)
        let clock = ForecastClock()

        var temperatures: [Date: ForecastTemperature] = [:]
        var apparentTemperatures: [Date: ForecastTemperature] = [:]
        for element in location.elements {
            switch element.name {
            case "溫度":
                for time in element.times {
                    guard let date = clock.date(time.date) else { continue }
                    let celsius = time.values.lazy.compactMap { $0.temperature?.value }.first
                    if temperatures[date]?.celsius == nil {
                        temperatures[date] = ForecastTemperature(date: date, celsius: celsius)
                    }
                }
            case "體感溫度":
                for time in element.times {
                    guard let date = clock.date(time.date) else { continue }
                    let celsius = time.values.lazy.compactMap { $0.apparentTemperature?.value }.first
                    if apparentTemperatures[date]?.celsius == nil {
                        apparentTemperatures[date] = ForecastTemperature(date: date, celsius: celsius)
                    }
                }
            default:
                continue
            }
        }
        var rain: [Date: RainProbability] = [:]
        for element in location.elements where element.name == "3小時降雨機率" {
            for time in element.times {
                guard let start = clock.date(time.start), let end = clock.date(time.end), start < end else { continue }
                let chance = time.values.lazy.compactMap { value in
                    value.rainPercent
                }.first
                if rain[start]?.percent == nil {
                    rain[start] = RainProbability(start: start, end: end, percent: chance)
                }
            }
        }

        guard !rain.isEmpty || !temperatures.isEmpty || !apparentTemperatures.isEmpty else { throw WeatherError.noForecast }
        return ShortForecast(
            temperatures: temperatures.values.sorted { $0.date < $1.date },
            apparentTemperatures: apparentTemperatures.values.sorted { $0.date < $1.date },
            rain: rain.values.sorted { $0.start < $1.start }
        )
    }
    func weeklyForecast(key: String, region: WeatherRegion) async throws -> WeeklyForecast {
        let data = try await responseData(
            dataset: region.weeklyDataset,
            category: .weeklyForecast,
            key: key,
            filters: [
                URLQueryItem(name: "LocationName", value: region.district),
                URLQueryItem(name: "ElementName", value: "最高溫度,最低溫度,天氣現象,12小時降雨機率")
            ]
        )
        return try Self.parseWeeklyForecast(data, geocode: region.id)
    }

    static func parseWeeklyForecast(_ data: Data, geocode: String) throws -> WeeklyForecast {
        let location = try forecastLocation(in: data, geocode: geocode)
        let clock = ForecastClock()
        var periods: [Date: WeeklyForecast.Period] = [:]
        for element in location.elements {
            for time in element.times {
                guard let start = clock.date(time.start), let end = clock.date(time.end), start < end else { continue }
                var period = periods[start] ?? WeeklyForecast.Period(start: start, end: end)
                guard period.end == end else { continue }
                switch element.name {
                case "最高溫度": period.high = period.high ?? time.values.lazy.compactMap { $0.high?.value }.first
                case "最低溫度": period.low = period.low ?? time.values.lazy.compactMap { $0.low?.value }.first
                case "天氣現象": period.weather = period.weather ?? time.values.lazy.compactMap(\.weatherDescription).first
                case "12小時降雨機率": period.rain = period.rain ?? time.values.lazy.compactMap(\.rainPercent).first
                default: continue
                }
                periods[start] = period
            }
        }
        let forecast = WeeklyForecast(periods: periods.values.sorted { $0.start < $1.start })
        guard !forecast.daily.isEmpty else { throw WeatherError.noForecast }
        return forecast
    }

    private static func forecastLocation(in data: Data, geocode: String) throws -> ForecastResponse.Location {
        guard let response = try? JSONDecoder().decode(ForecastResponse.self, from: data),
              response.success == "true" else { throw WeatherError.invalidResponse }
        guard let location = response.records.groups.lazy.flatMap(\.locations).first(where: { $0.geocode == geocode })
        else { throw WeatherError.noForecast }
        return location
    }
}

private struct ForecastClock {
    private let standard = ISO8601DateFormatter()
    private let fractional: ISO8601DateFormatter = {
        let clock = ISO8601DateFormatter()
        clock.formatOptions.insert(.withFractionalSeconds)
        return clock
    }()

    func date(_ value: String?) -> Date? {
        value.flatMap { standard.date(from: $0) ?? fractional.date(from: $0) }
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
        let apparentTemperature: FieldNumber?
        let rainProbability: FieldNumber?
        let high: FieldNumber?
        let low: FieldNumber?
        let weather: String?
        enum CodingKeys: String, CodingKey {
            case temperature = "Temperature"
            case apparentTemperature = "ApparentTemperature"
            case rainProbability = "ProbabilityOfPrecipitation"
            case high = "MaxTemperature", low = "MinTemperature", weather = "Weather"
        }

        var rainPercent: Int? {
            rainProbability?.value.flatMap { (0...100).contains($0) ? Int(exactly: $0) : nil }
        }

        var weatherDescription: String? {
            guard let weather = weather?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !["", "-", "-99", "X"].contains(weather) else { return nil }
            return weather
        }
    }
}
