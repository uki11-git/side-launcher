//
//  PasteboardItem.swift
//  Clip
//
//  Created by Riley Testut on 6/11/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import CoreData
import MobileCoreServices

private extension PasteboardItemRepresentation.RepresentationType
{
    var priority: Int {
        switch self
        {
        case .attributedText: return 0
        case .text: return 1
        case .url: return 2
        case .image: return 3
        }
    }
}

@objc(PasteboardItem)
public class PasteboardItem: NSManagedObject, Identifiable
{
    /* Properties */
    @NSManaged public internal(set) var date: Date
    @NSManaged public var isMarkedForDeletion: Bool
    
    // 自分用の変更: 位置情報は保存しない。保存先の形を変えずに済むよう項目だけ残し、以前の版が付けた分を消すときにだけ使う。
    @NSManaged private var latitude: NSNumber?
    @NSManaged private var longitude: NSNumber?
    
    /* Relationships */
    @nonobjc public var representations: [PasteboardItemRepresentation] {
        return self._representations.array as! [PasteboardItemRepresentation]
    }
    @NSManaged @objc(representations) private var _representations: NSOrderedSet
    
    @NSManaged public var preferredRepresentation: PasteboardItemRepresentation?
    
    private override init(entity: NSEntityDescription, insertInto context: NSManagedObjectContext?)
    {
        super.init(entity: entity, insertInto: context)
    }
    
    public init?(representations: [PasteboardItemRepresentation], context: NSManagedObjectContext)
    {
        guard !representations.isEmpty else { return nil }
        
        super.init(entity: PasteboardItem.entity(), insertInto: context)
        
        self._representations = NSOrderedSet(array: representations)
        
        let prioritizedRepresentationTypes = PasteboardItemRepresentation.RepresentationType.allCases.sorted { $0.priority > $1.priority }
        for type in prioritizedRepresentationTypes
        {
            guard let representation = representations.first(where: { $0.type == type }) else { continue }
            
            self.preferredRepresentation = representation
            break
        }
    }
    
    override public func awakeFromInsert()
    {
        super.awakeFromInsert()
        
        self.date = Date()
        
        // 保存先の初期値が 0.0 なので、何もしないと「緯度0・経度0」が入る。必ず空にする。
        self.latitude = nil
        self.longitude = nil
    }
}

public extension PasteboardItem
{
    @nonobjc class func fetchRequest() -> NSFetchRequest<PasteboardItem>
    {
        return NSFetchRequest<PasteboardItem>(entityName: "PasteboardItem")
    }
    
    /// 以前の版が履歴に付けた位置情報を、すべて消す
    class func removeAllLocations(in context: NSManagedObjectContext) throws
    {
        let fetchRequest = PasteboardItem.fetchRequest() as NSFetchRequest<PasteboardItem>
        fetchRequest.predicate = NSPredicate(format: "latitude != nil OR longitude != nil")
        
        let items = try context.fetch(fetchRequest)
        guard !items.isEmpty else { return }
        
        for item in items
        {
            item.latitude = nil
            item.longitude = nil
        }
        
        try context.save()
    }
    
    class func historyFetchRequest() -> NSFetchRequest<PasteboardItem>
    {
        let fetchRequest = PasteboardItem.fetchRequest() as NSFetchRequest<PasteboardItem>
        fetchRequest.predicate = NSPredicate(format: "%K == NO", #keyPath(PasteboardItem.isMarkedForDeletion))
        fetchRequest.sortDescriptors = [NSSortDescriptor(keyPath: \PasteboardItem.date, ascending: false)]
        fetchRequest.fetchLimit = UserDefaults.shared.historyLimit.rawValue
        return fetchRequest
    }
}

// SwiftUI
extension PasteboardItem
{
    class func make(item: NSItemProviderWriting, date: Date = Date(), context: NSManagedObjectContext) -> PasteboardItem
    {
        let itemProvider = NSItemProvider(object: item)
        let semaphore = DispatchSemaphore(value: 0)
        
        let childContext = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        var objectID: NSManagedObjectID!
        
        PasteboardItemRepresentation.representations(for: itemProvider, in: childContext) { (representations) in
            let item = PasteboardItem(representations: representations, context: childContext)!
            item.date = date
            
            try! childContext.obtainPermanentIDs(for: [item])
            objectID = item.objectID
            
            try! childContext.save()
            semaphore.signal()
        }
        semaphore.wait()
                
        let pasteboardItem = context.object(with: objectID) as! PasteboardItem
        return pasteboardItem
    }
}
