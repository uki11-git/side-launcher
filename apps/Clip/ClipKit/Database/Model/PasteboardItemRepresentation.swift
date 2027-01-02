//
//  PasteboardItemRepresentation.swift
//  Clip
//
//  Created by Riley Testut on 6/11/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit
import CoreData
import MobileCoreServices
import UniformTypeIdentifiers

extension PasteboardItemRepresentation
{
    @objc public enum RepresentationType: Int16, CaseIterable
    {
        case text
        case attributedText
        case url
        case image
        
        public var localizedName: String {
            switch self
            {
            case .text: return NSLocalizedString("Text", comment: "")
            case .attributedText: return NSLocalizedString("Text", comment: "")
            case .url: return NSLocalizedString("URL", comment: "")
            case .image: return NSLocalizedString("Image", comment: "")
            }
        }
    }
}

@objc(PasteboardItemRepresentation)
public class PasteboardItemRepresentation: NSManagedObject
{
    /* Properties */
    @NSManaged public private(set) var uti: String
    @NSManaged public private(set) var type: RepresentationType
    
    @NSManaged private var data: Data?
    @NSManaged private var string: String?
    @NSManaged private var url: URL?
    
    /* Relationships */
    @NSManaged public var item: PasteboardItem?
    @NSManaged private var preferringItem: PasteboardItem? // Inverse of PasteboardItem.preferredRepresentation.
    
    private override init(entity: NSEntityDescription, insertInto context: NSManagedObjectContext?)
    {
        super.init(entity: entity, insertInto: context)
    }
    
    private init(uti: String, type: RepresentationType, context: NSManagedObjectContext)
    {
        super.init(entity: PasteboardItemRepresentation.entity(), insertInto: context)
        self.uti = uti
        self.type = type
    }
    
    private convenience init(uti: String, text: String, context: NSManagedObjectContext)
    {
        self.init(uti: uti, type: .text, context: context)
        self.string = text.trimmingTrailingWhitespace()
    }
    
    private convenience init(uti: String, data: Data, type: RepresentationType, context: NSManagedObjectContext)
    {
        self.init(uti: uti, type: type, context: context)
        self.data = data
    }
    
    private convenience init(uti: String, url: URL, context: NSManagedObjectContext)
    {
        self.init(uti: uti, type: .url, context: context)
        self.url = url
    }
    
    public static func representations(for itemProvider: NSItemProvider, in context: NSManagedObjectContext, completionHandler: @escaping ([PasteboardItemRepresentation]) -> Void)
    {
        var representations = [PasteboardItemRepresentation]()
        
        let dispatchGroup = DispatchGroup()
        
        let supportedTextUTIs = [kUTTypeUTF8PlainText, kUTTypePlainText, kUTTypeText]
        if let uti = supportedTextUTIs.first(where: { itemProvider.hasItemConformingToTypeIdentifier($0 as String) }), itemProvider.canLoadObject(ofClass: NSString.self)
        {
            dispatchGroup.enter()
            
            itemProvider.loadObject(ofClass: NSString.self) { (text, error) in
                context.perform {
                    switch Result(text, error)
                    {
                    case .failure(let error): print(error)
                    case .success(let text):
                        let representation = PasteboardItemRepresentation(uti: uti as String, text: text as! String, context: context)
                        representations.append(representation)
                    }
                    
                    dispatchGroup.leave()
                }
            }
        }
        
        // 自分用の変更: ふつうの文字があれば、書式付きの分は保存しない(末尾の改行を確実に取り除くため。書式は残さなくてよい)
        let hasPlainText = itemProvider.hasItemConformingToTypeIdentifier(kUTTypePlainText as String) && itemProvider.canLoadObject(ofClass: NSString.self)
        
        let supportedAttributedTextUTIs = [kUTTypeRTF, kUTTypeHTML, kUTTypeFlatRTFD, kUTTypeRTFD]
        if !hasPlainText, let uti = supportedAttributedTextUTIs.first(where: { itemProvider.hasItemConformingToTypeIdentifier($0 as String) }), itemProvider.canLoadObject(ofClass: NSAttributedString.self)
        {
            dispatchGroup.enter()
            
            itemProvider.loadDataRepresentation(forTypeIdentifier: uti as String) { (data, error) in
                context.perform {
                    switch Result(data, error)
                    {
                    case .failure(let error): print(error)
                    case .success(let data):
                        let isRTF = (uti as String) == (kUTTypeRTF as String)
                        let trimmedData = isRTF ? data.trimmingTrailingWhitespaceInRTF() : data
                        let representation = PasteboardItemRepresentation(uti: uti as String, data: trimmedData, type: .attributedText, context: context)
                        representations.append(representation)
                    }
                    
                    dispatchGroup.leave()
                }
            }
        }
        
        let supportedImageUTIs = [kUTTypePNG, kUTTypeJPEG, kUTTypeImage]
        // 表計算などは、文字と一緒に、その見た目の画像も渡してくる。文字のほうが先に並んでいれば、文字のコピーとして扱う
        let types = itemProvider.registeredTypeIdentifiers
        let textIndex = types.firstIndex(where: { UTType($0)?.conforms(to: .plainText) ?? false }) ?? .max
        let imageIndex = types.firstIndex(where: { UTType($0)?.conforms(to: .image) ?? false }) ?? .max
        
        if !(hasPlainText && textIndex < imageIndex), let supportedUTI = supportedImageUTIs.first(where: { itemProvider.hasItemConformingToTypeIdentifier($0 as String) })
        {
            // 自分用の変更: HEIC などは、大まかな名前(public.image)ではなく、実際の形式の名前で残す(貼り付けられないアプリがあるため)
            let uti = itemProvider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: UTType(supportedUTI as String) ?? .image) ?? false }) ?? (supportedUTI as String)
            
            dispatchGroup.enter()
            
            itemProvider.loadDataRepresentation(forTypeIdentifier: uti) { (data, error) in
                context.perform {
                    switch Result(data, error)
                    {
                    case .failure(let error): print(error)
                    case .success(let data):
                        guard data.count <= UserDefaults.shared.maximumClippingSize else { break }
                        
                        guard let imageUTI = ImageData.typeIdentifier(of: data) else { break } // 画像として読めないもの
                        
                        let representation = PasteboardItemRepresentation(uti: imageUTI, data: data, type: .image, context: context)
                        representations.append(representation)
                    }
                    
                    dispatchGroup.leave()
                }
            }
        }
        
        let supportedURLUTIs = [kUTTypeFileURL, kUTTypeURL]
        if let uti = supportedURLUTIs.first(where: { itemProvider.hasItemConformingToTypeIdentifier($0 as String) }), itemProvider.canLoadObject(ofClass: NSURL.self)
        {
            dispatchGroup.enter()
            
            itemProvider.loadObject(ofClass: NSURL.self) { (url, error) in
                context.perform {
                    switch Result(url, error)
                    {
                    case .failure(let error as NSError) where error.domain == NSItemProvider.errorDomain && error.code == NSItemProvider.ErrorCode.unavailableCoercionError.rawValue:
                        // Ignore, corrupted data.
                        break
                        
                    case .failure(let error): print("Failed to load URL.", error)
                        
                    case .success(let url):
                        let representation = PasteboardItemRepresentation(uti: uti as String, url: url as! URL, context: context)
                        representations.append(representation)
                    }
                    
                    dispatchGroup.leave()
                }
            }
        }
        
        dispatchGroup.notify(queue: .global()) {
            context.perform {
                let sortedRepresentations = representations.sorted(by: { (a, b) -> Bool in
                    guard let indexA = itemProvider.registeredTypeIdentifiers.firstIndex(of: a.uti) else { return false }
                    guard let indexB = itemProvider.registeredTypeIdentifiers.firstIndex(of: b.uti) else { return false }
                    
                    return indexA < indexB
                })
                
                completionHandler(sortedRepresentations)
            }
        }
    }
}

