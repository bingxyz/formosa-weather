import AppKit
import SwiftUI

@MainActor
final class StationDetailPanelController {
    private var panel: NSPanel?
    private var hostingController: NSHostingController<StationDetailContainerView>?
    private var isTriggerHovered = false
    private var isPanelHovered = false
    private var showTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var pendingPresentation: Presentation?

    struct Presentation {
        let anchorView: NSView
        let observation: Observation
        let region: WeatherRegion
        let usesCurrentLocation: Bool
    }

    func setTriggerHovered(
        _ hovering: Bool,
        anchorView: NSView?,
        observation: Observation,
        region: WeatherRegion,
        usesCurrentLocation: Bool
    ) {
        isTriggerHovered = hovering
        if hovering {
            guard let anchorView, anchorView.window != nil else { return }
            hideTask?.cancel()
            hideTask = nil
            let next = Presentation(
                anchorView: anchorView,
                observation: observation,
                region: region,
                usesCurrentLocation: usesCurrentLocation
            )
            pendingPresentation = next
            if panel?.isVisible == true {
                show(next)
            } else {
                showTask?.cancel()
                showTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(140))
                    guard let self, !Task.isCancelled, self.isTriggerHovered, let presentation = self.pendingPresentation else {
                        return
                    }
                    self.show(presentation)
                }
            }
        } else {
            showTask?.cancel()
            showTask = nil
            scheduleHideIfNeeded()
        }
    }

    func closeImmediately() {
        isTriggerHovered = false
        isPanelHovered = false
        showTask?.cancel()
        showTask = nil
        hideTask?.cancel()
        hideTask = nil
        pendingPresentation = nil
        panel?.orderOut(nil)
    }

    private func setPanelHovered(_ hovering: Bool) {
        isPanelHovered = hovering
        if hovering {
            hideTask?.cancel()
            hideTask = nil
        } else {
            scheduleHideIfNeeded()
        }
    }

    private func scheduleHideIfNeeded() {
        guard !isTriggerHovered, !isPanelHovered else { return }
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard let self, !Task.isCancelled, !self.isTriggerHovered, !self.isPanelHovered else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func show(_ presentation: Presentation) {
        let rootView = StationDetailContainerView(
            observation: presentation.observation,
            region: presentation.region,
            usesCurrentLocation: presentation.usesCurrentLocation,
            onHoverChange: { [weak self] hovering in
                self?.setPanelHovered(hovering)
            }
        )

        let panel: NSPanel
        let hosting: NSHostingController<StationDetailContainerView>
        if let existingPanel = self.panel, let existingHosting = self.hostingController {
            panel = existingPanel
            hosting = existingHosting
            hosting.rootView = rootView
        } else {
            hosting = NSHostingController(rootView: rootView)
            let created = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 292, height: 480),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isFloatingPanel = true
            created.level = .popUpMenu
            created.isOpaque = false
            created.backgroundColor = .clear
            created.hasShadow = true
            created.hidesOnDeactivate = true
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

            hosting.view.wantsLayer = true
            hosting.view.layer?.backgroundColor = NSColor.clear.cgColor

            let cornerRadius: CGFloat = 18
            if #available(macOS 26.0, *) {
                let glassView = NSGlassEffectView()
                glassView.cornerRadius = cornerRadius
                glassView.contentView = hosting.view
                created.contentView = glassView
            } else {
                let visualEffect = NSVisualEffectView()
                visualEffect.material = .popover
                visualEffect.blendingMode = .behindWindow
                visualEffect.state = .active
                visualEffect.maskImage = Self.roundedMaskImage(cornerRadius: cornerRadius)

                hosting.view.translatesAutoresizingMaskIntoConstraints = false
                visualEffect.addSubview(hosting.view)
                NSLayoutConstraint.activate([
                    hosting.view.topAnchor.constraint(equalTo: visualEffect.topAnchor),
                    hosting.view.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor),
                    hosting.view.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
                    hosting.view.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
                ])
                created.contentView = visualEffect
            }

            self.panel = created
            self.hostingController = hosting
            panel = created
        }

        guard let anchorWindow = presentation.anchorView.window else { return }
        hosting.view.layoutSubtreeIfNeeded()
        let fitting = hosting.view.fittingSize
        let width: CGFloat = 292
        let screenFrame = anchorWindow.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxHeight = max(320, screenFrame.height - 24)
        let height = min(max(fitting.height, 260), maxHeight)

        let visibleInWindow = presentation.anchorView.convert(presentation.anchorView.bounds, to: nil)
        let anchorFrame = anchorWindow.convertToScreen(visibleInWindow)
        let gap: CGFloat = 8
        let preferredRightX = anchorFrame.maxX + gap
        let preferredLeftX = anchorFrame.minX - gap - width
        let originX: CGFloat
        if preferredRightX + width <= screenFrame.maxX - 8 {
            originX = preferredRightX
        } else if preferredLeftX >= screenFrame.minX + 8 {
            originX = preferredLeftX
        } else {
            originX = max(screenFrame.minX + 8, min(preferredLeftX, screenFrame.maxX - width - 8))
        }

        let topAlignedY = anchorFrame.maxY - height
        let originY = max(screenFrame.minY + 8, min(topAlignedY, screenFrame.maxY - height - 8))

        panel.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
        panel.invalidateShadow()
        panel.orderFront(nil)
    }

    private static func roundedMaskImage(cornerRadius: CGFloat) -> NSImage {
        let edge = cornerRadius * 2 + 2
        let size = NSSize(width: edge, height: edge)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(
            top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius
        )
        image.resizingMode = .stretch
        return image
    }
}

