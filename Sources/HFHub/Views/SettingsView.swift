import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var pathInput = ""
    @State private var showEnv = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("设置")).font(.title3.bold())

            GroupBox(L("hf CLI 路径")) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        TextField(L("留空则自动检测"), text: $pathInput)
                            .textFieldStyle(.roundedBorder)
                        Button(L("浏览…")) { browse() }
                        Button(L("自动检测")) {
                            pathInput = ""
                            appState.overridePath = ""
                        }
                    }
                    if let url = appState.binaryURL {
                        Text(L("当前使用:%@", url.path))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    if let version = appState.versionText {
                        Text(L("版本:%@", version))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Button(L("应用并重新检测")) {
                            appState.overridePath = pathInput
                            Task { await appState.refreshStatus() }
                        }
                        .buttonStyle(.borderedProminent)
                        Button(L("查看 hf env")) {
                            showEnv = true
                            Task { await appState.loadEnv() }
                        }
                    }
                }
                .padding(6)
            }

            GroupBox(L("语言")) {
                VStack(alignment: .leading, spacing: 10) {
                    Picker(L("界面语言"), selection: Binding(
                        get: { AppLanguage.saved },
                        set: { AppLanguage.applyAndRelaunch($0) }
                    )) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(L(lang.label)).tag(lang)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 160)
                    Text(L("切换语言后 app 会自动重启以生效。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(6)
            }

            if showEnv, let envText = appState.envText {
                GroupBox("hf env") {
                    LogConsole(text: envText)
                        .frame(height: 200)
                        .padding(6)
                }
            }

            Spacer()

            HStack {
                Text(L("HF Hub %@ · 包装 Hugging Face CLI 的 macOS 图形客户端", AppState.appVersion))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L("关闭")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear {
            pathInput = appState.overridePath
        }
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = L("选择 hf 可执行文件")
        if panel.runModal() == .OK, let url = panel.url {
            pathInput = url.path
        }
    }
}
