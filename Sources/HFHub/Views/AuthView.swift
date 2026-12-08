import SwiftUI
import AppKit

struct AuthView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var taskCenter: TaskCenter
    @State private var showTokenSheet = false
    @State private var tokenInput = ""
    @State private var activeTaskID: UUID?
    @State private var tokenListOutput: String?
    @State private var confirmLogout = false
    @State private var deviceAuth: DeviceAuthInfo?


    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                statusCard
                actionsCard
                if let deviceAuth {
                    deviceAuthCard(deviceAuth)
                }
                if let activeTaskID, let task = taskCenter.task(withID: activeTaskID) {
                    taskCard(task)
                }
                if let tokenListOutput {
                    GroupBox(L("令牌列表(hf auth list)")) {
                        LogConsole(text: tokenListOutput)
                            .frame(height: 160)
                            .padding(6)
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle(L("账户"))
        .onChange(of: currentTask?.status) { _, status in
            if status != nil && status != .running {
                deviceAuth = nil
            }
        }
        .sheet(isPresented: $showTokenSheet) { tokenSheet }
        .confirmationDialog(L("要退出当前登录的令牌吗?"), isPresented: $confirmLogout) {
            Button(L("退出登录"), role: .destructive) { logout() }
        }
    }

    private var currentTask: TaskCenter.CLITask? {
        activeTaskID.flatMap { taskCenter.task(withID: $0) }
    }

    private func deviceAuthCard(_ info: DeviceAuthInfo) -> some View {
        GroupBox(L("浏览器授权")) {
            VStack(alignment: .leading, spacing: 8) {
                Label(L("已打开授权页。若页面没有自动填入授权码,请粘贴下面的代码。"),
                      systemImage: "globe")
                    .font(.callout)
                HStack(spacing: 10) {
                    Text(info.code)
                        .font(.system(.title3, design: .monospaced).bold())
                        .textSelection(.enabled)
                    Button(L("复制代码")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(info.code, forType: .string)
                    }
                    Button(L("重新打开授权页")) {
                        AuthFlow.open(info.url)
                    }
                }
                Text(L("在浏览器里确认授权后,登录会自动完成,登录状态随即刷新。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }

    private var statusCard: some View {
        GroupBox(L("登录状态")) {
            HStack(spacing: 12) {
                switch appState.authState {
                case .loggedIn(let name):
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.headline)
                        Text(L("已登录 huggingface.co"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                case .loggedOut:
                    Image(systemName: "circle.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("未登录")).font(.headline)
                        Text(L("可通过浏览器或 Token 登录"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                case .checking:
                    ProgressView()
                    Text(L("检查中…"))
                        .foregroundStyle(.secondary)
                case .unknown:
                    Text(L("未知")).foregroundStyle(.secondary)
                case .failed(let message):
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundStyle(.red)
                    Text(message)
                        .font(.callout)
                        .lineLimit(3)
                }
                Spacer()
                Button(L("刷新")) { Task { await appState.refreshAuth() } }
            }
            .padding(6)
        }
    }

    private var actionsCard: some View {
        GroupBox(L("操作")) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button(L("浏览器登录")) { browserLogin() }
                    Button(L("Token 登录…")) { showTokenSheet = true }
                    Button(L("令牌列表")) { loadTokenList() }
                    Button(L("退出登录…")) { confirmLogout = true }
                        .disabled(!appState.isLoggedIn)
                    Spacer()
                    Button(L("令牌设置页")) {
                        AuthFlow.open("https://huggingface.co/settings/tokens")
                    }
                }
                Text(L("浏览器登录会自动打开 hf 授权页,并把授权码复制到剪贴板;在浏览器确认即完成登录。Token 可在 huggingface.co/settings/tokens 创建。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(6)
        }
    }

    private func taskCard(_ task: TaskCenter.CLITask) -> some View {
        GroupBox(L("任务:%@", task.title)) {
            VStack(alignment: .leading, spacing: 8) {
                LogConsole(text: task.log, running: task.status == .running)
                    .frame(height: 200)
                HStack {
                    Text(task.statusText)
                    if let exitCode = task.exitCode {
                        Text(L("退出码 %d", exitCode))
                    }
                    Text(task.durationText)
                    Spacer()
                    Button(L("关闭")) { activeTaskID = nil }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(6)
        }
    }

    private var tokenSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("使用 Token 登录")).font(.headline)
            SecureField(L("粘贴 Access Token(hf_xxx…)"), text: $tokenInput)
                .textFieldStyle(.roundedBorder)
                .frame(width: 380)
            Text(L("Token 只会传给本地 hf CLI,并保存在本机的凭据存储中。"))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button(L("取消")) { showTokenSheet = false }
                Spacer()
                Button(L("登录")) { submitToken() }
                    .buttonStyle(.borderedProminent)
                    .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func browserLogin() {
        guard let cli = appState.cli else { return }
        AuthFlow.debugLog("browserLogin tapped")
        activeTaskID = taskCenter.submit(
            title: L("登录(浏览器)"),
            command: ["auth", "login"],
            cli: cli,
            onLine: { line in
                AuthFlow.handle(line: line) { info in self.deviceAuth = info }
            }) { _ in
            Task { await appState.refreshAuth() }
        }
    }

    private func submitToken() {
        let token = tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, let cli = appState.cli else { return }
        showTokenSheet = false
        tokenInput = ""
        activeTaskID = taskCenter.submit(
            title: L("登录(Token)"),
            command: ["auth", "login", "--token", token],
            cli: cli) { _ in
            Task { await appState.refreshAuth() }
        }
    }

    private func loadTokenList() {
        guard let cli = appState.cli else { return }
        Task {
            if let result = try? await cli.run(["auth", "list"]) {
                tokenListOutput = result.combinedOutput
            }
        }
    }

    private func logout() {
        guard let cli = appState.cli else { return }
        activeTaskID = taskCenter.submit(
            title: L("退出登录"),
            command: ["auth", "logout"],
            cli: cli,
            stdinText: "y\n") { _ in
            Task { await appState.refreshAuth() }
        }
    }
}

// MARK: - 设备码解析

/// hf 在无终端环境下走设备码流程,输出形如:
/// "Ask the user to open <URL> in a browser and enter the code <CODE>. The code expires in N seconds."
/// 独立于 View 类型,避免 MainActor 隔离带来的调用限制。
enum DeviceCodeParser {
    private static let regex: NSRegularExpression = {
        try! NSRegularExpression(
            pattern: "open (\\S+) in a browser and enter the code (\\S+)\\.")
    }()

    static func parse(_ text: String) -> (url: String, code: String)? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges >= 3,
              let urlRange = Range(match.range(at: 1), in: text),
              let codeRange = Range(match.range(at: 2), in: text) else {
            return nil
        }
        return (String(text[urlRange]), String(text[codeRange]))
    }
}


/// 浏览器登录的公共流程:解析设备码、复制代码、打开浏览器。
/// 独立于 View,便于启动探针(headless)复用同一条链路。
enum AuthFlow {
    @MainActor
    static func handle(line: String, onUpdate: @escaping @MainActor (DeviceAuthInfo) -> Void) {
        debugLog("line: \(line)")
        guard let parsed = DeviceCodeParser.parse(line) else { return }
        debugLog("parsed: \(parsed.url) / \(parsed.code)")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(parsed.code, forType: .string)
        onUpdate(DeviceAuthInfo(url: parsed.url, code: parsed.code))
        open(parsed.url)
    }

    static func open(_ string: String) {
        guard let url = URL(string: string) else {
            debugLog("bad url: \(string)")
            return
        }
        let ok = NSWorkspace.shared.open(url)
        debugLog("NSWorkspace.open(\(string)) -> \(ok)")
    }

    static func debugLog(_ line: String) {
        guard ProcessInfo.processInfo.environment["HFHubAuthDebug"] != nil else { return }
        let url = URL(fileURLWithPath: "/tmp/hfhub_auth.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        guard let data = "\(stamp) \(line)\n".data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    /// HFHubAuthProbe=1 时启动后自动跑一遍登录链路,验证流式输出 → 解析 → 打开浏览器。
    static func probeRun() {
        debugLog("probe start")
        guard let found = HFCLILocator.locate(override: nil) else {
            debugLog("probe: cli not found")
            return
        }
        let cli = HFCLI(url: found.url)
        Task {
            do {
                _ = try await cli.runStreamed(["auth", "login"], handle: nil, stdinText: nil) { line in
                    Task { @MainActor in
                        AuthFlow.handle(line: line.text) { _ in }
                    }
                }
                debugLog("probe: run finished")
            } catch {
                debugLog("probe: error \(error)")
            }
        }
    }
}

struct DeviceAuthInfo: Equatable {
    let url: String
    let code: String
}
