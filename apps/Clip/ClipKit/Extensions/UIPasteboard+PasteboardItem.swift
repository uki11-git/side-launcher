//
//  UIPasteboard+PasteboardItem.swift
//  ClipKit
//
//  Created by Riley Testut on 5/26/20.
//  Copyright © 2020 Riley Testut. All rights reserved.
//

import UIKit

public extension UIPasteboard
{
    func copy(_ pasteboardItem: PasteboardItem)
    {
        var representations = pasteboardItem.pasteboardValues
        representations[UTI.clipping] = [String: Any]()
        
        self.setItems([representations], options: [:])
    }
    
    /// 履歴の一部だけをコピーする。MyClip の中からのコピーだと分かる印も付ける
    func copyPart(_ text: String, url: URL?)
    {
        var representations: [String: Any] = ["public.utf8-plain-text": text, UTI.clipping: [String: Any]()]
        if let url = url
        {
            representations["public.url"] = url
        }
        
        self.setItems([representations], options: [:])
    }
}

public extension PasteboardItem
{
    /// クリップボードに渡す中身。書式付きの文字は、ふつうの文字にして渡す
    /// (HTML などは末尾の改行を取り除けないため。前の版で書式付きのまま保存した分にも効く)
    var pasteboardValues: [String: Any] {
        let plainTextUTI = "public.utf8-plain-text"
        var values = [String: Any]()
        var attributedText: PasteboardItemRepresentation?
        
        for representation in self.representations
        {
            if representation.type == .attributedText
            {
                attributedText = representation
            }
            else if let value = representation.pasteboardValue
            {
                // 前の版が大まかな名前(public.image)で保存した画像は、実際の形式の名前に直して渡す
                let imageUTI = representation.uti == "public.image" ? representation.dataValue.flatMap { ImageData.typeIdentifier(of: $0) } : nil
                values[imageUTI ?? representation.uti] = value
            }
        }
        
        let hasPlainText = self.representations.contains { $0.type == .text && $0.uti != "public.text" }
        if let attributedText = attributedText, !hasPlainText
        {
            if let text = attributedText.stringValue, !text.isEmpty
            {
                values["public.text"] = nil
                values[plainTextUTI] = text
            }
            else if let value = attributedText.pasteboardValue
            {
                values[attributedText.uti] = value // 文字にできなければ、元のまま渡す
            }
        }
        
        return values
    }
}
