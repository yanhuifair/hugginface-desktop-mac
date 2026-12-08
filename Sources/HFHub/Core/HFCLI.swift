import Foundation

// MARK: - 结果与错误

struct CLIResult: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String

    var succeeded: Bool { exitCode == 0 }

    var combinedOutput: String {
        if stderr.isEmpty { return stdout }
        if stdout.isEmpty { return stderr }
        return stdout + "\n" + stderr
    }
}

enum CLIError: LocalizedError {
    case binaryNotFound(tried: [String])
    case launchFailed(String)
    case commandFailed(exitCode: Int32, message: String)

    var errorDescription: String? {
        switch self {
        case .binaryNotFound(let tried):
            return L("找不到 hf 可执行文件。已尝试以下路径:\n")
                + tried.prefix(8).joined(separator: "\n")
                + L("\n\n可运行 curl -LsSf https://hf.co/cli/install.sh | bash 安装,")
                + L("或在设置中手动指定 hf 路径。")
        case .launchFailed(let message):
            return L("启动 hf 失败:%@", message)
        case .commandFailed(_, let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? L("hf 命令执行失败") : trimmed
        }
    }
}

extension CLIError {
    static func errorMessage(from result: CLIResult) -> String {
        let text = result.stderr.isEmpty ? result.stdout : result.stderr
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension JSONDecoder {
    static let hfDecoder = JSONDecoder()
}

// MARK: - 进程句柄(用于取消)

final class CLIProcessHandle: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var terminationRequested = false

    func attach(_ process: Process) {
        lock.lock()
        self.process = process
        let requested = terminationRequested
        lock.unlock()
        if requested { process.terminate() }
    }

    func requestTermination() {
        lock.lock()
        terminationRequested = true
        let process = self.process
        lock.unlock()
        process?.terminate()
    }

    var wasTerminationRequested: Bool {
        lock.lock()
        defer { lock.unlock() }
        return terminationRequested
    }

    func markFinished() {
        lock.lock()
        process = nil
        terminationRequested = false
        lock.unlock()
    }
}

// MARK: - 行缓冲与节流

final class CLILineBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    func append(_ line: String) {
        lock.lock()
        storage.append(line)
        lock.unlock()
    }

    func drain() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard !storage.isEmpty else { return nil }
        let text = storage.joined(separator: "\n")
        storage.removeAll(keepingCapacity: true)
        return text
    }
}

final class Throttle: @unchecked Sendable {
    private let lock = NSLock()
    private var lastFire: UInt64 = 0

    func shouldFire(intervalNanoseconds: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let now = DispatchTime.now().uptimeNanoseconds
        if now &- lastFire >= intervalNanoseconds {
            lastFire = now
            return true
        }
        return false
    }
}

// MARK: - hf 二进制检测

enum HFCLILocator {
    static func locate(override: String?) -> (url: URL, tried: [String])? {
        var tried: [String] = []
        var candidates: [String] = []

        if let override, !override.isEmpty {
            candidates.append((override as NSString).expandingTildeInPath)
        }
        let home = NSHomeDirectory()
        candidates.append(contentsOf: [
            home + "/.local/bin/hf",
            "/opt/homebrew/bin/hf",
            "/usr/local/bin/hf",
            "/usr/bin/hf",
        ])
        let pathValue = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for directory in pathValue.split(separator: ":") where !directory.isEmpty {
            candidates.append(String(directory) + "/hf")
        }

        let fileManager = FileManager.default
        var seen = Set<String>()
        for candidate in candidates where seen.insert(candidate).inserted {
            tried.append(candidate)
            if fileManager.isExecutableFile(atPath: candidate) {
                return (URL(fileURLWithPath: candidate), tried)
            }
        }
        return nil
    }
}

// MARK: - CLI 执行器

struct CLILine: Sendable {
    let text: String
    let isStderr: Bool
}

private struct CLIExecution: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

