import AppKit
import SwiftUI

struct RadarPanelView: View {
    @ObservedObject var model: WeatherModel
    let onClose: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var currentKind: WeatherImageryKind {
        model.imageryOption.kind
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            headerRow
            kindTabs
            subOptionRow
            imageryCanvas
            footerRow
        }
        .padding(12)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("氣象影像")
                    .font(.headline)
                Text(subtitleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            if model.isLoadingRadar {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("正在載入氣象影像")
            }
            Button {
                model.loadImagery(forceRefresh: true)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(model.isLoadingRadar || !model.hasKey)
            .help("重新整理氣象影像")
            .accessibilityLabel("重新整理氣象影像")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("關閉氣象影像")
            .accessibilityLabel("關閉氣象影像")
        }
    }

    private var kindTabs: some View {
        HStack(spacing: 2) {
            ForEach(WeatherImageryKind.allCases) { kind in
                let isSelected = currentKind == kind
                Button {
                    if currentKind != kind {
                        model.loadImagery(option: kind.defaultOption)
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

    private var subOptionRow: some View {
        HStack(spacing: 8) {
            ForEach(currentKind.options) { option in
                let isSelected = model.imageryOption == option
                Button {
                    if model.imageryOption != option {
                        model.loadImagery(option: option)
                    }
                } label: {
                    Text(option.title)
                        .font(.caption.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.09) : .clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private var imageryCanvas: some View {
        let activeImagery = model.weatherImagery?.option == model.imageryOption ? model.weatherImagery : nil
        let targetPoint = model.selection.location ?? model.region.referencePoint

        return ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.thinMaterial)

            if let imagery = activeImagery, let image = displayImage(from: imagery.imageData) {
                GeometryReader { proxy in
                    ZStack(alignment: .topLeading) {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: proxy.size.width, height: proxy.size.height)

                        if imagery.option.supportsLocationMarker,
                           let normalized = imagery.bounds?.normalizedPoint(for: targetPoint) {
                            locationMarker
                                .position(
                                    x: normalized.x * proxy.size.width,
                                    y: normalized.y * proxy.size.height
                                )
                        }
                    }
                }
            } else if model.isLoadingRadar {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("正在載入\(currentKind.title)…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let error = model.radarError {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(error.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                    if model.hasKey {
                        Button("重試") {
                            model.loadImagery(forceRefresh: true)
                        }
                        .controlSize(.small)
                    }
                }
            } else {
                Text("尚無\(currentKind.title)資料")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 336, height: 336)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10), lineWidth: 0.5)
        )
    }

    private var locationMarker: some View {
        ZStack {
            Circle()
                .fill(Color.accentColor.opacity(0.28))
                .frame(width: 18, height: 18)
            Circle()
                .fill(Color.white)
                .frame(width: 10, height: 10)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            Circle()
                .fill(Color.accentColor)
                .frame(width: 6.5, height: 6.5)
        }
        .accessibilityLabel(model.region.name)
    }

    private var footerRow: some View {
        HStack {
            Text("資料來源：中央氣象署")
            Spacer()
            if model.imageryOption.supportsLocationMarker {
                HStack(spacing: 4) {
                    Image(systemName: "mappin.and.ellipse")
                        .foregroundStyle(Color.accentColor)
                    Text(model.region.name)
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private var subtitleText: String {
        if let imagery = model.weatherImagery, imagery.option == model.imageryOption {
            return "\(clockText(imagery.date)) 觀測"
        }
        return currentKind == .rainfall ? "每 30 分鐘更新" : "每 10 分鐘更新"
    }

    private func displayImage(from data: Data) -> NSImage? {
        guard let image = NSImage(data: data) else { return nil }
        let original = image.size
        if original.width > 0, original.height > 0 {
            let scale = min(336 / original.width, 336 / original.height)
            image.size = NSSize(width: original.width * scale, height: original.height * scale)
        }
        return image
    }

    private func clockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "M/d HH:mm"
        return formatter.string(from: date)
    }
}
