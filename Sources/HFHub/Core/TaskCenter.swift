import Foundation
import SwiftUI

/// 所有长时间运行的 hf 命令(下载、上传、登录、清理等)都在这里作为后台任务执行,
/// 实时收集输出、支持取消。
@MainActor
final class TaskCenter: ObservableObject {

    struct CLITask: Identifiable, Sendable {
        enum Status: Sendable, Equatable {
            case running, success, failure, cancelled
        }

        let id = UUID()
        let title: String
        let commandText: String
        let startedAt = Date()
        var status: Status = .running
        var exitCode: Int32?
        var finishedAt: Date?
        var log = ""

        var durationText: String {
            let end = finishedAt ?? Date()
            let seconds = end.timeIntervalSince(startedAt)
            if seconds < 60 { return String(format: L("%.1f 秒"), seconds) }
            if seconds < 3600 { return String(format: L("%.1f 分钟"), seconds / 60) }
            return String(format: L("%.1f 小时"), seconds / 3600)
        }

        var statusText: String {
            switch status {
            case .running: return L("运行中")
            case .success: return L("完成")
            case .failure: return L("失败")
            case .cancelled: return L("已取消")
            }
        }
    }

    @Published private(set) var tasks: [CLITask] = []

    private struct RunningEntry {
        let handle: CLIProcessHandle
        let buffer: CLILineBuffer
    }
    private var runningEntries: [UUID: RunningEntry] = [:]

    var runningCount: Int {
        tasks.reduce(0) { $0 + ($1.status == .running ? 1 : 0) }
    }

    @discardableResult
    func submit(title: String,
                command: [String],
                cli: HFCLI,
                stdinText: String? = nil,
                onLine: ((String) -> Void)? = nil,
                onComplete: ((CLITask) -> Void)? = nil) -> UUID {
        let taskID = UUID()
        let handle = CLIProcessHandle()
        let buffer = CLILineBuffer()
        let throttle = Throttle()

        var task = CLITask(title: title, commandText: (["hf"] + command).joined(separator: " "))
        task.log = "$ hf " + command.joined(separator: " ")
        tasks.insert(task, at: 0)
        if tasks.count > 120 { tasks.removeLast() }
        runningEntries[taskID] = RunningEntry(handle: handle, buffer: buffer)

        Task.detached {
            var result: CLIResult?
            var failure: Error?
            do {
                result = try await cli.runStreamed(command, handle: handle, stdinText: stdinText) { line in
                    buffer.append(line.text)
                    if let onLine {
                        Task { @MainActor in onLine(line.text) }
                    }
                    if throttle.shouldFire(intervalNanoseconds: 200_000_000) {
                        if let text = buffer.drain() {
                            Task { @MainActor in
                                self.appendLog(taskID, text: text)
                            }
                        }
                    }
                }
            } catch {
                failure = error
            }
            let finalResult = result
            let finalFailure = failure
            await MainActor.run {
                self.finish(taskID,
                            handle: handle,
                            buffer: buffer,
                            result: finalResult,
                            failure: finalFailure,
                            onComplete: onComplete)
            }
        }
        return taskID
    }

    func cancel(_ taskID: UUID) {
        runningEntries[taskID]?.handle.requestTermination()
    }

    func clearFinished() {
        tasks.removeAll { $0.status != .running }
    }

    func task(withID id: UUID) -> CLITask? {
        tasks.first { $0.id == id }
    }

    // MARK: 内部

    private func appendLog(_ taskID: UUID, text: String) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].log += "\n" + text
        if tasks[index].log.count > 400_000 {
            tasks[index].log = String(tasks[index].log.suffix(300_000))
        }
    }

    private func finish(_ taskID: UUID,
                        handle: CLIProcessHandle,
                        buffer: CLILineBuffer,
                        result: CLIResult?,
                        failure: Error?,
                        onComplete: ((CLITask) -> Void)?) {
        if let text = buffer.drain() {
            appendLog(taskID, text: text)
        }
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        if handle.wasTerminationRequested {
            tasks[index].status = .cancelled
        } else if let result {
            tasks[index].status = result.succeeded ? .success : .failure
            tasks[index].exitCode = result.exitCode
        } else if let failure {
            tasks[index].status = .failure
            appendLog(taskID, text: L("错误:%@", failure.localizedDescription))
        }
        tasks[index].finishedAt = Date()
        runningEntries.removeValue(forKey: taskID)
        if let onComplete {
            onComplete(tasks[index])
        }
    }
}
