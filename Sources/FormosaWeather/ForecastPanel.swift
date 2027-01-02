import AppKit
import Charts
import SwiftUI

struct ForecastPanel: View {
    let forecast: ShortForecast?
    let weeklyForecast: WeeklyForecast?
    let error: WeatherError?
    let isLoading: Bool
    @Binding var selectedDate: Date?
    @AppStorage("shortForecastHours") private var hours = 24
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHoveringReturn = false
    @State private var hoveredDate: Date?

    private static let headerHeight: CGFloat = 22
    private static let chartHeight: CGFloat = 140
    private static let detailContentHeight: CGFloat = 164

    private var temperatureColor: Color {
        colorScheme == .dark ? .orange : Color(red: 0.85, green: 0.40, blue: 0.04)
    }

    private var apparentLineColor: Color {
        colorScheme == .dark
            ? Color(red: 1.0, green: 0.76, blue: 0.48).opacity(0.72)
            : Color(red: 0.54, green: 0.28, blue: 0.10).opacity(0.78)
    }

    private var apparentLegendColor: Color {
        colorScheme == .dark
            ? Color(red: 1.0, green: 0.76, blue: 0.48).opacity(0.82)
            : Color(red: 0.54, green: 0.28, blue: 0.10).opacity(0.85)
    }

