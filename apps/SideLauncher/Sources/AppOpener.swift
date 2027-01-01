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

    /// 開けたら true
    static func open(_ text: String) async -> Bool {
        let target = text.trimmingCharacters(in: .whitespaces)
        if target.lowercased().hasPrefix(appPrefix) {
            let bundleID = String(target.dropFirst(appPrefix.count))
            if openApp(bundleID: bundleID) { return true }
            // ID で開けなかったときは、わかっている URL で開き直す
            guard let spare = spareURLs[bundleID], let url = URL(string: spare) else { return false }
            return await UIApplication.shared.open(url)
        }
        guard let url = URL(string: target) else { return false }
        return await UIApplication.shared.open(url)
    }

    private static func openApp(bundleID: String) -> Bool {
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
