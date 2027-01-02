import AppKit
import SwiftUI

@MainActor
final class SidePanelController {
    private enum PinnedPanel {
        case radar
        case earthquake
    }

    private var panel: NSPanel?
    private var hostingController: NSHostingController<AnyView>?
    private var isTriggerHovered = false
    private var isPanelHovered = false
    private var pinnedPanel: PinnedPanel?
    private var isPinned: Bool { pinnedPanel != nil }
    private var showTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var pendingStation: StationPresentation?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    var onRadarOpenChanged: ((Bool) -> Void)?
    var onEarthquakeOpenChanged: ((Bool) -> Void)?
    var onDismissPopoverRequested: (() -> Void)?

    private struct StationPresentation {
        let anchorView: NSView
        let observation: Observation
        let region: WeatherRegion
        let usesCurrentLocation: Bool
    }

    func setStationDetailHovered(
        _ hovering: Bool,
        anchorView: NSView?,
        observation: Observation,
        region: WeatherRegion,
        usesCurrentLocation: Bool
    ) {
        isTriggerHovered = hovering
        guard !isPinned else { return }

        if hovering {
            guard let anchorView, anchorView.window != nil else { return }
            hideTask?.cancel()
            hideTask = nil
            let next = StationPresentation(
                anchorView: anchorView,
                observation: observation,
                region: region,
                usesCurrentLocation: usesCurrentLocation
            )
            pendingStation = next
            if panel?.isVisible == true {
                presentStation(next)
            } else {
                showTask?.cancel()
                showTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(140))
                    guard let self, !Task.isCancelled, !self.isPinned, self.isTriggerHovered,
                          let presentation = self.pendingStation else {
                        return
                    }
                    self.presentStation(presentation)
                }
            }
        } else {
            showTask?.cancel()
            showTask = nil
            scheduleHideIfNeeded()
        }
    }

    func toggleRadar(anchorView: NSView?, model: WeatherModel) {
        if pinnedPanel == .radar {
            closeImmediately()
            return
        }
        guard let anchorView, anchorView.window != nil else { return }
        let wasEarthquake = pinnedPanel == .earthquake
        showTask?.cancel()
        showTask = nil
        hideTask?.cancel()
        hideTask = nil
        pendingStation = nil
        pinnedPanel = .radar
        if wasEarthquake {
            onEarthquakeOpenChanged?(false)
        }
        onRadarOpenChanged?(true)
        model.loadImagery()

        let content = AnyView(
            RadarPanelView(model: model, onClose: { [weak self] in
                self?.closeImmediately()
            })
            .frame(width: 360)
        )
        present(content: content, width: 360, anchorView: anchorView)
        installOutsideClickMonitors()
    }

    func toggleEarthquake(anchorView: NSView?, model: WeatherModel) {
        if pinnedPanel == .earthquake {
            closeImmediately()
            return
        }
        guard let anchorView, anchorView.window != nil else { return }
        let wasRadar = pinnedPanel == .radar
        showTask?.cancel()
        showTask = nil
        hideTask?.cancel()
        hideTask = nil
        pendingStation = nil
        pinnedPanel = .earthquake
        if wasRadar {
            onRadarOpenChanged?(false)
        }
        onEarthquakeOpenChanged?(true)
        model.loadEarthquakes()

        let content = AnyView(
            EarthquakePanelView(model: model, onClose: { [weak self] in
                self?.closeImmediately()
            })
            .frame(width: 360)
        )
        present(content: content, width: 360, anchorView: anchorView)
        installOutsideClickMonitors()
    }

    func closeImmediately() {
        let previousPinned = pinnedPanel
        isTriggerHovered = false
        isPanelHovered = false
        pinnedPanel = nil
        showTask?.cancel()
        showTask = nil
        hideTask?.cancel()
        hideTask = nil
        pendingStation = nil
        removeOutsideClickMonitors()
        detachAndHidePanel()
        if previousPinned == .radar {
            onRadarOpenChanged?(false)
        } else if previousPinned == .earthquake {
            onEarthquakeOpenChanged?(false)
        }
    }

    private func installOutsideClickMonitors() {
        removeOutsideClickMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPinned else { return }
                self.closeImmediately()
                self.onDismissPopoverRequested?()
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53, let self, self.isPinned, !ImageLightboxController.shared.isPresented {
                self.closeImmediately()
                return nil
            }
            return event
        }
    }

    private func removeOutsideClickMonitors() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }

    private func detachAndHidePanel() {
        if let panel {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
    }

    private func setPanelHovered(_ hovering: Bool) {
        isPanelHovered = hovering
        guard !isPinned else { return }
        if hovering {
            hideTask?.cancel()
            hideTask = nil
        } else {
            scheduleHideIfNeeded()
        }
    }

    private func scheduleHideIfNeeded() {
        guard !isPinned, !isTriggerHovered, !isPanelHovered else { return }
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard let self, !Task.isCancelled, !self.isPinned,
                  !self.isTriggerHovered, !self.isPanelHovered else { return }
            self.detachAndHidePanel()
        }
    }

    private func presentStation(_ presentation: StationPresentation) {
        let content = AnyView(
            StationDetailView(
                observation: presentation.observation,
                region: presentation.region,
                usesCurrentLocation: presentation.usesCurrentLocation
            )
            .frame(width: 292)
            .onHover { [weak self] hovering in
                self?.setPanelHovered(hovering)
            }
        )
        present(content: content, width: 292, anchorView: presentation.anchorView)
    }

    private func present(content: AnyView, width: CGFloat, anchorView: NSView) {
        let panel: NSPanel
        let hosting: NSHostingController<AnyView>
        if let existingPanel = self.panel, let existingHosting = self.hostingController {
            panel = existingPanel
            hosting = existingHosting
            hosting.rootView = content
        } else {
            hosting = NSHostingController(rootView: content)
            hosting.sizingOptions = []
            let created = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: width, height: 480),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isFloatingPanel = true
            created.level = .popUpMenu
            created.isOpaque = false
            created.backgroundColor = .clear
            created.hasShadow = true
            created.hidesOnDeactivate = false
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

        guard let anchorWindow = anchorView.window else { return }
        let fitting = hosting.sizeThatFits(in: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        let screenFrame = anchorWindow.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxHeight = max(320, screenFrame.height - 24)
        let height = min(max(fitting.height, 260), maxHeight)

        let visibleInWindow = anchorView.convert(anchorView.bounds, to: nil)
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
        if panel.parent !== anchorWindow {
            panel.parent?.removeChildWindow(panel)
            anchorWindow.addChildWindow(panel, ordered: .above)
        }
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
