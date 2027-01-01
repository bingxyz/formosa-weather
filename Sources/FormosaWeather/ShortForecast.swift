import Foundation

struct ForecastTemperature: Identifiable, Sendable {
    let date: Date
    let celsius: Double?
    var id: Date { date }
}

struct RainProbability: Identifiable, Sendable {
    let start: Date
    let end: Date
    let percent: Int?
    var id: Date { start }
}

struct ShortForecast: Sendable {
    let temperatures: [ForecastTemperature]
    let apparentTemperatures: [ForecastTemperature]
    let rain: [RainProbability]

    init(
        temperatures: [ForecastTemperature],
        apparentTemperatures: [ForecastTemperature] = [],
        rain: [RainProbability]
    ) {
        self.temperatures = temperatures
        self.apparentTemperatures = apparentTemperatures
        self.rain = rain
    }

    func rainIntervals(from start: Date, through end: Date) -> [RainProbability] {
        rain.filter { $0.end > start && $0.start < end }
    }

    func temperatureSegments(
        from start: Date, through end: Date, maxGap: TimeInterval = 3_601
    ) -> [[ForecastTemperature]] {
        Self.segments(from: temperatures, start: start, through: end, maxGap: maxGap)
    }

    func apparentTemperatureSegments(
        from start: Date, through end: Date, maxGap: TimeInterval = 10_801
    ) -> [[ForecastTemperature]] {
        Self.segments(from: apparentTemperatures, start: start, through: end, maxGap: maxGap)
    }

    func dayTemperatureSegments(for date: Date) -> [[ForecastTemperature]] {
        guard let interval = WeatherTime.dayInterval(for: date) else { return [] }
        // CWA short forecasts transition from 1-hour steps to 3-hour steps on day 2–3.
        // Allow up to 3-hour spacing between valid consecutive entries while still breaking on missing values or larger gaps.
        return temperatureSegments(from: interval.start, through: interval.end, maxGap: 10_801)
    }

    func dayApparentTemperatureSegments(for date: Date) -> [[ForecastTemperature]] {
        guard let interval = WeatherTime.dayInterval(for: date) else { return [] }
        return apparentTemperatureSegments(from: interval.start, through: interval.end, maxGap: 10_801)
    }

    func dayRainIntervals(for date: Date) -> [RainProbability] {
        guard let interval = WeatherTime.dayInterval(for: date) else { return [] }
        return rainIntervals(from: interval.start, through: interval.end)
    }

    func dayPeakRain(for date: Date) -> Int? {
        dayRainIntervals(for: date).compactMap(\.percent).max()
    }

    func hasCoverage(on date: Date) -> Bool {
        !dayTemperatureSegments(for: date).isEmpty
            || !dayApparentTemperatureSegments(for: date).isEmpty
            || !dayRainIntervals(for: date).isEmpty
    }

    private static func segments(
        from points: [ForecastTemperature], start: Date, through end: Date, maxGap: TimeInterval
    ) -> [[ForecastTemperature]] {
        var segments: [[ForecastTemperature]] = []
        var segment: [ForecastTemperature] = []
        for point in points where (start...end).contains(point.date) {
            if point.celsius == nil || segment.last.map({ point.date.timeIntervalSince($0.date) > maxGap }) == true {
                if !segment.isEmpty { segments.append(segment) }
                segment = []
            }
            if point.celsius != nil { segment.append(point) }
        }
        if !segment.isEmpty { segments.append(segment) }
        return segments
    }
}

enum WeatherTime {
    static let timeZone = TimeZone(identifier: "Asia/Taipei")!

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    static func dayInterval(for date: Date) -> DateInterval? {
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        return DateInterval(start: start, end: end)
    }

    static func weekdayName(for date: Date) -> String {
        "週" + ["日", "一", "二", "三", "四", "五", "六"][calendar.component(.weekday, from: date) - 1]
    }

    static func shortWeekdayChar(for date: Date) -> String {
        ["日", "一", "二", "三", "四", "五", "六"][calendar.component(.weekday, from: date) - 1]
    }

    static func monthDay(for date: Date) -> String {
        "\(calendar.component(.month, from: date))/\(calendar.component(.day, from: date))"
    }

    static func nextForecastRefresh(after date: Date) -> Date {
        // Give the published forecast ten minutes to reach the API.
        return [5, 11, 17, 23].compactMap { hour in
            calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: 40), matchingPolicy: .nextTime)
        }.min() ?? date.addingTimeInterval(21_600)
    }

    static func hour(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