actor HFCLI {
    let url: URL

    init(url: URL) {
        self.url = url
    }

    func run(_ args: [String], stdinText: String? = nil) async throws -> CLIResult {
        try await execute(args: args, stdinText: stdinText, onLine: nil, handle: nil)
    }

    func runStreamed(_ args: [String],
                     handle: CLIProcessHandle? = nil,
                     stdinText: String? = nil,
                     onLine: (@Sendable (CLILine) -> Void)? = nil) async throws -> CLIResult {
        try await execute(args: args, stdinText: stdinText, onLine: onLine, handle: handle)
    }

    func runJSON<R: Decodable>(_ type: R.Type, _ args: [String]) async throws -> R {
        var fullArgs = args
        fullArgs.append("--json")
        let result = try await run(fullArgs)
        guard result.succeeded else {
            throw CLIError.commandFailed(exitCode: result.exitCode, message: result.combinedOutput)
        }
        do {
            let payload = HFJSON.extractPayload(from: result.stdout)
            return try JSONDecoder.hfDecoder.decode(R.self, from: Data(payload.utf8))
        } catch {
            let snippet = String(result.stdout.prefix(500))
            throw CLIError.commandFailed(
                exitCode: result.exitCode,
                message: L("无法解析 hf 的 JSON 输出:%@\n\n输出片段:\n%@", error.localizedDescription, snippet))
        }
    }

    // MARK: 内部实现

    private func execute(args: [String],
                         stdinText: String?,
                         onLine: ((@Sendable (CLILine) -> Void)?),
                         handle: CLIProcessHandle?) async throws -> CLIResult {
        let process = Process()
        process.executableURL = url
        process.arguments = args
        process.environment = Self.augmentedEnvironment()

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        let stdinPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = stdinPipe

        let collector = StreamCollector()
        let group = DispatchGroup()
        group.enter()
        group.enter()

        stdoutPipe.fileHandleForReading.readabilityHandler = { fileHandle in
            let chunk = fileHandle.availableData
            if chunk.isEmpty {
                fileHandle.readabilityHandler = nil
                group.leave()
                return
            }
            collector.consume(chunk) { line in
                onLine?(CLILine(text: line, isStderr: false))
            }
        }
        stderrPipe.fileHandleForReading.readabilityHandler = { fileHandle in
            let chunk = fileHandle.availableData
            if chunk.isEmpty {
                fileHandle.readabilityHandler = nil
                group.leave()
                return
            }
            collector.consume(chunk) { line in
                onLine?(CLILine(text: line, isStderr: true))
            }
        }

        handle?.attach(process)

        if let stdinText, let data = stdinText.data(using: .utf8) {
            stdinPipe.fileHandleForWriting.write(data)
        }
        stdinPipe.fileHandleForWriting.closeFile()

        let execution = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CLIExecution, Error>) in
            process.terminationHandler = { terminatedProcess in
                group.notify(queue: .global()) {
                    handle?.markFinished()
                    continuation.resume(returning: CLIExecution(
                        exitCode: terminatedProcess.terminationStatus,
                        stdout: collector.string(),
                        stderr: collector.string()))
                }
            }
            do {
                try process.run()
            } catch {
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                handle?.markFinished()
                continuation.resume(throwing: CLIError.launchFailed(error.localizedDescription))
            }
        }
        return CLIResult(exitCode: execution.exitCode, stdout: execution.stdout, stderr: execution.stderr)
    }

    private static func augmentedEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let extraPaths = [
            home + "/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
        let currentPath = environment["PATH"] ?? "/usr/bin:/bin"
        environment["PATH"] = (extraPaths + [currentPath]).joined(separator: ":")
        environment["TERM"] = "dumb"
        environment["NO_COLOR"] = "1"
        // hf 是 Python 脚本:管道下 stdout 默认块缓冲,设备码等提示会积压到退出才输出
        environment["PYTHONUNBUFFERED"] = "1"
        return environment
    }
}

// MARK: - 输出收集(按行切分 + 清理 ANSI 控制符)

private final class StreamCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private var fullText = ""
    private let cap = 3_000_000

    func consume(_ chunk: Data, emit: (String) -> Void) {
        lock.lock()
        buffer.append(chunk)

        var segments: [Data] = []
        var start = buffer.startIndex
        var index = buffer.startIndex
        while index < buffer.endIndex {
            let byte = buffer[index]
            if byte == 0x0A || byte == 0x0D {
                segments.append(buffer.subdata(in: start..<index))
                index += 1
                start = index
            } else {
                index += 1
            }
        }
        buffer = buffer.subdata(in: start..<buffer.endIndex)

        var cleaned: [String] = []
        for segment in segments {
            let text = Self.sanitize(String(decoding: segment, as: UTF8.self))
            if !text.isEmpty { cleaned.append(text) }
        }
        for text in cleaned {
            fullText.append(text)
            fullText.append("\n")
        }
        if fullText.count > cap {
            fullText = String(fullText.suffix(2_000_000))
        }
        lock.unlock()

        for text in cleaned { emit(text) }
    }

    func string() -> String {
        lock.lock()
        defer { lock.unlock() }
        let leftover = Self.sanitize(String(decoding: buffer, as: UTF8.self))
        if !leftover.isEmpty {
            if !fullText.isEmpty { fullText.append("\n") }
            fullText.append(leftover)
        }
        buffer = Data()
        return fullText
    }

    static func sanitize(_ input: String) -> String {
        var text = input
        text = text.replacingOccurrences(
            of: "\u{001B}\\[[0-9;:<>=?]*[ -/]*[@-~]",
            with: "", options: .regularExpression)
        text = text.replacingOccurrences(
            of: "\u{001B}\\][^\u{0007}\u{001B}]*",
            with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "\u{001B}", with: "")
        text = text.replacingOccurrences(of: "\u{0007}", with: "")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - JSON 提取

/// hf 在某些终端环境下会在 JSON 之后往 stdout 追加警告行(如缓存不一致提示)。
/// 这里用括号匹配(跳过字符串内部)提取第一个完整的 JSON 值。
enum HFJSON {
    static func extractPayload(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = trimmed.firstIndex(where: { $0 == "[" || $0 == "{" }) else {
            return trimmed
        }
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < trimmed.endIndex {
            let character = trimmed[index]
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
            } else {
                if character == "\"" {
                    inString = true
                } else if character == "[" || character == "{" {
                    depth += 1
                } else if character == "]" || character == "}" {
                    depth -= 1
                    if depth == 0 {
                        let end = trimmed.index(after: index)
                        return String(trimmed[start..<end])
                    }
                }
            }
            index = trimmed.index(after: index)
        }
        return String(trimmed[start...])
    }
}