    private var rainColor: Color {
        colorScheme == .dark ? .blue : Color(red: 0.05, green: 0.38, blue: 0.82)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let selectedDate {
                selectedDayView(for: selectedDate)
            } else {
                rollingForecastView(at: context.date)
            }
        }
        .onChange(of: selectedDate) { _ in hoveredDate = nil }
        .onChange(of: hours) { _ in hoveredDate = nil }
    }

    private func rollingForecastView(at now: Date) -> some View {
        let end = now.addingTimeInterval(Double(hours) * 3_600)
        let segments = forecast?.temperatureSegments(from: now, through: end) ?? []
        let apparentSegments = forecast?.apparentTemperatureSegments(from: now, through: end) ?? []
        let rain = forecast?.rainIntervals(from: now, through: end) ?? []
        let hasData = !segments.isEmpty || !apparentSegments.isEmpty || !rain.isEmpty

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("短期預報")
                    .font(.headline)
                Spacer()
                Picker("預報範圍", selection: $hours) {
                    Text("6 小時").tag(6)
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
                    let step = switch hours {
                    case 6: 2
                    case 12: 3
                    default: 6
                    }
                    timeline(
                        segments, apparentSegments: apparentSegments, rain: rain, start: now, end: end,
                        step: step, isFullDay: false,
                        accessibilityTitle: "未來 \(hours) 小時氣溫與降雨預報"
                    )
                    legendRow(
                        hasTemperature: !segments.isEmpty,
                        hasApparent: !apparentSegments.isEmpty,
                        hasRain: !rain.isEmpty
                    )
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
        let apparentSegments = forecast?.dayApparentTemperatureSegments(for: date) ?? []
        let rain = forecast?.dayRainIntervals(for: date) ?? []
        let hasShortData = !segments.isEmpty || !apparentSegments.isEmpty || !rain.isEmpty
        let periods = weeklyForecast?.day(for: date)?.periods ?? []

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Button {
                    selectedDate = nil
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.caption2.weight(.semibold))
                        Text("回短期預報")
                            .font(.caption)
                    }
                    .foregroundStyle(isHoveringReturn ? Color.primary : Color.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isHoveringReturn = $0 }
                .accessibilityLabel("返回短期預報")
            }
            .frame(height: Self.headerHeight)

            VStack(alignment: .leading, spacing: 6) {
                if hasShortData, let dayInterval {
                    timeline(
                        segments, apparentSegments: apparentSegments, rain: rain,
                        start: dayInterval.start, end: dayInterval.end,
                        step: 6, isFullDay: true,
                        accessibilityTitle: "\(title)氣溫與降雨預報"
                    )
                    legendRow(
                        hasTemperature: !segments.isEmpty,
                        hasApparent: !apparentSegments.isEmpty,
                        hasRain: !rain.isEmpty
                    )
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
        let symbol = WeatherSymbol.name(for: period.weather)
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

            WeatherSymbolImage(symbol: symbol, size: 16, weight: .medium, compactUnknown: true)
                .foregroundStyle(symbol == "sun.max" ? temperatureColor : Color.secondary)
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
                        .foregroundStyle(period.rain == nil ? Color.secondary : rainColor)
                        .accessibilityHidden(true)
                    Text(rainText)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(period.rain == nil ? Color.secondary : rainColor)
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

    private func legendRow(hasTemperature: Bool, hasApparent: Bool, hasRain: Bool) -> some View {
        HStack(spacing: 12) {
            if hasTemperature {
                legend("氣溫", color: temperatureColor)
            }
            if hasApparent {
                dashedLegend("體感", color: apparentLegendColor)
            }
            if hasRain {
                legend("降雨機率（3 小時區間）", color: rainColor)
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

    private func dashedLegend(_ title: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 3))
                path.addLine(to: CGPoint(x: 12, y: 3))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
            .frame(width: 12, height: 6)
            .accessibilityHidden(true)
            Text(title)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func timeline(
        _ segments: [[ForecastTemperature]],
        apparentSegments: [[ForecastTemperature]],
        rain: [RainProbability],
        start: Date, end: Date, step: Int, isFullDay: Bool, accessibilityTitle: String
    ) -> some View {
        let horizonTemperatures = (forecast?.temperatures.compactMap(\.celsius) ?? [])
            + (forecast?.apparentTemperatures.compactMap(\.celsius) ?? [])
        let temperatures = horizonTemperatures.isEmpty
            ? segments.flatMap { $0.compactMap(\.celsius) } + apparentSegments.flatMap { $0.compactMap(\.celsius) }
            : horizonTemperatures
        let minimum = floor((temperatures.min() ?? 0) - 1)
        let maximum = ceil((temperatures.max() ?? 0) + 3)
        let temperatureSpan = max(maximum - minimum, 2)
        let temperatureTicks = Array(stride(from: minimum, through: maximum, by: max(1, ceil(temperatureSpan / 4))))
        // The lower band has its own zero baseline and maps 0–100% linearly.
        // Only the upper band uses the Celsius axis.
        let rainBaseline = minimum - temperatureSpan * 0.68
        let rainHeight = temperatureSpan * 0.48
        let calendar = WeatherTime.calendar
        let ticks = Self.timeTicks(from: start, through: end, step: step)
        let midnights = isFullDay ? [] : ticks.filter { calendar.component(.hour, from: $0) == 0 }
        let validPoints = segments.flatMap { $0 }.filter { $0.celsius != nil }
        let validApparentPoints = apparentSegments.flatMap { $0 }.filter { $0.celsius != nil }
        let hoveredPoint = hoveredDate.flatMap { Self.nearestTemperature(to: $0, in: validPoints) }
        let hoveredApparent = hoveredPoint.flatMap { Self.nearestTemperature(to: $0.date, in: validApparentPoints)?.celsius }
        let hoveredRainInterval = hoveredPoint.flatMap { point in
            rain.first { point.date >= $0.start && point.date < $0.end }
        }
        let hoveredRain = hoveredRainInterval?.percent
        let ruleBottom = rain.isEmpty ? minimum : rainBaseline

        return Chart {
            ForEach(midnights, id: \.self) { midnight in
                RuleMark(x: .value("日期分界", midnight))
                    .foregroundStyle(Color.secondary.opacity(hoveredPoint == nil ? 0.4 : 0.2))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .accessibilityHidden(true)
            }
            if let hoveredPoint, let celsius = hoveredPoint.celsius {
                RuleMark(
                    x: .value("檢視時間", hoveredPoint.date),
                    yStart: .value("底部", ruleBottom),
                    yEnd: .value("氣溫", celsius)
                )
                .foregroundStyle(Color.primary.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .accessibilityHidden(true)
            }
            ForEach(apparentSegments.indices, id: \.self) { index in
                ForEach(apparentSegments[index]) { point in
                    if let celsius = point.celsius {
                        LineMark(
                            x: .value("時間", point.date),
                            y: .value("氣溫", celsius),
                            series: .value("時段", "apparent-\(index)")
                        )
                        .interpolationMethod(.linear)
                        .foregroundStyle(apparentLineColor)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .accessibilityHidden(true)
                    }
                }
            }
            ForEach(segments.indices, id: \.self) { index in
                ForEach(segments[index]) { point in
                    if let celsius = point.celsius {
                        LineMark(
                            x: .value("時間", point.date),
                            y: .value("氣溫", celsius),
                            series: .value("時段", "temp-\(index)")
                        )
                        .interpolationMethod(.linear)
                        .foregroundStyle(temperatureColor)
                        .accessibilityHidden(true)

                        PointMark(x: .value("時間", point.date), y: .value("氣溫", celsius))
                            .symbolSize(12)
                            .foregroundStyle(temperatureColor)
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
                let emphasis: RainEmphasis = if hoveredPoint == nil {
                    .normal
                } else if hoveredRainInterval?.id == interval.id {
                    .highlighted
                } else {
                    .dimmed
                }
                rainMarks(
                    interval, start: start, end: end,
                    baseline: rainBaseline, height: rainHeight,
                    emphasis: emphasis
                )
            }
        }
        .chartXScale(domain: start...end, range: .plotDimension(padding: 16))
        .chartYScale(domain: yRange(
            hasTemperature: !segments.isEmpty, hasRain: !rain.isEmpty,
            minimum: minimum, maximum: maximum, rainBaseline: rainBaseline, rainHeight: rainHeight
        ))
        .chartXAxis {
            let overlapWindow = end.timeIntervalSince(start) * 0.14
            AxisMarks(values: ticks) { value in
                AxisTick()
                AxisValueLabel(anchor: .top) {
                    if let date = value.as(Date.self) {
                        let overlapsHover = hoveredPoint.map {
                            abs($0.date.timeIntervalSince(date)) < overlapWindow
                        } ?? false
                        Group {
                            if isFullDay {
                                Text(date == end ? "24:00" : WeatherTime.hour(date))
                            } else if calendar.component(.hour, from: date) == 0 {
                                Text(WeatherTime.monthDay(for: date))
                                    .fontWeight(.medium)
                                    .foregroundStyle(.primary)
                            } else {
                                Text(WeatherTime.hour(date))
                            }
                        }
                        .opacity(overlapsHover ? 0 : 1)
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
        .chartOverlay { proxy in
            GeometryReader { geometry in
                let plotFrame = Self.plotFrame(in: geometry, proxy: proxy)
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case let .active(location):
                                let x = location.x - plotFrame.minX
                                if x >= 0, x <= plotFrame.width, let date = proxy.value(atX: x, as: Date.self) {
                                    hoveredDate = date
                                } else {
                                    hoveredDate = nil
                                }
                            case .ended:
                                hoveredDate = nil
                            }
                        }

                    if let hoveredPoint, let celsius = hoveredPoint.celsius,
                       let rawX = proxy.position(forX: hoveredPoint.date),
                       let rawY = proxy.position(forY: celsius) {
                        let pointX = plotFrame.minX + rawX
                        let pointY = plotFrame.minY + rawY

                        // Glowing ring marker on top of the active point
                        ZStack {
                            Circle()
                                .fill(temperatureColor.opacity(0.28))
                                .frame(width: 22, height: 22)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 11, height: 11)
                            Circle()
                                .fill(temperatureColor)
                                .frame(width: 7.5, height: 7.5)
                        }
                        .position(x: pointX, y: pointY)
                        .allowsHitTesting(false)

                        let halfBadge: CGFloat = (hoveredApparent != nil || hoveredRain != nil) ? 62 : 40
                        let clampedX = min(
                            max(pointX, plotFrame.minX + halfBadge),
                            max(plotFrame.minX + halfBadge, plotFrame.maxX - halfBadge)
                        )
                        let arrowOffset = min(max(pointX - clampedX, -(halfBadge - 12)), halfBadge - 12)
                        // Compact two-row bubble (~40pt tall): stay above unless the node is right near the top edge.
                        let placeBelow = (pointY - plotFrame.minY) < 34
                        // Keep a consistent 7pt gap between the pointer tip and the 11pt outer halo radius
                        // (11pt halo + 7pt gap + ~21pt half tooltip height = 39pt).
                        let tooltipY = placeBelow ? pointY + 39 : pointY - 39

                        hoverTooltip(
                            date: hoveredPoint.date,
                            celsius: celsius,
                            apparentCelsius: hoveredApparent,
                            rainPercent: hoveredRain,
                            showDayPrefix: !isFullDay,
                            arrowOffset: arrowOffset,
                            placeBelow: placeBelow
                        )
                        .fixedSize()
                        .position(x: clampedX, y: tooltipY)
                        .allowsHitTesting(false)

                        let axisLabel = isFullDay && hoveredPoint.date == end
                            ? "24:00"
                            : WeatherTime.hour(hoveredPoint.date)
                        let pillHalfWidth: CGFloat = 24
                        let pillX = min(
                            max(pointX, plotFrame.minX + pillHalfWidth),
                            max(plotFrame.minX + pillHalfWidth, plotFrame.maxX - pillHalfWidth)
                        )
                        Text(axisLabel)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                colorScheme == .dark ? Color.white.opacity(0.92) : Color.black.opacity(0.88),
                                in: RoundedRectangle(cornerRadius: 4)
                            )
                            .position(x: pillX, y: plotFrame.maxY + 10)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .frame(height: Self.chartHeight)
        .onChange(of: hoveredPoint?.date) { newDate in
            if newDate != nil {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        }
        .accessibilityLabel(accessibilityTitle)
    }

    private func hoverTooltip(
        date: Date, celsius: Double, apparentCelsius: Double?, rainPercent: Int?,
        showDayPrefix: Bool, arrowOffset: CGFloat, placeBelow: Bool
    ) -> some View {
        let timeLabel = showDayPrefix
            ? "\(WeatherTime.monthDay(for: date)) \(WeatherTime.hour(date))"
            : WeatherTime.hour(date)
        let pointer = TooltipPointer(pointingUp: placeBelow)
            .fill(.regularMaterial)
            .frame(width: 10, height: 5)
            .overlay {
                TooltipPointer(pointingUp: placeBelow)
                    .stroke(Color.primary.opacity(0.16), lineWidth: 0.5)
            }
            .offset(x: arrowOffset, y: placeBelow ? 0.5 : -0.5)

        return VStack(spacing: 0) {
            if placeBelow { pointer }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 12) {
                    Text(timeLabel)
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .fixedSize()
                    if let rainPercent {
                        Spacer(minLength: 4)
                        HStack(spacing: 2) {
                            Image(systemName: "drop")
                                .font(.system(size: 9, weight: .medium))
                            Text("\(rainPercent)%")
                                .font(.caption2.weight(.medium).monospacedDigit())
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .foregroundStyle(rainColor)
                        .fixedSize()
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(celsius.formatted(.number.precision(.fractionLength(0...1))))°C")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(temperatureColor)
                        .lineLimit(1)
                        .fixedSize()
                    if let apparentCelsius {
                        HStack(spacing: 2) {
                            Text("體感")
                                .foregroundStyle(.secondary)
                            Text("\(apparentCelsius.formatted(.number.precision(.fractionLength(0...1))))°")
                                .foregroundStyle(.primary)
                        }
                        .font(.caption2.monospacedDigit())
                        .lineLimit(1)
                        .fixedSize()
                    }
                }
                .fixedSize()
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.5)
            }
            if !placeBelow { pointer }
        }
        .fixedSize()
        .shadow(color: .black.opacity(0.24), radius: 5, y: 2)
    }

    private static func plotFrame(in geometry: GeometryProxy, proxy: ChartProxy) -> CGRect {
        if #available(macOS 14.0, *), let anchor = proxy.plotFrame {
            return geometry[anchor]
        }
        return geometry[proxy.plotAreaFrame]
    }

    static func nearestTemperature(to target: Date, in points: [ForecastTemperature]) -> ForecastTemperature? {
        guard let nearest = points.min(by: {
            abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target))
        }) else {
            return nil
        }
        return abs(nearest.date.timeIntervalSince(target)) <= 5_400 ? nearest : nil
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

    private enum RainEmphasis {
        case normal
        case highlighted
        case dimmed
    }

    @ChartContentBuilder
    private func rainMarks(
        _ interval: RainProbability, start: Date, end: Date, baseline: Double, height: Double,
        emphasis: RainEmphasis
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

        let barOpacity: Double = switch emphasis {
        case .normal: 0.65
        case .highlighted: 0.95
        case .dimmed: 0.22
        }

        if let percent = interval.percent, percent > 0 {
            RectangleMark(
                xStart: .value("開始", visibleStart.addingTimeInterval(inset)),
                xEnd: .value("結束", visibleEnd.addingTimeInterval(-inset)),
                yStart: .value("降雨基線", baseline),
                yEnd: .value("降雨比例", top)
            )
            .foregroundStyle(rainColor.opacity(barOpacity))
            .cornerRadius(3)
            .accessibilityHidden(true)
        }

        PointMark(x: .value("時間", center), y: .value("降雨比例", top))
            .symbolSize(0)
            .foregroundStyle(.clear)
            .annotation(position: .top, spacing: width < 3_600 ? 12 : 3) {
                if !clipsNarrowEnd {
                    let textColor: Color = if interval.percent == nil {
                        .secondary
                    } else if emphasis == .dimmed {
                        rainColor.opacity(0.45)
                    } else {
                        rainColor
                    }
                    Text(caption)
                        .font(.caption2.weight(emphasis == .highlighted ? .bold : .medium).monospacedDigit())
                        .foregroundStyle(textColor)
                        .fixedSize()
                }
            }
            .accessibilityLabel(range)
            .accessibilityValue(value)
    }
}

private struct TooltipPointer: Shape {
    var pointingUp = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if pointingUp {
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        } else {
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
        path.closeSubpath()
        return path
    }
}
