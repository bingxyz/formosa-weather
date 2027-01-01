import AppKit
import Combine
import SwiftUI

@main
struct FormosaWeatherApp: App {
    @NSApplicationDelegateAdaptor(WeatherAppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class WeatherAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let model = WeatherModel()
    let menuBarLabelImage = MenuBarLabelImage()
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var settingsWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupPopover()
        observeMenuBarUpdates()
        model.start()
        updateStatusItem()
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
        let contentView = WeatherPanel(
            model: model,
            openSettings: { [weak self] in self?.showSettings() }
        )
        let hostingController = NSHostingController(rootView: contentView)
        hostingController.sizingOptions = .preferredContentSize

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = hostingController
        self.popover = popover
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
        let symbol = observation.map { isCurrent ? $0.menuBarSymbol : "clock" } ?? fallbackSymbol
        let temperature = observation.map { "\($0.temperature.formatted(.number.precision(.fractionLength(0))))°" }
        let content = model.menuBarDisplay.content(symbol: symbol, temperature: temperature, isCurrent: isCurrent)

        button.image = menuBarLabelImage.image(
            symbol: content.symbol,
            temperature: content.temperature,
            style: model.menuBarColorStyle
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
            activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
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

        let settingsItem = NSMenuItem(title: "設定…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        menu.addItem(.separator())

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

    @objc private func openSettingsFromMenu() {
        showSettings()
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
            window = NSWindow(contentViewController: NSHostingController(rootView: WeatherSettingsView(model: model)))
            window.title = "Formosa Weather 設定"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 480, height: 550))
            window.contentMinSize = NSSize(width: 410, height: 420)
            window.center()
            settingsWindow = window
        }
        activate()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func showAbout() {
        popover?.performClose(nil)
        activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === settingsWindow { settingsWindow = nil }
    }

    private func activate() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

private struct WeatherPanel: View {
    @ObservedObject var model: WeatherModel
    let openSettings: () -> Void
    @State private var choosingRegion = false
    @State private var selectedForecastDate: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if choosingRegion {
                RegionPicker(region: model.region, locationRequest: model.locationRequest) { region, point in
                    model.selectCurrentLocation(region, point: point)
                    selectedForecastDate = nil
                    choosingRegion = false
                } onSelect: { region in
                    model.selectRegion(region)
                    selectedForecastDate = nil
                    choosingRegion = false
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
                Spacer()
                if model.isBusy {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("正在更新")
                }
                Button {
                    model.refresh(manual: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(!model.canRefresh)
                .help("重新整理")
                .accessibilityLabel("重新整理")

                Button(action: openSettings) {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .keyboardShortcut(",", modifiers: .command)
                .help("設定…")
                .accessibilityLabel("設定")
            }

            if let observation = model.observation {
                observationDetails(observation)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
            } else if model.isBusy {
                Text("正在讀取附近測站的氣溫…")
                    .foregroundStyle(.secondary)
            }

            if model.hasKey && model.error != .keychainAccessRequired {
                Divider()
                WeeklyForecastPanel(
                    forecast: model.weeklyForecast,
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
            if model.observation != nil || model.forecast != nil || model.weeklyForecast != nil {
                Link("資料來源：中央氣象署", destination: URL(string: "https://opendata.cwa.gov.tw/")!)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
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
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 10) {
                    WeatherSymbolImage(symbol: observation.symbol, size: 32)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current ? "測站實測" : "上次實測 · 資料可能已過期")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(observation.temperature.formatted(.number.precision(.fractionLength(1)))) °C")
                                .font(.system(.title, design: .rounded, weight: .medium))
                                .monospacedDigit()
                                .fixedSize()
                            Text(observation.weather ?? "天氣現象無資料")
                                .font(.subheadline)
                        }
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 18) {
                    Label(
                        observation.humidity.map { "\($0.formatted())%" } ?? "濕度無資料",
                        systemImage: "humidity"
                    )
                    .accessibilityLabel("相對濕度")
                    .accessibilityValue(observation.humidity.map { "\($0.formatted())%" } ?? "無資料")
                    Label(
                        observation.windSpeed.map { "\($0.formatted()) m/s" } ?? "風速無資料",
                        systemImage: "wind"
                    )
                    .accessibilityLabel("風速")
                    .accessibilityValue(observation.windSpeed.map { "\($0.formatted()) 公尺每秒" } ?? "無資料")
                }
                .font(.callout)
                VStack(alignment: .leading, spacing: 1) {
                    let kilometers = (observation.distance / 1_000).formatted(.number.precision(.fractionLength(1)))
                    let reference = model.usesCurrentLocation ? "目前位置" : "\(model.region.district)代表點"
                    Text("\(observation.stationName)站 · 距\(reference) \(kilometers) 公里")
                    Text("觀測於 \(observationTime(observation.date))")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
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
