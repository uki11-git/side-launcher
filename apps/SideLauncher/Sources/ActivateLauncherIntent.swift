import AppIntents
import Foundation

extension Notification.Name {
    static let launcherDidActivate = Notification.Name("launcherDidActivate")
}

/// サイドボタンの長押しで呼ばれる入口。
/// ふだんはアプリを前面に出すだけで、ショートカットや通知は経由しない(だから速い)。
/// 設定で「ポップアップ(実験)」を選ぶと、裏で起動して、今の画面の上に小さなメニューだけを出そうとする。
@AppIntent(schema: .assistant.activate)
struct ActivateLauncherIntent: AppIntent {
    static let title: LocalizedStringResource = "ランチャーを開く"
    static let description = IntentDescription("サイドボタンからランチャーを開きます。")
    static let isDiscoverable = true
    // 最初の値は決め打ちで書く(ビルド時にこの値が読み取られるため)。実際の値は init と設定の変更時に合わせる
    static var supportedModes: IntentModes = .foreground

    /// 設定が変わったときと、呼ばれる直前に、前面で起動するか裏で起動するかを合わせる
    static func applyDisplayMode() {
        supportedModes = LauncherDisplayMode.current == .popup ? .background : .foreground
    }

    init() {
        Self.applyDisplayMode()
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if LauncherDisplayMode.current == .popup {
            // 実験: 今の画面の上に、ボタン付きのパネルを出す。閉じられたときのエラーは無視する
            do {
                try await requestConfirmation(actionName: .continue, snippetIntent: LauncherMenuSnippetIntent())
            } catch {
            }
            return .result()
        }
        NotificationCenter.default.post(name: .launcherDidActivate, object: nil)
        return .result()
    }
}
