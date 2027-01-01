import AppIntents
import Foundation

extension Notification.Name {
    static let launcherDidActivate = Notification.Name("launcherDidActivate")
}

/// サイドボタンの長押しで呼ばれる入口。
/// アプリを前面に出すだけで、ショートカットや通知は経由しない(だから速い)。
@AppIntent(schema: .assistant.activate)
struct ActivateLauncherIntent: AppIntent {
    static let title: LocalizedStringResource = "ランチャーを開く"
    static let description = IntentDescription("サイドボタンからランチャーを開きます。")
    static let isDiscoverable = true
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .launcherDidActivate, object: nil)
        return .result()
    }
}
