import AppKit
import ImageIO
import SwiftUI

struct ImageryViewport: Equatable, Sendable {
    static let minScale: CGFloat = 1.0
    static let maxScale: CGFloat = 5.0
    static let step: CGFloat = 0.5
    static let doubleTapScale: CGFloat = 2.5
    static let identity = ImageryViewport(scale: 1.0, offset: .zero)

    var scale: CGFloat
    var offset: CGSize

    var isZoomed: Bool {
        scale > Self.minScale + 0.01
    }

    var canZoomIn: Bool {
        scale < Self.maxScale - 0.01
    }

    var canZoomOut: Bool {
        isZoomed
    }

    func zoomed(to targetScale: CGFloat, anchor: CGPoint? = nil, canvasSize: CGSize) -> ImageryViewport {
        let clampedScale = min(max(targetScale, Self.minScale), Self.maxScale)
        guard clampedScale > Self.minScale + 0.001 else {
            return .identity
        }
        let ratio = clampedScale / max(scale, Self.minScale)
        let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
        let focus = anchor ?? center
        let nextOffset = CGSize(
            width: (focus.x - center.x) - (focus.x - center.x - offset.width) * ratio,
            height: (focus.y - center.y) - (focus.y - center.y - offset.height) * ratio
        )
        return ImageryViewport(
            scale: clampedScale,
            offset: Self.clampedOffset(nextOffset, scale: clampedScale, canvasSize: canvasSize)
        )
    }

    func zoomedIn(canvasSize: CGSize) -> ImageryViewport {
        let stepped = (floor(scale / Self.step + 0.001) + 1) * Self.step
        return zoomed(to: stepped, canvasSize: canvasSize)
    }

    func zoomedOut(canvasSize: CGSize) -> ImageryViewport {
        let stepped = (ceil(scale / Self.step - 0.001) - 1) * Self.step
        return zoomed(to: stepped, canvasSize: canvasSize)
    }

    func panned(by translation: CGSize, canvasSize: CGSize) -> ImageryViewport {
        guard isZoomed else { return .identity }
        let proposed = CGSize(
            width: offset.width + translation.width,
            height: offset.height + translation.height
        )
        return ImageryViewport(
            scale: scale,
            offset: Self.clampedOffset(proposed, scale: scale, canvasSize: canvasSize)
        )
    }

    func transformedPoint(_ point: CGPoint, in canvasSize: CGSize) -> CGPoint {
        let centerX = canvasSize.width / 2
        let centerY = canvasSize.height / 2
        return CGPoint(
            x: centerX + (point.x - centerX) * scale + offset.width,
            y: centerY + (point.y - centerY) * scale + offset.height
        )
    }

    static func clampedOffset(_ offset: CGSize, scale: CGFloat, canvasSize: CGSize) -> CGSize {
        let maxX = max(0, (canvasSize.width * scale - canvasSize.width) / 2)
        let maxY = max(0, (canvasSize.height * scale - canvasSize.height) / 2)
        return CGSize(
            width: min(max(offset.width, -maxX), maxX),
            height: min(max(offset.height, -maxY), maxY)
        )
    }
}

final class DecodedImageCache {
    private var key: String?
    private var image: CGImage?

    func cgImage(for imagery: WeatherImagery) -> CGImage? {
        let nextKey = "\(imagery.option.rawValue)-\(imagery.date.timeIntervalSince1970)-\(imagery.imageData.count)"
        return cgImage(forKey: nextKey, data: imagery.imageData)
    }

    func cgImage(forKey nextKey: String, data: Data) -> CGImage? {
        if key == nextKey, let image {
            return image
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        key = nextKey
        image = decoded
        return decoded
    }
}

struct ImageryMagnifyMonitor: NSViewRepresentable {
    let onMagnify: (CGFloat, CGPoint) -> Void

    func makeNSView(context: Context) -> MagnifyHostView {
        let view = MagnifyHostView()
        view.onMagnify = onMagnify
        return view
    }

    func updateNSView(_ nsView: MagnifyHostView, context: Context) {
        nsView.onMagnify = onMagnify
    }

    static func dismantleNSView(_ nsView: MagnifyHostView, coordinator: ()) {
        nsView.removeMonitor()
    }

