import AppKit
import SwiftUI

struct RadarPanelView: View {
    @ObservedObject var model: WeatherModel
    let onClose: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow
            scopePicker
            radarCanvas
            footerRow
        }
        .padding(12)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("雷達回波圖")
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
                    .accessibilityLabel("正在載入雷達回波圖")
            }
            Button {
                model.loadRadar(forceRefresh: true)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(model.isLoadingRadar || !model.hasKey)
            .help("重新整理雷達回波圖")
            .accessibilityLabel("重新整理雷達回波圖")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("關閉雷達回波圖")
            .accessibilityLabel("關閉雷達回波圖")
        }
    }

    private var scopePicker: some View {
        Picker("顯示範圍", selection: Binding(
            get: { model.radarScope },
            set: { newScope in
                model.loadRadar(scope: newScope)
            }
        )) {
            ForEach(RadarScope.allCases) { scope in
                Text(scope.title).tag(scope)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
    }

    private var radarCanvas: some View {
        let activeEcho = model.radarEcho?.scope == model.radarScope ? model.radarEcho : nil
        let targetPoint = model.selection.location ?? model.region.referencePoint

        return ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.thinMaterial)

            if let echo = activeEcho, let image = NSImage(data: echo.imageData) {
                GeometryReader { proxy in
                    ZStack(alignment: .topLeading) {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: proxy.size.width, height: proxy.size.height)

                        if let normalized = echo.bounds.normalizedPoint(for: targetPoint) {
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
                    Text("正在載入雷達回波圖…")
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
                            model.loadRadar(forceRefresh: true)
                        }
                        .controlSize(.small)
                    }
                }
            } else {
                Text("尚無雷達回波資料")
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
            Text("藍點：\(model.region.district)")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private var subtitleText: String {
        if let echo = model.radarEcho, echo.scope == model.radarScope {
            return "\(clockText(echo.date)) 觀測 · \(echo.scope.rawValue)"
        }
        return "\(model.radarScope.rawValue) · 每 10 分鐘更新"
    }

    private func clockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "M/d HH:mm"
        return formatter.string(from: date)
    }
}
