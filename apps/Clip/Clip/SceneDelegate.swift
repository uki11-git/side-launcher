//
//  SceneDelegate.swift
//  Clip
//
//  Created by Riley Testut on 10/30/20.
//  Copyright © 2020 Riley Testut. All rights reserved.
//

import UIKit
import ClipKit

import Roxas

class SceneDelegate: UIResponder, UIWindowSceneDelegate
{
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions)
    {
        // Use this method to optionally configure and attach the UIWindow `window` to the provided UIWindowScene `scene`.
        // If using a storyboard, the `window` property will automatically be initialized and attached to the scene.
        // This delegate does not imply the connecting scene or session are new (see `application:configurationForConnectingSceneSession` instead).
        guard let _ = (scene as? UIWindowScene) else { return }
        
        // 自分用の追加: 一覧の画面に、右端の列(ランチャー)を重ねる
        if #available(iOS 26.0, *),
           let window = self.window,
           let navigationController = window.rootViewController as? UINavigationController,
           let historyViewController = navigationController.viewControllers.first as? HistoryViewController
        {
            window.rootViewController = nil
            window.rootViewController = LauncherContainerViewController(content: navigationController, history: historyViewController)
        }
        
        if let context = connectionOptions.urlContexts.first
        {
            self.open(context)
        }
    }

    func sceneWillEnterForeground(_ scene: UIScene)
    {
        // Called as the scene transitions from the background to the foreground.
        // Use this method to undo the changes made on entering the background.
        
        MonitorLog.didOpenScreen()
        
        guard DatabaseManager.shared.isStarted else { return }
        
        DatabaseManager.shared.refresh()
        
        guard !UIPasteboard.general.hasImages else {
            // Our duplicate detection does not work for images,
            // so don't automatically save images upon returning to foreground.
            // 自分用の追加: 画像は読まないと決めているので、確かめ済みにして、次からの回数の突き合わせを合わせる
            DatabaseManager.shared.markPasteboardAsChecked(changeCount: UIPasteboard.general.changeCount)
            return
        }
        
        // 自分用の追加: 前に確かめたコピーのままなら、読まない(読むたびに「○○からペースト」と出るため)
        guard DatabaseManager.shared.hasUncheckedPasteboard else {
            DatabaseManager.shared.markPasteboardAsChecked(changeCount: UIPasteboard.general.changeCount)
            return
        }
        
        MonitorLog.didReadPasteboard(changes: DatabaseManager.shared.changesSinceCheck, saves: DatabaseManager.shared.shortcutSaveCount)
        
        DatabaseManager.shared.savePasteboard { (result) in
            do
            {
                try result.get()
                print("Saved clipboard upon returning to foreground!")
            }
            catch PasteboardError.noItem, PasteboardError.duplicateItem
            {
                // Ignore
            }
            catch
            {
                print("Failed to save clipboard upon returning to app.")
            }
        }
    }
    
    func sceneWillResignActive(_ scene: UIScene)
    {
        // 自分用の追加: MyClip の中でコピーしたものは、保存の必要がない。離れる前に確かめ済みにしておく(中身は読まない)
        guard DatabaseManager.shared.isStarted,
              DatabaseManager.shared.hasUncheckedPasteboard,
              UIPasteboard.general.contains(pasteboardTypes: [UTI.clipping])
        else { return }
        DatabaseManager.shared.markPasteboardAsChecked(changeCount: UIPasteboard.general.changeCount)
    }
    
    func sceneDidEnterBackground(_ scene: UIScene)
    {
        // Called as the scene transitions from the foreground to the background.
        // Use this method to save data, release shared resources, and store enough scene-specific state information
        // to restore the scene back to its current state.
        
        #if targetEnvironment(simulator)
        // Audio extension hack to access pasteboard doesn't work in simulator, so for testing just start background task.
        RSTBeginBackgroundTask("com.uki11.clip.simulatorBackgroundTask")
        #endif
        
        DatabaseManager.shared.purge()
    }
    
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>)
    {
        guard let context = URLContexts.first else { return }
        self.open(context)
    }
}

private extension SceneDelegate
{
    func open(_ context: UIOpenURLContext)
    {
        guard context.url.scheme?.lowercased() == "clip" && context.url.host?.lowercased() == "settings" else { return }
        
        let openURL = URL(string: UIApplication.openSettingsURLString)!
        UIApplication.shared.open(openURL, options: [:], completionHandler: nil)
    }
}

