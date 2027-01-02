import Foundation

struct Observation: Sendable {
    struct TemperatureExtreme: Sendable, Equatable {
        let temperature: Double
        let occurredAt: Date?
    }

    struct UVSource: Sendable, Equatable {
        let stationName: String
        let distance: Double
        let date: Date
    }

    enum Precipitation: Sendable, Equatable {
        case amount(Double)
        case trace

        var hasRainfall: Bool {
            switch self {
            case .amount(let mm): mm > 0
            case .trace: true
            }
        }
    }

    let stationID: String
    let stationName: String
    let date: Date
    let distance: Double
    let temperature: Double
    let weather: String?
    let humidity: Double?
    let windSpeed: Double?
    let windDirection: Double?
    let gustSpeed: Double?
    let precipitation: Precipitation?
    let dailyHigh: TemperatureExtreme?
    let dailyLow: TemperatureExtreme?
    let uvIndex: Double?
    let uvSource: UVSource?
    let dataset: ObservationDataset

    init(
        stationID: String,
        stationName: String,
        date: Date,
        distance: Double,
        temperature: Double,
        weather: String?,
        humidity: Double?,
        windSpeed: Double?,
        windDirection: Double? = nil,
        gustSpeed: Double? = nil,
        precipitation: Precipitation? = nil,
        dailyHigh: TemperatureExtreme? = nil,
        dailyLow: TemperatureExtreme? = nil,
        uvIndex: Double? = nil,
        uvSource: UVSource? = nil,
        dataset: ObservationDataset
    ) {
        self.stationID = stationID
        self.stationName = stationName
        self.date = date
        self.distance = distance
        self.temperature = temperature
        self.weather = weather
        self.humidity = humidity
        self.windSpeed = windSpeed
        self.windDirection = windDirection
        self.gustSpeed = gustSpeed
        self.precipitation = precipitation
        self.dailyHigh = dailyHigh
        self.dailyLow = dailyLow
        self.uvIndex = uvIndex
        self.uvSource = uvSource
        self.dataset = dataset
    }

    var symbol: String { WeatherSymbol.name(for: weather) }

    var menuBarSymbol: String {
        let weatherSymbol = symbol
        if weatherSymbol == WeatherSymbol.unknown || weatherSymbol == WeatherSymbol.cloudy {
            return weatherSymbol
        }
        return "\(weatherSymbol).fill"
    }

    func isFresh(at now: Date) -> Bool {
        let age = now.timeIntervalSince(date)
        return age >= -60 && age <= dataset.maximumAge
    }

    /// Apparent temperature (°C) computed from station observations using the Steadman formula adopted by CWA.
    var apparentTemperature: Double? {
        guard let humidity, let windSpeed, (0...100).contains(humidity), windSpeed >= 0 else { return nil }
        let vaporPressure = (humidity / 100.0) * 6.105 * exp((17.27 * temperature) / (237.7 + temperature))
        return temperature + 0.33 * vaporPressure - 0.70 * windSpeed - 4.00
    }

    /// 8-point compass direction in Traditional Chinese when wind is measurable.
    var windDirectionLabel: String? {
        guard let windDirection, (0...360).contains(windDirection) else { return nil }
        if let windSpeed, windSpeed <= 0 { return nil }
        let normalized = (windDirection.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let directions = ["北", "東北", "東", "東南", "南", "西南", "西", "西北"]
        let index = Int((normalized + 22.5) / 45.0) % directions.count
        return directions[index]
    }

    /// CWA UV exposure level description.
    var uvLevel: String? {
        guard let uvIndex, uvIndex >= 0 else { return nil }
        switch uvIndex {
        case ..<3: return "低量"
        case ..<6: return "中量"
        case ..<8: return "高量"
        case ..<11: return "過量"
        default: return "危險"
        }
    }
}

enum WeatherSymbol {
    static let unknown = "cloud.questionmark"
    static let cloudy = "cloud.dual"

    static func name(for weather: String?) -> String {
        guard let weather else { return unknown }
        if weather.contains("雷") { return "cloud.bolt.rain" }
        if weather.contains("雪") { return "cloud.snow" }
        if weather.contains("雨") { return "cloud.rain" }
        if weather.contains("霧") { return "cloud.fog" }
        if weather.contains("多雲") && weather.contains("晴") { return "cloud.sun" }
        if let cloudyRange = weather.range(of: "多雲"), let overcastRange = weather.range(of: "陰") {
            return cloudyRange.lowerBound < overcastRange.lowerBound ? cloudy : "cloud"
        }
        if weather.contains("陰") { return "cloud" }
        if weather.contains("多雲") || weather.contains("雲") { return cloudy }
        if weather.contains("晴") { return "sun.max" }
        return unknown
    }
}

enum ObservationDataset: String, Sendable {
    case tenMinute = "O-A0003-001"
    case hourly = "O-A0001-001"

    var maximumAge: TimeInterval {
        switch self {
        case .tenMinute: 30 * 60
        case .hourly: 90 * 60
        }
    }
}