private struct StationDetailContainerView: View {
    let observation: Observation
    let region: WeatherRegion
    let usesCurrentLocation: Bool
    let onHoverChange: (Bool) -> Void

    var body: some View {
        StationDetailView(
            observation: observation,
            region: region,
            usesCurrentLocation: usesCurrentLocation
        )
        .frame(width: 292)
        .onHover(perform: onHoverChange)
    }
}

struct StationDetailView: View {
    let observation: Observation
    let region: WeatherRegion
    let usesCurrentLocation: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let solar = SolarTimes.calculate(
            for: .now,
            latitude: region.latitude,
            longitude: region.longitude
        )

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 9) {
                headerRow
                atmosphericCard
                windSection
                if let solar {
                    solarSection(solar)
                }
                stationInfoSection
                Text("資料來源：中央氣象署")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var headerRow: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(displayStationTitle)
                .font(.headline)
                .lineLimit(1)
            Spacer()
            Text("\(shortClock(observation.date)) 更新")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var atmosphericCard: some View {
        VStack(spacing: 0) {
            metricRow(
                icon: "gauge.with.dots.needle.bottom.50percent",
                iconColor: .secondary,
                title: "測站氣壓",
                value: observation.airPressure.map {
                    "\($0.formatted(.number.grouping(.never).precision(.fractionLength(1)))) hPa"
                } ?? "—"
            )
            Divider().opacity(0.45)
            metricRow(
                icon: "drop.halffull",
                iconColor: accentBlue,
                title: "露點溫度",
                value: observation.dewPoint.map {
                    "\($0.formatted(.number.precision(.fractionLength(1))))°C"
                } ?? "—"
            )
            if let visibility = observation.visibility {
                Divider().opacity(0.45)
                metricRow(
                    icon: "eye",
                    iconColor: .secondary,
                    title: "能見度",
                    value: visibility.contains("公里") ? visibility : "\(visibility) 公里"
                )
            }
            if let sunshine = observation.sunshineDuration {
                Divider().opacity(0.45)
                metricRow(
                    icon: "sun.max.fill",
                    iconColor: solarGold,
                    title: "今日日照",
                    value: "\(sunshine.formatted(.number.precision(.fractionLength(1)))) 小時"
                )
            }
        }
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(cardBorder)
    }

    private func metricRow(icon: String, iconColor: Color, title: String, value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.callout)
                .foregroundStyle(iconColor)
                .frame(width: 18)
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
    }

    private var windSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("風力觀測")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    WindCompassView(
                        degrees: (observation.windSpeed ?? 0) > 0 ? observation.windDirection : nil,
                        directionLabel: (observation.windSpeed ?? 0) > 0 ? observation.windDirectionLabel : ((observation.windSpeed ?? -1) == 0 ? "無風" : nil),
                        accentColor: accentBlue,
                        isDark: colorScheme == .dark
                    )
                    .frame(width: 58, height: 58)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(
                                observation.windSpeed.map {
                                    $0.formatted(.number.precision(.fractionLength(1)))
                                } ?? "—"
                            )
                            .font(.system(size: 24, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            Text("m/s")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        if let beaufort = observation.beaufortScale {
                            Text("蒲福風級 \(beaufort) 級")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }

                if let gustSpeed = observation.gustSpeed, gustSpeed > 0 {
                    Divider().opacity(0.45)
                    VStack(spacing: 4) {
                        HStack {
                            Text("今日最大陣風")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(gustSpeed.formatted(.number.precision(.fractionLength(1)))) m/s")
                                .fontWeight(.semibold)
                                .monospacedDigit()
                        }
                        if let occurredSummary = gustOccurredSummary {
                            HStack {
                                Text("發生時間")
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(occurredSummary)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                    .font(.caption)
                }
            }
            .padding(10)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(cardBorder)
        }
    }

    private func solarSection(_ solar: SolarTimes) -> some View {
        let now = Date.now
        let progress = solar.daylightProgress(at: now)
        let status = solar.statusText(at: now, latitude: region.latitude, longitude: region.longitude)

        return VStack(alignment: .leading, spacing: 5) {
            Text("日出與日落")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            VStack(spacing: 8) {
                HStack {
                    Text("日照進度")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(status)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(progress != nil ? solarGold : .secondary)
                        .monospacedDigit()
                }

                SolarArcView(
                    progress: progress,
                    goldColor: solarGold,
                    isDark: colorScheme == .dark
                )
                .frame(height: 48)

                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("日出")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            Image(systemName: "sunrise.fill")
                                .font(.caption)
                                .foregroundStyle(solarGold)
                            Text(shortClock(solar.sunrise))
                                .font(.callout.weight(.semibold))
                                .monospacedDigit()
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("日落")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            Image(systemName: "sunset.fill")
                                .font(.caption)
                                .foregroundStyle(solarGold)
                            Text(shortClock(solar.sunset))
                                .font(.callout.weight(.semibold))
                                .monospacedDigit()
                        }
                    }
                }
            }
            .padding(10)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(cardBorder)
        }
    }

    private var stationInfoSection: some View {
        let kilometers = (observation.distance / 1_000).formatted(.number.precision(.fractionLength(1)))
        let distanceLabel = usesCurrentLocation ? "距目前位置" : "距\(region.district)代表點"

        return VStack(alignment: .leading, spacing: 5) {
            Text("測站資訊")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            VStack(spacing: 5) {
                infoRow(title: "測站代號", value: observation.stationID)
                if let area = observation.administrativeArea {
                    infoRow(title: "所在行政區", value: area)
                }
                if let altitude = observation.altitude {
                    infoRow(
                        title: "海拔高度",
                        value: "\(altitude.formatted(.number.precision(.fractionLength(0...1)))) m"
                    )
                }
                infoRow(title: distanceLabel, value: "\(kilometers) 公里")
                infoRow(title: "資料集", value: observation.dataset.rawValue)
            }
            .padding(10)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(cardBorder)
        }
    }

    private func infoRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .foregroundStyle(.primary)
                .monospacedDigit()
        }
        .font(.caption)
    }

    private var displayStationTitle: String {
        observation.stationName.hasSuffix("站") ? observation.stationName : "\(observation.stationName)站"
    }

    private var gustOccurredSummary: String? {
        var parts: [String] = []
        if let time = observation.gustOccurredAt {
            parts.append(shortClock(time))
        }
        if let dir = observation.gustDirectionLabel {
            parts.append("\(dir)風")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08), lineWidth: 0.5)
    }

    private var accentBlue: Color {
        colorScheme == .dark ? Color(red: 0.42, green: 0.72, blue: 1.0) : Color(red: 0.06, green: 0.42, blue: 0.86)
    }

    private var solarGold: Color {
        colorScheme == .dark ? Color(red: 0.96, green: 0.76, blue: 0.34) : Color(red: 0.84, green: 0.54, blue: 0.06)
    }

    private func shortClock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

