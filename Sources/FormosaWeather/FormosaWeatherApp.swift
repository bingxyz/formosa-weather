import AppKit
import SwiftUI

@main
struct FormosaWeatherApp: App {
    @NSApplicationDelegateAdaptor(WeatherAppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            WeatherPanel(model: delegate.model)
        } label: {
            WeatherMenuLabel(model: delegate.model, renderer: delegate.menuBarLabelImage)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class WeatherAppDelegate: NSObject, NSApplicationDelegate {
    let model = WeatherModel()
    let menuBarLabelImage = MenuBarLabelImage()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
    }
}

private struct WeatherMenuLabel: View {
    @ObservedObject var model: WeatherModel
    let renderer: MenuBarLabelImage

    var body: some View {
        let observation = model.observation
        let isCurrent = observation?.isFresh(at: .now) == true && model.error == nil
        let symbol = observation.map { isCurrent ? $0.menuBarSymbol : "clock" } ?? "cloud"
        let temperature = model.showsMenuBarTemperature
            ? observation.map { "\($0.temperature.formatted(.number.precision(.fractionLength(0))))°" }
            : nil
        Image(nsImage: renderer.image(symbol: symbol, temperature: temperature))
            .accessibilityLabel("Formosa Weather")
            .accessibilityValue(temperature.map { isCurrent ? "實測氣溫 \($0)" : "上次實測氣溫 \($0)" } ?? "")
    }
}

private struct WeatherPanel: View {
    @ObservedObject var model: WeatherModel
    @State private var editingKey = false
    @State private var choosingRegion = false
    @State private var keyDraft = ""
    @State private var showingRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if editingKey {
                keySettings
            } else if choosingRegion {
                RegionPicker(region: model.region, locationRequest: model.locationRequest) { region, point in
                    model.selectCurrentLocation(region, point: point)
                    choosingRegion = false
                } onSelect: { region in
                    model.selectRegion(region)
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
        .background(.regularMaterial)
        .confirmationDialog("移除中央氣象署 API Key？", isPresented: $showingRemoval, titleVisibility: .visible) {
            Button("移除金鑰", role: .destructive) { model.removeKey() }
        }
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

                Menu {
                    Toggle("在選單列顯示氣溫", isOn: $model.showsMenuBarTemperature)
                    Divider()
                    Button("API Key 設定") { editingKey = true }
                    if model.error == .keychainAccessRequired {
                        Button("從鑰匙圈讀取 API Key") { model.authorizeStoredKey() }
                            .disabled(model.isBusy)
                    }
                    if model.canImportLegacyKey {
                        Button("從鑰匙圈匯入舊版 API Key") { model.importLegacyKey() }
                            .disabled(model.isBusy)
                    }
                    Button("移除金鑰", role: .destructive) { showingRemoval = true }
                        .disabled(!model.hasKey || model.isBusy)
                    Divider()
                    Button("結束 Formosa Weather") { NSApp.terminate(nil) }
                } label: {
                    Image(systemName: "gearshape")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("設定")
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
                ForecastPanel(forecast: model.forecast, error: model.forecastError, isLoading: model.isBusy)
                Divider()
                WeeklyForecastPanel(forecast: model.weeklyForecast, error: model.weeklyForecastError, isLoading: model.isBusy)
            }

            if let error = model.error {
                Text(error.localizedDescription)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if error == .missingKey || error == .keychainAccessRequired {
                    Text("請開啟右上角的齒輪選單。")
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

    private var keySettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button {
                    editingKey = false
                    keyDraft = ""
                } label: {
                    Label("返回天氣", systemImage: "chevron.left")
                }
                Spacer()
                Text("API Key 設定").font(.headline)
            }
            SecureField("中央氣象署 API Key", text: $keyDraft)
                .onSubmit(saveKey)
            HStack {
                Button("儲存並驗證", action: saveKey)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isBusy || keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
                Link("申請 API Key", destination: URL(string: "https://opendata.cwa.gov.tw/")!)
            }
        }
    }

    private func saveKey() {
        guard !keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !model.isBusy else { return }
        model.saveKey(keyDraft)
        keyDraft = ""
        editingKey = false
    }

    private func observationDetails(_ observation: Observation) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let current = observation.isFresh(at: context.date) && model.error == nil
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: observation.symbol)
                        .font(.system(size: 32))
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
