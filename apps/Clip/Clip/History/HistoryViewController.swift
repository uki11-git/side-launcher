//
//  HistoryViewController.swift
//  Clip
//
//  Created by Riley Testut on 6/10/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit
import MobileCoreServices
import Combine
import CoreLocation
import Contacts

import ClipKit
import Roxas

class HistoryViewController: UITableViewController
{
    private var dataSource: RSTFetchedResultsTableViewPrefetchingDataSource<PasteboardItem, UIImage>!
    
    private let _undoManager = UndoManager()
    
    private var prototypeCell: ClippingTableViewCell!
    private var navigationBarMaskView: UIView!
    private var navigationBarGradientView: GradientView!
    
    private var didAddInitialLayoutConstraints = false
    private var cachedHeights = [NSManagedObjectID: CGFloat]()
    
    private weak var selectedItem: PasteboardItem?
    private var updateTimer: Timer?
    private var fetchLimitSettingObservation: NSKeyValueObservation?
    private var cancellables = Set<AnyCancellable>()
    
    // 自分用の追加: まとめて選んで削除するためのボタン
    private var settingsButtonItem: UIBarButtonItem?
    private lazy var selectButtonItem = UIBarButtonItem(image: UIImage(systemName: "checkmark.circle"), style: .plain, target: self, action: #selector(HistoryViewController.startSelecting))
    private lazy var doneButtonItem = UIBarButtonItem(title: "完了", style: .done, target: self, action: #selector(HistoryViewController.finishSelecting))
    private lazy var deleteButtonItem = UIBarButtonItem(image: UIImage(systemName: "trash"), style: .plain, target: self, action: #selector(HistoryViewController.deleteSelectedItems))
    private lazy var selectAllButtonItem = UIBarButtonItem(title: "すべて選択", style: .plain, target: self, action: #selector(HistoryViewController.selectAllItems))
    
    private lazy var statusAreaTapRecognizer: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(HistoryViewController.handleStatusAreaTap(_:)))
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = self
        return recognizer
    }()
    
    /// 時計や電池を押したときの「一番上まで戻る」の合図を、選択中だけ受け取るための見えない部品。
    /// 一覧がすでに一番上にあると合図が一覧に届かないので、少しだけずらした状態のものを別に置く。
    private lazy var statusTapScrollView: UIScrollView = {
        let scrollView = UIScrollView()
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.scrollsToTop = false
        scrollView.isAccessibilityElement = false
        scrollView.delegate = self
        return scrollView
    }()
    
    private func updateStatusTapScrollView()
    {
        guard let container = self.navigationController?.view else { return }
        
        if self.statusTapScrollView.superview == nil
        {
            container.insertSubview(self.statusTapScrollView, at: 0)
        }
        self.statusTapScrollView.frame = container.bounds
        self.statusTapScrollView.contentSize = CGSize(width: container.bounds.width, height: container.bounds.height + 200)
        self.statusTapScrollView.contentOffset = CGPoint(x: 0, y: 100)
        
        self.statusTapScrollView.scrollsToTop = self.tableView.isEditing
        self.tableView.scrollsToTop = !self.tableView.isEditing
    }
    
    private func debugLog(_ message: String)
    {
        #if targetEnvironment(simulator)
        let url = URL(fileURLWithPath: "/tmp/clip-debug.txt")
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + (ProcessInfo.processInfo.environment["CLIP_TAG"] ?? "-") + " " + message + "\n").write(to: url, atomically: true, encoding: .utf8)
        #endif
    }
    
    private lazy var dateComponentsFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 1
        formatter.allowedUnits = [.second, .minute, .hour, .day]
        return formatter
    }()
    
    override var undoManager: UndoManager? {
        return _undoManager
    }
    
