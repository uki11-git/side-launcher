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
    @IBOutlet var locationButton: UIButton!
    
    @IBOutlet var bottomConstraint: NSLayoutConstraint!
    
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
        self.locationButton.configuration?.contentInsets = .zero
        self.contentImageView.heightAnchor.constraint(lessThanOrEqualToConstant: 300).isActive = true
    }
}
