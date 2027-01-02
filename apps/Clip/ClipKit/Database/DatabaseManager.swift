//
//  DatabaseManager.swift
//  Clip
//
//  Created by Riley Testut on 6/11/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import CoreData

import Roxas

private extension UserDefaults
{
    @NSManaged var previousHistoryToken: Data?
}

public enum PasteboardError: LocalizedError
{
    case unsupportedImageFormat
    case unsupportedItem
    case noItem
    case duplicateItem
    
    public var errorDescription: String? {
        switch self
        {
        case .unsupportedImageFormat: return NSLocalizedString("Unsupported image format.", comment: "")
        case .unsupportedItem: return NSLocalizedString("Unsupported clipboard item.", comment: "")
        case .noItem: return NSLocalizedString("No clipboard item.", comment: "")
        case .duplicateItem: return NSLocalizedString("Duplicate item.", comment: "")
        }
    }
}

private class PersistentContainer: RSTPersistentContainer
{
    override class func defaultDirectoryURL() -> URL
    {
        guard let appGroup = Bundle.main.appGroups.first else { return super.defaultDirectoryURL() }
        
        let sharedDirectoryURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)!
        
        let databaseDirectoryURL = sharedDirectoryURL.appendingPathComponent("Database")
        try? FileManager.default.createDirectory(at: databaseDirectoryURL, withIntermediateDirectories: true, attributes: nil)
        
        print("Database URL:", databaseDirectoryURL)
        return databaseDirectoryURL
    }
}

public class DatabaseManager
{
    public static let shared = DatabaseManager()
    
    public let persistentContainer: RSTPersistentContainer = PersistentContainer(name: "Model", bundle: Bundle(for: DatabaseManager.self))
    
    public private(set) var isStarted = false
    
    private var prepareCompletionHandlers = [(Result<Void, Error>) -> Void]()
    private let dispatchQueue = DispatchQueue(label: "com.uki11.clip.DatabaseManager")
    