    override var canBecomeFirstResponder: Bool {
        return true
    }
    
    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .darkContent // 背景が明るい色なので、時計や電池は黒で表示する
    }
    
    override func viewDidLoad()
    {
        super.viewDidLoad()
        
        self.subscribe()
        
        self.extendedLayoutIncludesOpaqueBars = true
        
        self.tableView.backgroundView = self.makeGradientView()
        
        self.updateDataSource()
        
        self.tableView.contentInset.top = 8
        self.tableView.estimatedRowHeight = 90 // 0 だと、高さの自動計算が働かない
        
        self.prototypeCell = ClippingTableViewCell.instantiate(with: ClippingTableViewCell.nib!)
        self.tableView.register(ClippingTableViewCell.nib, forCellReuseIdentifier: RSTCellContentGenericCellIdentifier)
        
        DatabaseManager.shared.persistentContainer.viewContext.undoManager = self.undoManager
        
        NotificationCenter.default.addObserver(self, selector: #selector(HistoryViewController.didEnterBackground(_:)), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(HistoryViewController.willEnterForeground(_:)), name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(HistoryViewController.settingsDidChange(_:)), name: SettingsViewController.settingsDidChangeNotification, object: nil)
        
        self.fetchLimitSettingObservation = UserDefaults.shared.observe(\.historyLimit) { [weak self] (defaults, change) in
            self?.updateDataSource()
        }
        
        self.navigationBarGradientView = self.makeGradientView()
        self.navigationBarGradientView.translatesAutoresizingMaskIntoConstraints = false
        
        self.navigationBarMaskView = UIView()
        self.navigationBarMaskView.clipsToBounds = true
        self.navigationBarMaskView.translatesAutoresizingMaskIntoConstraints = false
        self.navigationBarMaskView.addSubview(self.navigationBarGradientView)
        
        if let navigationBar = self.navigationController?.navigationBar
        {
            if #available(iOS 13.0, *)
            {
                let attributes: [NSAttributedString.Key: Any] = [.foregroundColor: UIColor.clipInk]
                navigationBar.tintColor = .clipInk
                
                let standardAppearance = navigationBar.standardAppearance
                standardAppearance.configureWithOpaqueBackground()
                standardAppearance.backgroundColor = .clipLightPink
                standardAppearance.titleTextAttributes = attributes
                standardAppearance.largeTitleTextAttributes = attributes
                standardAppearance.shadowImage = nil
                
                let scrollEdgeAppearance = navigationBar.scrollEdgeAppearance
                scrollEdgeAppearance?.configureWithTransparentBackground()
                scrollEdgeAppearance?.titleTextAttributes = attributes
                scrollEdgeAppearance?.largeTitleTextAttributes = attributes
            }
            else
            {
                navigationBar.shadowImage = UIImage()
                navigationBar.setBackgroundImage(nil, for: .default)
                navigationBar.insertSubview(self.navigationBarMaskView, at: 1)
            }
        }
        
        if let tabBar = self.navigationController?.tabBarController?.tabBar
        {
            let appearance = tabBar.standardAppearance
            tabBar.scrollEdgeAppearance = appearance
        }
        
        self.navigationController?.tabBarItem.image = UIImage(systemName: "list.bullet")
        
        // 自分用の追加: 選択ボタン、まとめて削除、長押しで従来のメニュー
        self.settingsButtonItem = self.navigationItem.rightBarButtonItem
        self.selectButtonItem.accessibilityLabel = "選択"
        self.deleteButtonItem.accessibilityLabel = "選んだものを削除"
        self.tableView.allowsMultipleSelectionDuringEditing = true
        self.tableView.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(HistoryViewController.handleLongPress(_:))))
        self.updateBarButtons()
        
        StatusBarTap.install()
        NotificationCenter.default.addObserver(forName: StatusBarTap.notification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.debugLog("STATUSBARTAP editing=\(self.tableView.isEditing)")
            guard self.tableView.isEditing, self.presentedViewController == nil else { return }
            self.setSelecting(false)
        }
        
        #if targetEnvironment(simulator)
        self.tableView.accessibilityIdentifier = "history"
        #endif
        
        self.startUpdating()
    }
    
    override func viewDidAppear(_ animated: Bool)
    {
        super.viewDidAppear(animated)
        
        self.becomeFirstResponder()
        
        // 自分用の追加: 選択中に、画面右端の時計や電池のあたりを押したら、選択を終える
        if self.statusAreaTapRecognizer.view == nil
        {
            self.view.window?.addGestureRecognizer(self.statusAreaTapRecognizer)
        }
    }
    
    /// 時計や電池が上端にあるとき(開いた縦向きなど)は、iOS から「一番上まで戻る」の合図として届く
    override func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool
    {
        self.debugLog("SCROLLTOTOP helper=\(scrollView === self.statusTapScrollView) editing=\(self.tableView.isEditing)")
        guard self.tableView.isEditing else { return true }
        
        self.setSelecting(false)
        return false
    }
    
    override func viewWillDisappear(_ animated: Bool)
    {
        super.viewWillDisappear(animated)
        
        self.resignFirstResponder()
    }
    
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator)
    {
        super.viewWillTransition(to: size, with: coordinator)
        
        self.cachedHeights.removeAll()
    }
    
    override func viewDidLayoutSubviews()
    {
        super.viewDidLayoutSubviews()
        
        if #available(iOS 13.0, *) {}
        else
        {
            if let navigationBar = self.navigationController?.navigationBar, !self.didAddInitialLayoutConstraints
            {
                self.didAddInitialLayoutConstraints = true
                
                NSLayoutConstraint.activate([self.navigationBarGradientView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
                                             self.navigationBarGradientView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
                                             self.navigationBarGradientView.topAnchor.constraint(equalTo: self.view.topAnchor),
                                             self.navigationBarGradientView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor)])
                
                NSLayoutConstraint.activate([self.navigationBarMaskView.leadingAnchor.constraint(equalTo: navigationBar.leadingAnchor),
                                             self.navigationBarMaskView.trailingAnchor.constraint(equalTo: navigationBar.trailingAnchor),
                                             self.navigationBarMaskView.topAnchor.constraint(equalTo: self.view.topAnchor),
                                             self.navigationBarMaskView.bottomAnchor.constraint(equalTo: navigationBar.bottomAnchor)])
            }
        }
    }
    
    override func prepare(for segue: UIStoryboardSegue, sender: Any?)
    {
        guard segue.identifier == "showSettings" else { return }
        guard let sender = sender as? UIBarButtonItem else { return }
        
        let navigationController = segue.destination as! UINavigationController
        
        let settingsViewController = navigationController.viewControllers[0] as! SettingsViewController
        settingsViewController.view.layoutIfNeeded()
        
        navigationController.preferredContentSize = CGSize(width: 375, height: settingsViewController.tableView.contentSize.height)
        
        navigationController.popoverPresentationController?.delegate = self
        navigationController.popoverPresentationController?.barButtonItem = sender
    }
}

