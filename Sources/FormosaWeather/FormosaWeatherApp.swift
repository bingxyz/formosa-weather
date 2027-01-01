import AppKit
import SwiftUI

@main
struct FormosaWeatherApp: App {
    @NSApplicationDelegateAdaptor(WeatherAppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            WeatherPanel(model: delegate.model)
        } label: {
            WeatherMenuLabel(model: delegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class WeatherAppDelegate: NSObject, NSApplicationDelegate {
    let model = WeatherModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
    }
}

private struct WeatherMenuLabel: View {
    @ObservedObject var model: WeatherModel

    var body: some View {
        if let observation = model.observation {
            let current = observation.isFresh(at: .now) && model.error == nil
            Label(
                "\(observation.temperature.formatted(.number.precision(.fractionLength(0))))°",
                systemImage: current ? observation.symbol : "clock"
            )
            .accessibilityLabel(current ? "目前實測氣溫" : "上次實測氣溫")
            .accessibilityValue("\(observation.temperature.formatted()) 度")
        } else {
            Image(systemName: "thermometer.medium")
                .accessibilityLabel("Formosa Weather")
        }
    }
}

private struct WeatherPanel: View {
    @ObservedObject var model: WeatherModel
    @State private var editingKey = false
    @State private var keyDraft = ""
    @State private var showingRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(Daan.name)
                    .font(.headline)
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
                .disabled(!model.canRefresh)
                .help("重新整理")
                .accessibilityLabel("重新整理")
            }

            if let observation = model.observation {
                observationDetails(observation)
            } else if model.isBusy {
                Text("正在讀取附近測站的氣溫…")
                    .foregroundStyle(.secondary)
            }

            if let error = model.error {
                Text(error.localizedDescription)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if model.error == .keychainAccessRequired && !editingKey {
                Button("從鑰匙圈讀取 API Key") { model.authorizeStoredKey() }
                    .disabled(model.isBusy)
            }

            Divider()

            if editingKey || model.error == .missingKey {
                VStack(alignment: .leading, spacing: 8) {
                    SecureField("中央氣象署 API Key", text: $keyDraft)
                        .onSubmit(saveKey)
                    HStack {
                        Button("儲存並驗證", action: saveKey)
                            .disabled(model.isBusy || keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if editingKey {
                            Button("取消") {
                                editingKey = false
                                keyDraft = ""
                            }
                        }
                        Spacer()
                        Link("申請 API Key", destination: URL(string: "https://opendata.cwa.gov.tw/")!)
                    }
                }
            }
            HStack {
                if !editingKey && model.error != .missingKey {
                    Button("API Key 設定") { editingKey = true }
                }
                if model.hasKey && !editingKey {
                    Button("移除金鑰", role: .destructive) { showingRemoval = true }
                        .disabled(model.isBusy)
                }
                Spacer()
                Button("結束") { NSApp.terminate(nil) }
            }
        }
        .controlSize(.small)
        .padding(16)
        .frame(width: 330, alignment: .leading)
        .confirmationDialog("移除中央氣象署 API Key？", isPresented: $showingRemoval, titleVisibility: .visible) {
            Button("移除金鑰", role: .destructive) { model.removeKey() }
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
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: observation.symbol)
                        .font(.system(size: 32))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current ? "測站實測" : "上次實測 · 資料可能已過期")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(observation.temperature.formatted(.number.precision(.fractionLength(1)))) °C")
                            .font(.system(size: 34, weight: .medium))
                            .monospacedDigit()
                    }
                    Spacer()
                    Text(observation.weather ?? "天氣現象無資料")
                        .font(.subheadline)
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
                VStack(alignment: .leading, spacing: 3) {
                    let kilometers = (observation.distance / 1_000).formatted(.number.precision(.fractionLength(1)))
                    Text("\(observation.stationName)站 · 距大安區代表點 \(kilometers) 公里")
                    Text("中央氣象署 · 觀測於 \(observationTime(observation.date))")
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
