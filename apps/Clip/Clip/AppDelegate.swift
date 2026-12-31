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
        
        ApplicationMonitor.shared.start()
        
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
    }
}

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
        
        let location = ApplicationMonitor.shared.locationManager.location
        
        // Delay until next run loop so UIPasteboard no longer returns nil items due to being in background.
        DispatchQueue.main.async {
            DatabaseManager.shared.savePasteboard(location: location) { (result) in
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
// ショートカットの「クリップボードを取得」の結果を受け取って、履歴に保存する。
// アプリ自身は裏でクリップボードを読めないので、読むのはショートカット側に任せている。

import AppIntents
import UniformTypeIdentifiers

@available(iOS 16.0, *)
struct SaveClippingIntent: AppIntent
{
    static var title: LocalizedStringResource = "クリッピングを保存"
    static var description = IntentDescription("受け取った内容(テキスト・URL・画像)を MyClip の履歴に保存します。")
    static var openAppWhenRun: Bool = false
    
    @Parameter(title: "内容")
    var content: IntentFile
    
    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$content) を MyClip に保存")
    }
    
    func perform() async throws -> some IntentResult
    {
        let itemProvider = try SaveClippingIntent.itemProvider(for: self.content)
        
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DatabaseManager.shared.prepare { (result) in
                continuation.resume(with: result)
            }
        }
        
        let location = await MainActor.run { ApplicationMonitor.shared.locationManager.location }
        
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DatabaseManager.shared.save(itemProvider: itemProvider, location: location) { (result) in
                switch result
                {
                case .success: continuation.resume()
                case .failure(PasteboardError.duplicateItem): continuation.resume() // 直前と同じ内容は、保存せずに成功として扱う
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
        }
        
        return .result()
    }
    
    /// 受け取ったファイルを、履歴に保存できる形(画像・URL・テキスト)にする
    private static func itemProvider(for file: IntentFile) throws -> NSItemProvider
    {
        let data = file.data
        
        if let type = file.type, type.conforms(to: .image), let image = UIImage(data: data)
        {
            return NSItemProvider(object: image)
        }
        
        if let text = String(data: data, encoding: .utf8), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.contains(where: { $0.isWhitespace }), let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme)
            {
                return NSItemProvider(object: url as NSURL)
            }
            
            return NSItemProvider(object: text as NSString)
        }
        
        if let image = UIImage(data: data)
        {
            return NSItemProvider(object: image)
        }
        
        throw PasteboardError.unsupportedItem
    }
}
