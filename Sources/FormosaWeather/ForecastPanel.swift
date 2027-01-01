import Charts
import SwiftUI

struct ForecastPanel: View {
    let forecast: ShortForecast?
    let error: WeatherError?
    let isLoading: Bool
    @State private var hours = 24

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let end = context.date.addingTimeInterval(Double(hours) * 3_600)
            let segments = forecast?.temperatureSegments(from: context.date, through: end) ?? []
            let rain = forecast?.rainIntervals(from: context.date, through: end) ?? []
            let hasData = !segments.isEmpty || !rain.isEmpty

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("未來 \(hours) 小時")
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
                if hasData {
                    timeline(segments, rain: rain, start: context.date, end: end)
                    HStack(spacing: 14) {
                        if !segments.isEmpty {
                            legend("氣溫", color: .orange)
                        }
                        if !rain.isEmpty {
                            legend("降雨機率（3 小時區間）", color: .blue)
                        }
                    }
                    .frame(maxWidth: .infinity)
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
        }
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
        _ segments: [[ForecastTemperature]], rain: [RainProbability], start: Date, end: Date
    ) -> some View {
        let temperatures = segments.flatMap { $0.compactMap(\.celsius) }
        let minimum = floor((temperatures.min() ?? 0) - 1)
        let maximum = ceil((temperatures.max() ?? 0) + 1)
        let temperatureSpan = maximum - minimum
        let temperatureTicks = Array(stride(from: minimum, through: maximum, by: ceil(temperatureSpan / 4)))
        // The lower band has its own zero baseline and maps 0–100% linearly.
        // Only the upper band uses the Celsius axis.
        let rainBaseline = minimum - temperatureSpan
        let rainHeight = temperatureSpan * 0.72

        return Chart {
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
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisTick()
                AxisValueLabel(anchor: .top) {
                    if let date = value.as(Date.self) { Text(WeatherTime.hour(date)) }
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
        .frame(height: !segments.isEmpty && !rain.isEmpty ? 198 : 115)
        .accessibilityLabel("未來 \(hours) 小時氣溫與降雨預報")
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
                Text(caption)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.primary)
                    .fixedSize()
            }
            .accessibilityLabel(range)
            .accessibilityValue(value)
    }
}