    private var previousHistoryToken: NSPersistentHistoryToken? {
        set {
            guard let value = newValue else {
                UserDefaults.shared.previousHistoryToken = nil
                return
            }
            
            let data = try? NSKeyedArchiver.archivedData(withRootObject: value, requiringSecureCoding: true)
            UserDefaults.shared.previousHistoryToken = data
        }
        get {
            guard let data = UserDefaults.shared.previousHistoryToken else { return nil }
            
            let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSPersistentHistoryToken.self, from: data)
            return token
        }
    }
    
    private init()
    {
    }
    
    public func prepare(completionHandler: @escaping (Result<Void, Error>) -> Void)
    {
        func finish(_ result: Result<Void, Error>)
        {
            self.dispatchQueue.async {
                switch result
                {
                case .success: self.isStarted = true
                case .failure: break
                }
                
                self.prepareCompletionHandlers.forEach { $0(result) }
                self.prepareCompletionHandlers.removeAll()
            }
        }
        
        self.dispatchQueue.async {
            self.prepareCompletionHandlers.append(completionHandler)
            guard self.prepareCompletionHandlers.count == 1 else { return }
            
            guard !self.isStarted else { return finish(.success(())) }
            
            self.persistentContainer.persistentStoreDescriptions.first?.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
            
            self.persistentContainer.loadPersistentStores { (description, error) in
                let result = Result(description, error).map { _ in () }
                
                // 自分用の追加: 以前の版が履歴に付けた位置情報を消す。
                // 一覧などが履歴を読み込む前に済ませて、古い内容とぶつからないようにする。
                if error == nil
                {
                    let context = self.persistentContainer.newBackgroundContext()
                    context.performAndWait {
                        do { try PasteboardItem.removeAllLocations(in: context) }
                        catch { print("Failed to remove locations.", error) }
                    }
                }
                
                finish(result)
                
                self.purge()
            }
        }
    }
    
    public func refresh()
    {
        DatabaseManager.shared.persistentContainer.performBackgroundTask { (context) in
            let fetchRequest = NSPersistentHistoryChangeRequest.fetchHistory(after: self.previousHistoryToken)
            
            do
            {
                guard
                    let result = try context.execute(fetchRequest) as? NSPersistentHistoryResult,
                    let transactions = result.result as? [NSPersistentHistoryTransaction]
                else { return }
                
                DispatchQueue.main.async {
                    
                    self.persistentContainer.viewContext.undoManager?.disableUndoRegistration()
                    defer { self.persistentContainer.viewContext.undoManager?.enableUndoRegistration() }
                    
                    for transaction in transactions
                    {
                        self.persistentContainer.viewContext.mergeChanges(fromContextDidSave: transaction.objectIDNotification())
                    }
                    
                    if let token = transactions.last?.token
                    {
                        self.previousHistoryToken = token
                    }
                }
            }
            catch let error as CocoaError where error.code.rawValue == NSPersistentHistoryTokenExpiredError
            {
                self.previousHistoryToken = nil
                self.refresh()
            }
            catch
            {
                print("Failed to fetch change history.", error)
            }
        }
    }
    
    public func purge()
    {
        // In-memory contexts don't support history tracking.
        guard let description = DatabaseManager.shared.persistentContainer.persistentStoreDescriptions.first, description.type != NSInMemoryStoreType else { return }
        
        DatabaseManager.shared.persistentContainer.performBackgroundTask { (context) in
            if let token = self.previousHistoryToken
            {
                let deleteHistoryRequest = NSPersistentHistoryChangeRequest.deleteHistory(before: token)
                
                do { try context.execute(deleteHistoryRequest) }
                catch { print("Failed to delete persistent distory.", error) }
            }
            
            do
            {
                let fetchRequest = PasteboardItem.historyFetchRequest() as! NSFetchRequest<NSManagedObjectID>
                fetchRequest.resultType = .managedObjectIDResultType
                
                let objectIDs = try context.fetch(fetchRequest)
                
                let deletionFetchRequest = PasteboardItem.fetchRequest() as NSFetchRequest<NSFetchRequestResult>
                deletionFetchRequest.predicate = NSPredicate(format: "NOT (SELF IN %@)", objectIDs)
                
                let batchDeleteRequest = NSBatchDeleteRequest(fetchRequest: deletionFetchRequest)
                batchDeleteRequest.resultType = .resultTypeObjectIDs
                
                guard
                    let result = try context.execute(batchDeleteRequest) as? NSBatchDeleteResult,
                    let deletedObjectIDs = result.result as? [NSManagedObjectID]
                else { return }
                
                let changes = [NSDeletedObjectsKey: deletedObjectIDs]
                
                DispatchQueue.main.async {
                    NSManagedObjectContext.mergeChanges(fromRemoteContextSave: changes, into: [DatabaseManager.shared.persistentContainer.viewContext])
                }
            }
            catch
            {
                print("Failed to delete pasteboard items.", error)
            }
        }
    }
}

// 自分用の追加: 同じコピーを何度も読まないための記録。
// ほかのアプリでコピーしたものの中身を読むと、iOS が「○○からペースト」の表示を出す。
// 中身を読まなくても分かる「変わった回数」(changeCount)を覚えておき、変わっていないときは読まない。
public extension DatabaseManager
{
    private static let checkedChangeCountKey = "checkedPasteboardChangeCount"
    private static let checkedBootTimeKey = "checkedPasteboardBootTime"
    private static let checkedDateKey = "checkedPasteboardDate"
    private static let shortcutSaveCountKey = "pasteboardShortcutSaveCount"
    
    /// iPhone が起動した時刻(1970年からの秒)。取れなければ nil
    private static var bootTime: Double? {
        var time = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0 else { return nil }
        return Double(time.tv_sec)
    }
    
