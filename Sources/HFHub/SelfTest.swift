import Foundation

/// 无界面自检:`HFHub --selftest`。验证二进制检测、CLI 调用与 JSON 解析链路。
enum SelfTest {
    static func runSynchronously() -> Bool {
        final class Flag: @unchecked Sendable { var value = false }
        let flag = Flag()
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            flag.value = await run()
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 180)
        return flag.value
    }

    static func run() async -> Bool {
        print("== HF Hub 自检 ==")
        guard let found = HFCLILocator.locate(override: nil) else {
            print("FAIL: 找不到 hf 可执行文件")
            return false
        }
        print("hf binary: \(found.url.path)")
        let cli = HFCLI(url: found.url)

        var ok = true

        do {
            let version = try await cli.run(["version"])
            let text = version.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            print("version: \(text) (exit \(version.exitCode))")
            if !version.succeeded { ok = false }
        } catch {
            print("FAIL version: \(error.localizedDescription)")
            ok = false
        }

        do {
            let models: [HubRepo] = try await cli.runJSON(
                [HubRepo].self,
                ["models", "list", "--search", "qwen", "--limit", "3"])
            print("models list: 解码 \(models.count) 条,首条 \(models.first?.id ?? "?")")
            if models.isEmpty { ok = false }
        } catch {
            print("FAIL models list: \(error.localizedDescription)")
            ok = false
        }

        do {
            let raw = try await cli.run(["cache", "list", "--limit", "5", "--json"])
            let payload = HFJSON.extractPayload(from: raw.stdout)
            let cache = try JSONDecoder().decode([CacheEntry].self, from: Data(payload.utf8))
            print("cache list: 解码 \(cache.count) 条")
        } catch {
            print("WARN cache list: \(error.localizedDescription)")
            if let decodingError = error as? DecodingError {
                switch decodingError {
                case .dataCorrupted(let context):
                    print("  dataCorrupted at \(context.codingPath.map(\.stringValue).joined(separator: ".")): \(context.debugDescription)")
                case .keyNotFound(let key, let context):
                    print("  keyNotFound \(key.stringValue): \(context.debugDescription)")
                case .typeMismatch(let type, let context):
                    print("  typeMismatch \(type): at \(context.codingPath.map(\.stringValue).joined(separator: ".")): \(context.debugDescription)")
                case .valueNotFound(let type, let context):
                    print("  valueNotFound \(type): \(context.debugDescription)")
                @unknown default:
                    break
                }
            }
        }

        do {
            let whoami = try await cli.run(["auth", "whoami"])
            if whoami.succeeded {
                print("whoami: 已登录")
            } else {
                let message = CLIError.errorMessage(from: whoami)
                print("whoami: 未登录(\(message.prefix(80)))")
            }
        } catch {
            print("WARN whoami: \(error.localizedDescription)")
        }

        // 设备码消息解析(浏览器登录依赖)
        let sample = "Ask the user to open https://hf.co/oauth/device in a browser and enter the code L7PB-CJ4Y. The code expires in 300 seconds. Waiting for authorization..."
        if let parsed = DeviceCodeParser.parse(sample),
           parsed.url == "https://hf.co/oauth/device",
           parsed.code == "L7PB-CJ4Y" {
            print("device code parse: ok (\(parsed.url) / \(parsed.code))")
        } else {
            print("FAIL device code parse")
            ok = false
        }

        do {
            let result = try await cli.run(["buckets", "--help"])
            let subs = CommandHelpParser.subcommands(in: result.combinedOutput)
            print("help parse: \(subs.count) 个子命令,含 create: \(subs.contains("create"))")
            if subs.isEmpty || !subs.contains("create") {
                print("FAIL help parse")
                ok = false
            }
        } catch {
            print("WARN help parse: \(error.localizedDescription)")
        }

        print(ok ? "SELFTEST OK" : "SELFTEST FAILED")
        return ok
    }
}
