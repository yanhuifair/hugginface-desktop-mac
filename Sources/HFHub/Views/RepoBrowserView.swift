import SwiftUI
import AppKit

enum RepoKind: String, CaseIterable, Identifiable, Hashable {
    case model
    case dataset
    case space

    var id: String { rawValue }

    var title: String {
        switch self {
        case .model: return L("模型")
        case .dataset: return L("数据集")
        case .space: return L("空间")
        }
    }

    var listCommand: String {
        switch self {
        case .model: return "models"
        case .dataset: return "datasets"
        case .space: return "spaces"
        }
    }

    var urlPrefix: String {
        switch self {
        case .model: return "models"
        case .dataset: return "datasets"
        case .space: return "spaces"
        }
    }

    var sortOptions: [(label: String, value: String)] {
        [
            (L("趋势"), "trending_score"),
            (L("下载最多"), "downloads"),
            (L("点赞最多"), "likes"),
            (L("最新创建"), "created_at"),
            (L("最近更新"), "last_modified"),
        ]
    }
}

struct RepoBrowserView: View {
    let kind: RepoKind

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var taskCenter: TaskCenter
    @Environment(\.openURL) private var openURL

    @State private var searchText = ""
    @State private var activeSearch = ""
    @State private var sort = "trending_score"
    @State private var items: [HubRepo] = []
    @State private var loadState: LoadState = .idle
    @State private var reloadToken = UUID()

    @State private var selectedID: String?
    @State private var detail: HubRepo?
    @State private var detailState: LoadState = .idle

    @State private var downloadRepo: HubRepo?

    enum LoadState: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    var body: some View {
        HStack(spacing: 0) {
            listColumn
                .frame(width: 340)
            Divider()
            detailColumn
                .frame(maxWidth: .infinity)
        }
        .navigationTitle(kind.title)
        .task(id: reloadToken) { await loadList() }
        .task(id: selectedID) { await loadDetail() }
        .sheet(item: $downloadRepo) { repo in
            DownloadSheet(repo: repo, kind: kind)
                .environmentObject(appState)
                .environmentObject(taskCenter)
        }
    }

    // MARK: 列表列

