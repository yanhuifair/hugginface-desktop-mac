import SwiftUI

struct JobsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var taskCenter: TaskCenter

    let onNavigate: (AppSection) -> Void

    @State private var entries: [[String: JSONValue]] = []
    @State private var loadState: LoadState = .idle
    @State private var reloadToken = UUID()
    @State private var selection: String?
    @State private var activeTaskID: UUID?

    enum LoadState: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L("共 %d 个作业", entries.count))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L("刷新")) { reloadToken = UUID() }
            }
            .padding(10)
            Divider()
            content
        }
        .navigationTitle(L("作业"))
        .task(id: reloadToken) { await load() }
    }

    @ViewBuilder
    private var content: some View {
        switch loadState {
        case .failed(let message):
            if MyReposView.looksLikeAuthError(message) {
                LoginPrompt { onNavigate(.account) }
            } else {
                ErrorCard(message: message) { reloadToken = UUID() }
            }
        case .loading, .idle:
            VStack(spacing: 10) {
                ProgressView()
                Text(L("加载中…"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded:
            if entries.isEmpty {
                Text(L("暂无作业"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    List(selection: $selection) {
                        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                            jobRow(entry).tag(jobID(of: entry))
                        }
                    }
                    .frame(width: 320)
                    Divider()
                    detailPane
                }
            }
        }
    }

    private func jobRow(_ entry: [String: JSONValue]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(jobID(of: entry) ?? "—")
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 6) {
                if let stage = jobStage(of: entry) {
                    InfoBadge(text: stage, color: stageColor(stage))
                }
                if let name = entry["name"]?.displayText, !name.isEmpty {
                    Text(name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
        }
        .padding(.vertical, 2)
    }

    private func stageColor(_ stage: String) -> Color {
        switch stage.uppercased() {
        case "RUNNING", "SCHEDULING": return .green
        case "COMPLETED": return .blue
        case "ERROR", "FAILED": return .red
        case "CANCELED", "CANCELLED": return .gray
        default: return .secondary
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        if let selection, let entry = entries.first(where: { jobID(of: $0) == selection }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(jobID(of: entry) ?? "—")
                        .font(.title3.bold())
                        .textSelection(.enabled)
                    HStack {
                        Button(L("查看日志")) { fetchLogs(entry) }
                        Button(L("取消作业")) { cancelJob(entry) }
                        Spacer()
                    }
                    if let taskID = activeTaskID, let task = taskCenter.task(withID: taskID) {
                        GroupBox(L("任务:%@", task.title)) {
                            VStack(alignment: .leading, spacing: 6) {
                                LogConsole(text: task.log, running: task.status == .running)
                                    .frame(height: 200)
                                HStack {
                                    Text(task.statusText)
                                    if let exitCode = task.exitCode {
                                        Text(L("退出码 %d", exitCode))
                                    }
                                    Spacer()
                                    Button(L("关闭")) { activeTaskID = nil }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            .padding(6)
                        }
                    }
                    GroupBox(L("原始数据(JSON)")) {
                        Text(JSONValue.object(entry).prettyJSON)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text(L("在左侧选择一个作业"))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func jobID(of entry: [String: JSONValue]) -> String? {
        for key in ["id", "job_id", "jobId"] {
            if let value = entry[key]?.displayText, !value.isEmpty { return value }
        }
        return entry["name"]?.displayText
    }

    private func jobStage(of entry: [String: JSONValue]) -> String? {
        JSONValue.object(entry).value(atPath: ["status", "stage"])?.displayText
            ?? entry["stage"]?.displayText
            ?? entry["status"]?.displayText
    }

    private func load() async {
        guard let cli = await appState.readyCLI() else {
            loadState = .failed(appState.lastError ?? L("找不到 hf"))
            return
        }
        loadState = .loading
        do {
            let result = try await cli.run(["jobs", "list", "--limit", "50", "--json"])
            guard result.succeeded else {
                throw CLIError.commandFailed(exitCode: result.exitCode, message: result.combinedOutput)
            }
            let data = Data(HFJSON.extractPayload(from: result.stdout).utf8)
            if let array = try? JSONDecoder().decode([[String: JSONValue]].self, from: data) {
                entries = array
            } else if let object = try? JSONDecoder().decode([String: JSONValue].self, from: data) {
                entries = object["jobs"]?.arrayValue.compactMap { item in
                    if case .object(let dict) = item { return dict }
                    return nil
                } ?? []
            } else {
                entries = []
            }
            selection = entries.compactMap { jobID(of: $0) }.first
            loadState = .loaded
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    private func fetchLogs(_ entry: [String: JSONValue]) {
        guard let id = jobID(of: entry), let cli = appState.cli else { return }
        activeTaskID = taskCenter.submit(
            title: L("日志 %@", id),
            command: ["jobs", "logs", id, "--tail", "300"],
            cli: cli)
    }

    private func cancelJob(_ entry: [String: JSONValue]) {
        guard let id = jobID(of: entry), let cli = appState.cli else { return }
        activeTaskID = taskCenter.submit(
            title: L("取消作业 %@", id),
            command: ["jobs", "cancel", id],
            cli: cli,
            stdinText: "y\n")
    }
}
