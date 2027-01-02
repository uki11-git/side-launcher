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
    
    /// 一覧の上に固定で出す「現在のクリップボード」と、その分だけ一覧を下げるための空き
    private let currentView = CurrentClippingView()
    private var currentViewHeight: NSLayoutConstraint!
    private let currentViewSpacer = UIView()
    /// 見出しが縮んでいないときの、見出しの下端。一覧を動かして見出しが縮んでも、上の面は動かさない
    private var expandedTop: CGFloat = 0
    private var layoutSize = CGSize.zero
    
    /// コピーした直後の約1.4秒だけ、上の面と行に「コピーしました」とチェックを出す
    private var copiedItemID: NSManagedObjectID?
    private var copyCount = 0
    /// コピーした直後、一覧の並びが変わるまでの間に、上の面に出しておくもの
    private var pendingCurrent: (itemID: NSManagedObjectID?, content: ClippingContent, app: String?, thumbnail: UIImage?, date: Date)?
    private var isShowingCopied = false
    private var navigationBarMaskView: UIView!
    private var navigationBarGradientView: GradientView!
    
    private var didAddInitialLayoutConstraints = false
    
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
        didSet { if self.isViewLoaded, self.showsCopyDate != oldValue { self.tableView.reloadData(); self.updateCurrentView() } }
    }
    private lazy var copyDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
    private let gradientViews = NSHashTable<GradientView>.weakObjects()
    private weak var placeholderView: RSTPlaceholderView?
    
    private let copyFeedbackGenerator = UINotificationFeedbackGenerator()
    
    // 押してコピーするための受け取り役。行の選択(didSelectRowAt)に任せると、押している間に一覧が更新されたとき
    // (アプリを開いた直後の自動保存など)に、押したことが取り消されてしまう。そこで、一覧そのものでタップを受け取る。
    private var pressedItem: PasteboardItem?
    /// 長押しのメニュー(Copy・Delete・Share)が出ているか。出ている間に外側を押したら、コピーせずにメニューを閉じるだけにする。
    /// メニューは触れた時点で先に消えることがあるので、表示中かどうかを自分で覚えておく
    private var isMenuOpen = false
    private var menuCount = 0
    private var menuShownDate = Date.distantPast
    /// 外側を押してメニューを閉じた時刻。同じ押し方で、抜き出しボタンが動かないようにする
    private var menuClosedDate = Date.distantPast
    /// 「選択」で選んでいる最中か。スワイプで削除ボタンが出ている間も tableView.isEditing は true になることがあるので、分けて覚える
    private var isSelecting = false
    /// 左へスワイプして、削除ボタンが出ているか。出ている間に行を押したら、コピーせずに閉じるだけにする
    private var isSwipeOpen = false
    private var swipeClosedDate = Date.distantPast
    /// この距離まで左へ引いて離すと、削除ボタンを押さなくても削除する。
    /// iOS 標準の「最後まで引くと実行」は行の幅に比例し、開いた横向きでは引く量が多すぎるので、幅に関係なく決める
    private static let swipeDeleteDistance: CGFloat = 130
    private var swipedItem: PasteboardItem?
    private var isPastSwipeDistance = false
    private let swipeFeedbackGenerator = UIImpactFeedbackGenerator(style: .medium)
    private lazy var swipeDistanceRecognizer: UIPanGestureRecognizer = {
        let recognizer = UIPanGestureRecognizer(target: self, action: #selector(HistoryViewController.handleSwipeDistance(_:)))
        // 距離を見るだけ。一覧のスクロールや、標準のスワイプの邪魔をしない
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = self
        return recognizer
    }()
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
        
        self.tableView.estimatedRowHeight = 57 // 0 だと、高さの自動計算が働かない
        
        self.tableView.register(ClippingTableViewCell.self, forCellReuseIdentifier: RSTCellContentGenericCellIdentifier)
        
        // 自分用の変更: 保存先(Core Data)に「取り消し」の記録を任せない。
        // 任せると、前面に戻って一覧を読み直すときに、裏で変わった項目の控えを作ろうとして落ちることがあった(ビルド112)。
        // 削除の取り消しは setMarkedForDeletion で自分で記録する。
        DatabaseManager.shared.persistentContainer.viewContext.undoManager = nil
        
        self.addCurrentView()
        NotificationCenter.default.addObserver(self, selector: #selector(HistoryViewController.historyDidChange(_:)), name: .NSManagedObjectContextObjectsDidChange, object: DatabaseManager.shared.persistentContainer.viewContext)
        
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
        self.tableView.addGestureRecognizer(self.swipeDistanceRecognizer)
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
        
        // 向きを変え終わって、余白の値が決まってから、上の面の位置を計算し直す
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self = self else { return }
            self.layoutSize = .zero
            self.view.setNeedsLayout()
        }
    }
    
    override func viewDidLayoutSubviews()
    {
        super.viewDidLayoutSubviews()
        
        self.layoutCurrentView()
        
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
        
        self.copyItem(item)
    }
    
    @objc override func delete(_ sender: Any?)
    {
        guard let item = self.selectedItem else { return }
        
        self.removeItems([item])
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
    
    /// 行の中身を先に消してから、残りの行を詰める。
    /// 実際に保存するのは、アプリが裏に回ったとき。それまでは、端末を振れば取り消せる
    func removeItems(_ items: [PasteboardItem], completionHandler: (() -> Void)? = nil)
    {
        let itemIDs = Set(items.map { AnyHashable($0.objectID) })
        let cells = self.tableView.visibleCells.compactMap { $0 as? ClippingTableViewCell }.filter { $0.itemID.map { itemIDs.contains($0) } ?? false }
        
        self.tableView.isUserInteractionEnabled = false
        UIView.animate(withDuration: cells.isEmpty ? 0 : 0.18, animations: {
            cells.forEach { $0.hideContents() }
        }, completion: { [weak self] _ in
            guard let self = self else { return }
            
            CATransaction.begin()
            CATransaction.setCompletionBlock {
                self.tableView.isUserInteractionEnabled = true
                completionHandler?()
            }
            self.setMarkedForDeletion(true, for: items.filter { !$0.isMarkedForDeletion })
            DatabaseManager.shared.persistentContainer.viewContext.processPendingChanges() // ここで一覧から行が消える
            CATransaction.commit()
        })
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
            guard let self = self else { return }
            self.configure(cell as! ClippingTableViewCell, item: item)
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
    
    var theme: ClippingTheme
    {
        return self.isBlackTheme ? .dark : .light
    }
    
    var backgroundColors: [UIColor]
    {
        return self.isBlackTheme ? [.black, .black] : [self.theme.background, self.theme.background]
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
        self.updateCurrentView()
        self.setNeedsStatusBarAppearanceUpdate()
    }
    
    func applyNavigationBarColors()
    {
        guard let navigationBar = self.navigationController?.navigationBar else { return }
        
        let ink: UIColor = self.isBlackTheme ? .white : .clipInk
        let attributes: [NSAttributedString.Key: Any] = [.foregroundColor: ink]
        navigationBar.tintColor = ink
        
        let standardAppearance = navigationBar.standardAppearance
        standardAppearance.configureWithOpaqueBackground()
        standardAppearance.backgroundColor = self.theme.background
        standardAppearance.titleTextAttributes = attributes
        standardAppearance.largeTitleTextAttributes = attributes
        standardAppearance.shadowImage = nil
        navigationBar.standardAppearance = standardAppearance
        
        if let scrollEdgeAppearance = navigationBar.scrollEdgeAppearance
        {
            scrollEdgeAppearance.configureWithTransparentBackground()
            scrollEdgeAppearance.titleTextAttributes = attributes
            scrollEdgeAppearance.largeTitleTextAttributes = attributes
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
        self.updateCurrentView()
        
        self.startUpdating()
    }
    
    /// 右に出す時刻。今日なら時刻だけ、それより前は日付も、今年でなければ年も出す
    func dateText(for date: Date) -> String?
    {
        if self.showsCopyDate
        {
            let calendar = Calendar.current
            if calendar.isDateInToday(date)
            {
                self.copyDateFormatter.dateFormat = "HH:mm:ss"
            }
            else
            {
                let isThisYear = calendar.isDate(date, equalTo: Date(), toGranularity: .year)
                self.copyDateFormatter.dateFormat = isThisYear ? "M/d HH:mm:ss" : "yyyy/M/d HH:mm:ss"
            }
            return self.copyDateFormatter.string(from: date)
        }
        
        if Date().timeIntervalSince(date) < 2 { return NSLocalizedString("now", comment: "") }
        return self.dateComponentsFormatter.string(from: date, to: Date())
    }
    
    func sourceApp(for item: PasteboardItem) -> String?
    {
        // MyClip の中でコピーしたものは、ショートカットからは届かない。「MyClip」になるのは、コピーした直後に
        // MyClip へ切り替えて、切り替えた先を取ってしまったときだけなので、間違った名前は出さない
        guard let name = SourceAppStore.name(for: item.date), name != "MyClip", name != Bundle.main.bundleIdentifier else { return nil }
        return SourceAppName.display(name)
    }
    
    func configure(_ cell: ClippingTableViewCell, item: PasteboardItem)
    {
        let content = ClippingContent.content(for: item)
        let itemID = item.objectID
        let thumbnail = content.kind == .image ? ClippingThumbnails.cached(for: item) : nil
        
        cell.configure(itemID: itemID, content: content, thumbnail: thumbnail, date: self.dateText(for: item.date), app: self.sourceApp(for: item),
                       isCopied: self.copiedItemID == itemID, isSelecting: self.isSelecting, theme: self.theme) { [weak self, weak item] (part) in
            guard let self = self, let item = item else { return false }
            return self.copyPart(part, of: item)
        }
        
        if content.kind == .image, thumbnail == nil
        {
            ClippingThumbnails.load(for: item) { [weak cell] (image) in
                guard let cell = cell, cell.itemID == AnyHashable(itemID) else { return }
                cell.setThumbnail(image)
            }
        }
    }
    
    func showMenu(at indexPath: IndexPath)
    {
        guard let cell = self.tableView.cellForRow(at: indexPath) as? ClippingTableViewCell else { return }
        
        let item = self.dataSource.item(at: indexPath)
        self.selectedItem = item
        
        let targetRect = cell.contentView.frame
        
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
                cell.setDate(self.dateText(for: item.date))
            }
            
            if let date = self.currentDate
            {
                self.currentView.setDate(self.dateText(for: date))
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
        self.updateCurrentView()
        guard !self.tableView.isEditing else { return }
        self.tableView.reloadData()
    }
    
    @objc func historyDidChange(_ notification: Notification)
    {
        // 一覧の並びが変わり終わってから、上の面に反映する
        DispatchQueue.main.async { [weak self] in
            self?.updateCurrentView()
        }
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
        self.tableView.reloadData()
        self.updateCurrentView()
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
    
    // 自分用の追加: 左へスワイプして削除。最後まで引くと、そのまま削除する
    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration?
    {
        guard !self.isSelecting, let item = self.item(at: indexPath) else { return nil }
        
        let action = UIContextualAction(style: .destructive, title: "削除") { [weak self] (_, _, completionHandler) in
            guard let self = self else { return completionHandler(false) }
            // 行は指で左へ引かれていて重ならないので、中身を先に消さずに、そのまま外す
            guard !item.isMarkedForDeletion else { return completionHandler(true) }
            self.setMarkedForDeletion(true, for: [item])
            DatabaseManager.shared.persistentContainer.viewContext.processPendingChanges()
            completionHandler(true)
        }
        action.image = UIImage(systemName: "trash")
        
        let configuration = UISwipeActionsConfiguration(actions: [action])
        configuration.performsFirstActionWithFullSwipe = true
        return configuration
    }
    
    override func tableView(_ tableView: UITableView, willBeginEditingRowAt indexPath: IndexPath)
    {
        self.isSwipeOpen = true
    }
    
    override func tableView(_ tableView: UITableView, didEndEditingRowAt indexPath: IndexPath?)
    {
        self.isSwipeOpen = false
        self.swipeClosedDate = Date()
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
        // 初回はクリップボードへの書き込みに時間がかかることがあるので、先に画面へ出す
        self.showCopied(itemID: item.objectID, content: ClippingContent.content(for: item), app: self.sourceApp(for: item), thumbnail: ClippingThumbnails.cached(for: item))
        
        UIPasteboard.general.copy(item)
        DatabaseManager.shared.moveToTop(item)
    }
    
    /// 文章の中の一部だけをコピーする。元の文章は動かさず、その一部を新しい行として一番上に足す
    /// - Returns: コピーしたら true
    func copyPart(_ part: ClippingContent.Part, of item: PasteboardItem) -> Bool
    {
        // 長押しのメニューが出ているときは、メニューを閉じるだけにする
        if self.isMenuOpen
        {
            self.isMenuOpen = false
            UIMenuController.shared.setMenuVisible(false, animated: true)
            return false
        }
        guard Date().timeIntervalSince(self.menuClosedDate) > 0.6 else { return false }
        guard !self.isSwipeOpen, Date().timeIntervalSince(self.swipeClosedDate) > 0.3 else { return false }
        guard !self.tableView.isEditing, !item.isDeleted, item.managedObjectContext != nil else { return false }
        
        self.showCopied(itemID: nil, content: ClippingContent.text(part.text), app: self.sourceApp(for: item), thumbnail: nil)
        
        var url: URL?
        if part.kind == .link, let partURL = URL(string: part.text), ["http", "https"].contains(partURL.scheme?.lowercased() ?? "")
        {
            url = partURL
        }
        UIPasteboard.general.copyPart(part.text, url: url)
        
        let itemProvider = url.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider(object: part.text as NSString)
        DatabaseManager.shared.savePart(itemProvider, of: item)
        return true
    }
    
    @objc func handleCopyTap(_ gestureRecognizer: UITapGestureRecognizer)
    {
        guard let item = self.pressedItem else { return }
        self.pressedItem = nil
        
        guard !self.tableView.isEditing, !item.isDeleted, item.managedObjectContext != nil else { return }
        self.copyItem(item)
    }
    
    /// コピーしたことを、上の面のラベルとアイコン、行のチェックで約1.4秒知らせる
    func showCopied(itemID: NSManagedObjectID?, content: ClippingContent, app: String?, thumbnail: UIImage?)
    {
        self.copyFeedbackGenerator.notificationOccurred(.success)
        
        self.copyCount += 1
        let count = self.copyCount
        self.copiedItemID = itemID
        self.isShowingCopied = true
        self.pendingCurrent = (itemID, content, app, thumbnail, Date())
        self.updateCurrentView()
        self.updateCopiedMarks()
        
        // この後の処理に時間がかかっても見えるように、すぐ画面に出す
        self.currentView.layoutIfNeeded()
        CATransaction.flush()
        
        UIAccessibility.post(notification: .announcement, argument: "コピーしました")
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            guard let self = self, self.copyCount == count else { return } // 続けて押したときは、後の分に任せる
            self.copiedItemID = nil
            self.isShowingCopied = false
            self.pendingCurrent = nil
            self.updateCurrentView()
            self.updateCopiedMarks()
        }
    }
    
    func updateCopiedMarks()
    {
        for case let cell as ClippingTableViewCell in self.tableView.visibleCells
        {
            guard let indexPath = self.tableView.indexPath(for: cell), let item = self.item(at: indexPath) else { continue }
            cell.setCopied(self.copiedItemID == item.objectID, kind: ClippingContent.content(for: item).kind, theme: self.theme)
        }
    }
    
    /// 一覧の並びが変わっている途中でも、範囲の外を読まないようにする
    func item(at indexPath: IndexPath) -> PasteboardItem?
    {
        guard let items = self.dataSource.fetchedResultsController.fetchedObjects, items.indices.contains(indexPath.row) else { return nil }
        return items[indexPath.row]
    }
    
    // MARK: 現在のクリップボード
    
    var currentDate: Date?
    {
        return self.pendingCurrent?.date ?? self.latestItem?.date
    }
    
    /// 一番新しい項目
    var latestItem: PasteboardItem?
    {
        return self.dataSource?.fetchedResultsController.fetchedObjects?.first(where: { !$0.isMarkedForDeletion && !$0.isDeleted })
    }
    
    func addCurrentView()
    {
        // 一覧と一緒に動かないように、表の枠のほうに合わせて置く
        self.currentView.translatesAutoresizingMaskIntoConstraints = false
        self.currentView.layer.zPosition = 10
        self.currentView.isHidden = true
        self.tableView.addSubview(self.currentView)
        
        self.currentViewHeight = self.currentView.heightAnchor.constraint(equalToConstant: 152)
        NSLayoutConstraint.activate([
            self.currentView.topAnchor.constraint(equalTo: self.tableView.frameLayoutGuide.topAnchor),
            self.currentView.leadingAnchor.constraint(equalTo: self.tableView.frameLayoutGuide.leadingAnchor),
            self.currentView.trailingAnchor.constraint(equalTo: self.tableView.frameLayoutGuide.trailingAnchor),
            self.currentViewHeight
        ])
    }
    
    /// 上の面の位置を、見出しと右上のボタンのすぐ下に合わせ、一覧をその下から始める
    func layoutCurrentView()
    {
        let size = self.view.bounds.size
        let top = self.view.safeAreaInsets.top
        // ランチャーと重ねるときは標準の見出しを使わないので、余白は動かない。いつも今の値に合わせる。
        // 標準の見出しを使うときは、向きを変えている途中に、前の向きの余白がまだ残っていることがある。一番大きい値を覚えたままにすると、
        // 上の面が下がりすぎて、一番上の行が隠れてしまう。そこで、一覧が一番上にあるときは、いつも今の値に合わせ直す。
        // 下へ動かしているときに小さくなるのは、見出しが縮んだだけなので、合わせない
        let isAtTop = self.tableView.contentOffset.y <= 1 - self.tableView.adjustedContentInset.top
        if self.usesLauncher || size != self.layoutSize || isAtTop || top > self.expandedTop
        {
            self.layoutSize = size
            self.expandedTop = top
        }
        
        // 右上のボタンは、見出しが縮んでも動かないので、必ずその下に置く
        let container: UIView = self.navigationController?.parent?.view ?? self.tableView
        let headerBottom = LauncherLayout(size: container.bounds.size, insets: container.safeAreaInsets).headerBottom
        let height = max(self.expandedTop + 2, headerBottom) + CurrentClippingView.height + CurrentClippingView.spacing
        
        if self.currentViewHeight.constant != height
        {
            self.currentViewHeight.constant = height
        }
        self.currentView.setSideInsets(self.view.safeAreaInsets)
        
        let spacing = max(0, height - self.expandedTop)
        if self.tableView.tableHeaderView == nil || abs(self.currentViewSpacer.frame.height - spacing) > 0.5
        {
            self.currentViewSpacer.isUserInteractionEnabled = false
            self.currentViewSpacer.frame = CGRect(x: 0, y: 0, width: size.width, height: spacing)
            self.tableView.tableHeaderView = self.currentViewSpacer // 高さを変えたときは、入れ直さないと反映されない
        }
        
        // 右端のスクロールの印が、見出しや上の面の横に出ないように、一覧の始まりに合わせる
        if abs(self.tableView.verticalScrollIndicatorInsets.top - spacing) > 0.5
        {
            self.tableView.verticalScrollIndicatorInsets.top = spacing
        }
        
        // 表はあとから行を足すので、上の面の手前に来た行があれば、順番を直す(下に隠れた行のボタンを押さないように)
        let subviews = self.tableView.subviews
        if let index = subviews.firstIndex(of: self.currentView), subviews[(index + 1)...].contains(where: { $0 is UITableViewCell })
        {
            self.tableView.bringSubviewToFront(self.currentView)
        }
        
        // 一覧を初めて読み込んだあとに、上の面も出す
        if self.currentView.isHidden, self.latestItem != nil
        {
            self.updateCurrentView()
        }
    }
    
    func updateCurrentView()
    {
        guard self.isViewLoaded else { return }
        
        if let pending = self.pendingCurrent
        {
            self.currentView.isHidden = false
            self.currentView.configure(itemID: pending.itemID.map { AnyHashable($0) } ?? AnyHashable(self.copyCount), content: pending.content, thumbnail: pending.thumbnail,
                                       date: self.dateText(for: pending.date), app: pending.app, isCopied: self.isShowingCopied, theme: self.theme)
            return
        }
        
        guard let item = self.latestItem else
        {
            self.currentView.isHidden = true
            return
        }
        
        let content = ClippingContent.content(for: item)
        let itemID = AnyHashable(item.objectID)
        let thumbnail = content.kind == .image ? ClippingThumbnails.cached(for: item) : nil
        self.currentView.isHidden = false
        self.currentView.configure(itemID: itemID, content: content, thumbnail: thumbnail, date: self.dateText(for: item.date), app: self.sourceApp(for: item),
                                   isCopied: false, theme: self.theme)
        
        if content.kind == .image, thumbnail == nil
        {
            ClippingThumbnails.load(for: item) { [weak self] (image) in
                guard let self = self, self.currentView.itemID == itemID else { return }
                self.currentView.setThumbnail(image)
            }
        }
    }
    
    func updateBarButtons()
    {
        if self.isSelecting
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
        self.isSelecting = selecting
        self.tableView.setEditing(selecting, animated: true)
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
            // 選択を終えると一覧を読み直すので、行が詰まり終わってからにする(途中で読み直すと、表示が乱れる)
            self?.removeItems(items) {
                self?.setSelecting(false)
            }
        })
        self.present(alertController, animated: true)
    }
    
    @objc func handleSwipeDistance(_ gestureRecognizer: UIPanGestureRecognizer)
    {
        let translation = gestureRecognizer.translation(in: self.tableView)
        
        switch gestureRecognizer.state
        {
        case .began:
            let location = gestureRecognizer.location(in: self.tableView)
            let start = CGPoint(x: location.x - translation.x, y: location.y - translation.y)
            self.swipedItem = self.tableView.indexPathForRow(at: start).flatMap { self.item(at: $0) }
            self.isPastSwipeDistance = false
            self.swipeFeedbackGenerator.prepare()
            
        case .changed:
            // 離せば削除される所まで来たこと(と、戻したこと)を、振動で知らせる
            let isPast = self.isSwipeOpen && -translation.x >= HistoryViewController.swipeDeleteDistance
            if isPast != self.isPastSwipeDistance
            {
                self.isPastSwipeDistance = isPast
                self.swipeFeedbackGenerator.impactOccurred()
            }
            
        case .ended:
            let isPast = -translation.x >= HistoryViewController.swipeDeleteDistance
            guard isPast, let item = self.swipedItem else { break }
            self.swipedItem = nil
            
            // 標準の「最後まで引くと実行」が先に動いたときは、二重に削除しないように、その後で確かめる
            DispatchQueue.main.async {
                guard self.isSwipeOpen, !self.isSelecting, !item.isDeleted, item.managedObjectContext != nil, !item.isMarkedForDeletion else { return }
                self.removeItems([item])
            }
            
        case .cancelled, .failed: self.swipedItem = nil
        default: break
        }
    }
    
    @objc func handleStatusAreaTap(_ gestureRecognizer: UITapGestureRecognizer)
    {
        guard self.isSelecting, self.presentedViewController == nil else { return }
        self.setSelecting(false)
    }
    
    /// 長押しで、これまでのメニュー(Copy・Delete・Share)を出す
    @objc func handleLongPress(_ gestureRecognizer: UILongPressGestureRecognizer)
    {
        guard gestureRecognizer.state == .began, !self.tableView.isEditing, !self.isInCurrentView(gestureRecognizer.location(in: self.currentView)) else { return }
        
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
        guard self.isViewLoaded, self.isSelecting else { return }
        self.finishSelecting()
    }
}

