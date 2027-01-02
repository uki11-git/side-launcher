//
//  AppDelegate.swift
//  Clip
//
//  Created by Riley Testut on 6/10/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit
import UserNotifications

import ClipKit
import Roxas

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool
    {
        // Override point for customization after application launch.
        print(RoxasVersionNumber)
        
        self.window?.tintColor = .clipPink
        
        UserDefaults.shared.registerAppDefaults()
        
        func printError<T>(from result: Result<T, Error>, title: String)
        {
            guard let error = result.error else { return }
            print(title, error)
        }
        
        DatabaseManager.shared.prepare() { printError(from: $0, title: "Database Error:") }
        
        ApplicationMonitor.shared.start(launchedByLocation: launchOptions?[.location] != nil)
        
        #if targetEnvironment(simulator)
        // 見た目の確認用: シミュレーターで CLIP_DEMO を付けて起動したときだけ、見本の履歴を入れる
        if ProcessInfo.processInfo.environment["CLIP_DEMO"] != nil
        {
            self.insertDemoClippings()
            return true
        }
        #endif
        
        self.registerForNotifications()
        
        return true
    }

    func applicationWillResignActive(_ application: UIApplication) {
        // Sent when the application is about to move from active to inactive state. This can occur for certain types of temporary interruptions (such as an incoming phone call or SMS message) or when the user quits the application and it begins the transition to the background state.
        // Use this method to pause ongoing tasks, disable timers, and invalidate graphics rendering callbacks. Games should use this method to pause the game.
    }

    func applicationDidEnterBackground(_ application: UIApplication)
    {
        #if targetEnvironment(simulator)
        // Audio extension hack to access pasteboard doesn't work in simulator, so for testing just start background task.
        RSTBeginBackgroundTask("com.uki11.clip.simulatorBackgroundTask")
        #endif
        
        DatabaseManager.shared.purge()
    }

    func applicationWillEnterForeground(_ application: UIApplication)
    {
        DatabaseManager.shared.refresh()
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        // Restart any tasks that were paused (or not yet started) while the application was inactive. If the application was previously in the background, optionally refresh the user interface.
    }

    func applicationWillTerminate(_ application: UIApplication) {
        // Called when the application is about to terminate. Save data if appropriate. See also applicationDidEnterBackground:.
        MonitorLog.willTerminate()
        ApplicationMonitor.shared.willTerminate()
    }
}

#if targetEnvironment(simulator)
private extension AppDelegate
{
    func insertDemoClippings()
    {
        let texts = ["常に1つだけ", "https://example.com/very/long/path/to/a/page?query=sample&lang=ja", "同時に見える理由\n「queued」は順番待ちです。\n実際に動いているのは1つだけです。", "りんご", "みかん", "打ち合わせは明日の15時からに変更になりました。資料は前日までに送ります。", "clock-alarm://", "東京駅", "ABC-123", "短い文字", "もう1件", "最後の1件"]
        func insert(_ index: Int)
        {
            guard index < texts.count else { return }
            DatabaseManager.shared.save(itemProvider: NSItemProvider(object: texts[index] as NSString)) { _ in insert(index + 1) }
        }
        DatabaseManager.shared.prepare { _ in DispatchQueue.main.async { insert(0) } }
    }
}
#endif

