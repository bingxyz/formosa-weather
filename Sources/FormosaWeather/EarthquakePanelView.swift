import AppKit
import SwiftUI

struct EarthquakePanelView: View {
    private static let canvasSize = CGSize(width: 336, height: 252)

    @ObservedObject var model: WeatherModel
    let onClose: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    @State private var viewport = ImageryViewport.identity
    @State private var dragTranslation: CGSize = .zero
    @State private var imageCache = DecodedImageCache()
    @State private var hoveredReportID: String?
    @State private var isSourceLinkHovered = false

    private var reports: [EarthquakeReport] {
        model.currentEarthquakeReports
    }

    private var selectedReport: EarthquakeReport? {
        model.selectedEarthquakeReport
    }

    private var effectiveViewport: ImageryViewport {
        if dragTranslation != .zero {
            return viewport.panned(by: dragTranslation, canvasSize: Self.canvasSize)
        }
        return viewport
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            headerRow
            kindTabs
            listSection
            Divider()
                .opacity(0.6)
            detailHeader(report: selectedReport)
            reportImageCanvas(report: selectedReport)
            footerRow
        }
        .padding(12)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: selectedReport?.id) { _ in
            viewport = .identity
            dragTranslation = .zero
        }
        .onChange(of: model.earthquakeKind) { _ in
            viewport = .identity
            dragTranslation = .zero
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("地震報告")
                .font(.headline)
            Spacer()
            if model.isLoadingEarthquakeList {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("正在載入地震報告")
            }
            Button {
                model.loadEarthquakes(forceRefresh: true)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(model.isLoadingEarthquakeList || !model.hasKey)
            .help("重新整理地震報告")
            .accessibilityLabel("重新整理地震報告")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("關閉地震報告")
            .accessibilityLabel("關閉地震報告")
        }
    }

    private var kindTabs: some View {
        HStack(spacing: 2) {
            ForEach(EarthquakeKind.allCases) { kind in
                let isSelected = model.earthquakeKind == kind
                Button {
                    if model.earthquakeKind != kind {
                        model.loadEarthquakes(kind: kind)
                    }
                } label: {
                    Text(kind.title)
                        .font(.caption.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary.opacity(0.8)))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(
                            isSelected
                                ? AnyShapeStyle(Color.accentColor)
                                : AnyShapeStyle(.clear),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    private var listSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("發生時間 / 震央")
                Spacer()
                Text("規模")
                    .frame(width: 34, alignment: .trailing)
                Text("震度")
                    .frame(width: 44, alignment: .center)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 3)

            if !reports.isEmpty {
                ForEach(reports) { report in
                    reportRow(report)
                }
            } else if model.isLoadingEarthquakeList {
                HStack {
                    Spacer()
                    ProgressView()
                        .controlSize(.small)
                    Text("正在載入\(model.earthquakeKind.title)地震報告…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.vertical, 24)
            } else if let error = model.earthquakeError {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(error.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                    if model.hasKey {
                        Button("重試") {
                            model.loadEarthquakes(forceRefresh: true)
                        }
                        .controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else {
                Text("目前尚無\(model.earthquakeKind.title)地震資料")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            }
        }
        .padding(.bottom, 5)
        .frame(minHeight: 168, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08), lineWidth: 0.5)
        )
    }

    private func reportRow(_ report: EarthquakeReport) -> some View {
        let isSelected = selectedReport?.id == report.id
        let isHovered = hoveredReportID == report.id

        return Button {
            model.selectEarthquake(report)
        } label: {
            HStack(spacing: 6) {
                Text(clockText(report.originTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isSelected ? Color.primary.opacity(0.85) : Color.secondary)
                    .fixedSize()

                Text(report.shortLocation)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Text(String(format: "%.1f", report.magnitude))
                    .font(.caption.monospacedDigit().weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .frame(width: 34, alignment: .trailing)

                intensityBadge(report)
                    .frame(width: 44, alignment: .center)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(colorScheme == .dark ? 0.30 : 0.16)
                            : (isHovered ? Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.05) : .clear)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .onHover { hovering in
            if hovering {
                hoveredReportID = report.id
            } else if hoveredReportID == report.id {
                hoveredReportID = nil
            }
        }
    }

    private func intensityBadge(_ report: EarthquakeReport) -> some View {
        let text = report.formattedMaxIntensity ?? "—"
        let (fg, bg): (Color, Color) = switch report.maxIntensityRank {
        case 5...:
            (
                colorScheme == .dark ? Color(red: 1.0, green: 0.48, blue: 0.45) : Color(red: 0.78, green: 0.16, blue: 0.14),
                Color.red.opacity(colorScheme == .dark ? 0.24 : 0.14)
            )
        case 4:
            (
                colorScheme == .dark ? Color(red: 1.0, green: 0.66, blue: 0.34) : Color(red: 0.80, green: 0.38, blue: 0.05),
                Color.orange.opacity(colorScheme == .dark ? 0.22 : 0.14)
            )
        default:
            (
                Color.primary.opacity(colorScheme == .dark ? 0.88 : 0.78),
                Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
            )
        }

        return Text(text)
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg, in: Capsule())
    }

    private func detailHeader(report: EarthquakeReport?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(report?.shortLocation ?? "地震報告圖")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(report == nil ? .secondary : .primary)
                .lineLimit(1)
            Spacer()
            if let report {
                Text("深度 \(String(format: "%.1f", report.depthKm)) km")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func reportImageCanvas(report: EarthquakeReport?) -> some View {
        let current = effectiveViewport

        return ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.thinMaterial)

            if let report,
               let image = model.selectedEarthquakeImage,
               let cgImage = imageCache.cgImage(forKey: "\(report.id)-\(image.url.absoluteString)", data: image.data) {
                GeometryReader { proxy in
                    Image(decorative: cgImage, scale: 1.0)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(current.scale)
                        .offset(current.offset)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .contentShape(Rectangle())
                        .gesture(
                            SpatialTapGesture(count: 2)
                                .onEnded { value in
                                    withAnimation(.easeOut(duration: 0.18)) {
                                        if viewport.isZoomed {
                                            viewport = .identity
                                        } else {
                                            viewport = viewport.zoomed(
                                                to: ImageryViewport.doubleTapScale,
                                                anchor: value.location,
                                                canvasSize: proxy.size
                                            )
                                        }
                                    }
                                }
                        )
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { value in
                                    guard viewport.isZoomed else { return }
                                    dragTranslation = value.translation
                                }
                                .onEnded { value in
                                    guard viewport.isZoomed else { return }
                                    viewport = viewport.panned(by: value.translation, canvasSize: proxy.size)
                                    dragTranslation = .zero
                                }
                        )
                        .background(
                            ImageryMagnifyMonitor { magnification, location in
                                let factor = exp(magnification)
                                viewport = viewport.zoomed(
                                    to: viewport.scale * factor,
                                    anchor: location,
                                    canvasSize: proxy.size
                                )
                            }
                        )
                }
            } else if model.isLoadingEarthquakeImage || (report == nil && model.isLoadingEarthquakeList) {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("正在載入地震報告圖…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let error = model.earthquakeImageError {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(error == .http(404) ? "氣象署已移除此筆較早期的報告圖片" : error.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                    if error == .http(404), let webURL = report?.webURL {
                        Button("在瀏覽器查看報告") {
                            NSWorkspace.shared.open(webURL)
                        }
                        .controlSize(.small)
                    } else {
                        Button("重試") {
                            model.retrySelectedEarthquakeImage()
                        }
                        .controlSize(.small)
                    }
                }
            } else if report == nil {
                Text("選取地震紀錄以檢視報告圖片")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("此筆地震未提供報告圖片")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: Self.canvasSize.width, height: Self.canvasSize.height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10), lineWidth: 0.5)
        )
    }

    private var footerRow: some View {
        let destination = selectedReport?.webURL ?? model.earthquakeKind.webListURL
        let linkTitle: String = {
            guard let report = selectedReport else { return "中央氣象署地震報告" }
            switch report.kind {
            case .significant:
                return "第 \(report.earthquakeNo) 號地震報告"
            case .local:
                return "小區域地震報告"
            }
        }()

        return HStack {
            Button {
                NSWorkspace.shared.open(destination)
            } label: {
                HStack(spacing: 3) {
                    Text(linkTitle)
                        .monospacedDigit()
                        .underline(isSourceLinkHovered)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.5, weight: .semibold))
                }
                .foregroundStyle(isSourceLinkHovered ? .primary : .secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isSourceLinkHovered = $0 }
            .help("在瀏覽器開啟\(linkTitle)")
            .accessibilityLabel("在瀏覽器開啟\(linkTitle)")

            Spacer()

            if let report = selectedReport, let image = model.selectedEarthquakeImage {
                HStack(spacing: 4) {
                    zoomControls
                    Button {
                        ImageLightboxController.shared.present(
                            ImageLightboxItem(
                                title: "\(report.shortLocation)（規模 \(String(format: "%.1f", report.magnitude))）",
                                subtitle: "\(clockText(report.originTime)) · 深度 \(String(format: "%.1f", report.depthKm)) km",
                                imageData: image.data,
                                cacheKey: "\(report.id)-\(image.url.absoluteString)",
                                markerNormalizedPoint: nil,
                                markerLabel: nil,
                                webURL: report.webURL ?? model.earthquakeKind.webListURL
                            )
                        )
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption2.weight(.semibold))
                            .frame(width: 22, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                    )
                    .help("全螢幕預覽")
                    .accessibilityLabel("全螢幕預覽地震報告圖")
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private var zoomControls: some View {
        let current = effectiveViewport
        let label = String(format: "%.1f×", current.scale)

        return HStack(spacing: 2) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    viewport = viewport.zoomedOut(canvasSize: Self.canvasSize)
                }
            } label: {
                Image(systemName: "minus")
                    .font(.caption2.weight(.semibold))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!current.canZoomOut)
            .foregroundStyle(current.canZoomOut ? .primary : .quaternary)
            .help("縮小")
            .accessibilityLabel("縮小報告圖")

            Button {
                guard viewport.isZoomed else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    viewport = .identity
                }
            } label: {
                Text(label)
                    .font(.caption2.weight(current.isZoomed ? .semibold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(current.isZoomed ? Color.primary : Color.primary.opacity(0.82))
                    .frame(minWidth: 32, minHeight: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(current.isZoomed ? "重設縮放" : "目前縮放倍率")
            .accessibilityLabel("重設縮放")

            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    viewport = viewport.zoomedIn(canvasSize: Self.canvasSize)
                }
            } label: {
                Image(systemName: "plus")
                    .font(.caption2.weight(.semibold))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!current.canZoomIn)
            .foregroundStyle(current.canZoomIn ? .primary : .quaternary)
            .help("放大")
            .accessibilityLabel("放大報告圖")
        }
        .padding(.horizontal, 3)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
        )
    }

    private func clockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter.string(from: date)
    }
}
