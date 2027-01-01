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
    let rain: [RainProbability]

    func rainIntervals(from start: Date, through end: Date) -> [RainProbability] {
        rain.filter { $0.end > start && $0.start < end }
    }

    func temperatureSegments(from start: Date, through end: Date) -> [[ForecastTemperature]] {
        var segments: [[ForecastTemperature]] = []
        var segment: [ForecastTemperature] = []
        for point in temperatures where (start...end).contains(point.date) {
            if point.celsius == nil || segment.last.map({ point.date.timeIntervalSince($0.date) > 3_601 }) == true {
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
