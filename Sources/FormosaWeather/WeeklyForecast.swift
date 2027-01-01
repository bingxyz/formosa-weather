import Foundation

struct DailyForecast: Identifiable, Sendable {
    let date: Date
    var high: Double? = nil
    var low: Double? = nil
    var weather: String? = nil
    var peakRain: Int? = nil
    var periods: [WeeklyForecast.Period] = []

    var id: Date { date }
    var hasCoverage: Bool { high != nil || low != nil || weather != nil || peakRain != nil }
}

struct WeeklyForecast: Sendable {
    struct Period: Identifiable, Sendable {
        let start: Date
        let end: Date
        var high: Double? = nil
        var low: Double? = nil
        var weather: String? = nil
        var rain: Int? = nil

        var id: Date { start }
        var hasCoverage: Bool { high != nil || low != nil || weather != nil || rain != nil }
    }

    let daily: [Date: DailyForecast]

    init(periods: [Period]) {
        let calendar = WeatherTime.calendar
        let grouped = Dictionary(grouping: periods) { period in
            // CWA's day starts at 06:00 and includes the overnight period ending at 06:00 the next morning.
            calendar.startOfDay(for: period.start.addingTimeInterval(-6 * 3_600))
        }

        daily = grouped.reduce(into: [:]) { days, entry in
            let (date, candidates) = entry
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { return }
            let dayEnd = next.addingTimeInterval(6 * 3_600)
            let valid = candidates.filter { $0.end <= dayEnd && $0.hasCoverage }.sorted { $0.start < $1.start }
            let weather = valid.first {
                (6..<18).contains(calendar.component(.hour, from: $0.start)) && $0.weather != nil
            }?.weather ?? valid.lazy.compactMap(\.weather).first
            let day = DailyForecast(
                date: date,
                high: valid.compactMap(\.high).max(),
                low: valid.compactMap(\.low).min(),
                weather: weather,
                peakRain: valid.compactMap(\.rain).max(),
                periods: valid
            )
            if day.hasCoverage { days[date] = day }
        }
    }

    func day(for date: Date) -> DailyForecast? {
        daily[WeatherTime.calendar.startOfDay(for: date)]
    }

    func days(startingAt now: Date) -> [DailyForecast] {
        let calendar = WeatherTime.calendar
        let today = calendar.startOfDay(for: now)
        return (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: today).map { day in
                daily[day] ?? DailyForecast(date: day)
            }
        }
    }
}
