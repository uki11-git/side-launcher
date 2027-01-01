import AppIntents
import SwiftUI
import UIKit

// 実験: サイドボタンを長押ししたとき、ランチャーを全画面で開く代わりに、
// 今開いているアプリの上に小さなメニュー(iOS 標準のパネル)だけを出す。
//
// 仕組み:
//   1. サイドボタンの入口(ActivateLauncherIntent)を「裏で起動」にする
//   2. その中で、ボタン付きのパネル(スニペット)を出すよう iOS に頼む
//   3. パネルの項目を押すと、OpenLauncherItemIntent がその URL を開く
//
// サイドボタンの入口からパネルを出せるかどうかは、Apple の資料に書かれていない。
// 実機で試すまで、動くかどうかはわからない。だめなら設定で「全画面」に戻す。

/// ランチャーの出し方
enum LauncherDisplayMode: String, CaseIterable, Identifiable {
    case fullScreen, popup

    private static let key = "launcherDisplayMode"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fullScreen: return "全画面"
        case .popup: return "ポップアップ(実験)"
        }
    }

    static var current: LauncherDisplayMode {
        get { UserDefaults.standard.string(forKey: key).flatMap(LauncherDisplayMode.init(rawValue:)) ?? .fullScreen }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
            ActivateLauncherIntent.applyDisplayMode()
        }
    }
}

/// パネルの中身を描く。項目を押すたびに iOS から呼び直される。
struct LauncherMenuSnippetIntent: SnippetIntent {
    static let title: LocalizedStringResource = "ランチャーのメニュー"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult & ShowsSnippetView {
        .result(view: LauncherSnippetView(items: LauncherStore.savedItems()))
    }
}

/// パネルの項目を押したときに動く。アプリを前に出してから、その URL を開く。
struct OpenLauncherItemIntent: AppIntent {
    static let title: LocalizedStringResource = "ランチャーの項目を開く"
    static let isDiscoverable = false
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "URL")
    var url: String

    init() {}

    init(url: String) {
        self.url = url
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let target = URL(string: url.trimmingCharacters(in: .whitespaces)) else { return .result() }
        let opened = await UIApplication.shared.open(target)
        if !opened {
            // まだ画面が前に出ていないなどで開けなかったときは、画面が出てから開き直す
            PendingOpen.url = target
            NotificationCenter.default.post(name: .launcherOpenPending, object: nil)
        }
        return .result()
    }
}

/// パネルから頼まれたが、まだ開けていない URL
enum PendingOpen {
    @MainActor static var url: URL?
}

extension Notification.Name {
    static let launcherOpenPending = Notification.Name("launcherOpenPending")
}

/// パネルの見た目。タイル型で、全画面のメニューと同じ並び。
/// パネルの枠や背景は iOS が描くので、ここでは中身だけを並べる。
struct LauncherSnippetView: View {
    let items: [LauncherItem]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 10) {
            ForEach(items) { item in
                Button(intent: OpenLauncherItemIntent(url: item.url)) {
                    VStack(spacing: 6) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 54, height: 54)
                            .background(Circle().fill(Color(hex: item.colorHex)))
                        Text(item.title)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
    }
}
