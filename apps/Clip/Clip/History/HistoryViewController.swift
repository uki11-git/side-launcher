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
    
    // 自分用の追加: 右端の列(ランチャー)と組み合わせるときの状態。LauncherContainerViewController が設定する
    /// true なら、選択・設定・完了などのボタンは重ねた画面のほうで出すので、ここでは出さない
    var usesLauncher = false {
        didSet { if self.isViewLoaded { self.updateBarButtons() } }
    }
    /// 選択中かどうかと、選んだ件数が変わったことを知らせる
    var selectionChanged: ((Bool, Int) -> Void)?
    /// 画面を黒ベースにするか
    var isBlackTheme = false {
        didSet { if self.isViewLoaded, self.isBlackTheme != oldValue { self.applyTheme() } }
    }
    /// 履歴の時刻を、コピーした日時(秒まで)で出すか。false なら「3m」のような、今からどのくらい前か
    var showsCopyDate = true {
        didSet { if self.isViewLoaded, self.showsCopyDate != oldValue { self.tableView.reloadData() } }
    }
    private lazy var copyDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
    private let gradientViews = NSHashTable<GradientView>.weakObjects()
    private weak var placeholderView: RSTPlaceholderView?
    
    private weak var copiedMessageView: UIView?
    private let copyFeedbackGenerator = UINotificationFeedbackGenerator()
    
    // 押してコピーするための受け取り役。行の選択(didSelectRowAt)に任せると、押している間に一覧が更新されたとき
    // (アプリを開いた直後の自動保存など)に、押したことが取り消されてしまう。そこで、一覧そのものでタップを受け取る。
    private var pressedItem: PasteboardItem?
    /// 長押しのメニュー(Copy・Delete・Share)が出ているか。出ている間に外側を押したら、コピーせずにメニューを閉じるだけにする。
    /// メニューは触れた時点で先に消えることがあるので、表示中かどうかを自分で覚えておく
    private var isMenuOpen = false
    private var menuCount = 0
    private var menuShownDate = Date.distantPast
    private lazy var copyTapRecognizer: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(HistoryViewController.handleCopyTap(_:)))
        recognizer.delegate = self
        return recognizer
    }()
    
    private lazy var statusAreaTapRecognizer: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(HistoryViewController.handleStatusAreaTap(_:)))
        // 反応するのは選択を終える場所だけなので、押したことを下の行に伝えない(行の選択が変わるのを防ぐ)
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = self
        return recognizer
    }()
    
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
        // 背景が明るい色のときは、時計や電池を黒で表示する
        return self.isBlackTheme ? .lightContent : .darkContent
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
        
        // 自分用の変更: 保存先(Core Data)に「取り消し」の記録を任せない。
        // 任せると、前面に戻って一覧を読み直すときに、裏で変わった項目の控えを作ろうとして落ちることがあった(ビルド112)。
        // 削除の取り消しは setMarkedForDeletion で自分で記録する。
        DatabaseManager.shared.persistentContainer.viewContext.undoManager = nil
        
        NotificationCenter.default.addObserver(self, selector: #selector(HistoryViewController.didEnterBackground(_:)), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(HistoryViewController.willEnterForeground(_:)), name: UIApplication.willEnterForegroundNotification, object: nil)
        
        NotificationCenter.default.addObserver(self, selector: #selector(HistoryViewController.sourceAppDidChange(_:)), name: SourceAppStore.didChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(HistoryViewController.menuDidHide(_:)), name: UIMenuController.didHideMenuNotification, object: nil)
        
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
                self.applyNavigationBarColors()
            }
            else
            {
                navigationBar.shadowImage = UIImage()
                navigationBar.setBackgroundImage(nil, for: .default)
                navigationBar.insertSubview(self.navigationBarMaskView, at: 1)
            }
        }
        
        // 自分用の追加: 選択ボタン、まとめて削除、長押しで従来のメニュー
        self.settingsButtonItem = self.navigationItem.rightBarButtonItem
        self.selectButtonItem.accessibilityLabel = "選択"
        self.deleteButtonItem.accessibilityLabel = "選んだものを削除"
        self.tableView.allowsMultipleSelectionDuringEditing = true
        self.tableView.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(HistoryViewController.handleLongPress(_:))))
        self.tableView.addGestureRecognizer(self.copyTapRecognizer)
        self.updateBarButtons()
        self.applyTheme()
        
        #if targetEnvironment(simulator)
        self.tableView.accessibilityIdentifier = "history"
        #endif
        
        self.startUpdating()
    }
    
    override func viewDidAppear(_ animated: Bool)
    {
        super.viewDidAppear(animated)
        
        self.becomeFirstResponder()
        
        // 自分用の追加: 選択中に、画面右端の列の空いているところを押したら、選択を終える
        if self.statusAreaTapRecognizer.view == nil
        {
            self.view.window?.addGestureRecognizer(self.statusAreaTapRecognizer)
        }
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
        self.showCopiedMessage()
    }
    
    @objc override func delete(_ sender: Any?)
    {
        guard let item = self.selectedItem else { return }
        
        // 実際に保存するのは、アプリが裏に回ったとき。それまでは取り消せる。
        self.setMarkedForDeletion(true, for: [item])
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
    /// 削除の印を付け外しし、取り消し(端末を振る)とやり直しができるように記録する
    func setMarkedForDeletion(_ isMarked: Bool, for items: [PasteboardItem])
    {
        let items = items.filter { !$0.isDeleted && $0.managedObjectContext != nil }
        guard !items.isEmpty else { return }
        
        for item in items
        {
            item.isMarkedForDeletion = isMarked
        }
        
        self.undoManager?.registerUndo(withTarget: self) { (viewController) in
            viewController.setMarkedForDeletion(!isMarked, for: items)
        }
    }
    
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
            cell.setBlackTheme(self?.isBlackTheme ?? false)
            
            // 自分用の追加: 選択中だけ、左の丸にチェックが入るようにする(背景は灰色にしない)
            cell.selectionStyle = (self?.tableView.isEditing ?? false) ? .default : .none
            if cell.multipleSelectionBackgroundView == nil
            {
                cell.multipleSelectionBackgroundView = UIView()
            }
            
            self?.updateDate(for: cell, item: item)
            
            if let representation = item.preferredRepresentation
            {
                // 自分用の追加: コピーしたときに開いていたアプリが分かれば、種類の横に出す
                let typeName = representation.type.localizedName
                cell.titleLabel.text = SourceAppStore.name(for: item.date).map { "\(typeName)・\(SourceAppName.display($0))" } ?? typeName
                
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
        placeholderView.textLabel.textColor = self.isBlackTheme ? .white : .clipInk
        placeholderView.detailTextLabel.text = NSLocalizedString("Items that you've copied to the clipboard will appear here.", comment: "")
        placeholderView.detailTextLabel.textColor = self.isBlackTheme ? .white : .clipInk
        self.placeholderView = placeholderView
        
        let gradientView = self.makeGradientView()
        gradientView.addSubview(placeholderView, pinningEdgesWith: .zero)
        dataSource.placeholderView = gradientView
        
        return dataSource
    }
    
    func makeGradientView() -> GradientView
    {
        let gradientView = GradientView()
        gradientView.colors = self.backgroundColors
        self.gradientViews.add(gradientView)
        return gradientView
    }
    
    var backgroundColors: [UIColor]
    {
        return self.isBlackTheme ? [.black, .black] : [.clipLightPink, .clipTiffany]
    }
    
    /// 自分用の追加: 画面の色(ティファニーブルーか黒)を、背景・見出し・行に反映する
    func applyTheme()
    {
        for gradientView in self.gradientViews.allObjects
        {
            gradientView.colors = self.backgroundColors
        }
        
        let ink: UIColor = self.isBlackTheme ? .white : .clipInk
        self.placeholderView?.textLabel.textColor = ink
        self.placeholderView?.detailTextLabel.textColor = ink
        
        self.applyNavigationBarColors()
        self.tableView.reloadData()
        self.setNeedsStatusBarAppearanceUpdate()
    }
    
    func applyNavigationBarColors()
    {
        guard let navigationBar = self.navigationController?.navigationBar else { return }
        
        let ink: UIColor = self.isBlackTheme ? .white : .clipInk
        let attributes: [NSAttributedString.Key: Any] = [.foregroundColor: ink]
        navigationBar.tintColor = ink
        
        // 選択中は、見出し(○件を選択)の右にボタンが3つ並ぶので、文字を小さくして場所を空ける
        var largeAttributes = attributes
        if self.usesLauncher, self.tableView.isEditing
        {
            largeAttributes[.font] = UIFont.systemFont(ofSize: 24, weight: .bold)
        }
        
        let standardAppearance = navigationBar.standardAppearance
        standardAppearance.configureWithOpaqueBackground()
        standardAppearance.backgroundColor = self.isBlackTheme ? .black : .clipLightPink
        standardAppearance.titleTextAttributes = attributes
        standardAppearance.largeTitleTextAttributes = largeAttributes
        standardAppearance.shadowImage = nil
        navigationBar.standardAppearance = standardAppearance
        
        if let scrollEdgeAppearance = navigationBar.scrollEdgeAppearance
        {
            scrollEdgeAppearance.configureWithTransparentBackground()
            scrollEdgeAppearance.titleTextAttributes = attributes
            scrollEdgeAppearance.largeTitleTextAttributes = largeAttributes
            navigationBar.scrollEdgeAppearance = scrollEdgeAppearance
        }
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
        if self.showsCopyDate
        {
            // 今年でなければ、年も出す
            let isThisYear = Calendar.current.isDate(item.date, equalTo: Date(), toGranularity: .year)
            self.copyDateFormatter.dateFormat = isThisYear ? "M/d HH:mm:ss" : "yyyy/M/d HH:mm:ss"
            cell.dateLabel.text = self.copyDateFormatter.string(from: item.date)
        }
        else if Date().timeIntervalSince(item.date) < 2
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
        
        self.isMenuOpen = true
        self.menuCount += 1
        self.menuShownDate = Date()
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
    
    @objc func sourceAppDidChange(_ notification: Notification)
    {
        // 選択中に読み直すと、選んだものが外れるので、次に開いたときに任せる
        guard !self.tableView.isEditing else { return }
        self.tableView.reloadData()
    }
    
    @objc func menuDidHide(_ notification: Notification)
    {
        // 外側を押したときは、その押した動きが「押してコピー」に届くまで、少しだけ覚えておく
        // 出した直後に届くのは、前のメニューの分などなので、無視する
        guard Date().timeIntervalSince(self.menuShownDate) > 0.3 else { return }
        let count = self.menuCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self = self, self.menuCount == count, !UIMenuController.shared.isMenuVisible else { return }
            self.isMenuOpen = false
        }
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
        // 自分用の変更: ここでは、選択中に選ぶだけ。押してコピーするのは copyTapRecognizer だけに任せる。
        // (ここでもコピーすると、copyTapRecognizer が受け取らなかったタップ(長押しのメニューを閉じるときなど)でもコピーされてしまう)
        if tableView.isEditing
        {
            self.updateBarButtons()
        }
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
    func copyItem(_ item: PasteboardItem)
    {
        // 初回はクリップボードへの書き込みに時間がかかることがあるので、先に札を出す
        self.showCopiedMessage()
        self.copyFeedbackGenerator.notificationOccurred(.success)
        
        UIPasteboard.general.copy(item)
    }
    
    @objc func handleCopyTap(_ gestureRecognizer: UITapGestureRecognizer)
    {
        guard let item = self.pressedItem else { return }
        self.pressedItem = nil
        
        guard !self.tableView.isEditing, !item.isDeleted, item.managedObjectContext != nil else { return }
        self.copyItem(item)
    }
    
    /// 一覧の中央(右端の時計やボタンの列を除いた範囲の中央)に「コピーしました」の札を1秒ほど出す。自動で消え、出ている間も下の一覧を操作できる。
    func showCopiedMessage()
    {
        guard let container = self.navigationController?.view else { return }
        
        self.copiedMessageView?.removeFromSuperview() // 続けて押したときは、出し直す
        
        let imageView = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold)))
        imageView.tintColor = self.isBlackTheme ? .black : .white
        
        let label = UILabel()
        label.text = "コピーしました"
        label.font = .systemFont(ofSize: 18, weight: .semibold)
        label.textColor = self.isBlackTheme ? .black : .white
        
        let stackView = UIStackView(arrangedSubviews: [imageView, label])
        stackView.axis = .vertical
        stackView.alignment = .center
        stackView.spacing = 10
        stackView.translatesAutoresizingMaskIntoConstraints = false
        
        let messageView = UIView()
        messageView.backgroundColor = self.isBlackTheme ? .clipTiffany : .clipInk
        messageView.layer.cornerRadius = 18
        messageView.isUserInteractionEnabled = false
        messageView.translatesAutoresizingMaskIntoConstraints = false
        messageView.addSubview(stackView)
        container.addSubview(messageView)
        self.copiedMessageView = messageView
        
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: messageView.topAnchor, constant: 22),
            stackView.bottomAnchor.constraint(equalTo: messageView.bottomAnchor, constant: -22),
            stackView.leadingAnchor.constraint(equalTo: messageView.leadingAnchor, constant: 30),
            stackView.trailingAnchor.constraint(equalTo: messageView.trailingAnchor, constant: -30),
            messageView.centerXAnchor.constraint(equalTo: container.safeAreaLayoutGuide.centerXAnchor),
            messageView.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        
        // この後の処理に時間がかかっても札が見えるように、すぐ画面に出す
        container.layoutIfNeeded()
        CATransaction.flush()
        
        UIAccessibility.post(notification: .announcement, argument: "コピーしました")
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak messageView] in
            UIView.animate(withDuration: 0.25, animations: { messageView?.alpha = 0 }) { _ in
                messageView?.removeFromSuperview()
            }
        }
    }
    
    func updateBarButtons()
    {
        if self.tableView.isEditing
        {
            let count = self.tableView.indexPathsForSelectedRows?.count ?? 0
            self.deleteButtonItem.isEnabled = (count > 0)
            self.navigationItem.rightBarButtonItems = self.usesLauncher ? [] : [self.doneButtonItem, self.deleteButtonItem]
            self.navigationItem.leftBarButtonItem = self.usesLauncher ? nil : self.selectAllButtonItem
            self.navigationItem.title = (count > 0) ? "\(count)件を選択" : "選択"
            self.selectionChanged?(true, count)
        }
        else
        {
            self.navigationItem.rightBarButtonItems = self.usesLauncher ? [] : [self.settingsButtonItem, self.selectButtonItem].compactMap { $0 }
            self.navigationItem.leftBarButtonItem = nil
            self.navigationItem.title = "MyClip"
            self.selectionChanged?(false, 0)
        }
    }
    
    func setSelecting(_ selecting: Bool)
    {
        self.tableView.setEditing(selecting, animated: true)
        self.applyNavigationBarColors()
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
            self?.setMarkedForDeletion(true, for: items)
            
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

extension HistoryViewController
{
    /// 右上の「選択」から呼ぶ
    func beginSelecting()
    {
        self.startSelecting()
    }
    
    func selectAllFromLauncher()
    {
        self.selectAllItems()
    }
    
    func deleteSelectedFromLauncher()
    {
        self.deleteSelectedItems()
    }
    
    /// 右上の「完了」と、サイドボタンで呼ばれたときに、選択中なら終える
    func endSelecting()
    {
        guard self.isViewLoaded, self.tableView.isEditing else { return }
        self.finishSelecting()
    }
}

extension HistoryViewController: UIPopoverPresentationControllerDelegate
{
    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle
    {
        return .none
    }
}

// 自分用の追加: 右端の列の空いているところを押したかどうかの判定
extension HistoryViewController: UIGestureRecognizerDelegate
{
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool
    {
        if gestureRecognizer === self.copyTapRecognizer
        {
            self.pressedItem = nil
            
            // 長押しのメニューが出ているときに外側を押したら、メニューを閉じるだけにする
            if self.isMenuOpen
            {
                self.isMenuOpen = false
                UIMenuController.shared.setMenuVisible(false, animated: true)
                // 受け取ったうえで、何もコピーしない(pressedItem が空なので)。ほかの処理にも、このタップを渡さない
                return true
            }
            
            // 選択中と、動いている一覧を止めるために触れたときは、コピーしない
            guard !self.tableView.isEditing, !self.tableView.isDecelerating,
                  let indexPath = self.tableView.indexPathForRow(at: touch.location(in: self.tableView))
            else { return false }
            
            // 指を離すまでに行がずれても、押したときの項目をコピーする
            self.pressedItem = self.dataSource.item(at: indexPath)
            self.copyFeedbackGenerator.prepare()
            return true
        }
        
        guard gestureRecognizer === self.statusAreaTapRecognizer else { return true }
        guard self.tableView.isEditing, let window = gestureRecognizer.view else { return false }
        
        // 右端の列があるのは、閉じた状態、開いた横向き、並べて表示したときの右側。
        // 時計と電池そのものを押すとコントロールセンターが開き、アプリには届かない。
        // 開いた縦向きでは、時計の列はなく、アプリの列のために空けた右端(LauncherLayout.extraRightInset)がその代わりになる。
        // 向きによっては時計の列が左に来るので、左右のどちらにあるかも見る(LauncherLayout の hasRail・trailing と同じ決まり)。
        let insets = window.safeAreaInsets
        let x = touch.location(in: window).x
        if max(insets.left, insets.right) >= 60, insets.left > insets.right
        {
            guard x <= insets.left else { return false }
        }
        else
        {
            let inset = max(insets.right, self.view.safeAreaInsets.right)
            guard inset >= 40, x >= window.bounds.width - inset else { return false }
        }
        
        // 同じ列に並ぶ「完了」やごみ箱などのボタンを押したときは、ボタンの動きを優先する。
        // (ボタンの入れ物が列全体に広がっていることがあるので、ボタンくらいの大きさのものだけを見る)
        var view = touch.view
        while let current = view
        {
            if current is UIControl, current.bounds.height <= 80 { return false }
            view = current.superview
        }
        return true
    }
}