extension HistoryViewController
{
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool
    {
        let supportedActions = [#selector(UIResponderStandardEditActions.copy(_:)), #selector(UIResponderStandardEditActions.delete(_:)), #selector(HistoryViewController._share(_:))]
        
        let isSupported = supportedActions.contains(action)
        return isSupported
    }
    
    @objc override func copy(_ sender: Any?)
    {
        guard let item = self.selectedItem else { return }
        
        UIPasteboard.general.copy(item)
    }
    
    @objc override func delete(_ sender: Any?)
    {
        guard let item = self.selectedItem else { return }
        
        // Use the main view context so we can undo this operation easily.
        // Saving a context can mess with its undo history, so we only save main context when we enter background.
        item.isMarkedForDeletion = true
    }
    
    @objc func _share(_ sender: Any?)
    {
        guard let item = self.selectedItem, let indexPath = self.dataSource.fetchedResultsController.indexPath(forObject: item) else { return }
        
        let cell = self.tableView.cellForRow(at: indexPath)
        
        let activityViewController = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        activityViewController.popoverPresentationController?.sourceItem = cell
        self.present(activityViewController, animated: true, completion: nil)
    }
}

private extension HistoryViewController
{
    func subscribe()
    {
        //TODO: Uncomment once we can tell user to enable location for background execution.
        //ApplicationMonitor.shared.locationManager.$status
        //    .receive(on: RunLoop.main)
        //    .compactMap { $0?.error }
        //    .sink { self.present($0) }
        //    .store(in: &self.cancellables)
    }
    