extension AppDelegate: UNUserNotificationCenterDelegate
{
    private func registerForNotifications()
    {
        let category = UNNotificationCategory(identifier: UNNotificationCategory.clipboardReaderIdentifier, actions: [], intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
        
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { (success, error) in
        }
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void)
    {
        completionHandler(.alert)
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void)
    {
        guard response.notification.request.content.categoryIdentifier == UNNotificationCategory.clipboardReaderIdentifier else { return }
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        
        // Delay until next run loop so UIPasteboard no longer returns nil items due to being in background.
        DispatchQueue.main.async {
            DatabaseManager.shared.savePasteboard { (result) in
                switch result
                {
                case .success: break
                case .failure(PasteboardError.duplicateItem): break
                    
                case .failure(let error):
                    DispatchQueue.main.async {
                        let alertController = UIAlertController(title: NSLocalizedString("Failed to Save Clipboard", comment: ""), message: error.localizedDescription, preferredStyle: .alert)
                        alertController.addAction(.ok)
                        self.window?.rootViewController?.present(alertController, animated: true, completion: nil)
                    }
                }
                
                print("Save clipboard with result:", result)
                
                completionHandler()
            }
        }
    }
}

// MARK: - Save Clipping (Shortcuts) -
// 公開されている Clip のソースには無い、自分用に足した部分。
// 配布版 Clip のショートカット「Save Clipping」と同じ形(名前 SaveClippingIntent、引数 content はテキスト)にしてある。
// アプリ自身は裏でクリップボードを読めないので、読むのはショートカット側に任せている。

import AppIntents
import UniformTypeIdentifiers

@available(iOS 16.0, *)
struct SaveClippingIntent: AppIntent
{
    static var title: LocalizedStringResource = "クリッピングを保存"
    static var description = IntentDescription("受け取ったテキストや URL を MyClip の履歴に保存します。")
    static var openAppWhenRun: Bool = false
    
    @Parameter(title: "内容")
    var content: String
    
    /// 前の版のショートカットは渡してこないので、無くてもよい
    @Parameter(title: "コピー元のアプリ")
    var sourceApp: String?
    
    /// 名前が空で渡ってくるアプリがあるので、ID も受け取る
    @Parameter(title: "コピー元のアプリのID")
    var sourceAppID: String?
    
    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$content) を MyClip に保存") {
            \.$sourceApp
            \.$sourceAppID
        }
    }
    
    func perform() async throws -> some IntentResult
    {
        let startDate = Date()
        
        // ショートカットがクリップボードを文字にできなかったとき、目に見えない代用の文字(U+FFFC など)だけが
        // 渡されることがある。そのまま保存すると中身のない行になるので、取り除いてから判断する。
        let invisible = CharacterSet(charactersIn: "\u{FFFC}\u{FFFD}\u{200B}\u{200C}\u{200D}\u{2060}\u{FEFF}")
        let text = String(String.UnicodeScalarView(self.content.unicodeScalars.filter { !invisible.contains($0) }))
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .result() }
        
        let itemProvider: NSItemProvider
        if !trimmed.contains(where: { $0.isWhitespace }), let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme)
        {
            itemProvider = NSItemProvider(object: url as NSURL)
        }
        else
        {
            itemProvider = NSItemProvider(object: text as NSString)
        }
        
        try await ShortcutSaver.save(itemProvider, appName: self.sourceApp, appID: self.sourceAppID, startDate: startDate)
        
        return .result()
    }
}

/// 画像用。文字のほうの形を変えると、今のショートカットが動かなくなるので、別のアクションにした
@available(iOS 16.0, *)
struct SaveImageClippingIntent: AppIntent
{
    static var title: LocalizedStringResource = "画像のクリッピングを保存"
    static var description = IntentDescription("受け取った画像を、元の大きさのまま MyClip の履歴に保存します。")
    static var openAppWhenRun: Bool = false
    
    @Parameter(title: "画像", supportedContentTypes: [.image])
    var image: IntentFile
    
    @Parameter(title: "コピー元のアプリ")
    var sourceApp: String?
    
    @Parameter(title: "コピー元のアプリのID")
    var sourceAppID: String?
    
    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$image) を MyClip に保存") {
            \.$sourceApp
            \.$sourceAppID
        }
    }
    
    func perform() async throws -> some IntentResult
    {
        let startDate = Date()
        
        let data = self.image.data
        guard let typeIdentifier = ImageData.typeIdentifier(of: data) else { return .result() }
        
        // 圧縮し直されないように、受け取ったデータをそのまま渡す
        let itemProvider = NSItemProvider()
        itemProvider.registerDataRepresentation(forTypeIdentifier: typeIdentifier, visibility: .all) { (completionHandler) in
            completionHandler(data, nil)
            return nil
        }
        
        try await ShortcutSaver.save(itemProvider, appName: self.sourceApp, appID: self.sourceAppID, startDate: startDate)
        
        return .result()
    }
}