    private var listColumn: some View {
        VStack(spacing: 0) {
            HStack {
                TextField(L("搜索%@…", kind.title), text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { triggerSearch() }
                Button {
                    triggerSearch()
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .help(L("搜索"))
            }
            .padding(10)

            Picker(L("排序"), selection: $sort) {
                ForEach(kind.sortOptions, id: \.value) { option in
                    Text(option.label).tag(option.value)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            .onChange(of: sort) {
                reloadToken = UUID()
            }

            Divider()

            switch loadState {
            case .failed(let message):
                ErrorCard(message: message) { reloadToken = UUID() }
            case .loading, .idle:
                VStack(spacing: 10) {
                    ProgressView()
                    Text(L("加载中…"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded:
                if items.isEmpty {
                    Text(activeSearch.isEmpty ? L("暂无结果") : L("没有找到匹配的结果"))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(selection: $selectedID) {
                        ForEach(items) { repo in
                            repoRow(repo).tag(repo.id)
                        }
                    }
                    .listStyle(.inset)
                }
            }
        }
    }

    private func triggerSearch() {
        activeSearch = searchText
        reloadToken = UUID()
    }

    private func repoRow(_ repo: HubRepo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(repo.id)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if let downloads = repo.downloads {
                    Text(Fmt.count(downloads))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 4) {
                if let tag = repo.pipelineTag ?? repo.sdk {
                    InfoBadge(text: tag, color: .blue)
                }
                if repo.isPrivate == true {
                    InfoBadge(text: L("私有"), color: .gray)
                }
                if repo.isGated {
                    InfoBadge(text: L("门控"), color: .orange)
                }
                if let likes = repo.likes, likes > 0 {
                    Text("♥ \(Fmt.count(likes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: 详情列

    @ViewBuilder
    private var detailColumn: some View {
        switch detailState {
        case .idle:
            EmptyView()
        case .loading:
            VStack(spacing: 10) {
                ProgressView()
                Text(L("加载详情…"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ErrorCard(message: message)
        case .loaded:
            if let detail {
                detailContent(detail)
            } else {
                Text(L("在左侧选择一个%@", kind.title))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func detailContent(_ repo: HubRepo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(repo.id)
                        .font(.title2.bold())
                        .textSelection(.enabled)
                    HStack(spacing: 6) {
                        if let tag = repo.pipelineTag ?? repo.sdk {
                            InfoBadge(text: tag, color: .blue)
                        }
                        if repo.isPrivate == true { InfoBadge(text: L("私有"), color: .gray) }
                        if repo.isGated { InfoBadge(text: L("门控"), color: .orange) }
                        if let likes = repo.likes {
                            InfoBadge(text: "♥ \(Fmt.count(likes))", color: .pink)
                        }
                        if let downloads = repo.downloads {
                            InfoBadge(text: "↓ \(Fmt.count(downloads))", color: .green)
                        }
                        if let createdAt = repo.createdAt {
                            InfoBadge(text: L("创建于 %@", Fmt.date(createdAt)))
                        }
                    }
                }

                HStack {
                    Button(L("下载…")) { downloadRepo = repo }
                        .buttonStyle(.borderedProminent)
                    Button(L("网页打开")) {
                        if let url = URL(string: "https://huggingface.co/\(kind.urlPrefix)/\(repo.id)") {
                            openURL(url)
                        }
                    }
                    Button(L("复制 ID")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(repo.id, forType: .string)
                    }
                    if let host = repo.host, !host.isEmpty {
                        Button(L("打开空间")) {
                            let urlString = host.hasPrefix("http") ? host : "https://\(host)"
                            if let url = URL(string: urlString) { openURL(url) }
                        }
                    }
                    Spacer()
                }

                if let description = repo.description, !description.isEmpty {
                    DisclosureGroup(L("描述")) {
                        Text(description)
                            .font(.callout)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if let runtime = repo.runtime {
                    GroupBox(L("运行状态")) {
                        VStack(alignment: .leading, spacing: 6) {
                            if let stage = runtime.stage {
                                LabeledContent(L("状态"), value: stage)
                            }
                            if let hardware = runtime.hardware {
                                LabeledContent(L("硬件"), value: hardware)
                            }
                            if let sleepTime = runtime.sleepTime {
                                LabeledContent(L("休眠时间"), value: "\(sleepTime / 3600) 小时")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                    }
                }

                if let files = repo.siblings, !files.isEmpty {
                    GroupBox(L("文件(%d)", files.count)) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(files) { file in
                                HStack {
                                    Image(systemName: "doc")
                                        .foregroundStyle(.secondary)
                                    Text(file.rfilename)
                                        .font(.system(.caption, design: .monospaced))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    if let size = file.size {
                                        Text(Fmt.bytes(size))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                    }
                }

                if let total = repo.safetensorsTotal {
                    Text(L("模型参数量约 %@", Fmt.count(Int(total))))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: 数据加载

    private func loadList() async {
        guard let cli = await appState.readyCLI() else {
            loadState = .failed(appState.lastError ?? L("找不到 hf"))
            return
        }
        loadState = .loading
        do {
            var args = [kind.listCommand, "list", "--limit", "50"]
            if !activeSearch.isEmpty {
                args += ["--search", activeSearch]
            }
            args += ["--sort", sort]
            let list: [HubRepo] = try await cli.runJSON([HubRepo].self, args)
            items = list
            selectedID = list.first?.id
            loadState = .loaded
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    private func loadDetail() async {
        guard let selectedID else {
            detail = nil
            detailState = .idle
            return
        }
        guard let cli = await appState.readyCLI() else {
            detailState = .failed(appState.lastError ?? L("找不到 hf"))
            return
        }
        detailState = .loading
        do {
            let info: HubRepo = try await cli.runJSON(HubRepo.self, [kind.listCommand, "info", selectedID])
            detail = info
            detailState = .loaded
        } catch {
            detailState = .failed(error.localizedDescription)
        }
    }
}

// MARK: - 下载面板

struct DownloadSheet: View {
    let repo: HubRepo
    let kind: RepoKind

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var taskCenter: TaskCenter
    @Environment(\.dismiss) private var dismiss

    @State private var destination: String
    @State private var include = ""
    @State private var exclude = ""
    @State private var revision = ""
    @State private var taskID: UUID?

    init(repo: HubRepo, kind: RepoKind) {
        self.repo = repo
        self.kind = kind
        let defaultDestination = NSHomeDirectory() + "/Downloads/" + Fmt.sanitizeFolderName(repo.id)
        _destination = State(initialValue: defaultDestination)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("下载 %@", repo.id))
                .font(.headline)

            if let taskID, let task = taskCenter.task(withID: taskID) {
                taskProgress(task)
            } else {
                form
            }
        }
        .padding(20)
        .frame(width: 620, height: 480)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent(L("保存位置")) {
                HStack {
                    TextField(L("目标文件夹"), text: $destination)
                        .textFieldStyle(.roundedBorder)
                    Button(L("选择…")) { chooseFolder() }
                }
            }
            LabeledContent(L("包含(可选)")) {
                TextField(L("如 *.json 或 llama-7b/*"), text: $include)
                    .textFieldStyle(.roundedBorder)
            }
            LabeledContent(L("排除(可选)")) {
                TextField(L("如 *.bin"), text: $exclude)
                    .textFieldStyle(.roundedBorder)
            }
            LabeledContent(L("版本(可选)")) {
                TextField(L("如 main 或 commit 哈希"), text: $revision)
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Button(L("取消")) { dismiss() }
                Spacer()
                Button(L("开始下载")) { startDownload() }
                    .buttonStyle(.borderedProminent)
                    .disabled(destination.isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func taskProgress(_ task: TaskCenter.CLITask) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                switch task.status {
                case .running:
                    ProgressView().controlSize(.small)
                    Text(L("下载中…"))
                case .success:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(L("下载完成"))
                case .failure:
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                    Text(L("下载失败"))
                case .cancelled:
                    Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    Text(L("已取消"))
                }
                Spacer()
                Text(task.durationText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LogConsole(text: task.log, running: task.status == .running)
                .frame(maxHeight: .infinity)
            HStack {
                if task.status == .running, let taskID {
                    Button(L("取消下载")) { taskCenter.cancel(taskID) }
                }
                if task.status == .success {
                    Button(L("打开文件夹")) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: destination))
                    }
                }
                Spacer()
                Button(L("关闭")) { dismiss() }
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("选择")
        if panel.runModal() == .OK, let url = panel.url {
            destination = url.path
        }
    }

    private func startDownload() {
        guard let cli = appState.cli else { return }
        var args = ["download", repo.id, "--type", kind.rawValue, "--local-dir", destination]
        let trimmedInclude = include.trimmingCharacters(in: .whitespaces)
        let trimmedExclude = exclude.trimmingCharacters(in: .whitespaces)
        let trimmedRevision = revision.trimmingCharacters(in: .whitespaces)
        if !trimmedInclude.isEmpty { args += ["--include", trimmedInclude] }
        if !trimmedExclude.isEmpty { args += ["--exclude", trimmedExclude] }
        if !trimmedRevision.isEmpty { args += ["--revision", trimmedRevision] }
        taskID = taskCenter.submit(title: L("下载 %@", repo.id), command: args, cli: cli)
    }
}