    /// 最後に確かめたあと、iPhone が再起動していないか。
    /// changeCount は再起動で数え直しになり、前の数と偶然重なることがあるので、再起動をまたいだ記録は使わない。
    /// 時計の自動補正で起動時刻は少し動くため、30秒までの差は同じ起動とみなす。
    private var isCheckedSinceBoot: Bool {
        guard let current = DatabaseManager.bootTime,
              let saved = UserDefaults.shared.object(forKey: DatabaseManager.checkedBootTimeKey) as? Double
        else { return false }
        return abs(current - saved) < 30
    }
    
    /// 前に確かめてから、ショートカット経由で保存できた回数
    var shortcutSaveCount: Int {
        return UserDefaults.shared.integer(forKey: DatabaseManager.shortcutSaveCountKey)
    }
    
    /// 前に確かめてから、コピーされた回数。分からなければ nil。画面が出ているときだけ正しい
    var changesSinceCheck: Int? {
        guard self.isCheckedSinceBoot,
              let checked = UserDefaults.shared.object(forKey: DatabaseManager.checkedChangeCountKey) as? Int
        else { return nil }
        return UIPasteboard.general.changeCount - checked
    }
    
    /// まだ確かめていないコピーがあるか。画面が出ているときに呼ぶ。
    /// コピーされた回数と、ショートカット経由で保存できた回数が同じなら、全部保存済みとみなす。
    /// 数が合わないときは、取りこぼしを防ぐため、確かめていないものとして扱う。
    var hasUncheckedPasteboard: Bool {
        guard let changes = self.changesSinceCheck else { return true }
        return changes != 0 && changes != self.shortcutSaveCount
    }
    
    /// ショートカット経由で保存できたときに呼ぶ。
    /// 裏にいる間は changeCount を正しく受け取れないようなので、ここでは回数だけを数え、画面を開いたときに突き合わせる。
    /// - Parameter copiedAt: 保存した中身がコピーされた時刻。アプリを開いて確かめ終わった分が、あとから届いたときは数えない
    ///   (数えると、コピーの回数と合わなくなり、次に開いたときに余計に読み直してしまう)
    func didSaveFromShortcut(copiedAt: Date? = nil)
    {
        if let copiedAt = copiedAt,
           let checkedDate = UserDefaults.shared.object(forKey: DatabaseManager.checkedDateKey) as? Date,
           copiedAt <= checkedDate
        {
            return
        }
        
        UserDefaults.shared.set(self.shortcutSaveCount + 1, forKey: DatabaseManager.shortcutSaveCountKey)
    }
    
    func markPasteboardAsChecked(changeCount: Int)
    {
        UserDefaults.shared.set(changeCount, forKey: DatabaseManager.checkedChangeCountKey)
        UserDefaults.shared.set(DatabaseManager.bootTime, forKey: DatabaseManager.checkedBootTimeKey)
        UserDefaults.shared.set(Date(), forKey: DatabaseManager.checkedDateKey)
        UserDefaults.shared.set(0, forKey: DatabaseManager.shortcutSaveCountKey)
    }
}

public extension DatabaseManager
{
    func savePasteboard(completionHandler: @escaping (Result<Void, Error>) -> Void)
    {
        let changeCount = UIPasteboard.general.changeCount
        let finish: (Result<Void, Error>) -> Void = { (result) in
            switch result
            {
            case .success, .failure(PasteboardError.duplicateItem), .failure(PasteboardError.unsupportedItem):
                self.markPasteboardAsChecked(changeCount: changeCount)
            case .failure: break // 読めなかったときは、次の機会にもう一度試す
            }
            completionHandler(result)
        }
        
        do
        {
            guard !UIPasteboard.general.hasColors else {
                throw PasteboardError.unsupportedItem // Accessing UIPasteboard.items causes crash as of iOS 12.3 if it contains a UIColor.
            }
            
            // 自分用の追加: このアプリからコピーしたものは、中身を読まずに見分ける
            guard !UIPasteboard.general.contains(pasteboardTypes: [UTI.clipping]) else { throw PasteboardError.duplicateItem }
            
            print("Did update pasteboard!")
            
            guard let itemProvider = UIPasteboard.general.itemProviders.first else { throw PasteboardError.noItem }
            guard !itemProvider.registeredTypeIdentifiers.contains(UTI.clipping) else { throw PasteboardError.duplicateItem } // Ignore copies that we made from the app.
            
            self.save(itemProvider: itemProvider, completionHandler: finish)
        }
        catch
        {
            finish(.failure(error))
        }
    }
    