private struct WindCompassView: View {
    let degrees: Double?
    let directionLabel: String?
    let accentColor: Color
    let isDark: Bool

    var body: some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let ringRadius = min(size.width, size.height) / 2 - 5

                let ring = Path(ellipseIn: CGRect(
                    x: center.x - ringRadius,
                    y: center.y - ringRadius,
                    width: ringRadius * 2,
                    height: ringRadius * 2
                ))
                context.stroke(ring, with: .color(.primary.opacity(isDark ? 0.24 : 0.20)), lineWidth: 1.5)

                if let degrees {
                    let rad = degrees * .pi / 180.0
                    let dotCenter = CGPoint(
                        x: center.x + CGFloat(sin(rad)) * ringRadius,
                        y: center.y - CGFloat(cos(rad)) * ringRadius
                    )
                    let dotRadius: CGFloat = 4
                    let dot = Path(ellipseIn: CGRect(
                        x: dotCenter.x - dotRadius,
                        y: dotCenter.y - dotRadius,
                        width: dotRadius * 2,
                        height: dotRadius * 2
                    ))
                    context.fill(dot, with: .color(accentColor))
                }
            }

            VStack(spacing: 0) {
                if let directionLabel {
                    Text(directionLabel)
                        .font(.system(size: directionLabel.count > 1 ? 13 : 16, weight: .semibold))
                        .foregroundStyle(.primary)
                } else {
                    Text("—")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                if let degrees {
                    Text("\(Int(degrees.rounded()))°")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
    }
}

private struct SolarArcView: View {
    let progress: Double?
    let goldColor: Color
    let isDark: Bool

    var body: some View {
        Canvas { context, size in
            let insetX: CGFloat = 14
            let horizonY = size.height - 8
            let peakY: CGFloat = 10
            let spanX = size.width - insetX * 2
            let amplitude = horizonY - peakY

            func arcPoint(at t: Double) -> CGPoint {
                let x = insetX + CGFloat(t) * spanX
                let y = horizonY - CGFloat(sin(t * .pi)) * amplitude
                return CGPoint(x: x, y: y)
            }

            // Horizon line
            var horizon = Path()
            horizon.move(to: CGPoint(x: 4, y: horizonY))
            horizon.addLine(to: CGPoint(x: size.width - 4, y: horizonY))
            context.stroke(horizon, with: .color(.primary.opacity(isDark ? 0.16 : 0.14)), lineWidth: 1)

            // Full dashed arc
            var fullArc = Path()
            let steps = 48
            for i in 0...steps {
                let p = arcPoint(at: Double(i) / Double(steps))
                if i == 0 { fullArc.move(to: p) } else { fullArc.addLine(to: p) }
            }
            context.stroke(
                fullArc,
                with: .color(goldColor.opacity(isDark ? 0.40 : 0.35)),
                style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])
            )

            // Elapsed solid arc + glowing sun when daytime
            if let progress {
                let clamped = max(0, min(1, progress))
                var elapsedArc = Path()
                let elapsedSteps = max(2, Int(Double(steps) * clamped))
                for i in 0...elapsedSteps {
                    let t = clamped * Double(i) / Double(elapsedSteps)
                    let p = arcPoint(at: t)
                    if i == 0 { elapsedArc.move(to: p) } else { elapsedArc.addLine(to: p) }
                }
                context.stroke(
                    elapsedArc,
                    with: .color(goldColor),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round)
                )

                let sun = arcPoint(at: clamped)
                let glow = Path(ellipseIn: CGRect(x: sun.x - 9, y: sun.y - 9, width: 18, height: 18))
                context.fill(glow, with: .color(goldColor.opacity(isDark ? 0.28 : 0.22)))
                let dot = Path(ellipseIn: CGRect(x: sun.x - 4.5, y: sun.y - 4.5, width: 9, height: 9))
                context.fill(dot, with: .color(goldColor))
            }

            // Sunrise and sunset endpoint dots
            for endT in [0.0, 1.0] {
                let p = arcPoint(at: endT)
                let endpoint = Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5))
                context.fill(endpoint, with: .color(goldColor.opacity(0.85)))
            }
        }
    }
}
