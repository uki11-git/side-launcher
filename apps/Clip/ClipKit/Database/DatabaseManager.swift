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
    /// - Parameter isRecopy: MyClip の中で、履歴の一部をコピーしたとき
    func save(itemProvider: NSItemProvider, copiedAt: Date? = nil, sourceApp: String? = nil, isRecopy: Bool = false, completionHandler: @escaping (Result<Void, Error>) -> Void)
    {
        do
        {
            let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
            PasteboardItemRepresentation.representations(for: itemProvider, in: context) { (representations) in
                do
                {
                    guard let pasteboardItem = PasteboardItem(representations: representations, context: context) else {
                        // 大きすぎる画像などは、次に開いたときに何度も読み直さないように、「中身がない」とは区別する
                        throw itemProvider.hasItemConformingToTypeIdentifier("public.image") ? PasteboardError.unsupportedItem : PasteboardError.noItem
                    }
                    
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
                    var sameItem = previousItem.flatMap { (item) -> PasteboardItem? in
                        // コピーされた時刻より後に保存された項目なら、同じコピーを先に保存したものかもしれない
                        let isSameCopy = copiedAt.map { item.date >= $0 } ?? false
                        return pasteboardItem.hasSameContent(as: item, isSameCopy: isSameCopy) ? item : nil
                    }
                    if sameItem == nil, let copiedAt = copiedAt
                    {
                        // 先にアプリを開いて保存済みの項目が、そのあと別の項目をコピーし直したために、一番上ではなくなっていることがある。
                        // コピーされた時刻より新しい項目も、いくつか比べる
                        fetchRequest.predicate = NSPredicate(format: "%K == NO AND %K >= %@", #keyPath(PasteboardItem.isMarkedForDeletion), #keyPath(PasteboardItem.date), copiedAt as NSDate)
                        fetchRequest.fetchLimit = 10
                        sameItem = try context.fetch(fetchRequest).first(where: { $0 != pasteboardItem && pasteboardItem.hasSameContent(as: $0, isSameCopy: true) })
                    }
                    
                    if let sameItem = sameItem
                    {
                        // 同じ内容をもう一度コピーしたときは、行を増やさずに、時刻(とアプリ名)だけを新しくする
                        if let newDate = isRecopy ? Date() : copiedAt, sameItem == previousItem, sameItem.date < newDate
                        {
                            let oldDate = sameItem.date
                            context.rollback() // 保存するつもりだった新しい項目を取り消す
                            
                            if let name = sourceApp ?? SourceAppStore.name(for: oldDate)
                            {
                                SourceAppStore.set(name, for: newDate)
                            }
                            sameItem.date = newDate
                            context.transactionAuthor = Bundle.main.bundleIdentifier
                            try context.save()
                            SourceAppStore.remove(for: oldDate)
                            
                            let center = CFNotificationCenterGetDarwinNotifyCenter()
                            CFNotificationCenterPostNotification(center, .didChangePasteboard, nil, nil, true)
                            throw PasteboardError.duplicateItem
                        }
                        
                        // アプリを先に開いて保存済みだったときは、そのときに分からなかったアプリ名だけを足す
                        if let sourceApp = sourceApp, SourceAppStore.name(for: sameItem.date) == nil
                        {
                            SourceAppStore.set(sourceApp, for: sameItem.date)
                            DispatchQueue.main.async {
                                NotificationCenter.default.post(name: SourceAppStore.didChangeNotification, object: nil)
                            }
                        }
                        throw PasteboardError.duplicateItem
                    }
                    
                    // 一覧は日時の順に並ぶので、直前の項目より古くなるときは使わない。
                    // ただし、直前の項目が MyClip の中でコピーし直したものなら、それより前のコピーなので、その下に入れる
                    if let copiedAt = copiedAt, copiedAt > (previousItem?.date ?? .distantPast) || previousItem?.date == DatabaseManager.lastRecopyDate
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
                    
                    if isRecopy
                    {
                        DatabaseManager.lastRecopyDate = pasteboardItem.date
                    }
                    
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

// 自分用の追加: MyClip の中でコピーしたものを、一覧の一番上に出す
public extension DatabaseManager
{
    /// 履歴からコピーし直した項目を、一番上へ移す。時刻はコピーし直した時刻にし、コピー元のアプリ名は保つ。
    /// 一覧側の変更(削除の印など)を一緒に保存しないように、裏で別に保存する
    func moveToTop(_ item: PasteboardItem)
    {
        let objectID = item.objectID
        guard !objectID.isTemporaryID else { return }
        
        let context = self.persistentContainer.newBackgroundContext()
        context.perform {
            do
            {
                DatabaseManager.saveLock.lock()
                defer { DatabaseManager.saveLock.unlock() }
                
                guard let item = try context.existingObject(with: objectID) as? PasteboardItem else { return }
                
                // 名前は日時と組で残しているので、新しい日時にも付けてから保存する
                let oldDate = item.date
                let newDate = try self.nextDate(in: context)
                let sourceApp = SourceAppStore.name(for: oldDate)
                if let sourceApp = sourceApp
                {
                    SourceAppStore.set(sourceApp, for: newDate)
                }
                
                item.date = newDate
                context.transactionAuthor = Bundle.main.bundleIdentifier
                
                do
                {
                    try context.save()
                }
                catch
                {
                    SourceAppStore.remove(for: newDate)
                    throw error
                }
                
                DatabaseManager.lastRecopyDate = newDate
                SourceAppStore.remove(for: oldDate)
                
                let center = CFNotificationCenterGetDarwinNotifyCenter()
                CFNotificationCenterPostNotification(center, .didChangePasteboard, nil, nil, true)
            }
            catch
            {
                print("Failed to move pasteboard item to top.", error)
            }
        }
    }
    
    /// 項目の一部だけをコピーしたとき、その一部を新しい項目として一番上に足す。アプリ名は元の項目から引き継ぐ
    func savePart(_ itemProvider: NSItemProvider, of item: PasteboardItem)
    {
        let sourceApp = SourceAppStore.name(for: item.date)
        self.save(itemProvider: itemProvider, sourceApp: sourceApp, isRecopy: true) { _ in }
    }
    
    /// 一番上になる日時。今の時刻が、一番新しい項目より前(時計の補正など)なら、それより少しだけ後にする
    private func nextDate(in context: NSManagedObjectContext) throws -> Date
    {
        let fetchRequest = PasteboardItem.fetchRequest() as NSFetchRequest<PasteboardItem>
        fetchRequest.sortDescriptors = [NSSortDescriptor(keyPath: \PasteboardItem.date, ascending: false)]
        fetchRequest.fetchLimit = 1
        
        let now = Date()
        guard let latest = try context.fetch(fetchRequest).first?.date, latest >= now else { return now }
        return latest.addingTimeInterval(0.001)
    }
}

// 自分用の追加: 直前の項目と同じ内容かどうかの判定
private extension DatabaseManager
{
    static let saveLock = NSLock()
    
    /// MyClip の中で最後にコピーし直した項目の日時。saveLock の中で読み書きする
    static var lastRecopyDate: Date?
}

private extension PasteboardItem
{
    /// 元のコードは、保存した形式(書式なし・書式付き・URL)が全部そろって同じときだけ、同じ内容とみなしていた。
    /// ショートカット経由では書式なしの文字だけが、アプリを開いたときは書式付きも一緒に保存されるので、
    /// 同じコピーが別物と判定されて二重に登録されていた。ここでは、文字そのものが同じなら同じ内容とみなす。
    /// - Parameter isSameCopy: 1回のコピーが2つの経路(ショートカットと、アプリを開いたとき)で届いた可能性があるとき。
    ///   ショートカットが画像を圧縮し直していても、同じ画像とみなす。ふだんは、似た画像を取りこぼさないように、データが同じときだけ同じとみなす
    func hasSameContent(as other: PasteboardItem, isSameCopy: Bool = false) -> Bool
    {
        let data = self.representations.first(where: { $0.type == .image })?.dataValue
        let otherData = other.representations.first(where: { $0.type == .image })?.dataValue
        if data != nil || otherData != nil
        {
            guard let data = data, let otherData = otherData else { return false }
            return data == otherData || (isSameCopy && ImageData.looksSame(data, otherData))
        }
        
        // 見出しの文字が同じでも、リンク先が違えば別の内容
        if let url = self.comparableURL, let otherURL = other.comparableURL, url != otherURL { return false }
        
        if !self.comparableStrings.isDisjoint(with: other.comparableStrings) { return true }
        guard isSameCopy else { return false }
        
        // 同じコピーでも、箇条書きの印や空白は、届き方によって少し変わる。文字と数字だけで比べる
        func letters(_ strings: Set<String>) -> Set<String>
        {
            return Set(strings.map { String($0.filter { $0.isLetter || $0.isNumber }) }.filter { !$0.isEmpty })
        }
        return !letters(self.comparableStrings).isDisjoint(with: letters(other.comparableStrings))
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
    
    private static let lock = NSLock()
    
    static func remove(for date: Date)
    {
        self.lock.lock()
        defer { self.lock.unlock() }
        
        guard var names = UserDefaults.shared.dictionary(forKey: self.key) as? [String: String] else { return }
        guard names.removeValue(forKey: self.itemKey(date)) != nil else { return }
        UserDefaults.shared.set(names, forKey: self.key)
    }
    
    static func set(_ name: String, for date: Date)
    {
        self.lock.lock()
        defer { self.lock.unlock() }
        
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
