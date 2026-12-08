import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {

    enum AuthState: Sendable {
        case unknown
        case checking
        case loggedIn(String)
        case loggedOut(String)
        case failed(String)
    }

    @Published private(set) var binaryURL: URL?
    @Published private(set) var cli: HFCLI?
    @Published private(set) var versionText: String?

    /// App 版本号:读自 bundle 的 Info.plist(package_app.sh 从 VERSION 文件写入);
    /// 非 bundle 方式运行(如 swift run)时显示 dev。
    static let appVersion: String = {
        if let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, !v.isEmpty {
            return v
        }
        return "dev"
    }()
    @Published private(set) var authState: AuthState = .unknown
    @Published private(set) var envText: String?
    @Published private(set) var lastError: String?

    @Published var overridePath: String {
        didSet {
            UserDefaults.standard.set(overridePath.isEmpty ? nil : overridePath, forKey: Self.overrideKey)
        }
    }

    private static let overrideKey = "hfBinaryOverride"

    init() {
        overridePath = UserDefaults.standard.string(forKey: Self.overrideKey) ?? ""
    }

    var isLoggedIn: Bool {
        if case .loggedIn = authState { return true }
        return false
    }

    /// 等待 CLI 就绪(启动时 bootstrap 需要一点时间),超时返回 nil。
    func readyCLI(timeoutSeconds: Double = 20) async -> HFCLI? {
        if let cli { return cli }
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if let cli { return cli }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return cli
    }

    func bootstrap() async {
        await refreshStatus()
    }

    func refreshStatus() async {
        let found = HFCLILocator.locate(override: overridePath.isEmpty ? nil : overridePath)
        binaryURL = found?.url
        if let url = found?.url {
            cli = HFCLI(url: url)
        } else {
            cli = nil
        }

        if found == nil {
            lastError = CLIError.binaryNotFound(tried: []).localizedDescription
            authState = .failed(lastError ?? L("找不到 hf"))
            return
        }
        lastError = nil

        if let cli {
            if let version = try? await cli.run(["version"]) {
                versionText = version.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                versionText = nil
            }
        }
        await refreshAuth()
    }

    func refreshAuth() async {
        guard let cli else { return }
        authState = .checking
        do {
            let result = try await cli.run(["auth", "whoami", "--json"])
            if result.succeeded {
                let text = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if let user = try? JSONDecoder.hfDecoder.decode(WhoAmI.self, from: Data(text.utf8)) {
                    authState = .loggedIn(user.displayLine)
                } else if !text.isEmpty, !text.hasPrefix("{"), !text.hasPrefix("[") {
                    authState = .loggedIn(text)
                } else {
                    authState = .loggedIn(L("已登录"))
                }
            } else {
                authState = .loggedOut(CLIError.errorMessage(from: result))
            }
        } catch {
            authState = .failed(error.localizedDescription)
        }
    }

    func loadEnv() async {
        guard let cli else { return }
        if let result = try? await cli.run(["env"]) {
            envText = result.combinedOutput
        }
    }
}