extension PasteboardItemRepresentation
{
    @nonobjc class func fetchRequest() -> NSFetchRequest<PasteboardItemRepresentation>
    {
        return NSFetchRequest<PasteboardItemRepresentation>(entityName: "PasteboardItemRepresentation")
    }
}

public extension PasteboardItemRepresentation
{
    var value: Any? {
        switch self.type
        {
        case .text: return self.stringValue
        case .attributedText: return self.attributedStringValue
        case .url: return self.urlValue
        case .image: return self.imageValue
        }
    }
    
    var pasteboardValue: Any? {
        switch self.type
        {
        case .text: return self.string?.trimmingTrailingWhitespace() // 前の版で保存した分にも効くように、取り出すときにも取り除く
        case .attributedText: return self.data
        case .url: return self.url
        case .image: return self.data
        }
    }
    
    var stringValue: String? {
        switch self.type
        {
        case .text: return self.string?.trimmingTrailingWhitespace()
        case .attributedText: return self.attributedStringValue?.string.trimmingTrailingWhitespace()
        case .url: return self.urlValue?.absoluteString
        case .image: return nil
        }
    }
    
    var imageValue: UIImage? {
        guard let data = self.data, let image = UIImage(data: data) else { return nil }
        return image
    }
    
    var urlValue: URL? {
        return self.url
    }
    
    var dataValue: Data? {
        return self.data
    }
    
    var attributedStringValue: NSAttributedString? {
        let type: NSAttributedString.DocumentType
        
        // 自分用の変更: 種類の判定を、新しい書き方(UTType)に置き換えた。
        // 元の書き方(String を CFString として照合)だと、新しい開発ツールでは当てはまらず、常に nil になることがあるため。
        guard let utType = UTType(self.uti) else { return nil }
        
        if utType.conforms(to: .rtf) { type = .rtf }
        else if utType.conforms(to: .html) { type = .html }
        else if utType.conforms(to: .rtfd) || utType.conforms(to: .flatRTFD) { type = .rtfd }
        else { return nil }
        
        guard let data = self.data ?? self.string?.data(using: .utf8) else { return nil }
        
        let attributedString = try? NSAttributedString(data: data, options: [.documentType : type], documentAttributes: nil)
        return attributedString
    }
}

// 自分用の追加: 末尾の改行と空白を取り除く。文の途中と先頭はそのまま。空白だけの文字は、消えてしまわないように変えない
private extension String
{
    func trimmingTrailingWhitespace() -> String
    {
        // 目に見えない文字(幅のない空白、画像の代わりの文字など)が最後にあると、その手前の改行が残るので、一緒に取り除く
        let removed = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FFFC}\u{200B}\u{2060}\u{FEFF}"))
        let scalars = self.unicodeScalars
        guard let last = scalars.lastIndex(where: { !removed.contains($0) }) else { return self }
        return String(scalars[...last])
    }
}

private extension Data
{
    /// 書式付きの文字(RTF)の、末尾の改行と空白を取り除く。取り除くものがなければ、元のデータのまま返す
    func trimmingTrailingWhitespaceInRTF() -> Data
    {
        guard let text = try? NSAttributedString(data: self, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) else { return self }
        
        let length = (text.string.trimmingTrailingWhitespace() as NSString).length
        guard length > 0, length < text.length else { return self }
        
        let trimmed = text.attributedSubstring(from: NSRange(location: 0, length: length))
        let data = try? trimmed.data(from: NSRange(location: 0, length: length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        return data ?? self
    }
}
