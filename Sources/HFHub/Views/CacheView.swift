import SwiftUI
import AppKit

struct CacheView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var taskCenter: TaskCenter

    @State private var entries: [CacheEntry] = []
    @State private var loadState: LoadState = .idle
    @State private var reloadToken = UUID()
    @State private var selection: CacheEntry.ID?
    @State private var confirmPrune = false
    @State private var confirmRemove = false
    @State private var activeTaskID: UUID?
    @State private var sortKey: CacheSortKey = .id
    @State private var sortAscending = true

    enum CacheSortKey: String, CaseIterable, Identifiable {
        case id, type, size, accessed, refs
        var id: String { rawValue }
        var label: String {
            switch self {
            case .id: return L("仓库 ID")
            case .type: return L("类型")
            case .size: return L("大小")
            case .accessed: return L("最近访问")
            case .refs: return L("版本数")
            }
        }
    }

    private var sortedEntries: [CacheEntry] {
        let sorted: [CacheEntry]
        switch sortKey {
        case .id:
            sorted = entries.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        case .type:
            sorted = entries.sorted { ($0.repoType ?? "").localizedStandardCompare($1.repoType ?? "") == .orderedAscending }
        case .size:
            sorted = entries.sorted { ($0.sizeBytes ?? -1) < ($1.sizeBytes ?? -1) }
        case .accessed:
            sorted = entries.sorted { ($0.lastAccessed ?? "").localizedStandardCompare($1.lastAccessed ?? "") == .orderedAscending }
        case .refs:
            sorted = entries.sorted { ($0.refs?.count ?? 0) < ($1.refs?.count ?? 0) }
        }
        return sortAscending ? sorted : sorted.reversed()
    }

    enum LoadState: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    private var totalBytes: Int64 {
        entries.reduce(Int64(0)) { $0 + ($1.sizeBytes ?? 0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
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
                Table(sortedEntries, selection: $selection) {
                    TableColumn(L("仓库 ID"), value: \.id)
                    TableColumn(L("类型")) { entry in
                        Text(entry.repoType ?? "—")
                    }
                    TableColumn(L("大小")) { entry in
                        Text(entry.sizeText ?? "—")
                    }
                    TableColumn(L("最近访问")) { entry in
                        Text(entry.lastAccessed ?? "—")
                    }
                    TableColumn(L("版本数")) { entry in
                        Text("\(entry.refs?.count ?? 0)")
                    }
                }
            }
            if let activeTaskID, let task = taskCenter.task(withID: activeTaskID) {
                Divider()
                taskPanel(task)
            }
        }
        .navigationTitle(L("缓存"))
        .task(id: reloadToken) { await load() }
        .confirmationDialog(L("要清理失效版本和未完成的下载吗?"), isPresented: $confirmPrune) {
            Button(L("清理"), role: .destructive) { prune() }
        }
        .confirmationDialog(L("要从缓存中移除这个仓库吗?"), isPresented: $confirmRemove) {
            Button(L("移除"), role: .destructive) { removeSelected() }
        }
    }

    private var headerBar: some View {
        HStack {
            Text(L("共 %d 个仓库 · 约 %@", entries.count, Fmt.bytes(totalBytes)))
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Picker(L("排序"), selection: $sortKey) {
                ForEach(CacheSortKey.allCases) { key in
                    Text(key.label).tag(key)
                }
            }
            .pickerStyle(.menu)
            .frame(width: 130)
            Button {
                sortAscending.toggle()
            } label: {
                Image(systemName: sortAscending ? "arrow.up" : "arrow.down")
            }
            .help(sortAscending ? L("升序") : L("降序"))
            if selection != nil {
                Button(L("移除…")) { confirmRemove = true }
                Button(L("校验")) { verifySelected() }
            }
            Button(L("清理失效")) { confirmPrune = true }
            Button(L("打开缓存目录")) {
                NSWorkspace.shared.open(
                    URL(fileURLWithPath: NSHomeDirectory() + "/.cache/huggingface/hub"))
            }
            Button(L("刷新")) { reloadToken = UUID() }
        }
        .padding(10)
    }

    private func taskPanel(_ task: TaskCenter.CLITask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(task.title)
                    .font(.callout.bold())
                Spacer()
                Text(task.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(L("关闭")) { activeTaskID = nil }
            }
            LogConsole(text: task.log, running: task.status == .running)
                .frame(height: 160)
        }
        .padding(10)
    }

    private func load() async {
        guard let cli = await appState.readyCLI() else {
            loadState = .failed(appState.lastError ?? L("找不到 hf"))
            return
        }
        loadState = .loading
        do {
            let list: [CacheEntry] = try await cli.runJSON([CacheEntry].self, ["cache", "list", "--limit", "1000"])
            entries = list
            loadState = .loaded
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    private func prune() {
        guard let cli = appState.cli else { return }
        activeTaskID = taskCenter.submit(title: L("清理缓存"), command: ["cache", "prune", "--yes"], cli: cli)
    }

    private func removeSelected() {
        guard let selection, let cli = appState.cli else { return }
        activeTaskID = taskCenter.submit(
            title: L("移除缓存 %@", selection),
            command: ["cache", "rm", selection, "--yes"],
            cli: cli) { _ in
            reloadToken = UUID()
        }
    }

    private func verifySelected() {
        guard let selection, let cli = appState.cli else { return }
        guard let entry = entries.first(where: { $0.id == selection }) else { return }
        var args = ["cache", "verify", entry.repoId ?? entry.id]
        if let repoType = entry.repoType {
            args += ["--type", repoType]
        }
        activeTaskID = taskCenter.submit(title: L("校验 %@", entry.repoId ?? entry.id), command: args, cli: cli)
    }
}
