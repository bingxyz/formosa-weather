import SwiftUI

struct WeeklyForecastPanel: View {
    let forecast: WeeklyForecast?
    let error: WeatherError?
    let isLoading: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let days = forecast?.days(startingAt: context.date) ?? []
            let hasData = days.contains(where: \.hasCoverage)
            VStack(alignment: .leading, spacing: 6) {
                Text("七日預報").font(.headline)
                if hasData {
                    let bounds = temperatureBounds(days)
                    HStack(spacing: 2) {
                        ForEach(days) { day in
                            let today = WeatherTime.calendar.isDate(day.date, inSameDayAs: context.date)
                            dayColumn(day, bounds: bounds, today: today)
                        }
                    }
                    Text("降雨機率為各日有資料的 12 小時時段最高值")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if error == nil {
                    Text(isLoading ? "正在載入七日預報…" : "目前無七日預報")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let error {
                    Text(hasData ? "更新失敗 · 顯示上次取得的七日預報" : error.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func dayColumn(_ day: DailyForecast, bounds: ClosedRange<Double>, today: Bool) -> some View {
        let calendar = WeatherTime.calendar
        let weekday = today ? "今天" : "週" + ["日", "一", "二", "三", "四", "五", "六"][calendar.component(.weekday, from: day.date) - 1]
        let date = "\(calendar.component(.month, from: day.date))/\(calendar.component(.day, from: day.date))"
        let high = degrees(day.high)
        let low = degrees(day.low)
        let rain = day.peakRain.map { "\($0)%" } ?? "—"
        let symbol = day.weather == nil ? "questionmark" : WeatherSymbol.name(for: day.weather)

        return VStack(spacing: 3) {
            Text(weekday).font(.caption2.weight(.semibold))
            Text(date)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(symbol == "sun.max" ? Color.orange : Color.secondary)
                .frame(height: 16)
            Text(rain)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(day.peakRain == nil ? Color.secondary : Color.blue)
            temperatureBar(day, bounds: bounds)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background {
            if today { RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.055)) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(weekday) \(date)")
        .accessibilityValue(
            "\(day.weather ?? "天氣現象無資料")，最高 \(high)，最低 \(low)，12 小時時段最高降雨機率 \(rain)"
        )
    }

    private func temperatureBar(_ day: DailyForecast, bounds: ClosedRange<Double>) -> some View {
        GeometryReader { proxy in
            let trackTop: CGFloat = 15
            let trackHeight = proxy.size.height - trackTop * 2
            let centerX = proxy.size.width / 2
            let span = bounds.upperBound - bounds.lowerBound
            let minBar: CGFloat = 3
            let highY = day.high.map { trackTop + trackHeight * (bounds.upperBound - $0) / span } ?? trackTop
            let lowY = day.low.map { trackTop + trackHeight * (bounds.upperBound - $0) / span } ?? trackTop + trackHeight
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 4, height: trackHeight)
                    .position(x: centerX, y: trackTop + trackHeight / 2)
                if let low = day.low, let high = day.high, high >= low {
                    Capsule()
                        .fill(Color.orange.opacity(0.75))
                        .frame(width: 4, height: max(minBar, lowY - highY))
                        .position(x: centerX, y: (highY + lowY) / 2)
                }
                Text(degrees(day.high))
                    .font(.caption.weight(.medium).monospacedDigit())
                    .fixedSize()
                    .position(x: centerX, y: highY - 9)
                Text(degrees(day.low))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .position(x: centerX, y: lowY + 9)
            }
        }
        .frame(height: 81)
        .accessibilityHidden(true)
    }

    private func temperatureBounds(_ days: [DailyForecast]) -> ClosedRange<Double> {
        let values = days.flatMap { [$0.high, $0.low].compactMap { $0 } }
        let lower = values.min() ?? 0
        let upper = values.max() ?? 0
        return lower == upper ? (lower - 1)...(upper + 1) : lower...upper
    }

    private func degrees(_ value: Double?) -> String {
        value.map { "\($0.formatted(.number.precision(.fractionLength(0))))°" } ?? "—"
    }
}