    func makeDataSource() -> RSTFetchedResultsTableViewPrefetchingDataSource<PasteboardItem, UIImage>
    {
        let fetchRequest = PasteboardItem.historyFetchRequest()
        fetchRequest.returnsObjectsAsFaults = false
        fetchRequest.relationshipKeyPathsForPrefetching = [#keyPath(PasteboardItem.preferredRepresentation)]
        
        let dataSource = RSTFetchedResultsTableViewPrefetchingDataSource<PasteboardItem, UIImage>(fetchRequest: fetchRequest, managedObjectContext: DatabaseManager.shared.persistentContainer.viewContext)
        dataSource.cellConfigurationHandler = { [weak self] (cell, item, indexPath) in
            let cell = cell as! ClippingTableViewCell
            cell.contentLabel.isHidden = false
            cell.contentImageView.isHidden = true
            
            // 自分用の追加: 選択中だけ、左の丸にチェックが入るようにする(背景は灰色にしない)
            cell.selectionStyle = (self?.tableView.isEditing ?? false) ? .default : .none
            if cell.multipleSelectionBackgroundView == nil
            {
                cell.multipleSelectionBackgroundView = UIView()
            }
            
            self?.updateDate(for: cell, item: item)
            
            if let representation = item.preferredRepresentation
            {
                cell.titleLabel.text = representation.type.localizedName
                
                switch representation.type
                {
                case .text:
                    // 自分用の追加: 中身が空や、目に見えない文字だけのときは、何が入っているかを表示する(原因調査用)
                    let string = representation.stringValue ?? ""
                    if string.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.contains(where: { $0.properties.generalCategory != .format && $0.value != 0xFFFC && $0.value != 0xFFFD })
                    {
                        cell.contentLabel.text = string
                    }
                    else
                    {
                        let codes = string.unicodeScalars.prefix(6).map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
                        cell.contentLabel.text = "(表示できる文字なし: \(string.unicodeScalars.count)文字 \(codes))"
                    }
                case .attributedText:
                    // 自分用の追加: 書式付きの文字を表示用に変換できなかったときは、同じ項目の書式なしの文字を出す。
                    // それも無ければ、何が入っているかを表示する(原因調査用)
                    if let string = representation.attributedStringValue?.string, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    {
                        cell.contentLabel.text = string
                    }
                    else if let plain = item.representations.first(where: { $0.type == .text })?.stringValue, !plain.isEmpty
                    {
                        cell.contentLabel.text = plain
                    }
                    else
                    {
                        cell.contentLabel.text = "(書式付きの文字を表示できません: \(representation.uti))"
                    }
                case .url: cell.contentLabel.text = representation.urlValue?.absoluteString
                case .image:
                    cell.contentLabel.isHidden = true
                    cell.contentImageView.isHidden = false
                    cell.contentImageView.isIndicatingActivity = true
                }
            }
            else
            {
                cell.titleLabel.text = NSLocalizedString("Unknown", comment: "")
                cell.contentLabel.isHidden = true
            }
            
            if UserDefaults.shared.showLocationIcon
            {
                cell.locationButton.isHidden = (item.location == nil)
                cell.locationButton.addTarget(self, action: #selector(HistoryViewController.showLocation(_:)), for: .primaryActionTriggered)
            }
            else
            {
                cell.locationButton.isHidden = true
            }
            
            if indexPath.row < UserDefaults.shared.historyLimit.rawValue
            {
                cell.bottomConstraint.isActive = true
            }
            else
            {
                // Make it not active so we can collapse the cell to a height of 0 without auto layout errors.
                cell.bottomConstraint.isActive = false
            }
        }
        
        dataSource.prefetchHandler = { (item, indexPath, completionHandler) in
            guard let representation = item.preferredRepresentation, representation.type == .image else { return nil }
            
            return RSTBlockOperation() { (operation) in
                guard let image = representation.imageValue?.resizing(toFill: CGSize(width: 500, height: 500)) else { return completionHandler(nil, nil) }
                completionHandler(image, nil)
            }
        }
        
        dataSource.prefetchCompletionHandler = { (cell, image, indexPath, error) in
            DispatchQueue.main.async {
                let cell = cell as! ClippingTableViewCell

                if let image = image
                {
                    cell.contentImageView.image = image
                }
                else
                {
                    cell.contentImageView.image = nil
                }

                cell.contentImageView.isIndicatingActivity = false
            }
        }
        
        let placeholderView = RSTPlaceholderView()
        placeholderView.textLabel.text = NSLocalizedString("No Clippings", comment: "")
        placeholderView.textLabel.textColor = .clipInk
        placeholderView.detailTextLabel.text = NSLocalizedString("Items that you've copied to the clipboard will appear here.", comment: "")
        placeholderView.detailTextLabel.textColor = .clipInk
        
        
        let gradientView = self.makeGradientView()
        gradientView.addSubview(placeholderView, pinningEdgesWith: .zero)
        dataSource.placeholderView = gradientView
        
        return dataSource
    }
    
    func makeGradientView() -> GradientView
    {
        let gradientView = GradientView()
        gradientView.colors = [.clipLightPink, .clipTiffany]
        return gradientView
    }
    
    func updateDataSource()
    {
        self.stopUpdating()
        
        self.dataSource = self.makeDataSource()
        self.tableView.dataSource = self.dataSource
        self.tableView.prefetchDataSource = self.dataSource
        self.tableView.reloadData()
        
        self.startUpdating()
    }
    
    func updateDate(for cell: ClippingTableViewCell, item: PasteboardItem)
    {
        if Date().timeIntervalSince(item.date) < 2
        {
            cell.dateLabel.text = NSLocalizedString("now", comment: "")
        }
        else
        {
            cell.dateLabel.text = self.dateComponentsFormatter.string(from: item.date, to: Date())
        }
    }
    
    func showMenu(at indexPath: IndexPath)
    {
        guard let cell = self.tableView.cellForRow(at: indexPath) as? ClippingTableViewCell else { return }
        
        let item = self.dataSource.item(at: indexPath)
        self.selectedItem = item
        
        let targetRect = cell.clippingView.frame
        
        self.becomeFirstResponder()
        
        UIMenuController.shared.setTargetRect(targetRect, in: cell)
        UIMenuController.shared.setMenuVisible(true, animated: true)
    }
    
    @objc func showLocation(_ sender: UIButton)
    {
        let point = self.view.convert(sender.center, from: sender.superview!)
        guard let indexPath = self.tableView.indexPathForRow(at: point) else { return }
        
        let item = self.dataSource.item(at: indexPath)
        guard let location = item.location else { return }
        
        let geocoder = CLGeocoder()
        geocoder.reverseGeocodeLocation(location) { (placemarks, error) in
            DispatchQueue.main.async {
                let title: String
                let message: String?
                
                if let placemarks, let placemark = placemarks.first,
                   let postalAddress = placemark.postalAddress?.mutableCopy() as? CNMutablePostalAddress
                {
                    // The location isn't precise, so don't pretend that it is by showing street address.
                    postalAddress.street = ""
                    postalAddress.subLocality = ""
                    
                    let formatter = CNPostalAddressFormatter()
                    
                    if let sublocality = placemark.subLocality
                    {
                        title = sublocality + "\n" + formatter.string(from: postalAddress)
                    }
                    else
                    {
                        title = formatter.string(from: postalAddress)
                    }

                    message = nil
                }
                else if let error
                {
                    title = NSLocalizedString("Unable to Look Up Location", comment: "")
                    message = error.localizedDescription + "\n\n" + "\(location.coordinate.latitude), \(location.coordinate.longitude)"
                }
                else
                {
                    title = "\(location.coordinate.latitude), \(location.coordinate.longitude)"
                    message = nil
                }
                
                let alertController = UIAlertController(title: title, message: message, preferredStyle: .alert)
                alertController.addAction(.ok)
                self.present(alertController, animated: true)
            }
        }
    }
    
    func startUpdating()
    {
        self.stopUpdating()
        
        self.updateTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] (timer) in
            guard let self = self else { return }
            
            for indexPath in self.tableView.indexPathsForVisibleRows ?? []
            {
                guard let cell = self.tableView.cellForRow(at: indexPath) as? ClippingTableViewCell else { continue }
                
                let item = self.dataSource.item(at: indexPath)
                self.updateDate(for: cell, item: item)
            }
        }
    }
    
