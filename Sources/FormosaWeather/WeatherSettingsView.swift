import SwiftUI

struct WeatherSettingsView: View {
    @ObservedObject var model: WeatherModel
    @State private var editingKey = false
    @State private var keyDraft = ""
    @State private var showingRemoval = false

    var body: some View {
        Form {
            Section("一般") {
                Picker("選單列顯示", selection: $model.menuBarDisplay) {
                    ForEach(MenuBarDisplay.allCases) { display in
                        Text(display.title).tag(display)
                    }
                }
                .pickerStyle(.radioGroup)
                LaunchAtLoginSetting()
            }

            Section("地點") {
                LabeledContent("定位方式", value: model.restoresCurrentLocation ? "使用目前位置" : "手動指定")
                LabeledContent("目前地區", value: model.region.name)
                Text("從天氣面板左上角的地名切換地區。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("氣象資料") {
                LabeledContent("資料來源", value: "中央氣象署")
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
            }
        }
        .formStyle(.grouped)
        .alert("移除中央氣象署 API Key？", isPresented: $showingRemoval) {
            Button("取消", role: .cancel) {}
            Button("移除金鑰", role: .destructive) { model.removeKey() }
        }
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
