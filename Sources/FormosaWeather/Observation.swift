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
    let gustDirection: Double?
    let gustOccurredAt: Date?
    let airPressure: Double?
    let visibility: String?
    let sunshineDuration: Double?
    let altitude: Double?
    let countyName: String?
    let townName: String?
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
        gustDirection: Double? = nil,
        gustOccurredAt: Date? = nil,
        airPressure: Double? = nil,
        visibility: String? = nil,
        sunshineDuration: Double? = nil,
        altitude: Double? = nil,
        countyName: String? = nil,
        townName: String? = nil,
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
        self.gustDirection = gustDirection
        self.gustOccurredAt = gustOccurredAt
        self.airPressure = airPressure
        self.visibility = visibility
        self.sunshineDuration = sunshineDuration
        self.altitude = altitude
        self.countyName = countyName
        self.townName = townName
        self.precipitation = precipitation
        self.dailyHigh = dailyHigh
        self.dailyLow = dailyLow
        self.uvIndex = uvIndex
        self.uvSource = uvSource
        self.dataset = dataset
    }

    var symbol: String { symbol(isNight: false) }

    func symbol(isNight: Bool) -> String {
        WeatherSymbol.name(for: weather, isNight: isNight)
    }

    var menuBarSymbol: String { menuBarSymbol(isNight: false) }

    func menuBarSymbol(isNight: Bool) -> String {
        let weatherSymbol = symbol(isNight: isNight)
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

    /// Dew point (°C) computed from temperature and relative humidity via the Magnus formula.
    var dewPoint: Double? {
        guard let humidity, humidity > 0, humidity <= 100 else { return nil }
        let a = 17.625
        let b = 243.04
        let gamma = log(humidity / 100.0) + (a * temperature) / (b + temperature)
        return (b * gamma) / (a - gamma)
    }

    /// 8-point compass direction in Traditional Chinese when wind is measurable.
    var windDirectionLabel: String? {
        if let windSpeed, windSpeed <= 0 { return nil }
        return Self.compassDirectionLabel(for: windDirection)
    }

    /// 8-point compass direction for peak gust.
    var gustDirectionLabel: String? {
        Self.compassDirectionLabel(for: gustDirection)
    }

    static func compassDirectionLabel(for degrees: Double?) -> String? {
        guard let degrees, (0...360).contains(degrees) else { return nil }
        let normalized = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let directions = ["北", "東北", "東", "東南", "南", "西南", "西", "西北"]
        let index = Int((normalized + 22.5) / 45.0) % directions.count
        return directions[index]
    }

    /// WMO Beaufort scale (0–12) derived from 10-minute sustained wind speed in m/s.
    var beaufortScale: Int? {
        guard let windSpeed, windSpeed >= 0 else { return nil }
        switch windSpeed {
        case ..<0.3: return 0
        case ..<1.6: return 1
        case ..<3.4: return 2
        case ..<5.5: return 3
        case ..<8.0: return 4
        case ..<10.8: return 5
        case ..<13.9: return 6
        case ..<17.2: return 7
        case ..<20.8: return 8
        case ..<24.5: return 9
        case ..<28.5: return 10
        case ..<32.7: return 11
        default: return 12
        }
    }

    var administrativeArea: String? {
        let joined = [countyName, townName].compactMap { $0 }.joined()
        return joined.isEmpty ? nil : joined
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

struct SolarTimes: Equatable, Sendable {
    let sunrise: Date
    let sunset: Date

    /// Progress from sunrise (0.0) to sunset (1.0), or nil when outside daylight hours.
    func daylightProgress(at date: Date) -> Double? {
        let total = sunset.timeIntervalSince(sunrise)
        guard total > 0 else { return nil }
        let elapsed = date.timeIntervalSince(sunrise)
        guard elapsed >= 0, elapsed <= total else { return nil }
        return elapsed / total
    }

    func statusText(
        at date: Date,
        latitude: Double,
        longitude: Double,
        timeZone: TimeZone = TimeZone(identifier: "Asia/Taipei")!
    ) -> String {
        if date < sunrise {
            let remaining = sunrise.timeIntervalSince(date)
            return remaining < 60 ? "即將日出" : "距日出 \(Self.formatDuration(remaining))"
        }
        if date < sunset {
            let remaining = sunset.timeIntervalSince(date)
            return remaining < 60 ? "即將日落" : "距日落 \(Self.formatDuration(remaining))"
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: date),
           let nextSolar = Self.calculate(for: tomorrow, latitude: latitude, longitude: longitude, timeZone: timeZone) {
            let remaining = nextSolar.sunrise.timeIntervalSince(date)
            if remaining >= 60 {
                return "距明日日出 \(Self.formatDuration(remaining))"
            }
        }
        return "已日落"
    }

    private static func formatDuration(_ interval: TimeInterval) -> String {
        let totalMinutes = max(1, Int((interval / 60.0).rounded()))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 {
            return "\(minutes) 分鐘"
        }
        if minutes == 0 {
            return "\(hours) 小時"
        }
        return "\(hours) 小時 \(minutes) 分"
    }

    static func isNight(
        at date: Date,
        latitude: Double,
        longitude: Double,
        timeZone: TimeZone = TimeZone(identifier: "Asia/Taipei")!
    ) -> Bool {
        guard let solar = calculate(for: date, latitude: latitude, longitude: longitude, timeZone: timeZone) else {
            return false
        }
        return date < solar.sunrise || date >= solar.sunset
    }

    /// Computes local sunrise and sunset using the NOAA simplified solar position equations.
    static func calculate(
        for date: Date,
        latitude: Double,
        longitude: Double,
        timeZone: TimeZone = TimeZone(identifier: "Asia/Taipei")!
    ) -> SolarTimes? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let dayOfYear = calendar.ordinality(of: .day, in: .year, for: date) else { return nil }
        let startOfDay = calendar.startOfDay(for: date)

        let gamma = (2.0 * .pi / 365.0) * Double(dayOfYear - 1)
        let eqtime = 229.18 * (
            0.000075
            + 0.001868 * cos(gamma)
            - 0.032077 * sin(gamma)
            - 0.014615 * cos(2 * gamma)
            - 0.040849 * sin(2 * gamma)
        )
        let declination = 0.006918
            - 0.399912 * cos(gamma)
            + 0.070257 * sin(gamma)
            - 0.006758 * cos(2 * gamma)
            + 0.000907 * sin(2 * gamma)
            - 0.002697 * cos(3 * gamma)
            + 0.00148 * sin(3 * gamma)

        let latRad = latitude * .pi / 180.0
        let zenithRad = 90.833 * .pi / 180.0
        let cosHA = (cos(zenithRad) / (cos(latRad) * cos(declination))) - tan(latRad) * tan(declination)
        guard (-1.0...1.0).contains(cosHA) else { return nil }

        let haDeg = acos(cosHA) * 180.0 / .pi
        let offsetMinutes = Double(timeZone.secondsFromGMT(for: startOfDay)) / 60.0
        let sunriseMinutes = 720.0 - 4.0 * (longitude + haDeg) - eqtime + offsetMinutes
        let sunsetMinutes = 720.0 - 4.0 * (longitude - haDeg) - eqtime + offsetMinutes

        return SolarTimes(
            sunrise: startOfDay.addingTimeInterval(sunriseMinutes * 60.0),
            sunset: startOfDay.addingTimeInterval(sunsetMinutes * 60.0)
        )
    }
}

enum WeatherSymbol {
    static let unknown = "cloud.questionmark"
    static let cloudy = "cloud.dual"

    static func name(for weather: String?, isNight: Bool = false) -> String {
        guard let weather else { return unknown }
        if weather.contains("雷") { return "cloud.bolt.rain" }
        if weather.contains("雪") { return "cloud.snow" }
        if weather.contains("雨") { return "cloud.rain" }
        if weather.contains("霧") { return "cloud.fog" }
        if weather.contains("多雲") && weather.contains("晴") { return isNight ? "cloud.moon" : "cloud.sun" }
        if let cloudyRange = weather.range(of: "多雲"), let overcastRange = weather.range(of: "陰") {
            return cloudyRange.lowerBound < overcastRange.lowerBound ? cloudy : "cloud"
        }
        if weather.contains("陰") { return "cloud" }
        if weather.contains("多雲") || weather.contains("雲") { return cloudy }
        if weather.contains("晴") { return isNight ? "moon.stars" : "sun.max" }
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
