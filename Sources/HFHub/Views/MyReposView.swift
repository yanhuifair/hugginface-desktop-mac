import SwiftUI
import AppKit

struct MyReposView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var taskCenter: TaskCenter
    @Environment(\.openURL) private var openURL

    let onNavigate: (AppSection) -> Void

    @State private var entries: [[String: JSONValue]] = []
    @State private var loadState: LoadState = .idle
    @State private var reloadToken = UUID()
    @State private var selection: String?
    @State private var showCreateSheet = false
    @State private var confirmDelete = false

    enum LoadState: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            content
        }
        .navigationTitle(L("我的仓库"))
        .task(id: reloadToken) { await load() }
        .sheet(isPresented: $showCreateSheet) {
            CreateRepoSheet()
                .environmentObject(appState)
                .environmentObject(taskCenter)
        }
        .confirmationDialog(L("确定要删除这个仓库吗?此操作不可撤销。"), isPresented: $confirmDelete) {
            Button(L("删除"), role: .destructive) { deleteSelected() }
        }
    }

    private var headerBar: some View {
        HStack {
            Text(L("共 %d 个仓库", entries.count))
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button(L("刷新")) { reloadToken = UUID() }
            Button(L("新建仓库…")) { showCreateSheet = true }
                .buttonStyle(.borderedProminent)
        }
        .padding(10)
    }

    @ViewBuilder
    private var content: some View {
        switch loadState {
        case .failed(let message):
            if Self.looksLikeAuthError(message) {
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
                Text(L("还没有仓库"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    List(selection: $selection) {
                        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                            repoRow(entry).tag(repoID(of: entry))
                        }
                    }
                    .frame(width: 320)
                    Divider()
                    detailPane
                }
            }
        }
    }

    private func repoRow(_ entry: [String: JSONValue]) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(repoID(of: entry))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(repoType(of: entry))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if entry["private"]?.displayText == "true" {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var detailPane: some View {
        if let selection, let entry = entries.first(where: { repoID(of: $0) == selection }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(repoID(of: entry))
                        .font(.title3.bold())
                        .textSelection(.enabled)
                    HStack {
                        Button(L("网页打开")) {
                            let type = repoType(of: entry)
                            if ["model", "dataset", "space"].contains(type),
                               let url = URL(string: "https://huggingface.co/\(type)s/\(repoID(of: entry))") {
                                openURL(url)
                            }
                        }
                        Button(L("删除…")) { confirmDelete = true }
                        Spacer()
                    }
                    GroupBox(L("原始数据(JSON)")) {
                        Text(entryPrettyJSON(entry))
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
            Text(L("在左侧选择一个仓库"))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func repoID(of entry: [String: JSONValue]) -> String {
        entry["id"]?.displayText
            ?? entry["repo_id"]?.displayText
            ?? entry["name"]?.displayText
            ?? "—"
    }

    private func repoType(of entry: [String: JSONValue]) -> String {
        entry["type"]?.displayText ?? entry["repo_type"]?.displayText ?? "—"
    }

    private func entryPrettyJSON(_ entry: [String: JSONValue]) -> String {
        JSONValue.object(entry).prettyJSON
    }

    static func looksLikeAuthError(_ message: String) -> Bool {
        message.contains("Not logged in") || message.contains("401") || message.contains("Unauthorized")
    }

    private func load() async {
        guard let cli = await appState.readyCLI() else {
            loadState = .failed(appState.lastError ?? L("找不到 hf"))
            return
        }
        loadState = .loading
        do {
            let result = try await cli.run(["repos", "list", "--limit", "100", "--json"])
            guard result.succeeded else {
                throw CLIError.commandFailed(exitCode: result.exitCode, message: result.combinedOutput)
            }
            let data = Data(HFJSON.extractPayload(from: result.stdout).utf8)
            if let array = try? JSONDecoder().decode([[String: JSONValue]].self, from: data) {
                entries = array
            } else if let object = try? JSONDecoder().decode([String: JSONValue].self, from: data) {
                // 兼容 {"repos": [...]} 这类包裹结构
                entries = object.values.compactMap { value -> [[String: JSONValue]] in
                    value.arrayValue.compactMap { item in
                        if case .object(let dict) = item { return dict }
                        return nil
                    }
                }.first ?? []
            } else {
                entries = []
            }
            selection = entries.map { repoID(of: $0) }.first
            loadState = .loaded
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    private func deleteSelected() {
        guard let selection, let cli = appState.cli else { return }
        guard let entry = entries.first(where: { repoID(of: $0) == selection }) else { return }
        let type = repoType(of: entry)
        var args = ["repos", "delete", selection, "--yes"]
        if ["model", "dataset", "space"].contains(type) {
            args += ["--type", type]
        }
        _ = taskCenter.submit(title: L("删除仓库 %@", selection), command: args, cli: cli) { _ in
            reloadToken = UUID()
        }
    }
}

// MARK: - 新建仓库

struct CreateRepoSheet: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var taskCenter: TaskCenter
    @Environment(\.dismiss) private var dismiss

    @State private var repoID = ""
    @State private var repoType = "model"
    @State private var isPrivate = false
    @State private var sdk = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("新建仓库")).font(.headline)
            LabeledContent(L("仓库 ID")) {
                TextField(L("如 myuser/my-model 或 my-model"), text: $repoID)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 320)
            }
            Picker(L("类型"), selection: $repoType) {
                Text(L("模型")).tag("model")
                Text(L("数据集")).tag("dataset")
                Text(L("空间")).tag("space")
            }
            .pickerStyle(.segmented)
            Toggle(L("私有"), isOn: $isPrivate)
            if repoType == "space" {
                LabeledContent(L("SDK(可选)")) {
                    TextField(L("如 gradio、static"), text: $sdk)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }
            }
            HStack {
                Button(L("取消")) { dismiss() }
                Spacer()
                Button(L("创建")) { create() }
                    .buttonStyle(.borderedProminent)
                    .disabled(repoID.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func create() {
        guard let cli = appState.cli else { return }
        let trimmedID = repoID.trimmingCharacters(in: .whitespaces)
        var args = ["repos", "create", trimmedID, "--type", repoType]
        if isPrivate { args.append("--private") }
        let trimmedSDK = sdk.trimmingCharacters(in: .whitespaces)
        if !trimmedSDK.isEmpty { args += ["--sdk", trimmedSDK] }
        dismiss()
        _ = taskCenter.submit(title: L("创建仓库 %@", trimmedID), command: args, cli: cli)
    }
}