    /// Saves the given item as a new clipping.
    /// Used by `savePasteboard` and by the "Save Clipping" shortcut action, which receives its content from Shortcuts instead of reading the pasteboard.
    /// - Parameter copiedAt: コピーされた時刻が分かっているとき。nil なら、保存した時刻を使う
    /// - Parameter sourceApp: コピーしたときに開いていたアプリの名前が分かっているとき
    func save(itemProvider: NSItemProvider, copiedAt: Date? = nil, sourceApp: String? = nil, completionHandler: @escaping (Result<Void, Error>) -> Void)
    {
        do
        {
            let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
            PasteboardItemRepresentation.representations(for: itemProvider, in: context) { (representations) in
                do
                {
                    guard let pasteboardItem = PasteboardItem(representations: representations, context: context) else { throw PasteboardError.noItem }
                    
                    print(pasteboardItem)
                    
                    let fetchRequest = PasteboardItem.fetchRequest() as NSFetchRequest<PasteboardItem>
                    fetchRequest.predicate = NSPredicate(format: "%K == NO", #keyPath(PasteboardItem.isMarkedForDeletion))
                    fetchRequest.sortDescriptors = [NSSortDescriptor(keyPath: \PasteboardItem.date, ascending: false)]
                    fetchRequest.relationshipKeyPathsForPrefetching = ["representations"]
                    fetchRequest.includesPendingChanges = false
                    fetchRequest.fetchLimit = 1
                    
                    // 自分用の追加: ショートカット経由の保存と、アプリを開いたときの保存がほぼ同時に走っても、
                    // 「直前の項目と比べる → 保存する」が1つずつ順番に行われるようにする。
                    DatabaseManager.saveLock.lock()
                    defer { DatabaseManager.saveLock.unlock() }
                    
                    let previousItem = try context.fetch(fetchRequest).first
                    if let previousItem = previousItem
                    {
                        guard !pasteboardItem.hasSameContent(as: previousItem) else {
                            // アプリを先に開いて保存済みだったときは、そのときに分からなかったアプリ名だけを足す
                            if let sourceApp = sourceApp, SourceAppStore.name(for: previousItem.date) == nil
                            {
                                SourceAppStore.set(sourceApp, for: previousItem.date)
                                DispatchQueue.main.async {
                                    NotificationCenter.default.post(name: SourceAppStore.didChangeNotification, object: nil)
                                }
                            }
                            throw PasteboardError.duplicateItem
                        }
                    }
                    
                    // 一覧は日時の順に並ぶので、直前の項目より古くなるときは使わない
                    if let copiedAt = copiedAt, copiedAt > (previousItem?.date ?? .distantPast)
                    {
                        pasteboardItem.date = copiedAt
                    }
                    
                    guard let _ = pasteboardItem.preferredRepresentation else { throw PasteboardError.unsupportedItem }
                    
                    // 保存すると一覧がすぐ更新されるので、その前に残しておく
                    if let sourceApp = sourceApp
                    {
                        SourceAppStore.set(sourceApp, for: pasteboardItem.date)
                    }
                    
                    context.transactionAuthor = Bundle.main.bundleIdentifier
                    try context.save()
                    
                    let center = CFNotificationCenterGetDarwinNotifyCenter()
                    CFNotificationCenterPostNotification(center, .didChangePasteboard, nil, nil, true)
                    
                    DispatchQueue.main.async {
                        completionHandler(.success(()))
                    }
                }
                catch
                {
                    DispatchQueue.main.async {
                        print("Failed to handle pasteboard item.", error)
                        completionHandler(.failure(error))
                    }
                }
            }
        }
        catch
        {
            completionHandler(.failure(error))
        }
    }
}

// 自分用の追加: 直前の項目と同じ内容かどうかの判定
private extension DatabaseManager
{
    static let saveLock = NSLock()
}

private extension PasteboardItem
{
    /// 元のコードは、保存した形式(書式なし・書式付き・URL)が全部そろって同じときだけ、同じ内容とみなしていた。
    /// ショートカット経由では書式なしの文字だけが、アプリを開いたときは書式付きも一緒に保存されるので、
    /// 同じコピーが別物と判定されて二重に登録されていた。ここでは、文字そのものが同じなら同じ内容とみなす。
    func hasSameContent(as other: PasteboardItem) -> Bool
    {
        let hasImage = (self.representations + other.representations).contains { $0.type == .image }
        if hasImage
        {
            // 画像を含むときは、元のコードと同じ比べ方をする
            let values = self.representations.reduce(into: [:], { ($0[$1.type] = $1.value as? NSObject) })
            let otherValues = other.representations.reduce(into: [:], { ($0[$1.type] = $1.value as? NSObject) })
            return values == otherValues
        }
        
        // 見出しの文字が同じでも、リンク先が違えば別の内容
        if let url = self.comparableURL, let otherURL = other.comparableURL, url != otherURL { return false }
        
        return !self.comparableStrings.isDisjoint(with: other.comparableStrings)
    }
    
