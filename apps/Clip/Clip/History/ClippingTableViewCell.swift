//
//  ClippingTableViewCell.swift
//  Clip
//
//  Created by Riley Testut on 6/13/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit

@objc(ClippingTableViewCell)
class ClippingTableViewCell: UITableViewCell
{
    @IBOutlet var clippingView: UIView!
    
    @IBOutlet var titleLabel: UILabel!
    @IBOutlet var dateLabel: UILabel!
    @IBOutlet var contentLabel: UILabel!
    @IBOutlet var contentImageView: UIImageView!
    
    @IBOutlet var bottomConstraint: NSLayoutConstraint!
    
    // 自分用の追加: 黒ベースの表示。すりガラスの効果は、元に戻せるように覚えておく
    private var isBlackTheme: Bool?
    private var originalEffects = [(view: UIVisualEffectView, effect: UIVisualEffect?)]()
    
    override func awakeFromNib()
    {
        super.awakeFromNib()
        
        self.clippingView.layer.cornerRadius = 10
        self.clippingView.layer.masksToBounds = true
        
        self.contentImageView.layer.cornerRadius = 10
        self.contentImageView.layer.masksToBounds = true
        
        // 自分用の追加: 行の高さは中身に合わせて自動で決まるので、長い文字と大きな画像に上限を付ける
        self.contentLabel.numberOfLines = 10
        
        // 見出しにアプリ名が付いて長くなっても、日時が欠けないようにする
        self.dateLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        self.titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        self.titleLabel.lineBreakMode = .byTruncatingMiddle // アプリの ID が長いときに、区別できる末尾を残す
        
        // 自分用の変更: 一度に多くの履歴が見えるように、上下の余白を詰める(行と行の間は xib で 8pt にしてある)
        self.clippingView.insetsLayoutMarginsFromSafeArea = false
        self.clippingView.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 8, trailing: 12)
        self.contentImageView.heightAnchor.constraint(lessThanOrEqualToConstant: 300).isActive = true
    }
    
    func setBlackTheme(_ isBlack: Bool)
    {
        guard isBlack != self.isBlackTheme else { return }
        self.isBlackTheme = isBlack
        
        if self.originalEffects.isEmpty
        {
            self.originalEffects = self.effectViews(in: self.clippingView).map { (view: $0, effect: $0.effect) }
        }
        
        if isBlack
        {
            self.originalEffects.forEach { $0.view.effect = nil }
            self.clippingView.backgroundColor = UIColor(white: 0.11, alpha: 1)
            self.titleLabel.textColor = UIColor(red: 0x2F/255.0, green: 0xD0/255.0, blue: 0xCB/255.0, alpha: 1)
            self.dateLabel.textColor = UIColor(white: 0.66, alpha: 1)
            self.contentLabel.textColor = .white
        }
        else
        {
            // 背景のすりガラスは残し、文字を背景の色に溶け込ませる効果(UIVibrancyEffect)だけを外す。付いたままだと、文字の色が薄くなる
            self.originalEffects.forEach { $0.view.effect = ($0.effect is UIVibrancyEffect) ? nil : $0.effect }
            self.clippingView.backgroundColor = nil
            self.titleLabel.textColor = UIColor(red: 0x00/255.0, green: 0x70/255.0, blue: 0x6C/255.0, alpha: 1) // 濃いティファニー
            self.dateLabel.textColor = UIColor(white: 0.29, alpha: 1)
            self.contentLabel.textColor = .black
        }
    }
    
    private func effectViews(in view: UIView) -> [UIVisualEffectView]
    {
        return view.subviews.flatMap { (subview) -> [UIVisualEffectView] in
            if let effectView = subview as? UIVisualEffectView
            {
                return [effectView] + self.effectViews(in: effectView.contentView)
            }
            return self.effectViews(in: subview)
        }
    }
}
