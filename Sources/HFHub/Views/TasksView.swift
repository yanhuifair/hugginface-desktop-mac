import SwiftUI

struct TasksView: View {
    @EnvironmentObject var taskCenter: TaskCenter
    @Environment(\.dismiss) private var dismiss

    @State private var selection: TaskCenter.CLITask.ID?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                listColumn
                    .frame(width: 300)
                Divider()
                detailPane
                    .frame(maxWidth: .infinity)
            }
            Divider()
            bottomBar
        }
        .frame(width: 880, height: 540)
    }

    private var listColumn: some View {
        List(selection: $selection) {
            ForEach(taskCenter.tasks) { task in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(task.title)
                            .lineLimit(1)
                            .fontWeight(.medium)
                        Spacer()
                        statusDot(task.status)
                    }
                    Text(task.commandText)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text("\(task.durationText) · \(task.statusText)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .tag(task.id)
            }
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        let task = selection.flatMap { id in taskCenter.tasks.first { $0.id == id } }
        if let task {
            VStack(alignment: .leading, spacing: 8) {
                Text("$ \(task.commandText)")
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                LogConsole(text: task.log, running: task.status == .running)
                    .frame(maxHeight: .infinity)
            }
            .padding(12)
        } else {
            Text(L("选择任务查看输出"))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var bottomBar: some View {
        HStack {
            if let task = selection.flatMap({ id in taskCenter.tasks.first { $0.id == id } }),
               task.status == .running {
                Button(L("取消任务")) { taskCenter.cancel(task.id) }
            }
            Button(L("清除已完成")) { taskCenter.clearFinished() }
            Spacer()
            Button(L("关闭")) { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(10)
    }

    private func statusDot(_ status: TaskCenter.CLITask.Status) -> AnyView {
        let color: Color
        switch status {
        case .running: color = .blue
        case .success: color = .green
        case .failure: color = .red
        case .cancelled: color = .gray
        }
        return AnyView(
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
        )
    }
}