    func stopUpdating()
    {
        self.updateTimer?.invalidate()
        self.updateTimer = nil
    }
}

private extension HistoryViewController
{
    func present(_ error: Error)
    {
        let nsError = error as NSError
        
        let alertController = UIAlertController(title: nsError.localizedFailureReason ?? nsError.localizedDescription,
                                                message: nsError.localizedRecoverySuggestion, preferredStyle: .alert)
        
        if let recoverableError = error as? RecoverableError, !recoverableError.recoveryOptions.isEmpty
        {
            alertController.addAction(.cancel)
            
            for (index, title) in zip(0..., recoverableError.recoveryOptions)
            {
                let action = UIAlertAction(title: title, style: .default) { (action) in
                    recoverableError.attemptRecovery(optionIndex: index) { (success) in
                        print("Recovered from error with success:", success)
                    }
                }
                alertController.addAction(action)
            }
        }
        else
        {
            alertController.addAction(.ok)
        }
        
        self.present(alertController, animated: true, completion: nil)
    }
}

private extension HistoryViewController
{
    @objc func didEnterBackground(_ notification: Notification)
    {
        // Save any pending changes to disk.
        if DatabaseManager.shared.persistentContainer.viewContext.hasChanges
        {
            do
            {
                try DatabaseManager.shared.persistentContainer.viewContext.save()
            }
            catch
            {
                print("Failed to save view context.", error)
            }
        }
        
        self.undoManager?.removeAllActions()
        
        self.stopUpdating()
    }
    