private extension HistoryViewController
{
    /// 上の面の下に隠れている行に、押したことを渡さないための判定
    func isInCurrentView(_ point: CGPoint) -> Bool
    {
        return !self.currentView.isHidden && self.currentView.bounds.contains(point)
    }
    
    func isInButton(_ view: UIView?) -> Bool
    {
        var view = view
        while let current = view, current !== self.tableView
        {
            if current is UIControl { return true }
            view = current.superview
        }
        return false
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
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool
    {
        return gestureRecognizer === self.swipeDistanceRecognizer
    }
    
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool
    {
        guard gestureRecognizer === self.swipeDistanceRecognizer else { return true }
        
        // 左へ引いたときだけ。上の面の上では受け取らない
        let velocity = self.swipeDistanceRecognizer.velocity(in: self.tableView)
        return !self.isSelecting && velocity.x < 0 && abs(velocity.x) > abs(velocity.y)
            && !self.isInCurrentView(gestureRecognizer.location(in: self.currentView))
    }
    
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool
    {
        if gestureRecognizer === self.copyTapRecognizer
        {
            self.pressedItem = nil
            
            // 長押しのメニューが出ているときに外側を押したら、メニューを閉じるだけにする
            if self.isMenuOpen
            {
                self.isMenuOpen = false
                self.menuClosedDate = Date()
                UIMenuController.shared.setMenuVisible(false, animated: true)
                // 受け取ったうえで、何もコピーしない(pressedItem が空なので)。ほかの処理にも、このタップを渡さない
                return true
            }
            
            // 削除ボタンが出ているときは、閉じるだけにする
            guard !self.isSwipeOpen, Date().timeIntervalSince(self.swipeClosedDate) > 0.3 else { return false }
            
            // 上の面と、抜き出しボタンを押したときは、行全体をコピーしない
            guard !self.isInCurrentView(touch.location(in: self.currentView)), !self.isInButton(touch.view) else { return false }
            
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
        guard self.isSelecting, let window = gestureRecognizer.view else { return false }
        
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