    private var comparableURL: String? {
        return self.representations.first(where: { $0.type == .url })?.urlValue?.absoluteString
    }
    
    private var comparableStrings: Set<String> {
        var strings = [self.comparableURL, self.representations.first(where: { $0.type == .text })?.stringValue].compactMap { $0 }
        if strings.isEmpty, let attributed = self.representations.first(where: { $0.type == .attributedText })?.stringValue
        {
            strings.append(attributed)
        }
        
        // 改行の種類、前後の空白、目に見えない文字の違いは無視する
        let invisible = CharacterSet(charactersIn: "\u{FFFC}\u{FFFD}\u{200B}\u{2060}\u{FEFF}")
        return Set(strings.map { string in
            let normalized = string.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            return String(String.UnicodeScalarView(normalized.unicodeScalars.filter { !invisible.contains($0) })).trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty })
    }
}

/// 自分用の追加: コピーしたときに開いていたアプリの名前。
/// 履歴の保存先(Core Data)に項目を足すと、今ある履歴の移行が要る。元の部品(Roxas)の移行処理はこのアプリの構成に合わず、
/// 履歴を開けなくなるおそれがあるので、保存先の形は変えずに、項目の日時と組にして別に残す。
public enum SourceAppStore
{
    /// すでに一覧に出ている項目に、あとからアプリ名が付いた
    public static let didChangeNotification = Notification.Name("SourceAppStoreDidChange")
    
    private static let key = "clippingSourceApps"
    private static let limit = 500
    
    private static func itemKey(_ date: Date) -> String
    {
        return String(date.timeIntervalSinceReferenceDate)
    }
    
    public static func name(for date: Date) -> String?
    {
        return (UserDefaults.shared.dictionary(forKey: self.key) as? [String: String])?[self.itemKey(date)]
    }
    
    static func set(_ name: String, for date: Date)
    {
        var names = UserDefaults.shared.dictionary(forKey: self.key) as? [String: String] ?? [:]
        names[self.itemKey(date)] = name
        
        if names.count > self.limit
        {
            let oldKeys = names.keys.sorted { (Double($0) ?? 0) < (Double($1) ?? 0) }.prefix(names.count - self.limit)
            oldKeys.forEach { names[$0] = nil }
        }
        
        UserDefaults.shared.set(names, forKey: self.key)
    }
}
