import SwiftUI

struct WeeklyForecastPanel: View {
    let forecast: WeeklyForecast?
    var shortForecast: ShortForecast? = nil
    let error: WeatherError?
    let isLoading: Bool
    @Binding var selectedDate: Date?
    @State private var hoveredDate: Date?
    @Environment(\.colorScheme) private var colorScheme

    private var temperatureBarColor: Color {
        colorScheme == .dark ? Color.orange.opacity(0.75) : Color(red: 0.85, green: 0.40, blue: 0.04).opacity(0.85)
    }

    private var rainColor: Color {
        colorScheme == .dark ? .blue : Color(red: 0.05, green: 0.38, blue: 0.82)
    }

    private var sunColor: Color {
        colorScheme == .dark ? .orange : Color(red: 0.85, green: 0.40, blue: 0.04)
    }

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
                            let isSelected = selectedDate.map { WeatherTime.calendar.isDate($0, inSameDayAs: day.date) } ?? false
                            dayColumn(day, bounds: bounds, today: today, isSelected: isSelected)
                        }
                    }
                    Text("降雨機率為每日各預報時段最大值")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .help("優先依中央氣象署逐 12 小時預報取當日 06:00 至翌日 06:00 最大值；若缺值且短期預報涵蓋該日，改取當日 3 小時預報最大值；其餘無官方資料時段顯示 —。")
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

    private func dayColumn(
        _ day: DailyForecast, bounds: ClosedRange<Double>, today: Bool, isSelected: Bool
    ) -> some View {
        let weekday = today ? "今天" : WeatherTime.weekdayName(for: day.date)
        let date = WeatherTime.monthDay(for: day.date)
        let high = degrees(day.high)
        let low = degrees(day.low)
        let peakRain = day.peakRain ?? shortForecast?.dayPeakRain(for: day.date)
        let rain = peakRain.map { "\($0)%" } ?? "—"
        let symbol = WeatherSymbol.name(for: day.weather)
        let isHovered = hoveredDate == day.date

        return Button {
            selectedDate = isSelected ? nil : day.date
        } label: {
            VStack(spacing: 3) {
                Text(weekday)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.primary)
                Text(date)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Color.secondary)
                WeatherSymbolImage(symbol: symbol, size: 13, weight: .medium, compactUnknown: true)
                    .foregroundStyle(symbol == "sun.max" ? sunColor : Color.secondary)
                    .frame(height: 16)
                Text(rain)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(peakRain == nil ? Color.secondary : rainColor)
                temperatureBar(day, bounds: bounds)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(dayBackground(isSelected: isSelected, today: today, isHovered: isHovered))
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.accentColor.opacity(0.75), lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredDate = day.date
            } else if hoveredDate == day.date {
                hoveredDate = nil
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(weekday) \(date)")
        .accessibilityValue(
            "\(day.weather ?? "天氣現象無資料")，最高 \(high)，最低 \(low)，12 小時時段最高降雨機率 \(rain)"
        )
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func dayBackground(isSelected: Bool, today: Bool, isHovered: Bool) -> Color {
        if isSelected { return Color.accentColor.opacity(isHovered ? 0.18 : 0.14) }
        if today { return Color.primary.opacity(isHovered ? 0.10 : 0.055) }
        return isHovered ? Color.primary.opacity(0.07) : .clear
    }

    private func temperatureBar(_ day: DailyForecast, bounds: ClosedRange<Double>) -> some View {
        GeometryReader { proxy in
            let trackTop: CGFloat = 15
            let trackHeight = proxy.size.height - trackTop * 2
            let centerX = proxy.size.width / 2
            let span = bounds.upperBound - bounds.lowerBound
            let minBar: CGFloat = 3
            let highY: CGFloat = day.high.map { trackTop + trackHeight * CGFloat((bounds.upperBound - $0) / span) } ?? trackTop
            let lowY: CGFloat = day.low.map { trackTop + trackHeight * CGFloat((bounds.upperBound - $0) / span) } ?? (trackTop + trackHeight)
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 4, height: trackHeight)
                    .position(x: centerX, y: trackTop + trackHeight / 2)
                if let low = day.low, let high = day.high, high >= low {
                    Capsule()
                        .fill(temperatureBarColor)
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
