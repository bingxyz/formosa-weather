import AppKit
import SwiftUI

struct WeatherSettingsView: View {
    @ObservedObject var model: WeatherModel
    @ObservedObject var updateChecker: UpdateChecker
    @ObservedObject var requestStatistics: RequestStatistics
    var openRequestStatistics: () -> Void = {}
    @State private var editingKey = false
    @State private var keyDraft = ""
    @State private var showingRemoval = false
    @State private var previewNight = false
    private let previewRenderer = MenuBarLabelImage()

    var body: some View {
        Form {
            Section("選單列外觀") {
                menuBarPreview
                Picker("選單列顯示", selection: $model.menuBarDisplay) {
                    ForEach(MenuBarDisplay.allCases) { display in
                        Text(display.title).tag(display)
                    }
                }
                .pickerStyle(.radioGroup)
                Toggle("顯示小數點一位", isOn: $model.showsMenuBarDecimal)
                    .disabled(model.menuBarDisplay == .iconOnly)
                Toggle("顯示氣象特報圓點", isOn: $model.showsMenuBarAdvisoryDot)
                Picker("圖示配色", selection: $model.menuBarIconColorMode) {
                    ForEach(MenuBarIconColorMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                LabeledContent("文字顏色") {
                    HStack(spacing: 8) {
                        Picker("文字顏色", selection: $model.menuBarTextColorMode) {
                            ForEach(MenuBarTextColorMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                        if model.menuBarTextColorMode == .custom {
                            ColorPicker("自訂文字顏色", selection: customColorBinding, supportsOpacity: false)
                                .labelsHidden()
                        }
                    }
                }
            }

            Section("一般") {
                LaunchAtLoginSetting()
                Toggle("自動檢查更新", isOn: $updateChecker.automaticallyChecksForUpdates)
                LabeledContent("版本") {
                    HStack(spacing: 8) {
                        Text("v\(updateChecker.currentVersionString)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        switch updateChecker.status {
                        case .checking:
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel("正在檢查更新")
                        case let .available(release):
                            Link("下載 \(release.tagName)", destination: release.url)
                        case .upToDate:
                            Text("已是最新")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        case .idle, .failed:
                            Button("檢查更新") {
                                updateChecker.checkForUpdates(userInitiated: true)
                            }
                        }
                    }
                }
                if case let .failed(message) = updateChecker.status {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("氣象資料") {
                LabeledContent("資料來源") {
                    Link(destination: URL(string: "https://opendata.cwa.gov.tw/")!) {
                        HStack(spacing: 3) {
                            Text("中央氣象署")
                            Image(systemName: "arrow.up.right")
                                .font(.caption2)
                        }
                    }
                }
                LabeledContent("API Key") {
                    if model.isKeyVerified {
                        Label("已驗證", systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                    } else {
                        Text(keyStatus).foregroundStyle(.secondary)
                    }
                }
                if editingKey {
                    SecureField("中央氣象署 API Key", text: $keyDraft)
                        .onSubmit(saveKey)
                    HStack {
                        Button("儲存並驗證", action: saveKey)
                            .disabled(model.isBusy || keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button("取消") {
                            editingKey = false
                            keyDraft = ""
                        }
                        Spacer()
                        Link("申請 API Key", destination: URL(string: "https://opendata.cwa.gov.tw/")!)
                    }
                } else {
                    LabeledContent {
                        Button(model.hasKey ? "更換金鑰…" : "輸入金鑰…") { editingKey = true }
                            .disabled(model.isBusy)
                    } label: {
                        Text("儲存於 macOS 鑰匙圈")
                            .foregroundStyle(.secondary)
                    }
                    if model.error == .keychainAccessRequired {
                        Button("從鑰匙圈讀取 API Key") { model.authorizeStoredKey() }
                            .disabled(model.isBusy)
                    }
                    if model.canImportLegacyKey {
                        Button("從鑰匙圈匯入舊版 API Key") { model.importLegacyKey() }
                            .disabled(model.isBusy)
                    }
                    if model.hasKey {
                        Button("移除金鑰…", role: .destructive) { showingRemoval = true }
                            .disabled(model.isBusy)
                    }
                }
                if let error = model.error, error != .missingKey {
                    Text(error.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                LabeledContent {
                    Button("查看統計…", action: openRequestStatistics)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("請求統計")
                        Text("今日已送出 \(requestStatistics.todayNetworkRequestCount()) 次 API 請求（本次啟動 \(requestStatistics.networkRequestCount) 次）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .alert("移除中央氣象署 API Key？", isPresented: $showingRemoval) {
            Button("取消", role: .cancel) {}
            Button("移除金鑰", role: .destructive) { model.removeKey() }
        }
    }

    private struct PreviewSample: Identifiable {
        let label: String
        let symbol: String
        let nightSymbol: String?
        let celsius: Double
        var id: String { label }

        func displaySymbol(isNight: Bool) -> String {
            isNight ? (nightSymbol ?? symbol) : symbol
        }
    }

    private struct AdvisoryPreviewSample: Identifiable {
        let label: String
        let tone: AdvisoryTone
        var id: AdvisoryTone { tone }
    }

    private static let previewSamples: [PreviewSample] = [
        .init(label: "晴", symbol: "sun.max.fill", nightSymbol: "moon.stars.fill", celsius: 28.4),
        .init(label: "多雲時晴", symbol: "cloud.sun.fill", nightSymbol: "cloud.moon.fill", celsius: 24.2),
        .init(label: "多雲", symbol: WeatherSymbol.cloudy, nightSymbol: nil, celsius: 21.5),
        .init(label: "陰", symbol: "cloud.fill", nightSymbol: nil, celsius: 18.3),
        .init(label: "雨", symbol: "cloud.rain.fill", nightSymbol: nil, celsius: 16.1),
        .init(label: "雷雨", symbol: "cloud.bolt.rain.fill", nightSymbol: nil, celsius: 22.8),
        .init(label: "霧", symbol: "cloud.fog.fill", nightSymbol: nil, celsius: 15.0),
        .init(label: "雪", symbol: "cloud.snow.fill", nightSymbol: nil, celsius: 2.3),
        .init(label: "天氣未知", symbol: WeatherSymbol.unknown, nightSymbol: nil, celsius: 20.5)
    ]

    private static let advisoryPreviewSamples: [AdvisoryPreviewSample] = [
        .init(label: "黃色燈號", tone: .yellow),
        .init(label: "橙色燈號", tone: .orange),
        .init(label: "紅色燈號", tone: .red)
    ]

    private var menuBarPreview: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("選單列預覽")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("預覽時段", selection: $previewNight) {
                    Text("日間").tag(false)
                    Text("夜間").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
            }
            VStack(spacing: 10) {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(Self.previewSamples) { sample in
                        let formattedTemp = MenuBarDisplay.formatTemperature(
                            sample.celsius,
                            showsDecimal: model.showsMenuBarDecimal
                        )
                        let content = model.menuBarDisplay.content(
                            symbol: sample.displaySymbol(isNight: previewNight),
                            temperature: formattedTemp,
                            isCurrent: true
                        )
                        let image = previewRenderer.image(
                            symbol: content.symbol,
                            temperature: content.temperature,
                            style: model.menuBarColorStyle,
                            isNight: previewNight
                        )
                        VStack(spacing: 4) {
                            Image(nsImage: image)
                                .frame(height: 18)
                            Text(sample.label)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(sample.label) 預覽")
                    }
                }
                if model.showsMenuBarAdvisoryDot {
                    Divider()
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(Self.advisoryPreviewSamples) { sample in
                            let formattedTemp = MenuBarDisplay.formatTemperature(
                                13.6,
                                showsDecimal: model.showsMenuBarDecimal
                            )
                            let content = model.menuBarDisplay.content(
                                symbol: "cloud.fill",
                                temperature: formattedTemp,
                                isCurrent: true
                            )
                            let image = previewRenderer.image(
                                symbol: content.symbol,
                                temperature: content.temperature,
                                style: model.menuBarColorStyle,
                                advisoryTone: sample.tone,
                                isNight: previewNight
                            )
                            VStack(spacing: 4) {
                                Image(nsImage: image)
                                    .frame(height: 18)
                                Text(sample.label)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(sample.label) 預覽")
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            }
        }
    }

    private var customColorBinding: Binding<Color> {
        Binding(
            get: { Color(nsColor: model.menuBarCustomTextColor.nsColor) },
            set: { model.menuBarCustomTextColor = MenuBarColor(nsColor: NSColor($0)) }
        )
    }

    private var keyStatus: String {
        if model.error == .keychainAccessRequired { return "需要鑰匙圈授權" }
        if model.error == .unauthorized { return "金鑰未獲授權" }
        if model.isBusy && !model.hasKey { return "檢查中…" }
        return model.hasKey ? "已儲存" : "未設定"
    }

    private func saveKey() {
        let value = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !model.isBusy else { return }
        model.saveKey(value)
        keyDraft = ""
        editingKey = false
    }
}
