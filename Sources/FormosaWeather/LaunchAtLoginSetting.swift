import AppKit
import ServiceManagement
import SwiftUI

struct LaunchAtLoginSetting: View {
    @State private var status = SMAppService.mainApp.status
    @State private var errorMessage: String?

    var body: some View {
        Toggle("登入時啟動", isOn: Binding(
            get: { status == .enabled || status == .requiresApproval },
            set: { enabled in setLaunchAtLogin(enabled) }
        ))
        .onAppear(perform: refreshStatus)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshStatus()
        }

        if status == .requiresApproval {
            LabeledContent {
                Button("開啟系統設定…") { SMAppService.openSystemSettingsLoginItems() }
            } label: {
                Text("請在系統設定中允許登入時啟動。")
                    .foregroundStyle(.secondary)
            }
        }
        if let errorMessage {
            Text(errorMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func refreshStatus() {
        status = SMAppService.mainApp.status
        if status == .enabled { errorMessage = nil }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = service.status == .requiresApproval
                ? nil : "無法更新登入項目。請在 macOS 系統設定中確認目前狀態。"
        }
        status = service.status
    }
}
