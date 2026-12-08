import SwiftUI

struct ConsoleView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var taskCenter: TaskCenter

    @State private var input = "models list --search qwen --limit 5"
    @State private var selectedTaskID: UUID?

    private let quickCommands: [(label: String, command: String)] = [
        ("whoami", "auth whoami"),
        ("version", "version"),
        ("env", "env"),
        ("cache list", "cache list --limit 10"),
        ("jobs list", "jobs list --limit 10"),
        (L("模型搜索"), "models list --search qwen --limit 5"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("hf")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
                TextField(L("输入 hf 子命令,如 models list --search qwen --limit 5"), text: $input)
                    .font(.system(.body, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { run() }
                Button(L("运行")) { run() }
                    .buttonStyle(.borderedProminent)
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)

            HStack(spacing: 8) {
                Text(L("快捷:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(quickCommands, id: \.command) { item in
                    Button(item.label) {
                        input = item.command
                        run()
                    }
                    .font(.caption)
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            Divider()

            outputArea
        }
        .navigationTitle(L("终端"))
    }

    @ViewBuilder
    private var outputArea: some View {
        let task = selectedTaskID.flatMap { taskCenter.task(withID: $0) } ?? taskCenter.tasks.first
        if let task {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("$ hf \(String(task.commandText.dropFirst(3)))")
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(1)
                    Spacer()
                    statusText(task)
                    Text(task.durationText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if task.status == .running {
                        Button(L("取消")) { taskCenter.cancel(task.id) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                LogConsole(text: task.log, running: task.status == .running)
                    .frame(maxHeight: .infinity)
                    .padding(12)
            }
        } else {
            VStack(spacing: 8) {
                Text(L("在上方输入命令后按回车运行,输出会显示在这里。"))
                    .foregroundStyle(.secondary)
                Text(L("注:参数按空格切分,引号包裹的参数会作为整体传入。"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func statusText(_ task: TaskCenter.CLITask) -> AnyView {
        switch task.status {
        case .running:
            return AnyView(Text(L("运行中")).foregroundStyle(.blue).font(.caption))
        case .success:
            return AnyView(Text(L("退出码 0")).foregroundStyle(.green).font(.caption))
        case .failure:
            return AnyView(Text(L("退出码 %d", task.exitCode ?? -1)).foregroundStyle(.red).font(.caption))
        case .cancelled:
            return AnyView(Text(L("已取消")).foregroundStyle(.secondary).font(.caption))
        }
    }

    private func run() {
        guard let cli = appState.cli else { return }
        let trimmed = input.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let tokens = tokenize(trimmed)
        let id = taskCenter.submit(title: "hf \(trimmed)", command: tokens, cli: cli)
        selectedTaskID = id
    }
}

/// 按空格切分但保留引号包裹的整体参数。
func tokenize(_ input: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    var quote: Character? = nil
    for ch in input {
        if let q = quote {
            if ch == q { quote = nil } else { current.append(ch) }
        } else if ch == "\"" || ch == "'" {
            quote = ch
        } else if ch == " " || ch == "\t" {
            if !current.isEmpty { tokens.append(current); current = "" }
        } else {
            current.append(ch)
        }
    }
    if !current.isEmpty { tokens.append(current) }
    return tokens
}
