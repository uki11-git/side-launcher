//
//  ApplicationMonitor.swift
//  Clip
//
//  Created by Riley Testut on 6/27/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit
import AVFoundation
import UserNotifications
import Combine

private enum UserNotification: String
{
    case appStoppedRunning = "com.uki11.clip.AppStoppedRunning"
}

/// 止まったときの知らせ。動いている間は出る前に入れ直すので、止まったときだけ順に出る
private enum StoppedReminder: TimeInterval, CaseIterable
{
    case first = 120
    case second = 600
    case third = 3600
    
    var interval: TimeInterval { return self.rawValue }
    
    var identifier: String {
        let base = UserNotification.appStoppedRunning.rawValue
        return self == .first ? base : "\(base).\(Int(self.rawValue))"
    }
    
    static var identifiers: [String] { return self.allCases.map { $0.identifier } }
}

private extension CFNotificationName
{
    static let altstoreRequestAppState: CFNotificationName = CFNotificationName("com.altstore.RequestAppState.com.uki11.clip" as CFString)
    static let altstoreAppIsRunning: CFNotificationName = CFNotificationName("com.altstore.AppState.Running.com.uki11.clip" as CFString)
}

private let ReceivedApplicationState: @convention(c) (CFNotificationCenter?, UnsafeMutableRawPointer?, CFNotificationName?, UnsafeRawPointer?, CFDictionary?) -> Void =
{ (center, observer, name, object, userInfo) in
    ApplicationMonitor.shared.receivedApplicationStateRequest()
}

class ApplicationMonitor
{
    static let shared = ApplicationMonitor()
    
    let pasteboardMonitor = PasteboardMonitor()
    let locationManager = LocationManager()
    
    private(set) var isMonitoring = false
    private var isTerminating = false
    
    private var backgroundTaskID: UIBackgroundTaskIdentifier?
}

extension ApplicationMonitor
{
    func start(launchedByLocation: Bool = false)
    {
        guard !self.isMonitoring else { return }
        self.isMonitoring = true
        
        MonitorLog.didLaunch(byLocation: launchedByLocation)
        
        self.cancelApplicationQuitNotification() // Cancel any notifications from a previous launch.
        self.scheduleApplicationQuitNotification()
        
        self.pasteboardMonitor.start() { (result) in
            switch result
            {
            case .success:
                self.locationManager.start()
                self.registerForNotifications()
                
            case .failure(let error):
                self.isMonitoring = false
                self.sendNotification(title: NSLocalizedString("Failed to Monitor Clipboard", comment: ""), message: error.localizedDescription)
            }
        }
    }
}

extension ApplicationMonitor
{
    /// 上へ払って終了したときなど、終了の合図を受け取れたときに呼ぶ。2分待たずに、すぐ知らせる
    func willTerminate()
    {
        guard self.isMonitoring else { return }
        self.isTerminating = true
        
        // 2分後の予約と同じ名前なので、その予約と入れ替わる
        let request = UNNotificationRequest(identifier: StoppedReminder.first.identifier, content: self.stoppedNotificationContent(), trigger: nil)
        
        // 終了する前に iOS へ渡し終えるまで、少しだけ待つ
        let semaphore = DispatchSemaphore(value: 0)
        UNUserNotificationCenter.current().add(request) { (error) in
            if error == nil
            {
                // すぐ知らせたので、後の分は要らない。渡せなかったときは、予約を残しておく
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [StoppedReminder.second.identifier, StoppedReminder.third.identifier])
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 1)
    }
}

private extension ApplicationMonitor
{
    func registerForNotifications()
    {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(center, nil, ReceivedApplicationState, CFNotificationName.altstoreRequestAppState.rawValue, nil, .deliverImmediately)
    }
    
    /// 「止まっています」の知らせの中身
    func stoppedNotificationContent() -> UNMutableNotificationContent
    {
        let content = UNMutableNotificationContent()
        content.title = "MyClipが止まっています"
        content.body = "押すと、コピーの見張りを再開します。"
        return content
    }
    
    func scheduleApplicationQuitNotification()
    {
        guard !self.isTerminating else { return }
        
        // 自分用の変更: 元は5秒ごとに入れ直し、6秒で通知していた。裏では入れ直しが少し遅れることがあり、
        // 動いているのに通知が出るおそれがあるので、20秒ごとに入れ直し、2分途切れたら通知する。
        // 1回では見逃したり、再起動の間に時刻が過ぎたりするので、10分後と1時間後にも出す
        let delay = 20 as TimeInterval
        
        for reminder in StoppedReminder.allCases
        {
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: reminder.interval, repeats: false)
            let request = UNNotificationRequest(identifier: reminder.identifier, content: self.stoppedNotificationContent(), trigger: trigger)
            UNUserNotificationCenter.current().add(request)
        }
        
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) {
            guard !self.isTerminating else { return }
            
            // If app is still running at this point, we schedule another notification with same identifier.
            // This prevents the currently scheduled notification from displaying, and starts another countdown timer.
            MonitorLog.isAlive(expectedInterval: delay)
            // 動いているので、出てしまった通知があれば消す
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: StoppedReminder.identifiers)
            self.scheduleApplicationQuitNotification()
        }
    }
    
    func cancelApplicationQuitNotification()
    {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: StoppedReminder.identifiers)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: StoppedReminder.identifiers)
    }
    
    func sendNotification(title: String, message: String)
    {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = message
        
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

private extension ApplicationMonitor
{
    func receivedApplicationStateRequest()
    {
        guard UIApplication.shared.applicationState != .background else { return }
        
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center!, CFNotificationName(CFNotificationName.altstoreAppIsRunning.rawValue), nil, nil, true)
    }
}
