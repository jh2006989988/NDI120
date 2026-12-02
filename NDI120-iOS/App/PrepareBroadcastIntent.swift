import Foundation
import AppIntents

struct Prepare120FPSIntent: AppIntent {
    static var title: LocalizedStringResource = "准备 120 帧投屏"
    static var description = IntentDescription("将 NDI 目标帧率设为 120 并打开应用。屏幕共享由你在系统面板确认。")
    static var openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        let store = try SharedStore()
        if let status = try store.readSnapshot(),
           ["running", "paused"].contains(status.state),
           Date().timeIntervalSince(status.updatedAt) < 5 {
            throw StreamError.message("当前投屏仍在进行，请先结束本次共享。")
        }
        var configuration = try store.loadConfiguration()
        configuration.targetFPS = 120
        try store.saveConfiguration(configuration)
        NotificationCenter.default.post(name: .ndiConfigurationUpdated, object: nil)
        return .result()
    }
}

struct NDI120Shortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: Prepare120FPSIntent(),
                    phrases: ["用 \(.applicationName) 准备投屏"],
                    shortTitle: "准备 120 帧投屏", systemImageName: "dot.radiowaves.left.and.right")
    }
}

extension Notification.Name {
    static let ndiConfigurationUpdated = Notification.Name("NDI120.ConfigurationUpdated")
}
