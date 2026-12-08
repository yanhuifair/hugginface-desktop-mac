import SwiftUI
import AppKit

@main
enum HFHubEntry {
    static func main() {
        if CommandLine.arguments.contains("--selftest") {
            exit(SelfTest.runSynchronously() ? 0 : 1)
        }
        HubApp.main()
    }
}

struct HubApp: App {
    @NSApplicationDelegateAdaptor(HFHubAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .background(ThemeIconSync())
        }
        .defaultSize(width: 1180, height: 760)
    }
}

final class HFHubAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        DockIconTheme.apply()
        if ProcessInfo.processInfo.environment["HFHubAuthProbe"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { AuthFlow.probeRun() }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { _ in DockIconTheme.apply() }
    }
}

/// 按当前明暗主题切换 Dock 图标(白底 / 深底两个内置变体)。
enum DockIconTheme {
    static func apply() {
        guard let app = NSApp else { return }
        let isDark = app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let name = isDark ? "AppIconDark" : "AppIconLight"
        guard let image = NSImage(named: name) else { return }
        app.applicationIconImage = image
    }
}

/// 跟随窗口外观变化(含系统主题切换与单应用外观覆盖)刷新图标。
struct ThemeIconSync: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear { DockIconTheme.apply() }
            .onChange(of: colorScheme) { _, _ in DockIconTheme.apply() }
    }
}