    @objc func willEnterForeground(_ notification: Notification)
    {
        self.startUpdating()
        
        // 自分用の追加: アプリが裏にいる間にショートカット経由で保存された分が、
        // 中身が空のまま・低い行の高さのまま・「No Clippings」が重なったまま表示されることがある。
        // 前面に戻るたびに、保存先から読み直して、行の高さも計算し直す。
        DatabaseManager.shared.persistentContainer.viewContext.refreshAllObjects()
        self.cachedHeights.removeAll()
        self.tableView.reloadData()
    }
    
    @objc func settingsDidChange(_ notification: Notification)
    {
        self.tableView.reloadData()
    }
    
    @IBAction func unwindToHistoryViewController(_ segue: UIStoryboardSegue)
    {
    }
}

extension HistoryViewController
{
    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat
    {
        // It's far *far* easier to simply set row height to 0 for cells beyond history limit
        // than to actually limit fetched results to the correct number live (with insertions and deletions).
        guard indexPath.row < UserDefaults.shared.historyLimit.rawValue else { return 0.0 }
        
        // 自分用の変更: 高さの計算を iOS に任せる。
        // 元のコードは、画面の外に置いた見本のセルで高さを測っていた。新しい iOS では、表の中のセルの上下の余白が
        // 見本より広く、行が約1行分低くなって、1行だけの文字がつぶれて見えなくなっていた。
        // 長い文字と画像の上限は ClippingTableViewCell で決めている。
        return UITableView.automaticDimension
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath)
    {
        // 自分用の変更: 押したら、メニューを出さずにすぐコピーする。選択中は、選ぶだけ。
        if tableView.isEditing
        {
            self.updateBarButtons()
            return
        }
        
        self.copyItem(at: indexPath)
    }
    
    override func tableView(_ tableView: UITableView, didDeselectRowAt indexPath: IndexPath)
    {
        if tableView.isEditing
        {
            self.updateBarButtons()
        }
    }
}

// 自分用の追加: 押してコピー、選んでまとめて削除
private extension HistoryViewController
{
    func copyItem(at indexPath: IndexPath)
    {
        let item = self.dataSource.item(at: indexPath)
        UIPasteboard.general.copy(item)
        
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        
        // コピーできたことが分かるように、見出しを1秒だけ差し替えて、行を一瞬うすくする
        guard let cell = self.tableView.cellForRow(at: indexPath) as? ClippingTableViewCell else { return }
        cell.titleLabel.text = "コピーしました"
        cell.clippingView.alpha = 0.5
        UIView.animate(withDuration: 0.35) { cell.clippingView.alpha = 1.0 }
        
        let objectID = item.objectID
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self,
                  let item = try? DatabaseManager.shared.persistentContainer.viewContext.existingObject(with: objectID) as? PasteboardItem,
                  let indexPath = self.dataSource.fetchedResultsController.indexPath(forObject: item),
                  let cell = self.tableView.cellForRow(at: indexPath) as? ClippingTableViewCell
            else { return }
            
            cell.titleLabel.text = item.preferredRepresentation?.type.localizedName ?? NSLocalizedString("Unknown", comment: "")
        }
    }
    
    func updateBarButtons()
    {
        if self.tableView.isEditing
        {
            let count = self.tableView.indexPathsForSelectedRows?.count ?? 0
            self.deleteButtonItem.isEnabled = (count > 0)
            self.navigationItem.rightBarButtonItems = [self.doneButtonItem, self.deleteButtonItem]
            self.navigationItem.leftBarButtonItem = self.selectAllButtonItem
            self.navigationItem.title = (count > 0) ? "\(count)件を選択" : "選択"
        }
        else
        {
            self.navigationItem.rightBarButtonItems = [self.settingsButtonItem, self.selectButtonItem].compactMap { $0 }
            self.navigationItem.leftBarButtonItem = nil
            self.navigationItem.title = "Clip"
        }
    }
    
    func setSelecting(_ selecting: Bool)
    {
        self.tableView.setEditing(selecting, animated: true)
        self.updateStatusTapScrollView()
        self.cachedHeights.removeAll()
        self.tableView.reloadData()
        self.updateBarButtons()
    }
    
