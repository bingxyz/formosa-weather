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
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("氣溫預報")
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
                if segments.isEmpty {
                    Text(isLoading ? "正在載入短期預報…" : "此時段無氣溫預報")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    temperatureChart(segments, start: context.date, end: end)
                }
                Divider()
                rainOutlook(rain)
                if let error {
                    Text(segments.isEmpty && rain.isEmpty ? error.localizedDescription : "更新失敗 · 顯示上次取得的預報")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func rainOutlook(_ intervals: [RainProbability]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label("降雨機率", systemImage: "drop")
                    .font(.headline)
                Spacer()
                Text("氣象署 3 小時區間")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if intervals.isEmpty {
                Text(isLoading ? "正在載入降雨預報…" : "此時段無降雨機率")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(intervals) { interval in
                        let range = "\(WeatherTime.hour(interval.start))–\(WeatherTime.hour(interval.end))"
                        VStack(spacing: 3) {
                            Text(interval.percent.map { "\($0)%" } ?? "—")
                                .font(.body.weight(.medium).monospacedDigit())
                            Text(range)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(range)
                        .accessibilityValue(interval.percent.map { "降雨機率百分之\($0)" } ?? "降雨機率無資料")
                    }
                }
            }
        }
    }

    private func temperatureChart(_ segments: [[ForecastTemperature]], start: Date, end: Date) -> some View {
        let temperatures = segments.flatMap { $0.compactMap(\.celsius) }
        let minimum = floor((temperatures.min() ?? 0) - 1)
        let maximum = ceil((temperatures.max() ?? 0) + 1)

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
                        .foregroundStyle(Color.accentColor)

                        PointMark(x: .value("時間", point.date), y: .value("氣溫", celsius))
                            .symbolSize(14)
                            .foregroundStyle(Color.accentColor)
                            .accessibilityLabel(WeatherTime.hour(point.date))
                            .accessibilityValue("\(celsius.formatted()) 度")
                    }
                }
            }
        }
        .chartXScale(domain: start...end, range: .plotDimension(padding: 16))
        .chartYScale(domain: minimum...maximum)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisTick()
                AxisValueLabel(anchor: .top) {
                    if let date = value.as(Date.self) { Text(WeatherTime.hour(date)) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let degrees = value.as(Double.self) { Text("\(degrees.formatted())°") }
                }
            }
        }
        .frame(height: 105)
        .accessibilityLabel("未來 \(hours) 小時氣溫預報")
    }
}
