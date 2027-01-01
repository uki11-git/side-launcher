import UIKit

/// 項目の「開く URL」に書かれたものを開く。
///
/// 書き方は2通り:
///   - ふつうの URL(clip:// など): iOS の公開の方法で開く
///   - app:アプリのID(app:com.apple.mobiletimer など): ID を指定してアプリを直接開く
///
/// 2つ目は iOS の非公開の仕組み(LSApplicationWorkspace)を使う。ショートカットアプリを通らずに
/// 時計アプリを開くための実験で、タブ(アラームなど)までは指定できない。iOS の更新で使えなくなることがある。
@MainActor
enum AppOpener {
    nonisolated static let appPrefix = "app:"

    private static let spareURLs = [
        "com.uki11.clip": "myclip://",
        "com.uki11.duocalendar": "duocal://open",
        "com.apple.Passwords": "otpauth-migration://",
        "com.apple.camera": "camera://",
        "com.apple.mobilecal": "calshow://",
        "com.apple.mobileslideshow": "photos-redirect://",
        "com.apple.MobileSMS": "sms:",
        "com.apple.AppStore": "itms-apps://",
        "com.apple.Maps": "maps://",
        "com.apple.mobilemail": "message://",
        "com.apple.weather": "weather://",
        "com.apple.mobilenotes": "mobilenotes://",
    ]

    /// 1つ開いている途中か。途中の間に押された分は、ためずに捨てる
    /// (ためると、固まったあとにアプリが次々と開いてしまう)
    private static var isOpening = false

    /// 最後に iOS へ出した依頼の返事。まだ来ていない間は、次の依頼を出さない
    /// (出すと iOS 側にたまり、あとからアプリが次々と開いてしまう)
    private static var lastAnswer: Answer?

    /// 開けたら true
    static func open(_ text: String) async -> Bool {
        guard !isOpening else { return true }
        isOpening = true
        defer { isOpening = false }
        return await openTarget(text)
    }

    private static func openTarget(_ text: String) async -> Bool {
        let target = text.trimmingCharacters(in: .whitespaces)
        if target.lowercased().hasPrefix(appPrefix) {
            let bundleID = String(target.dropFirst(appPrefix.count))
            if await openAppWithLimit(bundleID: bundleID) { return true }
            // ID で開けなかったときは、わかっている URL で開き直す
            guard let spare = spareURLs[bundleID], let url = URL(string: spare) else { return false }
            return await UIApplication.shared.open(url)
        }
        guard let url = URL(string: target) else { return false }
        return await UIApplication.shared.open(url)
    }

    /// iOS への依頼は返事が来るまで待たされることがあるので、画面を動かしている所(メインスレッド)では呼ばない。
    /// 3秒待っても返事がなければ、あきらめて次を押せるようにする
    private static func openAppWithLimit(bundleID: String) async -> Bool {
        if let lastAnswer, lastAnswer.value == nil { return false }

        // ランチャーが前面から外れたら、相手のアプリが開いたとみなす
        let left = Answer()
        let observer = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { _ in
            left.value = true
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        let answer = Answer()
        lastAnswer = answer
        DispatchQueue.global(qos: .userInitiated).async {
            answer.value = openApp(bundleID: bundleID)
        }
        for _ in 0..<60 {
            if let value = answer.value { return value || left.value == true }
            if left.value == true { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return left.value == true
    }

    /// 別のスレッドから受け取る返事
    private final class Answer: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Bool?

        var value: Bool? {
            get { lock.withLock { stored } }
            set { lock.withLock { stored = newValue } }
        }
    }

    nonisolated private static func openApp(bundleID: String) -> Bool {
        let shared = NSSelectorFromString("defaultWorkspace")
        let open = NSSelectorFromString("openApplicationWithBundleID:")
        // どれか1つでも見つからなければ、落ちずに「開けなかった」と返す
        guard !bundleID.isEmpty,
              let type = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
              type.responds(to: shared),
              let workspace = type.perform(shared)?.takeUnretainedValue() as? NSObject,
              workspace.responds(to: open),
              let method = workspace.method(for: open) else { return false }
        typealias OpenApp = @convention(c) (NSObject, Selector, NSString) -> Bool
        return unsafeBitCast(method, to: OpenApp.self)(workspace, open, bundleID as NSString)
    }
}