    final class MagnifyHostView: NSView {
        var onMagnify: ((CGFloat, CGPoint) -> Void)?
        private var monitor: Any?

        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                installMonitorIfNeeded()
            } else {
                removeMonitor()
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        private func installMonitorIfNeeded() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .magnify) { [weak self] event in
                guard let self, let window = self.window, window.isVisible else {
                    return event
                }
                let windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
                let localPoint = self.convert(windowPoint, from: nil)
                guard self.bounds.contains(localPoint) else {
                    return event
                }
                if event.magnification != 0 {
                    self.onMagnify?(event.magnification, localPoint)
                }
                return nil
            }
        }
    }
}

struct RadarPanelView: View {
    private static let canvasSize = CGSize(width: 336, height: 336)

    @ObservedObject var model: WeatherModel
    let onClose: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    @State private var viewport = ImageryViewport.identity
    @State private var dragTranslation: CGSize = .zero
    @State private var imageCache = DecodedImageCache()
    @State private var isSourceLinkHovered = false

    private var currentKind: WeatherImageryKind {
        model.imageryOption.kind
    }

    private var activeImagery: WeatherImagery? {
        model.weatherImagery?.option == model.imageryOption ? model.weatherImagery : nil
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
            subOptionRow
            imageryCanvas
            footerRow
        }
        .padding(12)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: model.imageryOption) { _ in
            viewport = .identity
            dragTranslation = .zero
        }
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
            if let imagery = activeImagery {
                HStack(spacing: 4) {
                    zoomControls
                    Button {
                        let targetPoint = model.selection.location ?? model.region.referencePoint
                        let normalized = imagery.option.supportsLocationMarker
                            ? imagery.bounds?.normalizedPoint(for: targetPoint)
                            : nil
                        ImageLightboxController.shared.present(
                            ImageLightboxItem(
                                title: "\(currentKind.title)・\(imagery.option.title)",
                                subtitle: "\(clockText(imagery.date)) 觀測",
                                imageData: imagery.imageData,
                                cacheKey: "\(imagery.option.rawValue)-\(imagery.date.timeIntervalSince1970)-\(imagery.imageData.count)",
                                markerNormalizedPoint: normalized,
                                markerLabel: model.region.name,
                                webURL: currentKind.webURL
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
                    .accessibilityLabel("全螢幕預覽\(currentKind.title)")
                }
            }
        }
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
            .accessibilityLabel("縮小影像")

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
            .accessibilityLabel("放大影像")
        }
        .padding(.horizontal, 3)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
        )
    }

    private var imageryCanvas: some View {
        let targetPoint = model.selection.location ?? model.region.referencePoint
        let current = effectiveViewport

        return ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.thinMaterial)

            if let imagery = activeImagery, let cgImage = imageCache.cgImage(for: imagery) {
                GeometryReader { proxy in
                    ZStack(alignment: .topLeading) {
                        Image(decorative: cgImage, scale: 1.0)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .scaleEffect(current.scale)
                            .offset(current.offset)

                        if imagery.option.supportsLocationMarker,
                           let normalized = imagery.bounds?.normalizedPoint(for: targetPoint) {
                            let basePoint = CGPoint(
                                x: normalized.x * proxy.size.width,
                                y: normalized.y * proxy.size.height
                            )
                            let mapped = current.transformedPoint(basePoint, in: proxy.size)
                            locationMarker
                                .position(x: mapped.x, y: mapped.y)
                                .allowsHitTesting(false)
                        }
                    }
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
        .frame(width: Self.canvasSize.width, height: Self.canvasSize.height)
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
            Button {
                NSWorkspace.shared.open(currentKind.webURL)
            } label: {
                HStack(spacing: 3) {
                    Text("資料來源：中央氣象署")
                        .underline(isSourceLinkHovered)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.5, weight: .semibold))
                }
                .foregroundStyle(isSourceLinkHovered ? .primary : .secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isSourceLinkHovered = $0 }
            .help("在瀏覽器開啟中央氣象署\(currentKind.title)完整版")
            .accessibilityLabel("在瀏覽器開啟中央氣象署\(currentKind.title)完整版")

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

    private func clockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "M/d HH:mm"
        return formatter.string(from: date)
    }
}
