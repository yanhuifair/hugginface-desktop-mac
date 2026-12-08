import SwiftUI
import AppKit

struct OverviewView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var taskCenter: TaskCenter

    let onNavigate: (AppSection) -> Void
    let onShowTasks: () -> Void

    @State private var cacheCount: Int?
    @State private var cacheBytes: Int64?
    @State private var cacheLoaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                cliCard
                HStack(alignment: .top, spacing: 16) {
                    accountCard
                    cacheCard
                }
                recentTasksCard
            }
            .padding(20)
        }
        .navigationTitle(L("概览"))
        .task { await loadCacheSummary() }
    }

    private var cliCard: some View {
        GroupBox("Hugging Face CLI") {
            VStack(alignment: .leading, spacing: 8) {
                if let version = appState.versionText {
                    LabeledContent(L("版本"), value: version)
                }
                if let url = appState.binaryURL {
                    Text(L("路径:%@", url.path))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } else if let error = appState.lastError {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                Button(L("重新检测")) {
                    Task { await appState.refreshStatus() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }

    private var accountCard: some View {
        GroupBox(L("账户")) {
            VStack(alignment: .leading, spacing: 10) {
                switch appState.authState {
                case .loggedIn(let name):
                    Label(name, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(L("已登录 huggingface.co"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .loggedOut:
                    Label(L("未登录"), systemImage: "circle.fill")
                        .foregroundStyle(.orange)
                case .checking:
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(L("检查中…"))
                    }
                case .unknown:
                    Text(L("未知")).foregroundStyle(.secondary)
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .lineLimit(3)
                }
                Button(L("前往账户页")) { onNavigate(.account) }
                    .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
        .frame(maxWidth: .infinity)
    }

    private var cacheCard: some View {
        GroupBox(L("本地缓存")) {
            VStack(alignment: .leading, spacing: 10) {
                if cacheLoaded {
                    Text(L("%d 个仓库 · 约 %@", cacheCount ?? 0, Fmt.bytes(cacheBytes)))
                        .font(.title3.bold())
                } else {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(L("统计中…"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button(L("查看缓存页")) { onNavigate(.cache) }
                    Button(L("打开缓存目录")) {
                        NSWorkspace.shared.open(
                            URL(fileURLWithPath: NSHomeDirectory() + "/.cache/huggingface/hub"))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
        .frame(maxWidth: .infinity)
    }

    private var recentTasksCard: some View {
        GroupBox(L("最近任务")) {
            VStack(alignment: .leading, spacing: 6) {
                if taskCenter.tasks.isEmpty {
                    Text(L("暂无任务。下载、上传等长时间操作会显示在这里。"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(taskCenter.tasks.prefix(6)) { task in
                        HStack(spacing: 8) {
                            statusIcon(task.status)
                            Text(task.title)
                                .lineLimit(1)
                            Spacer()
                            Text(task.durationText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button(L("查看全部任务")) { onShowTasks() }
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }

    private func statusIcon(_ status: TaskCenter.CLITask.Status) -> AnyView {
        switch status {
        case .running:
            return AnyView(ProgressView().controlSize(.small))
        case .success:
            return AnyView(Image(systemName: "checkmark.circle.fill").foregroundStyle(.green))
        case .failure:
            return AnyView(Image(systemName: "xmark.circle.fill").foregroundStyle(.red))
        case .cancelled:
            return AnyView(Image(systemName: "minus.circle.fill").foregroundStyle(.secondary))
        }
    }

    private func loadCacheSummary() async {
        guard let cli = await appState.readyCLI() else {
            cacheLoaded = true
            return
        }
        if let entries = try? await cli.runJSON([CacheEntry].self, ["cache", "list", "--limit", "1000"]) {
            cacheCount = entries.count
            cacheBytes = entries.reduce(Int64(0)) { $0 + ($1.sizeBytes ?? 0) }
        }
        cacheLoaded = true
    }
}
