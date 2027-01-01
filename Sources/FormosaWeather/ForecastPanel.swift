import Charts
import SwiftUI

struct ForecastPanel: View {
    let forecast: ShortForecast?
    let weeklyForecast: WeeklyForecast?
    let error: WeatherError?
    let isLoading: Bool
    @Binding var selectedDate: Date?
    @State private var hours = 24
    @State private var isHoveringReturn = false

    private static let headerHeight: CGFloat = 22
    private static let chartHeight: CGFloat = 140
    private static let detailContentHeight: CGFloat = 164

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let selectedDate {
                selectedDayView(for: selectedDate)
            } else {
                rollingForecastView(at: context.date)
            }
        }
    }

    private func rollingForecastView(at now: Date) -> some View {
        let end = now.addingTimeInterval(Double(hours) * 3_600)
        let segments = forecast?.temperatureSegments(from: now, through: end) ?? []
        let rain = forecast?.rainIntervals(from: now, through: end) ?? []
        let hasData = !segments.isEmpty || !rain.isEmpty

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("短期預報")
                    .font(.headline)
                Spacer()
                Picker("預報範圍", selection: $hours) {
                    Text("12 小時").tag(12)
                    Text("24 小時").tag(24)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            .frame(height: Self.headerHeight)

            VStack(alignment: .leading, spacing: 6) {
                if hasData {
                    timeline(
                        segments, rain: rain, start: now, end: end,
                        step: hours == 12 ? 3 : 6, isFullDay: false,
                        accessibilityTitle: "未來 \(hours) 小時氣溫與降雨預報"
                    )
                    legendRow(hasTemperature: !segments.isEmpty, hasRain: !rain.isEmpty)
                    if segments.isEmpty || rain.isEmpty {
                        Text(segments.isEmpty ? "此時段無氣溫預報" : "此時段無降雨機率")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if error == nil {
                    Text(isLoading ? "正在載入短期預報…" : "此時段無短期預報")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let error {
                    Text(hasData ? "更新失敗 · 顯示上次取得的預報" : error.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: Self.detailContentHeight, alignment: .top)
        }
    }

    private func selectedDayView(for date: Date) -> some View {
        let title = "\(WeatherTime.monthDay(for: date))（\(WeatherTime.shortWeekdayChar(for: date))）預報"
        let dayInterval = WeatherTime.dayInterval(for: date)
        let segments = forecast?.dayTemperatureSegments(for: date) ?? []
        let rain = forecast?.dayRainIntervals(for: date) ?? []
        let hasShortData = !segments.isEmpty || !rain.isEmpty
        let periods = weeklyForecast?.day(for: date)?.periods ?? []

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Button {
                    hours = 24
                    selectedDate = nil
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.caption2.weight(.semibold))
                        Text("未來 24 小時")
                            .font(.caption)
                    }
                    .foregroundStyle(isHoveringReturn ? Color.primary : Color.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isHoveringReturn = $0 }
                .accessibilityLabel("返回未來 24 小時預報")
            }
            .frame(height: Self.headerHeight)

            VStack(alignment: .leading, spacing: 6) {
                if hasShortData, let dayInterval {
                    timeline(
                        segments, rain: rain, start: dayInterval.start, end: dayInterval.end,
                        step: 6, isFullDay: true,
                        accessibilityTitle: "\(title)氣溫與降雨預報"
                    )
                    legendRow(hasTemperature: !segments.isEmpty, hasRain: !rain.isEmpty)
                    if segments.isEmpty || rain.isEmpty {
                        Text(segments.isEmpty ? "此日無氣溫預報" : "此日無降雨機率")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if !periods.isEmpty {
                    twelveHourPeriodsView(periods)
                } else if error == nil {
                    Text(isLoading ? "正在載入預報…" : "此日無預報資料")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if let error, !hasShortData, periods.isEmpty {
                    Text(error.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: Self.detailContentHeight, alignment: .top)
        }
    }

    private func twelveHourPeriodsView(_ periods: [WeeklyForecast.Period]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(periods) { period in
                periodRow(period)
            }
            Text("超出 3 日逐時預報範圍，依中央氣象署 12 小時時段顯示")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func periodRow(_ period: WeeklyForecast.Period) -> some View {
        let hour = WeatherTime.calendar.component(.hour, from: period.start)
        let label = (6..<18).contains(hour) ? "白天" : (hour >= 18 ? "夜間" : "凌晨")
        let range = "\(WeatherTime.hour(period.start))–\(WeatherTime.hour(period.end))"
        let rawSymbol = WeatherSymbol.name(for: period.weather)
        let symbol = rawSymbol == WeatherSymbol.unknown ? "questionmark" : rawSymbol
        let temperatureText = periodTemperatureText(low: period.low, high: period.high)
        let rainText = period.rain.map { "\($0)%" } ?? "—"

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.callout.weight(.medium))
                Text(range)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(width: 72, alignment: .leading)

            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(symbol == "sun.max" ? Color.orange : Color.secondary)
                .frame(width: 22)
                .accessibilityHidden(true)

            Text(period.weather ?? "天氣現象無資料")
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 1) {
                Text(temperatureText)
                    .font(.callout.weight(.medium).monospacedDigit())
                HStack(spacing: 3) {
                    Image(systemName: "drop.fill")
                        .font(.caption2)
                        .foregroundStyle(period.rain == nil ? Color.secondary : Color.blue)
                        .accessibilityHidden(true)
                    Text(rainText)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(period.rain == nil ? Color.secondary : Color.blue)
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(range)")
        .accessibilityValue("\(period.weather ?? "天氣現象無資料")，氣溫 \(temperatureText)，降雨機率 \(rainText)")
    }

    private func periodTemperatureText(low: Double?, high: Double?) -> String {
        switch (low, high) {
        case let (low?, high?):
            return "\(low.formatted(.number.precision(.fractionLength(0))))°–\(high.formatted(.number.precision(.fractionLength(0))))°"
        case let (nil, high?):
            return "最高 \(high.formatted(.number.precision(.fractionLength(0))))°"
        case let (low?, nil):
            return "最低 \(low.formatted(.number.precision(.fractionLength(0))))°"
        case (nil, nil):
            return "—"
        }
    }

    private func legendRow(hasTemperature: Bool, hasRain: Bool) -> some View {
        HStack(spacing: 14) {
            if hasTemperature {
                legend("氣溫", color: .orange)
            }
            if hasRain {
                legend("降雨機率（3 小時區間）", color: .blue)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func legend(_ title: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(title)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func timeline(
        _ segments: [[ForecastTemperature]], rain: [RainProbability],
        start: Date, end: Date, step: Int, isFullDay: Bool, accessibilityTitle: String
    ) -> some View {
        let horizonTemperatures = forecast?.temperatures.compactMap(\.celsius) ?? []
        let temperatures = horizonTemperatures.isEmpty
            ? segments.flatMap { $0.compactMap(\.celsius) }
            : horizonTemperatures
        let minimum = floor((temperatures.min() ?? 0) - 1)
        let maximum = ceil((temperatures.max() ?? 0) + 1)
        let temperatureSpan = max(maximum - minimum, 2)
        let temperatureTicks = Array(stride(from: minimum, through: maximum, by: max(1, ceil(temperatureSpan / 4))))
        // The lower band has its own zero baseline and maps 0–100% linearly.
        // Only the upper band uses the Celsius axis.
        let rainBaseline = minimum - temperatureSpan * 0.68
        let rainHeight = temperatureSpan * 0.48
        let calendar = WeatherTime.calendar
        let ticks = Self.timeTicks(from: start, through: end, step: step)
        let midnights = isFullDay ? [] : ticks.filter { calendar.component(.hour, from: $0) == 0 }

        return Chart {
            ForEach(midnights, id: \.self) { midnight in
                RuleMark(x: .value("日期分界", midnight))
                    .foregroundStyle(Color.secondary.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .accessibilityHidden(true)
            }
            ForEach(segments.indices, id: \.self) { index in
                ForEach(segments[index]) { point in
                    if let celsius = point.celsius {
                        LineMark(
                            x: .value("時間", point.date),
                            y: .value("氣溫", celsius),
                            series: .value("時段", index)
                        )
                        .interpolationMethod(.linear)
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)

                        PointMark(x: .value("時間", point.date), y: .value("氣溫", celsius))
                            .symbolSize(12)
                            .foregroundStyle(.orange)
                            .accessibilityLabel(WeatherTime.hour(point.date))
                            .accessibilityValue("\(celsius.formatted()) 度")
                    }
                }
            }
            if !rain.isEmpty {
                RuleMark(y: .value("降雨基線", rainBaseline))
                    .foregroundStyle(Color.secondary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
            }
            ForEach(rain) { interval in
                rainMarks(interval, start: start, end: end, baseline: rainBaseline, height: rainHeight)
            }
        }
        .chartXScale(domain: start...end, range: .plotDimension(padding: 16))
        .chartYScale(domain: yRange(
            hasTemperature: !segments.isEmpty, hasRain: !rain.isEmpty,
            minimum: minimum, maximum: maximum, rainBaseline: rainBaseline, rainHeight: rainHeight
        ))
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                AxisTick()
                AxisValueLabel(anchor: .top) {
                    if let date = value.as(Date.self) {
                        VStack(spacing: 1) {
                            Text(isFullDay && date == end ? "24:00" : WeatherTime.hour(date))
                            if !isFullDay && calendar.component(.hour, from: date) == 0 {
                                Text(WeatherTime.monthDay(for: date))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: segments.isEmpty ? [] : temperatureTicks) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let degrees = value.as(Double.self) { Text("\(degrees.formatted())°") }
                }
            }
        }
        .frame(height: Self.chartHeight)
        .accessibilityLabel(accessibilityTitle)
    }

    static func timeTicks(from start: Date, through end: Date, step: Int) -> [Date] {
        let calendar = WeatherTime.calendar
        guard let firstHour = calendar.dateInterval(of: .hour, for: start)?.start else { return [] }
        var ticks: [Date] = []
        var hour = firstHour
        while hour <= end {
            if hour >= start, calendar.component(.hour, from: hour).isMultiple(of: step) {
                ticks.append(hour)
            }
            guard let next = calendar.date(byAdding: .hour, value: 1, to: hour) else { break }
            hour = next
        }
        return ticks
    }

    private func yRange(
        hasTemperature: Bool, hasRain: Bool, minimum: Double, maximum: Double,
        rainBaseline: Double, rainHeight: Double
    ) -> ClosedRange<Double> {
        guard hasRain else { return minimum...maximum }
        let bottom = rainBaseline - rainHeight * 0.06
        let top = hasTemperature ? maximum : rainBaseline + rainHeight * 1.25
        return bottom...top
    }

    @ChartContentBuilder
    private func rainMarks(
        _ interval: RainProbability, start: Date, end: Date, baseline: Double, height: Double
    ) -> some ChartContent {
        let visibleStart = max(interval.start, start)
        let visibleEnd = min(interval.end, end)
        let width = visibleEnd.timeIntervalSince(visibleStart)
        let center = visibleStart.addingTimeInterval(width / 2)
        let inset = min(300, width / 5)
        let top = baseline + height * (Double(interval.percent ?? 0) / 100)
        let range = "\(WeatherTime.hour(interval.start))–\(WeatherTime.hour(interval.end))"
        let value = interval.percent.map { "降雨機率百分之\($0)" } ?? "降雨機率無資料"
        let caption = interval.percent.map { "\($0)%" } ?? "—"
        let clipsNarrowEnd = visibleEnd < interval.end && width < 3_600

        if let percent = interval.percent, percent > 0 {
            RectangleMark(
                xStart: .value("開始", visibleStart.addingTimeInterval(inset)),
                xEnd: .value("結束", visibleEnd.addingTimeInterval(-inset)),
                yStart: .value("降雨基線", baseline),
                yEnd: .value("降雨比例", top)
            )
            .foregroundStyle(Color.blue.opacity(0.65))
            .cornerRadius(3)
            .accessibilityHidden(true)
        }

        PointMark(x: .value("時間", center), y: .value("降雨比例", top))
            .symbolSize(0)
            .foregroundStyle(.clear)
            .annotation(position: .top, spacing: width < 3_600 ? 12 : 3) {
                if !clipsNarrowEnd {
                    Text(caption)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.primary)
                        .fixedSize()
                }
            }
            .accessibilityLabel(range)
            .accessibilityValue(value)
    }
}
