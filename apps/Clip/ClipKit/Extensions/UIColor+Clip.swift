//
//  UIColor+Clip.swift
//  Clip
//
//  Created by Riley Testut on 7/29/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit

public extension UIColor
{
    static let clipPink = UIColor(named: "Pink", in: Bundle(for: DatabaseManager.self), compatibleWith: nil)!
    static let clipLightPink = UIColor(named: "LightPink", in: Bundle(for: DatabaseManager.self), compatibleWith: nil)!
    
    // 自分用の変更: 配色をティファニーブルーにした。名前は元のまま(Pink = 文字やボタン用の濃い色、LightPink = 明るい色)
    static let clipTiffany = UIColor(red: 0x0A/255.0, green: 0xBA/255.0, blue: 0xB5/255.0, alpha: 1)
    /// 明るい背景の上に置く、見出しやボタンの濃い色
    static let clipInk = UIColor(red: 0x0B/255.0, green: 0x3B/255.0, blue: 0x3C/255.0, alpha: 1)
}