/// ショートカットから受け取った中身を保存する。文字と画像で共通
enum ShortcutSaver
{
    static func save(_ itemProvider: NSItemProvider, appName: String?, appID: String?, startDate: Date) async throws
    {
        let appName = appName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let appID = appID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sourceApp = SourceAppName.resolve(name: appName, bundleID: appID)
        
        let copy = await MainActor.run { SaveTimingLog.takeCopy() }
        
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DatabaseManager.shared.prepare { (result) in
                continuation.resume(with: result)
            }
        }
        
        let isSaved = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
            DatabaseManager.shared.save(itemProvider: itemProvider, copiedAt: copy?.date, sourceApp: sourceApp) { (result) in
                switch result
                {
                case .success: continuation.resume(returning: true)
                // 直前と同じ内容と、10MB を超える画像は、保存せずに成功として扱う
                case .failure(PasteboardError.duplicateItem), .failure(PasteboardError.unsupportedItem): continuation.resume(returning: false)
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
        }
        
        // 保存できた回数を数える。アプリを開いたときに読み直して「○○からペースト」と出るのを防ぐ
        await MainActor.run {
            DatabaseManager.shared.didSaveFromShortcut(copiedAt: copy?.date)
            
            if let copy = copy
            {
                SaveTimingLog.add(.init(copiedAt: copy.date, waiting: max(0, startDate.timeIntervalSince(copy.date)),
                                        saving: Date().timeIntervalSince(startDate), copies: copy.count, isSaved: isSaved,
                                        appName: appName, appID: appID))
            }
        }
    }
}

/// ショートカットから受け取った名前と ID から、表示するアプリ名を決める
enum SourceAppName
{
    /// 名前が空で渡ってくると分かっているアプリ
    private static let knownNames = ["com.readdle.smartemail": "Spark"]
    
    /// 履歴に残すもの。名前が空なら、ID をそのまま残す(どちらも空なら nil)
    static func resolve(name: String, bundleID: String) -> String?
    {
        if !name.isEmpty { return name }
        return bundleID.isEmpty ? nil : bundleID
    }
    
    /// 一覧に出す名前。残したものが ID で、名前が分かっていれば、その名前にする。分からなければ ID のまま出す。
    /// 表示するときに置き換えるので、あとから名前を登録すれば、それまでの履歴にも効く
    static func display(_ stored: String) -> String
    {
        if let known = self.knownNames[stored] { return known }
        return LauncherStore.presets.first(where: { $0.bundleID == stored })?.title ?? stored
    }
}

// MARK: - 見張りを再開 (Shortcuts) -
// 自分用の追加: 「MyClipが止まっています」の通知をきっかけに、オートメーションから呼ぶ。
// 呼ばれると iOS が MyClip を裏で起動し、起動時の処理(AppDelegate)でコピーの見張りが始まる。画面は開かない。

@available(iOS 16.0, *)
struct ResumeMonitoringIntent: AppIntent
{
    static var title: LocalizedStringResource = "見張りを再開"
    static var description = IntentDescription("MyClipを裏で起動し、コピーの見張りを再開します。画面は開きません。")
    static var openAppWhenRun: Bool = false
    
    func perform() async throws -> some IntentResult
    {
        await MainActor.run {
            MonitorLog.didResumeFromShortcut()
            ApplicationMonitor.shared.start() // すでに見張っていれば、何もしない
        }
        
        // 位置情報の更新が始まるまで、裏で動く時間を確保する
        try await Task.sleep(nanoseconds: 5_000_000_000)
        return .result()
    }
}
