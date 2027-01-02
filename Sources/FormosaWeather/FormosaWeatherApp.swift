import AppKit
import Combine
import SwiftUI

@main
struct FormosaWeatherApp: App {
    @NSApplicationDelegateAdaptor(WeatherAppDelegate.self) private var delegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("設定…") {
                    delegate.showSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

@MainActor
final class WeatherAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSPopoverDelegate {
    let model = WeatherModel()
    let menuBarLabelImage = MenuBarLabelImage()
    let updateChecker = UpdateChecker()
    private let sidePanelController = SidePanelController()
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var settingsWindow: NSWindow?
    private var statisticsWindow: NSWindow?
    private var popoverKeyMonitor: Any?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupPopover()
        observeMenuBarUpdates()
        model.start()
        updateStatusItem()
        updateChecker.checkForUpdates(userInitiated: false)
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("Formosa Weather")
        }
        statusItem = item
    }

    private func setupPopover() {
        sidePanelController.onRadarOpenChanged = { [weak self] isOpen in
            self?.model.isRadarPanelOpen = isOpen
        }
        sidePanelController.onEarthquakeOpenChanged = { [weak self] isOpen in
            self?.model.isEarthquakePanelOpen = isOpen
        }
        sidePanelController.onDismissPopoverRequested = { [weak self] in
            self?.popover?.performClose(nil)
        }
        let contentView = WeatherPanel(
            model: model,
            updateChecker: updateChecker,
            openSettings: { [weak self] in self?.showSettings() },
            onToggleEarthquake: { [weak self] in
                guard let self else { return }
                self.sidePanelController.toggleEarthquake(
                    anchorView: self.popover?.contentViewController?.view,
                    model: self.model
                )
            },
            onToggleRadar: { [weak self] in
                guard let self else { return }
                self.sidePanelController.toggleRadar(
                    anchorView: self.popover?.contentViewController?.view,
                    model: self.model
                )
            },
            onStationHover: { [weak self] hovering, observation in
                guard let self else { return }
                self.sidePanelController.setStationDetailHovered(
                    hovering,
                    anchorView: self.popover?.contentViewController?.view,
                    observation: observation,
                    region: self.model.region,
                    usesCurrentLocation: self.model.usesCurrentLocation
                )
            },
            onCloseSidePanel: { [weak self] in
                self?.sidePanelController.closeImmediately()
            }
        )
        let hostingController = NSHostingController(rootView: contentView)
        hostingController.sizingOptions = .preferredContentSize

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = hostingController
        self.popover = popover
    }

    func popoverDidClose(_ notification: Notification) {
        removePopoverKeyMonitor()
        sidePanelController.closeImmediately()
    }

