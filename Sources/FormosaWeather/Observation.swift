import Foundation

struct Observation: Sendable {
    let stationID: String
    let stationName: String
    let date: Date
    let distance: Double
    let temperature: Double
    let weather: String?
    let humidity: Double?
    let windSpeed: Double?
    let dataset: ObservationDataset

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