    @objc func startSelecting()
    {
        self.setSelecting(true)
    }
    
    @objc func finishSelecting()
    {
        self.setSelecting(false)
    }
    
    @objc func selectAllItems()
    {
        for section in 0 ..< self.tableView.numberOfSections
        {
            for row in 0 ..< self.tableView.numberOfRows(inSection: section)
            {
                self.tableView.selectRow(at: IndexPath(row: row, section: section), animated: false, scrollPosition: .none)
            }
        }
        
        self.updateBarButtons()
    }
    
    @objc func deleteSelectedItems()
    {
        let items = (self.tableView.indexPathsForSelectedRows ?? []).map { self.dataSource.item(at: $0) }
        guard !items.isEmpty else { return }
        
        let alertController = UIAlertController(title: "\(items.count)件を削除しますか?", message: nil, preferredStyle: .alert)
        alertController.addAction(UIAlertAction(title: "キャンセル", style: .cancel))
        alertController.addAction(UIAlertAction(title: "削除", style: .destructive) { [weak self] _ in
            // 1件ずつの削除と同じやり方(削除の印を付ける)。実際に消えるのは、アプリが裏に回ったとき。
            for item in items
            {
                item.isMarkedForDeletion = true
            }
            
            self?.setSelecting(false)
        })
        self.present(alertController, animated: true)
    }
    
    @objc func handleStatusAreaTap(_ gestureRecognizer: UITapGestureRecognizer)
    {
        guard self.tableView.isEditing, self.presentedViewController == nil else { return }
        self.setSelecting(false)
    }
    
    /// 長押しで、これまでのメニュー(Copy・Delete・Share)を出す
    @objc func handleLongPress(_ gestureRecognizer: UILongPressGestureRecognizer)
    {
        guard gestureRecognizer.state == .began, !self.tableView.isEditing else { return }
        
        let point = gestureRecognizer.location(in: self.tableView)
        guard let indexPath = self.tableView.indexPathForRow(at: point) else { return }
        
        self.showMenu(at: indexPath)
    }
}

extension HistoryViewController: UIPopoverPresentationControllerDelegate
{
    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle
    {
        return .none
    }
}

// 自分用の追加: 時計や電池のあたりを押したかどうかの判定
extension HistoryViewController: UIGestureRecognizerDelegate
{
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool
    {
        guard gestureRecognizer === self.statusAreaTapRecognizer else { return true }
        guard self.tableView.isEditing, let window = gestureRecognizer.view else { return false }
        
        // 右端の列があるのは、閉じた状態と、開いた横向き
        let inset = window.safeAreaInsets.right
        let point = touch.location(in: window)
        self.debugLog("TOUCH x=\(Int(point.x)) y=\(Int(point.y)) inset=\(Int(inset)) w=\(Int(window.bounds.width)) view=\(touch.view.map { String(describing: type(of: $0)) } ?? "nil") \(point.x >= window.bounds.width - inset ? "INCOLUMN" : "")")
        guard inset >= 60, point.x >= window.bounds.width - inset, point.y < window.bounds.height * 0.4 else { return false }
        
        // 同じ列に並ぶ「完了」やごみ箱のボタンを押したときは、ボタンの動きを優先する。
        // (ボタンの入れ物が列全体に広がっていることがあるので、ボタンくらいの大きさのものだけを見る)
        var view = touch.view
        while let current = view
        {
            if current is UIControl, current.bounds.height <= 80 { self.debugLog("CONTROL \(type(of: current))"); return false }
            view = current.superview
        }
        return true
    }
}

// 自分用の追加: 時計や電池を押したことを、iOS の内部の合図から受け取る(非公開の仕組み。無くなっていたら何もしない)
private enum StatusBarTap
{
    static let notification = Notification.Name("com.uki11.clip.statusBarTap")
    private static var isInstalled = false
    
    static func install()
    {
        guard !isInstalled else { return }
        isInstalled = true
        
        let selector = NSSelectorFromString("handleTapAction:")
        guard let method = class_getInstanceMethod(UIStatusBarManager.self, selector) else { return }
        
        typealias Function = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Function.self)
        let block: @convention(block) (AnyObject, AnyObject?) -> Void = { (manager, action) in
            NotificationCenter.default.post(name: StatusBarTap.notification, object: nil)
            original(manager, selector, action)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }
}
