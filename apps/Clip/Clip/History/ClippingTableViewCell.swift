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
    
    // 自分用の追加: 黒ベースの表示。すりガラスの効果と文字の色は、元に戻せるように覚えておく
    private var isBlackTheme = false
    private var originalEffects = [(view: UIVisualEffectView, effect: UIVisualEffect?)]()
    private var originalColors = [(label: UILabel, color: UIColor?)]()
    
    override func awakeFromNib()
    {
        super.awakeFromNib()
        
        self.clippingView.layer.cornerRadius = 10
        self.clippingView.layer.masksToBounds = true
        
        self.contentImageView.layer.cornerRadius = 10
        self.contentImageView.layer.masksToBounds = true
        
        // 自分用の追加: 行の高さは中身に合わせて自動で決まるので、長い文字と大きな画像に上限を付ける
        self.contentLabel.numberOfLines = 10
        
        // 自分用の変更: 一度に多くの履歴が見えるように、上下の余白を詰める(行と行の間は xib で 8pt にしてある)
        self.clippingView.insetsLayoutMarginsFromSafeArea = false
        self.clippingView.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 8, trailing: 12)
        self.contentImageView.heightAnchor.constraint(lessThanOrEqualToConstant: 300).isActive = true
    }
    
    func setBlackTheme(_ isBlack: Bool)
    {
        guard isBlack != self.isBlackTheme else { return }
        self.isBlackTheme = isBlack
        
        if isBlack
        {
            let labels: [UILabel] = [self.titleLabel, self.dateLabel, self.contentLabel]
            self.originalEffects = self.effectViews(in: self.clippingView).map { (view: $0, effect: $0.effect) }
            self.originalColors = labels.map { (label: $0, color: $0.textColor) }
            
            self.originalEffects.forEach { $0.view.effect = nil }
            self.clippingView.backgroundColor = UIColor(white: 0.11, alpha: 1)
            self.titleLabel.textColor = UIColor(red: 0x2F/255.0, green: 0xD0/255.0, blue: 0xCB/255.0, alpha: 1)
            self.dateLabel.textColor = UIColor(white: 0.66, alpha: 1)
            self.contentLabel.textColor = .white
        }
        else
        {
            self.originalEffects.forEach { $0.view.effect = $0.effect }
            self.originalColors.forEach { $0.label.textColor = $0.color }
            self.clippingView.backgroundColor = nil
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
