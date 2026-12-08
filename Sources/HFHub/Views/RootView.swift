import SwiftUI

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case overview
    case account
    case models
    case datasets
    case spaces
    case repos
    case cache
    case jobs
    case commands
    case console

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return L("概览")
        case .account: return L("账户")
        case .models: return L("模型")
        case .datasets: return L("数据集")
        case .spaces: return L("空间")
        case .repos: return L("我的仓库")
        case .cache: return L("缓存")
        case .jobs: return L("作业")
        case .commands: return L("命令中心")
        case .console: return L("终端")
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "sparkles"
        case .account: return "person.crop.circle"
        case .models: return "cube.box"
        case .datasets: return "cylinder.split.1x2"
        case .spaces: return "play.rectangle"
        case .repos: return "tray"
        case .cache: return "internaldrive"
        case .jobs: return "cpu"
        case .commands: return "square.grid.2x2"
        case .console: return "terminal"
        }
    }
}

struct RootView: View {
    @StateObject private var appState = AppState()
    @StateObject private var taskCenter = TaskCenter()

    @State private var selection: AppSection? = .overview
    @State private var showSettings = false
    @State private var showTasks = false

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $selection) { section in
                // 不用 Label:sidebar 单元格会把 Label 的图标单独按强调色渲染,
                // 这里自己排图标并显式指定普通标签色。
                HStack(spacing: 7) {
                    Image(systemName: section.symbol)
                        .frame(width: 18)
                    Text(section.title)
                }
                .tag(section)
                .foregroundStyle(selection == section ? .white : .primary)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            detailView
                .toolbar { toolbarContent }
        }
        .frame(minWidth: 1000, minHeight: 640)
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(appState)
                .environmentObject(taskCenter)
        }
        .sheet(isPresented: $showTasks) {
            TasksView()
                .environmentObject(appState)
                .environmentObject(taskCenter)
        }
        .task {
            await appState.bootstrap()
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection ?? .overview {
        case .overview:
            OverviewView(onNavigate: { selection = $0 }, onShowTasks: { showTasks = true })
                .environmentObject(appState)
                .environmentObject(taskCenter)
        case .account:
            AuthView()
                .environmentObject(appState)
                .environmentObject(taskCenter)
        case .models:
            RepoBrowserView(kind: .model)
                .environmentObject(appState)
                .environmentObject(taskCenter)
        case .datasets:
            RepoBrowserView(kind: .dataset)
                .environmentObject(appState)
                .environmentObject(taskCenter)
        case .spaces:
            RepoBrowserView(kind: .space)
                .environmentObject(appState)
                .environmentObject(taskCenter)
        case .repos:
            MyReposView(onNavigate: { selection = $0 })
                .environmentObject(appState)
                .environmentObject(taskCenter)
        case .cache:
            CacheView()
                .environmentObject(appState)
                .environmentObject(taskCenter)
        case .jobs:
            JobsView(onNavigate: { selection = $0 })
                .environmentObject(appState)
                .environmentObject(taskCenter)
        case .commands:
            CommandCenterView()
                .environmentObject(appState)
                .environmentObject(taskCenter)
        case .console:
            ConsoleView()
                .environmentObject(appState)
                .environmentObject(taskCenter)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                showTasks = true
            } label: {
                Label(
                    taskCenter.runningCount > 0 ? L("任务 (%d)", taskCenter.runningCount) : L("任务"),
                    systemImage: "list.bullet.rectangle")
            }
            Button {
                Task { await appState.refreshStatus() }
            } label: {
                Label(L("刷新状态"), systemImage: "arrow.clockwise")
            }
            Button {
                showSettings = true
            } label: {
                Label(L("设置"), systemImage: "gearshape")
            }
        }
    }
}
