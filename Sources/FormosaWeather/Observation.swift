import CoreLocation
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

    var symbol: String {
        guard let weather else { return "thermometer.medium" }
        if weather.contains("雷") { return "cloud.bolt.rain" }
        if weather.contains("雪") { return "cloud.snow" }
        if weather.contains("雨") { return "cloud.rain" }
        if weather.contains("霧") { return "cloud.fog" }
        if weather.contains("多雲") && weather.contains("晴") { return "cloud.sun" }
        if weather.contains("雲") || weather.contains("陰") { return "cloud" }
        if weather.contains("晴") { return "sun.max" }
        return "thermometer.medium"
    }

    func isFresh(at now: Date) -> Bool {
        let age = now.timeIntervalSince(date)
        return age >= -60 && age <= dataset.maximumAge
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

enum Daan {
    static let name = "臺北市大安區"
    static let latitude = 25.028247
    static let longitude = 121.526401
    static let maximumDistance = 15_000.0
}
