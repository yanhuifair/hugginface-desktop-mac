import Foundation
import AppKit

// MARK: - 语言选择

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, zhHans, en
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .zhHans: return "中文"
        case .en: return "English"
        }
    }

    private static let defaultsKey = "appLanguage"

    /// 用户在设置里选的值(默认跟随系统)。
    static var saved: AppLanguage {
        get {
            guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
                  let lang = AppLanguage(rawValue: raw) else { return .system }
            return lang
        }
        set {
            // 跟随系统 = 不存显式值,保持"未设置"语义
            if newValue == .system {
                UserDefaults.standard.removeObject(forKey: defaultsKey)
            } else {
                UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
            }
        }
    }

    /// 实际生效的语言:system 时按系统首选语言归到受支持的两种。
    static var current: AppLanguage {
        switch saved {
        case .system:
            let first = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return first.hasPrefix("zh") ? .zhHans : .en
        case .zhHans, .en:
            return saved
        }
    }

    /// 写入语言设置并重启 app(AppKit/SwiftUI 的语言在启动时定型)。
    static func applyAndRelaunch(_ language: AppLanguage) {
        switch language {
        case .system: UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        case .zhHans: UserDefaults.standard.set(["zh-Hans"], forKey: "AppleLanguages")
        case .en: UserDefaults.standard.set(["en"], forKey: "AppleLanguages")
        }
        saved = language  // .system 时会删除显式 key
        let bundlePath = Bundle.main.bundleURL.path
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5; open \(bundlePath)"]
        try? task.run()
        NSApp.terminate(nil)
    }
}

// MARK: - 文案查找

/// 以中文原文为 key 的轻量查找:中文直接返回原文,英文查表,缺失时回退原文。
/// 带参数的文案用 %d / %@ / %.1f 等占位符,见各调用点。
func L(_ template: String, _ args: CVarArg...) -> String {
    let localized: String
    switch AppLanguage.current {
    case .zhHans:
        localized = template
    case .en, .system:
        localized = LocalizationEN.table[template] ?? template
    }
    guard !args.isEmpty else { return localized }
    return String(format: localized, arguments: args)
}
