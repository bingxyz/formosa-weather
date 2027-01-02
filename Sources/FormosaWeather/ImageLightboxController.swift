import AppKit
import ImageIO
import SwiftUI

struct ImageLightboxItem {
    let title: String
    let subtitle: String?
    let imageData: Data
    let cacheKey: String
    let markerNormalizedPoint: CGPoint?
    let markerLabel: String?
    let webURL: URL?
}

@MainActor
final class ImageLightboxController {
    static let shared = ImageLightboxController()

    private var window: LightboxWindow?
    private var keyMonitor: Any?
    private(set) var isPresented = false

    private init() {}

    func present(_ item: ImageLightboxItem) {
        dismiss()

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { return }

        let view = ImageLightboxView(
            item: item,
            onDismiss: { [weak self] in self?.dismiss() }
        )
        let hosting = NSHostingController(rootView: view)
        let created = LightboxWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        created.contentViewController = hosting
        created.setFrame(screen.frame, display: true)
        created.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.hidesOnDeactivate = false
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        created.alphaValue = 0

        self.window = created
        self.isPresented = true
        installKeyMonitor()

        NSApp.activate(ignoringOtherApps: true)
        created.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            created.animator().alphaValue = 1
        }
    }

    func dismiss() {
        removeKeyMonitor()
        isPresented = false
        if let window {
            window.orderOut(nil)
            self.window = nil
        }
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isPresented else { return event }
            if event.keyCode == 53 { // Esc
                self.dismiss()
                return nil
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}

private final class LightboxWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private struct ImageLightboxView: View {
    let item: ImageLightboxItem
    let onDismiss: () -> Void

    @State private var viewport = ImageryViewport.identity
    @State private var dragTranslation: CGSize = .zero
    @State private var imageCache = DecodedImageCache()

    private var cgImage: CGImage? {
        imageCache.cgImage(forKey: item.cacheKey, data: item.imageData)
    }

    var body: some View {
        GeometryReader { screenProxy in
            let stageSize = fittedStageSize(in: screenProxy.size)
            let current = effectiveViewport(for: stageSize)

            ZStack {
                Color.black.opacity(0.84)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onDismiss()
                    }

                VStack(spacing: 14) {
                    topBar(stageSize: stageSize, current: current)
                        .frame(maxWidth: max(stageSize.width, 420))

                    imageStage(stageSize: stageSize, current: current)
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func topBar(stageSize: CGSize, current: ImageryViewport) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.72))
                        .monospacedDigit()
                }
            }

            Spacer()

            HStack(spacing: 2) {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        viewport = viewport.zoomedOut(canvasSize: stageSize)
                    }
                } label: {
                    Image(systemName: "minus")
                        .font(.caption.weight(.semibold))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!current.canZoomOut)
                .foregroundStyle(current.canZoomOut ? .white : .white.opacity(0.32))
                .help("縮小")
                .accessibilityLabel("縮小影像")

                Button {
                    guard viewport.isZoomed else { return }
                    withAnimation(.easeOut(duration: 0.16)) {
                        viewport = .identity
                    }
                } label: {
                    Text(String(format: "%.1f×", current.scale))
                        .font(.caption.weight(current.isZoomed ? .semibold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(current.isZoomed ? .white : .white.opacity(0.86))
                        .frame(minWidth: 38, minHeight: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(current.isZoomed ? "重設縮放" : "目前縮放倍率")
                .accessibilityLabel("重設縮放")

                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        viewport = viewport.zoomedIn(canvasSize: stageSize)
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.weight(.semibold))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!current.canZoomIn)
                .foregroundStyle(current.canZoomIn ? .white : .white.opacity(0.32))
                .help("放大")
                .accessibilityLabel("放大影像")
            }
            .padding(.horizontal, 4)
            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            if let webURL = item.webURL {
                Button {
                    NSWorkspace.shared.open(webURL)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.14), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("在瀏覽器開啟完整網頁")
                .accessibilityLabel("在瀏覽器開啟完整網頁")
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.16), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("關閉預覽（Esc）")
            .accessibilityLabel("關閉全螢幕預覽")
        }
    }

    private func imageStage(stageSize: CGSize, current: ImageryViewport) -> some View {
        ZStack(alignment: .topLeading) {
            if let cgImage {
                Image(decorative: cgImage, scale: 1.0)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: stageSize.width, height: stageSize.height)
                    .scaleEffect(current.scale)
                    .offset(current.offset)

                if let normalized = item.markerNormalizedPoint {
                    let basePoint = CGPoint(
                        x: normalized.x * stageSize.width,
                        y: normalized.y * stageSize.height
                    )
                    let mapped = current.transformedPoint(basePoint, in: stageSize)
                    lightboxMarker
                        .position(x: mapped.x, y: mapped.y)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(width: stageSize.width, height: stageSize.height)
        .background(Color.black.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.55), radius: 28, y: 12)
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
                                canvasSize: stageSize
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
                    viewport = viewport.panned(by: value.translation, canvasSize: stageSize)
                    dragTranslation = .zero
                }
        )
        .background(
            ImageryMagnifyMonitor { magnification, location in
                let factor = exp(magnification)
                viewport = viewport.zoomed(
                    to: viewport.scale * factor,
                    anchor: location,
                    canvasSize: stageSize
                )
            }
        )
    }

    private var lightboxMarker: some View {
        ZStack {
            Circle()
                .fill(Color.accentColor.opacity(0.30))
                .frame(width: 22, height: 22)
            Circle()
                .fill(Color.white)
                .frame(width: 12, height: 12)
                .shadow(color: .black.opacity(0.4), radius: 2.5, y: 1)
            Circle()
                .fill(Color.accentColor)
                .frame(width: 7.5, height: 7.5)
        }
        .accessibilityLabel(item.markerLabel ?? "目前位置")
    }

    private func effectiveViewport(for stageSize: CGSize) -> ImageryViewport {
        if dragTranslation != .zero {
            return viewport.panned(by: dragTranslation, canvasSize: stageSize)
        }
        return viewport
    }

    private func fittedStageSize(in screenSize: CGSize) -> CGSize {
        let maxWidth = max(320, screenSize.width - 96)
        let maxHeight = max(240, screenSize.height - 136)
        guard let cgImage, cgImage.width > 0, cgImage.height > 0 else {
            let side = min(maxWidth, maxHeight)
            return CGSize(width: side, height: side)
        }
        let ratio = CGFloat(cgImage.width) / CGFloat(cgImage.height)
        if maxWidth / maxHeight > ratio {
            return CGSize(width: (maxHeight * ratio).rounded(), height: maxHeight.rounded())
        } else {
            return CGSize(width: maxWidth.rounded(), height: (maxWidth / ratio).rounded())
        }
    }
}
