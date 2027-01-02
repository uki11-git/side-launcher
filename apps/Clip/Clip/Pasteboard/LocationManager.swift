//
//  LocationManager.swift
//  Clip
//
//  Created by Riley Testut on 11/6/20.
//  Copyright © 2020 Riley Testut. All rights reserved.
//

import CoreLocation
import Combine
import UIKit

extension LocationManager
{
    typealias Status = Result<Void, Swift.Error>
    
    enum Error: LocalizedError, RecoverableError
    {
        case requiresAlwaysAuthorization
        
        var failureReason: String? {
            switch self
            {
            case .requiresAlwaysAuthorization: return NSLocalizedString("Clip requires “Always” location permission.", comment: "")
            }
        }
        
        var recoverySuggestion: String? {
            switch self
            {
            case .requiresAlwaysAuthorization: return NSLocalizedString("Please grant Clip “Always” location permission in Settings so it can run in the background indefinitely.", comment: "")
            }
        }
        
        var recoveryOptions: [String] {
            switch self
            {
            case .requiresAlwaysAuthorization: return [NSLocalizedString("Open Settings", comment: "")]
            }
        }
        
        func attemptRecovery(optionIndex recoveryOptionIndex: Int) -> Bool
        {
            return false
        }
        
        func attemptRecovery(optionIndex recoveryOptionIndex: Int, resultHandler handler: @escaping (Bool) -> Void)
        {
            switch self
            {
            case .requiresAlwaysAuthorization:
                let openURL = URL(string: UIApplication.openSettingsURLString)!
                UIApplication.shared.open(openURL, options: [:], completionHandler: handler)
            }
        }
    }
}

// 自分用の注意: このアプリは位置を読み取らず、保存もしない。位置情報の許可は、アプリが裏で動き続けて
// クリップボードの変化に気づくためだけに使っている。これを止めると、自動保存の合図の通知が出なくなる。
class LocationManager: NSObject, ObservableObject
{
    @PublishedPipeline({ removeDuplicatesPipeline($0) })
    var status: Status? = nil
    
    private let locationManager: CLLocationManager
    
    override init()
    {
        self.locationManager = CLLocationManager()
        
        // 自分用の変更: 元は distanceFilter が最大、精度は最も粗い値(Reduced)だった。
        // iOS 16.4 以降は、その設定で大きな移動の検知も併用すると、アプリが裏で一時停止されることがある。
        // Apple の技術者が示した「止められない条件」(距離の絞り込みなし、精度は 100m 以上)に合わせる。
        self.locationManager.distanceFilter = kCLDistanceFilterNone
        self.locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        self.locationManager.pausesLocationUpdatesAutomatically = false
        self.locationManager.allowsBackgroundLocationUpdates = true
        
        super.init()
        
        self.locationManager.delegate = self
    }
    
    func start()
    {
        switch self.status
        {
        case .success: return
        case .failure, nil: break
        }
        
        if CLLocationManager.authorizationStatus() == .notDetermined || CLLocationManager.authorizationStatus() == .authorizedWhenInUse
        {
            self.locationManager.requestAlwaysAuthorization()
            return
        }
        
        self.locationManager.startUpdatingLocation()
        
        // 自分用の追加: 再起動のあとや、iOS に止められたあとは、上の仕組みだけでは自動で起動しない。
        // 大きく移動したときの知らせも受けるようにして、そのとき iOS に裏で起動し直してもらう。
        self.locationManager.startMonitoringSignificantLocationChanges()
    }
    
    func stop()
    {
        self.locationManager.stopUpdatingLocation()
        self.locationManager.stopMonitoringSignificantLocationChanges()
        self.status = nil
    }
}

private extension LocationManager
{
    static func removeDuplicatesPipeline<T: Publisher>(_ publisher: T) -> AnyPublisher<Status?, Never>
    where T.Output == Status?, T.Failure == Never
    {
        return publisher
            .removeDuplicates { (a, b) in
                switch (a, b)
                {
                case (nil, nil), (.success(()), .success(())): return true
                case (.failure(let errorA as NSError), .failure(let errorB as NSError)): return errorA.domain == errorB.domain && errorA.code == errorB.code
                case (nil, _), (.success, _), (.failure, _): return false
                }
            }
            .eraseToAnyPublisher()
    }
}

extension LocationManager: CLLocationManagerDelegate
{
    func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus)
    {
        switch status
        {
        case .notDetermined: break
        case .restricted, .denied, .authorizedWhenInUse: self.status = .failure(Error.requiresAlwaysAuthorization)
        case .authorizedAlways: self.start()
        @unknown default: break
        }
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation])
    {
        self.status = .success(())
    }
    
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Swift.Error)
    {
        if let error = error as? CLError
        {
            guard error.code != .denied else {
                self.status = .failure(Error.requiresAlwaysAuthorization)
                return
            }
        }
        
        self.status = .failure(error)
    }
}