    private func installPopoverKeyMonitor() {
        removePopoverKeyMonitor()
        popoverKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover?.isShown == true, !event.isARepeat else {
                return event
            }
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard modifiers == .command,
                  let key = event.charactersIgnoringModifiers?.lowercased() else {
                return event
            }
            switch key {
            case "r":
                if self.model.canRefresh {
                    self.model.refresh(manual: true)
                }
                return nil
            case "i":
                self.showRequestStatistics()
                return nil
            case ",":
                self.showSettings()
                return nil
            default:
                return event
            }
        }
    }

    private func removePopoverKeyMonitor() {
        if let popoverKeyMonitor {
            NSEvent.removeMonitor(popoverKeyMonitor)
            self.popoverKeyMonitor = nil
        }
    }

    private func observeMenuBarUpdates() {
        model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItem()
            }
            .store(in: &cancellables)

        Timer.publish(every: 60, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.updateStatusItem()
            }
            .store(in: &cancellables)
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let observation = model.observation
        let isCurrent = observation?.isFresh(at: .now) == true && model.error == nil
        let needsKey = !model.hasKey
            || model.error == .missingKey
            || model.error == .keychainAccessRequired
            || model.error == .unauthorized
        let fallbackSymbol = needsKey ? MenuBarLabelImage.cloudQuestionmarkSymbol : "cloud"
        let isNight = SolarTimes.isNight(at: .now, latitude: model.region.latitude, longitude: model.region.longitude)
        let symbol = observation.map { isCurrent ? $0.menuBarSymbol(isNight: isNight) : "clock" } ?? fallbackSymbol
        let temperature = observation.map {
            MenuBarDisplay.formatTemperature($0.temperature, showsDecimal: model.showsMenuBarDecimal)
        }
        let content = model.menuBarDisplay.content(symbol: symbol, temperature: temperature, isCurrent: isCurrent)

        button.image = menuBarLabelImage.image(
            symbol: content.symbol,
            temperature: content.temperature,
            style: model.menuBarColorStyle,
            advisoryTone: model.menuBarAdvisoryTone,
            isNight: isNight
        )
        button.imagePosition = .imageOnly
        button.setAccessibilityValue(temperature.map { isCurrent ? "實測氣溫 \($0)" : "上次實測氣溫 \($0)" } ?? "")
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)

        if isRightClick {
            popover?.performClose(nil)
            showContextMenu()
        } else {
            togglePopover(relativeTo: sender)
        }
    }

    private func togglePopover(relativeTo button: NSStatusBarButton) {
        guard let popover else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            activate()
            popover.contentViewController?.view.window?.makeKeyAndOrderFront(nil)
            installPopoverKeyMonitor()
        }
    }

    private func showContextMenu() {
        guard let statusItem, let button = statusItem.button else { return }
        let menu = NSMenu()
        menu.delegate = self

        let refreshItem = NSMenuItem(title: "重新整理", action: #selector(refreshWeather), keyEquivalent: "r")
        refreshItem.target = self
        refreshItem.isEnabled = model.canRefresh
        refreshItem.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        menu.addItem(refreshItem)

        if !model.pinnedRegions.isEmpty {
            let switchItem = NSMenuItem(title: "切換地區", action: nil, keyEquivalent: "")
            switchItem.image = NSImage(systemSymbolName: "mappin.and.ellipse", accessibilityDescription: nil)
            let submenu = NSMenu()

            let currentLocationItem = NSMenuItem(
                title: "使用目前位置",
                action: #selector(selectCurrentLocationFromMenu),
                keyEquivalent: ""
            )
            currentLocationItem.target = self
            currentLocationItem.image = NSImage(systemSymbolName: "location.fill", accessibilityDescription: nil)
            currentLocationItem.state = model.restoresCurrentLocation ? .on : .off
            submenu.addItem(currentLocationItem)

            submenu.addItem(.separator())

            for region in model.pinnedRegions {
                let item = NSMenuItem(
                    title: region.name,
                    action: #selector(selectPinnedRegionFromMenu(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = region.id
                item.state = (!model.restoresCurrentLocation && model.region == region) ? .on : .off
                submenu.addItem(item)
            }

            switchItem.submenu = submenu
            menu.addItem(switchItem)
        }

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "設定…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        let statisticsItem = NSMenuItem(title: "請求統計…", action: #selector(openRequestStatisticsFromMenu), keyEquivalent: "i")
        statisticsItem.target = self
        statisticsItem.image = NSImage(systemSymbolName: "chart.bar.xaxis", accessibilityDescription: nil)
        menu.addItem(statisticsItem)

        menu.addItem(.separator())

        if let release = updateChecker.availableRelease {
            let downloadItem = NSMenuItem(
                title: "下載新版本 \(release.tagName)…",
                action: #selector(openReleasePage),
                keyEquivalent: ""
            )
            downloadItem.target = self
            downloadItem.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
            menu.addItem(downloadItem)
        } else {
            let updateItem = NSMenuItem(
                title: updateChecker.status == .checking ? "正在檢查更新…" : "檢查更新…",
                action: #selector(checkForUpdatesFromMenu),
                keyEquivalent: ""
            )
            updateItem.target = self
            updateItem.isEnabled = updateChecker.status != .checking
            updateItem.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
            menu.addItem(updateItem)
        }

        let aboutItem = NSMenuItem(title: "關於 Formosa Weather", action: #selector(openAboutFromMenu), keyEquivalent: "")
        aboutItem.target = self
        aboutItem.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(title: "結束 Formosa Weather", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        quitItem.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem?.menu = nil
    }

    @objc private func refreshWeather() {
        model.refresh(manual: true)
    }

    @objc private func selectCurrentLocationFromMenu() {
        model.locateAndSelectCurrentLocation()
    }

    @objc private func selectPinnedRegionFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let region = RegionCatalog.region(id: id)
        else { return }
        model.selectRegion(region)
    }

    @objc private func openSettingsFromMenu() {
        showSettings()
    }

    @objc private func openRequestStatisticsFromMenu() {
        showRequestStatistics()
    }

    @objc private func checkForUpdatesFromMenu() {
        updateChecker.checkForUpdates(userInitiated: true) { [weak self] result in
            self?.presentUpdateResult(result)
        }
    }

    @objc private func openReleasePage() {
        let url = updateChecker.availableRelease?.url ?? UpdateChecker.releasesPageURL
        NSWorkspace.shared.open(url)
    }

    private func presentUpdateResult(_ result: UpdateStatus) {
        activate()
        let alert = NSAlert()
        switch result {
        case let .available(release):
            alert.messageText = "有新版本 \(release.tagName) 可供下載"
            alert.informativeText = "目前安裝版本為 v\(updateChecker.currentVersionString)。前往 GitHub Releases 下載新版後，請拖曳至「應用程式」覆蓋即可。"
            alert.addButton(withTitle: "前往下載")
            alert.addButton(withTitle: "稍後")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(release.url)
            }
        case .upToDate:
            alert.messageText = "目前已是最新版本"
            alert.informativeText = "Formosa Weather v\(updateChecker.currentVersionString) 已是最新版本。"
            alert.addButton(withTitle: "好")
            alert.runModal()
        case let .failed(message):
            alert.alertStyle = .warning
            alert.messageText = "無法檢查更新"
            alert.informativeText = message
            alert.addButton(withTitle: "前往 Releases 頁面")
            alert.addButton(withTitle: "好")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(UpdateChecker.releasesPageURL)
            }
        case .idle, .checking:
            break
        }
    }

    @objc private func openAboutFromMenu() {
        showAbout()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    func showSettings() {
        popover?.performClose(nil)
        let window: NSWindow
        if let settingsWindow {
            window = settingsWindow
        } else {
            window = NSWindow(contentViewController: NSHostingController(
                rootView: WeatherSettingsView(
                    model: model,
                    updateChecker: updateChecker,
                    requestStatistics: model.requestStatistics,
                    openRequestStatistics: { [weak self] in self?.showRequestStatistics() }
                )
            ))
            window.title = "Formosa Weather 設定"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 480, height: 600))
            window.contentMinSize = NSSize(width: 410, height: 420)
            window.center()
            settingsWindow = window
        }
        activate()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func showRequestStatistics() {
        popover?.performClose(nil)
        let window: NSWindow
        if let statisticsWindow {
            window = statisticsWindow
        } else {
            window = NSWindow(contentViewController: NSHostingController(
                rootView: RequestStatisticsView(statistics: model.requestStatistics)
            ))
            window.title = "Formosa Weather — 請求統計"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 520, height: 620))
            window.contentMinSize = NSSize(width: 460, height: 420)
            window.center()
            statisticsWindow = window
        }
        activate()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func showAbout() {
        popover?.performClose(nil)
        activate()
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let link = NSMutableAttributedString(
            string: "GitHub: github.com/bingxyz/formosa-weather",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .paragraphStyle: style,
                .link: URL(string: "https://github.com/bingxyz/formosa-weather")!
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [.credits: link])
    }

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === settingsWindow { settingsWindow = nil }
        if notification.object as? NSWindow === statisticsWindow { statisticsWindow = nil }
    }

    private func activate() {
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct WeatherPanel: View {
    @ObservedObject var model: WeatherModel
    @ObservedObject var updateChecker: UpdateChecker
    let openSettings: () -> Void
    let onToggleEarthquake: () -> Void
    let onToggleRadar: () -> Void
    let onStationHover: (Bool, Observation) -> Void
    let onCloseSidePanel: () -> Void
    @State private var choosingRegion = false
    @State private var selectedForecastDate: Date?
    @State private var isHoveringSourceLink = false
    @State private var activeObservationTooltip: ObservationTooltip?
    @State private var showingAdvisories = false
    @State private var isHoveringAdvisoryHeader = false
    @State private var hoveredLampAdvisory: WeatherAdvisory?
    @State private var isHoveringPinButton = false
    @State private var isHoveringStation = false
    @State private var hoveredToolbarTooltip: String?
    @State private var showsPinLimitNotice = false
    @State private var pinLimitNoticeTask: Task<Void, Never>?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if choosingRegion {
                RegionPicker(
                    region: model.region,
                    pinnedRegions: model.pinnedRegions,
                    locationRequest: model.locationRequest
                ) { region, point in
                    model.selectCurrentLocation(region, point: point)
                    selectedForecastDate = nil
                    choosingRegion = false
                } onSelect: { region in
                    model.selectRegion(region)
                    selectedForecastDate = nil
                    choosingRegion = false
                } onRemovePin: { region in
                    model.removePinned(region)
                } onCancel: {
                    choosingRegion = false
                }
            } else {
                weatherContent
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: 356, alignment: .leading)
    }

    private var weatherContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    isHoveringPinButton = false
                    showsPinLimitNotice = false
                    pinLimitNoticeTask?.cancel()
                    onCloseSidePanel()
                    choosingRegion = true
                } label: {
                    HStack(spacing: 4) {
                        if model.restoresCurrentLocation {
                            Image(systemName: model.usesCurrentLocation ? "location.fill" : "location")
                                .font(.caption)
                                .accessibilityHidden(true)
                        }
                        Text(model.region.name)
                            .font(.headline)
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                    }
                }
                .buttonStyle(.plain)
                .help("切換地區")
                .accessibilityLabel("切換地區：\(model.region.name)")
                .accessibilityValue(locationSource)

                let isPinned = model.isPinned(model.region)
                let isPinFull = !isPinned && !model.canPinMore
                Button {
                    if isPinFull {
                        showsPinLimitNotice = true
                        pinLimitNoticeTask?.cancel()
                        pinLimitNoticeTask = Task {
                            try? await Task.sleep(for: .seconds(2.2))
                            guard !Task.isCancelled else { return }
                            withAnimation(.easeOut(duration: 0.15)) {
                                showsPinLimitNotice = false
                            }
                        }
                    } else {
                        showsPinLimitNotice = false
                        pinLimitNoticeTask?.cancel()
                        model.togglePinned(model.region)
                    }
                } label: {
                    Image(systemName: isPinned ? "star.fill" : "star")
                        .font(.caption)
                        .foregroundStyle(
                            isPinned
                                ? (colorScheme == .dark
                                    ? Color(red: 0.98, green: 0.78, blue: 0.24)
                                    : Color(red: 0.86, green: 0.60, blue: 0.05))
                                : Color.secondary
                        )
                        .opacity(isPinFull ? 0.45 : 1)
                }
                .buttonStyle(.borderless)
                .hoverHighlight { hovering in
                    withAnimation(.easeOut(duration: 0.12)) {
                        isHoveringPinButton = hovering
                    }
                }
                .overlay(alignment: .topLeading) {
                    if isHoveringPinButton && !showsPinLimitNotice {
                        GeometryReader { proxy in
                            ObservationTooltipBubble(
                                text: isPinned
                                    ? "移除常用地點"
                                    : (model.canPinMore ? "加入常用地點" : "已達常用地點上限（\(PinnedRegions.maximumCount) 個）")
                            )
                            .fixedSize()
                            .offset(y: proxy.size.height + 6)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                        }
                    }
                }
                .accessibilityLabel(isPinned ? "移除常用地點 \(model.region.name)" : "將 \(model.region.name) 加入常用地點")

                Spacer()
                if model.isBusy {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("正在更新")
                }
                if model.hasKey {
                    Button(action: onToggleEarthquake) {
                        Image(systemName: "waveform.path.ecg")
                            .foregroundStyle(model.isEarthquakePanelOpen ? Color.accentColor : Color.primary)
                    }
                    .buttonStyle(.borderless)
                    .hoverHighlight { hovering in
                        setToolbarTooltip(hovering ? "地震報告" : nil, matching: "地震報告")
                    }
                    .accessibilityLabel("地震報告")

                    Button(action: onToggleRadar) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .foregroundStyle(model.isRadarPanelOpen ? Color.accentColor : Color.primary)
                    }
                    .buttonStyle(.borderless)
                    .hoverHighlight { hovering in
                        setToolbarTooltip(hovering ? "氣象影像" : nil, matching: "氣象影像")
                    }
                    .accessibilityLabel("氣象影像")
                }
                Button {
                    model.refresh(manual: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(!model.canRefresh)
                .hoverHighlight { hovering in
                    setToolbarTooltip(hovering ? "重新整理" : nil, matching: "重新整理")
                }
                .accessibilityLabel("重新整理")

                Button(action: openSettings) {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .hoverHighlight { hovering in
                    setToolbarTooltip(hovering ? "設定…" : nil, matching: "設定…")
                }
                .accessibilityLabel("設定")
            }
            .zIndex(30)
            .overlay(alignment: .topTrailing) {
                if let hoveredToolbarTooltip, !showsPinLimitNotice {
                    GeometryReader { proxy in
                        ObservationTooltipBubble(text: hoveredToolbarTooltip)
                            .fixedSize()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .offset(y: proxy.size.height + 6)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                if showsPinLimitNotice {
                    GeometryReader { proxy in
                        HStack(spacing: 5) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Text("已達上限（最多 \(PinnedRegions.maximumCount) 個），請先移除其他地點")
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(colorScheme == .dark ? Color(white: 0.16) : Color(white: 0.99))
                                .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.18), radius: 6, y: 2)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.orange.opacity(colorScheme == .dark ? 0.45 : 0.35), lineWidth: 0.75)
                        )
                        .fixedSize()
                        .offset(y: proxy.size.height + 6)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                }
            }
            .onChange(of: model.region) { _ in
                showsPinLimitNotice = false
                pinLimitNoticeTask?.cancel()
            }

            if !model.advisories.isEmpty {
                advisoryBanner(model.advisories)
                    .zIndex(20)
            }

            if let observation = model.observation {
                observationDetails(observation)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .zIndex(10)
            } else if model.isBusy {
                Text("正在讀取附近測站的氣溫…")
                    .foregroundStyle(.secondary)
            }

            if model.hasKey && model.error != .keychainAccessRequired {
                Divider()
                WeeklyForecastPanel(
                    forecast: model.weeklyForecast,
                    shortForecast: model.forecast,
                    error: model.weeklyForecastError,
                    isLoading: model.isBusy,
                    selectedDate: $selectedForecastDate
                )
                Divider()
                ForecastPanel(
                    forecast: model.forecast,
                    weeklyForecast: model.weeklyForecast,
                    error: model.forecastError,
                    isLoading: model.isBusy,
                    selectedDate: $selectedForecastDate
                )
            }

            if let error = model.error {
                Text(error.localizedDescription)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if error == .missingKey || error == .keychainAccessRequired {
                    Text("請從右上角齒輪開啟設定。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if model.observation != nil || model.forecast != nil || model.weeklyForecast != nil || updateChecker.availableRelease != nil {
                HStack {
                    if model.observation != nil || model.forecast != nil || model.weeklyForecast != nil {
                        Link(destination: URL(string: "https://opendata.cwa.gov.tw/")!) {
                            HStack(spacing: 3) {
                                Text("資料來源：中央氣象署")
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 9, weight: .medium))
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(isHoveringSourceLink ? .primary : .secondary)
                        .onHover { isHoveringSourceLink = $0 }
                    }
                    Spacer()
                    if let release = updateChecker.availableRelease {
                        Link("有新版本 \(release.tagName)", destination: release.url)
                            .font(.caption)
                    }
                }
            }
        }
    }

    private func advisoryBanner(_ advisories: [WeatherAdvisory]) -> some View {
        let primary = advisories[0]
        let bannerTone = advisories.highestTone ?? .neutral
        let tint = advisoryToneColor(bannerTone)
        let isMultiple = advisories.count > 1

        return VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    showingAdvisories.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    if isMultiple {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(tint)
                            .font(.callout.weight(.semibold))
                        Text("氣象警特報")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("\(advisories.count) 項")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        HStack(spacing: 6) {
                            ForEach(advisories.prefix(3)) { item in
                                Image(systemName: item.symbolName)
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(advisoryIconColor(for: item))
                            }
                            if advisories.count > 3 {
                                Text("+\(advisories.count - 3)")
                                    .font(.caption2.weight(.medium).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Image(systemName: primary.symbolName)
                            .foregroundStyle(advisoryIconColor(for: primary))
                            .font(.callout.weight(.semibold))
                        Text(primary.title)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let lamp = primary.lamp {
                            advisoryLampBadge(lamp, for: primary)
                        }
                        Spacer(minLength: 4)
                        if let endTime = primary.endTime, !showingAdvisories {
                            Text("至 \(observationTime(endTime))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Image(systemName: showingAdvisories ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isHoveringAdvisoryHeader ? .primary : .secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHoveringAdvisoryHeader = hovering
                }
            }

            if showingAdvisories {
                Divider().opacity(0.6)
                VStack(alignment: .leading, spacing: 10) {
                    if advisories.count == 1, let advisory = advisories.first {
                        VStack(alignment: .leading, spacing: 5) {
                            if let range = advisoryTimeRange(advisory) {
                                Text("有效時間：\(range)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            if let content = advisory.content {
                                Text(content)
                                    .font(.caption)
                                    .foregroundStyle(.primary.opacity(0.9))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    } else {
                        ForEach(advisories) { advisory in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .center, spacing: 6) {
                                    Image(systemName: advisory.symbolName)
                                        .font(.caption)
                                        .foregroundStyle(advisoryIconColor(for: advisory))
                                    Text(advisory.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    if let lamp = advisory.lamp {
                                        advisoryLampBadge(lamp, for: advisory)
                                    }
                                    Spacer(minLength: 4)
                                    if let range = advisoryTimeRange(advisory) {
                                        Text(range)
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                if let content = advisory.content {
                                    Text(content)
                                        .font(.caption)
                                        .foregroundStyle(.primary.opacity(0.9))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            if advisory.id != advisories.last?.id {
                                Divider().opacity(0.4)
                            }
                        }
                    }
                    Link(destination: primary.webURL ?? URL(string: "https://www.cwa.gov.tw/V8/C/P/Warning/FIFOWS.html")!) {
                        HStack(spacing: 3) {
                            Text("前往氣象署警特報")
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9, weight: .medium))
                        }
                        .font(.caption2)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(bannerTone == .neutral
                    ? Color.primary.opacity(isHoveringAdvisoryHeader
                        ? (colorScheme == .dark ? 0.13 : 0.09)
                        : (colorScheme == .dark ? 0.08 : 0.05))
                    : tint.opacity(isHoveringAdvisoryHeader
                        ? (colorScheme == .dark ? 0.24 : 0.17)
                        : (colorScheme == .dark ? 0.16 : 0.10)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(bannerTone == .neutral
                    ? Color.primary.opacity(isHoveringAdvisoryHeader
                        ? (colorScheme == .dark ? 0.30 : 0.24)
                        : (colorScheme == .dark ? 0.18 : 0.14))
                    : tint.opacity(isHoveringAdvisoryHeader
                        ? (colorScheme == .dark ? 0.60 : 0.48)
                        : (colorScheme == .dark ? 0.40 : 0.28)), lineWidth: 0.75)
        )
        .overlay(alignment: .topLeading) {
            if let advisory = hoveredLampAdvisory, !advisory.lampCriteriaLegend.isEmpty {
                GeometryReader { proxy in
                    advisoryLampLegendCard(advisory)
                        .frame(width: proxy.size.width, alignment: .leading)
                        .offset(y: proxy.size.height + 6)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .onChange(of: model.region.id) { _ in
            showingAdvisories = false
            isHoveringAdvisoryHeader = false
            hoveredLampAdvisory = nil
        }
        .onChange(of: showingAdvisories) { _ in
            hoveredLampAdvisory = nil
        }
    }

    private func advisoryToneColor(_ tone: AdvisoryTone) -> Color {
        switch tone {
        case .red: lampColor(.red)
        case .orange: lampColor(.orange)
        case .yellow: lampColor(.yellow)
        case .neutral: .secondary
        }
    }

    private func advisoryLampBadge(_ lamp: WeatherAdvisory.AlertLamp, for advisory: WeatherAdvisory) -> some View {
        let color = lampColor(lamp)
        let isHovered = hoveredLampAdvisory?.id == advisory.id
        return HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(color)
                .frame(width: 3.5, height: 11)
            Text(lamp.label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            color.opacity(isHovered ? (colorScheme == .dark ? 0.34 : 0.24) : (colorScheme == .dark ? 0.20 : 0.14)),
            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                if hovering {
                    hoveredLampAdvisory = advisory
                } else if hoveredLampAdvisory?.id == advisory.id {
                    hoveredLampAdvisory = nil
                }
            }
        }
    }

    private func advisoryLampLegendCard(_ advisory: WeatherAdvisory) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(advisory.title)燈號標準")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(advisory.lampCriteriaLegend) { item in
                let active = advisory.lamp == item.lamp
                let color = lampColor(item.lamp)
                HStack(alignment: .top, spacing: 6) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(color)
                        .frame(width: 4, height: 13)
                        .padding(.top, 1)
                    Text(item.lamp.label)
                        .font(.caption2.weight(active ? .semibold : .medium))
                        .foregroundStyle(active ? .primary : .secondary)
                        .fixedSize()
                    Text(item.description)
                        .font(.caption2)
                        .foregroundStyle(active ? .primary : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? color.opacity(colorScheme == .dark ? 0.20 : 0.13) : .clear)
                )
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(colorScheme == .dark ? Color(white: 0.15) : Color(white: 0.99))
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.5 : 0.2), radius: 8, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.18 : 0.12), lineWidth: 0.5)
        )
    }

    private func lampColor(_ lamp: WeatherAdvisory.AlertLamp) -> Color {
        switch lamp {
        case .red:
            colorScheme == .dark ? Color(red: 1.0, green: 0.36, blue: 0.36) : Color(red: 0.84, green: 0.12, blue: 0.12)
        case .orange:
            colorScheme == .dark ? .orange : Color(red: 0.88, green: 0.42, blue: 0.02)
        case .yellow:
            colorScheme == .dark ? Color(red: 0.96, green: 0.82, blue: 0.20) : Color(red: 0.78, green: 0.62, blue: 0.0)
        }
    }

    private func advisoryIconColor(for advisory: WeatherAdvisory) -> Color {
        let combined = "\(advisory.title) \(advisory.phenomena ?? "")"
        if combined.contains("颱風") {
            return colorScheme == .dark ? Color(red: 1.0, green: 0.38, blue: 0.38) : Color(red: 0.84, green: 0.14, blue: 0.14)
        }
        if combined.contains("雷") {
            return colorScheme == .dark ? Color(red: 0.68, green: 0.50, blue: 1.0) : Color(red: 0.50, green: 0.30, blue: 0.86)
        }
        if combined.contains("雨") {
            return colorScheme == .dark ? Color(red: 0.32, green: 0.66, blue: 1.0) : Color(red: 0.08, green: 0.44, blue: 0.92)
        }
        if combined.contains("低溫") || combined.contains("寒") {
            return colorScheme == .dark ? Color(red: 0.36, green: 0.72, blue: 1.0) : Color(red: 0.12, green: 0.50, blue: 0.95)
        }
        if combined.contains("高溫") {
            return colorScheme == .dark ? .orange : Color(red: 0.88, green: 0.42, blue: 0.04)
        }
        if combined.contains("強風") || combined.contains("風") {
            return colorScheme == .dark ? Color(red: 0.58, green: 0.72, blue: 0.76) : Color(red: 0.30, green: 0.43, blue: 0.48)
        }
        if combined.contains("霧") {
            return colorScheme == .dark ? Color(red: 0.68, green: 0.70, blue: 0.74) : Color(red: 0.46, green: 0.48, blue: 0.52)
        }
        return advisoryColor(for: advisory)
    }

    private func advisoryColor(for advisory: WeatherAdvisory) -> Color {
        if let lamp = advisory.lamp {
            return lampColor(lamp)
        }
        if advisory.title.contains("低溫") || advisory.phenomena?.contains("低溫") == true {
            return colorScheme == .dark ? Color(red: 0.32, green: 0.68, blue: 1.0) : Color(red: 0.05, green: 0.40, blue: 0.84)
        }
        switch advisory.severity {
        case .extreme:
            return colorScheme == .dark ? Color(red: 1.0, green: 0.38, blue: 0.38) : Color(red: 0.82, green: 0.14, blue: 0.14)
        case .warning:
            return colorScheme == .dark ? .orange : Color(red: 0.84, green: 0.38, blue: 0.04)
        case .advisory:
            return colorScheme == .dark ? Color(red: 0.98, green: 0.74, blue: 0.22) : Color(red: 0.76, green: 0.46, blue: 0.0)
        }
    }

    private func advisoryTimeRange(_ advisory: WeatherAdvisory) -> String? {
        switch (advisory.startTime, advisory.endTime) {
        case let (start?, end?):
            return "\(observationTime(start)) – \(observationTime(end))"
        case let (nil, end?):
            return "有效至 \(observationTime(end))"
        case let (start?, nil):
            return "\(observationTime(start)) 起"
        case (nil, nil):
            return nil
        }
    }

    private var locationSource: String {
        if model.usesCurrentLocation { return "目前位置" }
        if model.restoresCurrentLocation { return "上次定位地區" }
        return "手動選擇"
    }

    private func observationDetails(_ observation: Observation) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let current = observation.isFresh(at: context.date) && model.error == nil
            let isNight = SolarTimes.isNight(
                at: context.date,
                latitude: model.region.latitude,
                longitude: model.region.longitude
            )
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 10) {
                    WeatherSymbolImage(symbol: observation.symbol(isNight: isNight), size: 32)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(current ? "測站實測" : "上次實測 · 資料可能已過期")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            if observation.dailyHigh != nil || observation.dailyLow != nil {
                                dailyExtremeView(observation)
                            }
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(observation.temperature.formatted(.number.precision(.fractionLength(1)))) °C")
                                .font(.system(.title, design: .rounded, weight: .medium))
                                .monospacedDigit()
                                .fixedSize()
                            Text(observation.weather ?? "天氣現象無資料")
                                .font(.subheadline)
                                .lineLimit(1)
                        }
                    }
                }
                HStack(spacing: 12) {
                    Label(
                        observation.apparentTemperature.map {
                            "體感 \($0.formatted(.number.precision(.fractionLength(1))))°"
                        } ?? "體感 —",
                        systemImage: "thermometer.medium"
                    )
                    .monospacedDigit()
                    .hoverHighlight { hovering in
                        setObservationTooltip(
                            hovering ? ObservationTooltip(
                                id: "apparent",
                                text: "依實測氣溫、濕度與風速計算（Steadman 公式）",
                                placement: .aboveMetricsLeading
                            ) : nil,
                            id: "apparent"
                        )
                    }
                    .accessibilityLabel("體感溫度")
                    .accessibilityValue(
                        observation.apparentTemperature.map {
                            "\($0.formatted(.number.precision(.fractionLength(1)))) 度"
                        } ?? "無資料"
                    )
                    Label(
                        observation.humidity.map { "\($0.formatted())%" } ?? "濕度無資料",
                        systemImage: "humidity"
                    )
                    .monospacedDigit()
                    .hoverHighlight { hovering in
                        setObservationTooltip(
                            hovering ? ObservationTooltip(
                                id: "humidity",
                                text: humidityHelp(observation),
                                placement: .aboveMetricsLeading
                            ) : nil,
                            id: "humidity"
                        )
                    }
                    .accessibilityLabel("相對濕度")
                    .accessibilityValue(observation.humidity.map { "\($0.formatted())%" } ?? "無資料")
                    Label(windLabel(observation), systemImage: "wind")
                        .monospacedDigit()
                        .hoverHighlight { hovering in
                            setObservationTooltip(
                                hovering ? ObservationTooltip(
                                    id: "wind",
                                    text: windHelp(observation),
                                    placement: .aboveMetricsTrailing
                                ) : nil,
                                id: "wind"
                            )
                        }
                        .accessibilityLabel("風向與風速")
                        .accessibilityValue(windAccessibilityValue(observation))
                }
                .font(.callout)

                let showsRain = observation.precipitation?.hasRainfall == true
                let showsUV = (observation.uvIndex ?? 0) > 0
                VStack(alignment: .leading, spacing: 2) {
                    let kilometers = (observation.distance / 1_000).formatted(.number.precision(.fractionLength(1)))
                    let reference = model.usesCurrentLocation ? "目前位置" : "\(model.region.district)代表點"
                    let stationTitle = observation.stationName.hasSuffix("站") ? observation.stationName : "\(observation.stationName)站"
                    HStack(spacing: 4) {
                        Text("\(stationTitle) · 距\(reference) \(kilometers) 公里")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(isHoveringStation ? .secondary : .tertiary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(
                                Color.primary.opacity(
                                    isHoveringStation
                                        ? (colorScheme == .dark ? 0.16 : 0.11)
                                        : (colorScheme == .dark ? 0.09 : 0.06)
                                )
                            )
                    )
                    .padding(.leading, -6)
                    .padding(.bottom, 1)
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.12)) {
                            isHoveringStation = hovering
                        }
                        onStationHover(hovering, observation)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("觀測於 \(observationTime(observation.date))")
                        Spacer(minLength: 4)
                        if showsUV, let uv = observation.uvIndex {
                            HStack(spacing: 3) {
                                Image(systemName: "sun.max.fill")
                                    .foregroundStyle(uvColor(uv))
                                Text("UV")
                                    .foregroundStyle(.secondary)
                                Text(uvValueText(uv, level: observation.uvLevel))
                                    .foregroundStyle(.primary)
                                    .monospacedDigit()
                            }
                            .hoverHighlight { hovering in
                                setObservationTooltip(
                                    hovering ? ObservationTooltip(
                                        id: "uv",
                                        text: uvHelp(observation),
                                        placement: .aboveFooterTrailing
                                    ) : nil,
                                    id: "uv"
                                )
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("紫外線指數")
                            .accessibilityValue(uvAccessibilityValue(observation, uv: uv))
                        }
                        if showsRain, let precipitation = observation.precipitation {
                            HStack(spacing: 3) {
                                Image(systemName: "cloud.rain.fill")
                                    .foregroundStyle(.blue)
                                Text("累積雨量")
                                    .foregroundStyle(.secondary)
                                Text(precipitationValueText(precipitation))
                                    .foregroundStyle(.primary)
                                    .monospacedDigit()
                            }
                            .hoverHighlight { hovering in
                                setObservationTooltip(
                                    hovering ? ObservationTooltip(
                                        id: "rain",
                                        text: "該測站今日 00:00 起累積降水量",
                                        placement: .aboveFooterTrailing
                                    ) : nil,
                                    id: "rain"
                                )
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("今日累積雨量")
                            .accessibilityValue(precipitationAccessibilityValue(precipitation))
                        }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .overlay(alignment: activeObservationTooltip?.placement.alignment ?? .topTrailing) {
                if let tooltip = activeObservationTooltip {
                    ObservationTooltipBubble(text: tooltip.text)
                        .padding(tooltip.placement.insets)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
        }
    }

    private func dailyExtremeView(_ observation: Observation) -> some View {
        HStack(spacing: 6) {
            if let high = observation.dailyHigh {
                Text("↑ \(high.temperature.formatted(.number.precision(.fractionLength(1))))°")
                    .foregroundStyle(.primary.opacity(0.85))
            }
            if let low = observation.dailyLow {
                Text("↓ \(low.temperature.formatted(.number.precision(.fractionLength(1))))°")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .monospacedDigit()
        .fixedSize()
        .hoverHighlight { hovering in
            setObservationTooltip(
                hovering ? ObservationTooltip(
                    id: "extreme",
                    text: dailyExtremeHelp(observation),
                    placement: .belowExtremeTrailing
                ) : nil,
                id: "extreme"
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("今日測站實測極值")
        .accessibilityValue(dailyExtremeHelp(observation))
    }

    private func setToolbarTooltip(_ text: String?, matching key: String) {
        withAnimation(.easeOut(duration: 0.12)) {
            if let text {
                hoveredToolbarTooltip = text
            } else if hoveredToolbarTooltip == key {
                hoveredToolbarTooltip = nil
            }
        }
    }

    private func setObservationTooltip(_ tooltip: ObservationTooltip?, id: String) {
        withAnimation(.easeOut(duration: 0.12)) {
            if let tooltip {
                activeObservationTooltip = tooltip
            } else if activeObservationTooltip?.id == id {
                activeObservationTooltip = nil
            }
        }
    }

    private func dailyExtremeHelp(_ observation: Observation) -> String {
        var parts: [String] = []
        if let high = observation.dailyHigh {
            let value = high.temperature.formatted(.number.precision(.fractionLength(1)))
            if let time = high.occurredAt {
                parts.append("最高 \(value)°C（\(shortClockTime(time))）")
            } else {
                parts.append("最高 \(value)°C")
            }
        }
        if let low = observation.dailyLow {
            let value = low.temperature.formatted(.number.precision(.fractionLength(1)))
            if let time = low.occurredAt {
                parts.append("最低 \(value)°C（\(shortClockTime(time))）")
            } else {
                parts.append("最低 \(value)°C")
            }
        }
        return "今日實測：" + parts.joined(separator: " · ")
    }

    private func windLabel(_ observation: Observation) -> String {
        guard let speed = observation.windSpeed else { return "風速無資料" }
        let formatted = "\(speed.formatted()) m/s"
        if let direction = observation.windDirectionLabel {
            return "\(direction) \(formatted)"
        }
        return formatted
    }

    private func humidityHelp(_ observation: Observation) -> String {
        guard let humidity = observation.humidity else { return "相對濕度無資料" }
        var parts = ["相對濕度 \(humidity.formatted())%"]
        if let dewPoint = observation.dewPoint {
            parts.append("露點 \(dewPoint.formatted(.number.precision(.fractionLength(1))))°C")
        }
        return parts.joined(separator: " · ")
    }

    private func windHelp(_ observation: Observation) -> String {
        var parts: [String] = []
        if let direction = observation.windDirectionLabel, let degrees = observation.windDirection {
            parts.append("\(direction)風 \(Int(degrees.rounded()))°")
        }
        if let gust = observation.gustSpeed, gust > 0 {
            parts.append("最大陣風 \(gust.formatted()) m/s")
        }
        return parts.isEmpty ? "測站實測風速" : parts.joined(separator: " · ")
    }

    private func windAccessibilityValue(_ observation: Observation) -> String {
        guard let speed = observation.windSpeed else { return "無資料" }
        let speedText = "\(speed.formatted()) 公尺每秒"
        if let direction = observation.windDirectionLabel {
            return "\(direction)風 \(speedText)"
        }
        return speedText
    }

    private func precipitationValueText(_ precipitation: Observation.Precipitation) -> String {
        switch precipitation {
        case .amount(let mm):
            "\(mm.formatted(.number.precision(.fractionLength(0...1)))) mm"
        case .trace:
            "微量"
        }
    }

    private func precipitationAccessibilityValue(_ precipitation: Observation.Precipitation) -> String {
        switch precipitation {
        case .amount(let mm):
            "\(mm.formatted(.number.precision(.fractionLength(0...1)))) 毫米"
        case .trace:
            "微量雨跡"
        }
    }

    private func uvHelp(_ observation: Observation) -> String {
        guard let source = observation.uvSource else {
            return "紫外線來自 \(observation.stationName)站（\(shortClockTime(observation.date)) 觀測）"
        }
        let kilometers = (source.distance / 1_000).formatted(.number.precision(.fractionLength(1)))
        return "紫外線來自 \(source.stationName)站（距 \(kilometers) 公里 · \(shortClockTime(source.date)) 觀測）"
    }

    private func uvAccessibilityValue(_ observation: Observation, uv: Double) -> String {
        let base = uvValueText(uv, level: observation.uvLevel)
        guard let source = observation.uvSource else { return base }
        return "\(base)，來自 \(source.stationName)站"
    }

    private func uvValueText(_ uv: Double, level: String?) -> String {
        let value = uv.formatted(.number.precision(.fractionLength(0...1)))
        if let level {
            return "\(value) \(level)"
        }
        return value
    }

    private func uvColor(_ uv: Double) -> Color {
        switch uv {
        case ..<3: colorScheme == .dark ? .green : Color(red: 0.12, green: 0.56, blue: 0.24)
        case ..<6: colorScheme == .dark ? .yellow : Color(red: 0.82, green: 0.54, blue: 0.0)
        case ..<8: colorScheme == .dark ? .orange : Color(red: 0.85, green: 0.40, blue: 0.04)
        case ..<11: .red
        default: .purple
        }
    }

    private func shortClockTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func observationTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_TW")
        formatter.timeZone = TimeZone(identifier: "Asia/Taipei")
        formatter.dateFormat = "M/d HH:mm"
        return formatter.string(from: date)
    }
}

struct WeatherSymbolImage: View {
    let symbol: String
    let size: CGFloat
    var weight: Font.Weight = .regular
    var compactUnknown = false

    var body: some View {
        if symbol == WeatherSymbol.unknown {
            if compactUnknown {
                Image(systemName: "questionmark")
                    .font(.system(size: size, weight: weight))
            } else {
                ZStack {
                    Image(systemName: "cloud")
                        .font(.system(size: size, weight: weight))
                    Image(systemName: "questionmark")
                        .font(.system(size: size * 0.42, weight: .bold))
                        .offset(y: size * 0.08)
                }
            }
        } else if symbol == WeatherSymbol.cloudy {
            ZStack {
                Image(systemName: "cloud.fill")
                    .font(.system(size: size * 0.78, weight: weight))
                    .opacity(0.45)
                    .offset(x: size * 0.18, y: -size * 0.12)
                Image(systemName: "cloud.fill")
                    .font(.system(size: size * 0.88, weight: weight))
                    .offset(x: -size * 0.12, y: size * 0.08)
            }
        } else {
            Image(systemName: symbol)
                .font(.system(size: size, weight: weight))
        }
    }
}

private struct ObservationTooltip: Equatable {
    enum Placement: Equatable {
        case belowExtremeTrailing
        case aboveMetricsLeading
        case aboveMetricsTrailing
        case aboveFooterTrailing

        var alignment: Alignment {
            switch self {
            case .belowExtremeTrailing: .topTrailing
            case .aboveMetricsLeading: .topLeading
            case .aboveMetricsTrailing: .topTrailing
            case .aboveFooterTrailing: .bottomTrailing
            }
        }

        var insets: EdgeInsets {
            switch self {
            case .belowExtremeTrailing: EdgeInsets(top: 20, leading: 0, bottom: 0, trailing: 0)
            case .aboveMetricsLeading: EdgeInsets(top: 22, leading: 0, bottom: 0, trailing: 0)
            case .aboveMetricsTrailing: EdgeInsets(top: 22, leading: 0, bottom: 0, trailing: 0)
            case .aboveFooterTrailing: EdgeInsets(top: 0, leading: 0, bottom: 22, trailing: 0)
            }
        }
    }

    let id: String
    let text: String
    let placement: Placement
}

private struct ObservationTooltipBubble: View {
    let text: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.primary)
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(colorScheme == .dark ? Color(white: 0.16) : Color(white: 0.99))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.18), radius: 6, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.18 : 0.12), lineWidth: 0.5)
            )
    }
}

private struct HoverHighlightModifier: ViewModifier {
    let onHoverChange: (Bool) -> Void
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08) : .clear)
            )
            .padding(.horizontal, -5)
            .padding(.vertical, -2)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovered = hovering
                }
                onHoverChange(hovering)
            }
    }
}

private extension View {
    func hoverHighlight(onHoverChange: @escaping (Bool) -> Void) -> some View {
        modifier(HoverHighlightModifier(onHoverChange: onHoverChange))
    }
}
