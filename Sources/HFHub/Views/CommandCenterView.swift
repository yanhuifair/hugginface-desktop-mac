import SwiftUI

/// 命令中心:覆盖 hf CLI 全部子命令的通用运行器。
/// 子命令列表运行时从 `hf <family> --help` 解析;选中后展示帮助、参数输入与输出。
struct CommandCenterView: View {
    @EnvironmentObject var appState: AppState

    @State private var family: String = CommandFamilies.first ?? ""
    @State private var subcommands: [String] = []
    @State private var sub: String? = nil
    @State private var helpText: String = ""
    @State private var helpLoading = false
    @State private var argsText = ""
    @State private var jsonOutput = true
    @State private var outputText: String? = nil
    @State private var running = false
    @State private var listError: String? = nil

    private var commandPath: [String] {
        if family == CommandFamilies.topLevel {
            return sub.map { [$0] } ?? []
        }
        return sub.map { [family, $0] } ?? []
    }

    var body: some View {
        HStack(spacing: 0) {
            familyColumn
            Divider()
            subColumn
            Divider()
            detailColumn
        }
        .navigationTitle(L("命令中心"))
        .task(id: family) { await loadSubcommands() }
    }

    // MARK: 列

    private var familyColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            List(selection: $family) {
                Section(L("命令组")) {
                    ForEach(CommandFamilies.all, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 160)
        }
    }

    private var subColumn: some View {
        List(selection: $sub) {
            ForEach(subcommands, id: \.self) { name in
                Text(name).tag(name)
            }
        }
        .overlay {
            if let listError {
                VStack(spacing: 8) {
                    Text(listError).font(.callout).foregroundStyle(.secondary)
                    Button(L("重试")) { Task { await loadSubcommands() } }
                }
            } else if helpLoading && subcommands.isEmpty {
                ProgressView()
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 200)
    }

    private var detailColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            if commandPath.isEmpty {
                Text(L("在中间选择子命令"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack {
                    Text("$ hf " + commandPath.joined(separator: " "))
                        .font(.system(.callout, design: .monospaced))
                    Spacer()
                    Toggle(L("JSON 输出"), isOn: $jsonOutput)
                        .toggleStyle(.checkbox)
                    Button {
                        Task { await run() }
                    } label: {
                        Label(running ? L("运行中…") : L("运行"),
                              systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(running)
                }
                TextField(L("参数(空格切分,引号包裹整体传入)"), text: $argsText)
                    .textFieldStyle(.roundedBorder)
                GroupBox(L("帮助")) {
                    ScrollView {
                        Text(helpText.isEmpty ? "…" : helpText)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if let outputText {
                    GroupBox(L("输出")) {
                        LogConsole(text: outputText)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(6)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: commandPath) { await loadHelp() }
    }

    // MARK: 逻辑

    private func loadSubcommands() async {
        guard let cli = await appState.readyCLI() else {
            listError = appState.lastError ?? L("找不到 hf")
            return
        }
        listError = nil
        sub = nil
        subcommands = []
        do {
            let base = family == CommandFamilies.topLevel ? [] : [family]
            let result = try await cli.run(base + ["--help"])
            let text = result.combinedOutput
            subcommands = CommandHelpParser.subcommands(in: text)
            if subcommands.isEmpty {
                listError = L("未能从 --help 解析子命令列表")
            }
        } catch {
            listError = error.localizedDescription
        }
    }

    private func loadHelp() async {
        guard !commandPath.isEmpty else { return }
        guard let cli = await appState.readyCLI() else { return }
        helpLoading = true
        helpText = ""
        defer { helpLoading = false }
        do {
            let result = try await cli.run(commandPath + ["--help"])
            helpText = result.combinedOutput
        } catch {
            helpText = error.localizedDescription
        }
    }

    private func run() async {
        guard !commandPath.isEmpty else { return }
        guard let cli = await appState.readyCLI() else { return }
        running = true
        outputText = nil
        defer { running = false }
        var args = commandPath + tokenize(argsText)
        if jsonOutput { args += ["--json"] }
        do {
            let result = try await cli.run(args)
            var text = result.stdout
            if !result.stderr.isEmpty { text += "\n" + result.stderr }
            if jsonOutput, let payload = try? HFJSON.extractPayload(from: result.stdout) {
                text = CommandCenterView.prettyJSON(payload)
            }
            outputText = text
        } catch {
            outputText = L("错误:%@", error.localizedDescription)
        }
    }

    static func prettyJSON(_ text: String) -> String {
        guard let data = text.data(using: .utf8),
              let any = try? JSONSerialization.jsonObject(with: data),
              JSONSerialization.isValidJSONObject(any),
              let pretty = try? JSONSerialization.data(
                  withJSONObject: any,
                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return text }
        return String(data: pretty, encoding: .utf8) ?? text
    }
}

// MARK: - 命令组

enum CommandFamilies {
    static let topLevel = "(顶层)"
    static let first = topLevel
    static let all: [String] = [
        topLevel,
        "auth", "billing", "buckets", "cache", "collections", "datasets",
        "discussions", "endpoints", "extensions", "jobs", "models", "papers",
        "repos", "resource-groups", "sandbox", "skills", "spaces", "webhooks",
    ]
}

// MARK: - help 解析

enum CommandHelpParser {
    /// 从 `hf … --help` 输出里取命令区块的子命令名。
    /// 输出格式为缩进列表(Main commands: 后每行一个命令 + 描述);
    /// 注意上层会把每行 trim,因此不能依赖缩进判断,改用:
    /// 区块在下一个节标题(以 : 结尾)或首个非命令名行处结束。
    static func subcommands(in text: String) -> [String] {
        var names: [String] = []
        var inside = false
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if !inside {
                if trimmed.lowercased().hasSuffix("commands:") { inside = true }
                continue
            }
            if trimmed.isEmpty { continue }
            let token = trimmed.split(separator: " ").first.map(String.init) ?? ""
            if token.isEmpty { continue }
            if !isCommandName(token) { break }
            if !names.contains(token) { names.append(token) }
        }
        return names
    }

    private static func isCommandName(_ s: String) -> Bool {
        guard let first = s.first, ("a"..."z").contains(first) else { return false }
        return !s.hasPrefix("-")
            && s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    }
}
