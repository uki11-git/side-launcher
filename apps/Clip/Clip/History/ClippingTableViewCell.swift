//
//  ClippingTableViewCell.swift
//  Clip
//
//  Created by Riley Testut on 6/13/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//
//  自分用の変更: 左に種類のアイコン、中央に中身、右に時刻とアプリ名の形に作り直した(xib は使わない)
//

import UIKit

/// 左のアイコン。コピーした直後は、チェックに変わる
final class ClippingIconView: UIView
{
    private let imageView = UIImageView()
    
    override init(frame: CGRect)
    {
        super.init(frame: frame)
        
        self.layer.cornerRadius = 10
        self.layer.cornerCurve = .continuous
        self.imageView.contentMode = .center
        self.imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        self.imageView.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(self.imageView)
        
        NSLayoutConstraint.activate([
            self.widthAnchor.constraint(equalToConstant: 34),
            self.heightAnchor.constraint(equalToConstant: 34),
            self.imageView.centerXAnchor.constraint(equalTo: self.centerXAnchor),
            self.imageView.centerYAnchor.constraint(equalTo: self.centerYAnchor)
        ])
    }
    
    required init?(coder: NSCoder)
    {
        fatalError("init(coder:) has not been implemented")
    }
    
    func configure(kind: ClippingContent.Kind, isCopied: Bool, isFilled: Bool, theme: ClippingTheme)
    {
        let isFilled = isFilled || isCopied || kind == .color
        self.imageView.image = UIImage(systemName: isCopied ? "checkmark" : kind.symbol)
        self.imageView.tintColor = isFilled ? theme.onFill : theme.accent
        self.backgroundColor = isFilled ? theme.fill : theme.surface
    }
}

/// 右の2行(時刻とアプリ名)
final class ClippingInfoView: UIStackView
{
    let dateLabel = UILabel()
    private let appLabel = UILabel()
    
    override init(frame: CGRect)
    {
        super.init(frame: frame)
        
        self.axis = .vertical
        self.alignment = .trailing
        self.spacing = 2
        
        self.dateLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        self.appLabel.font = .systemFont(ofSize: 12)
        
        for label in [self.dateLabel, self.appLabel]
        {
            label.textAlignment = .right
            self.addArrangedSubview(label)
        }
        
        // 日付が付いて長くなっても、時刻は欠けないようにする。縮むのは、長いアプリ名のほう
        self.dateLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        self.appLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        self.setContentHuggingPriority(.required, for: .horizontal)
        
        NSLayoutConstraint.activate([
            self.widthAnchor.constraint(greaterThanOrEqualToConstant: 60),
            self.appLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 80)
        ])
        let fitting = self.widthAnchor.constraint(equalToConstant: 60)
        fitting.priority = .defaultLow
        fitting.isActive = true
    }
    
    required init(coder: NSCoder)
    {
        fatalError("init(coder:) has not been implemented")
    }
    
    func configure(date: String?, app: String?, theme: ClippingTheme)
    {
        self.dateLabel.text = date
        self.dateLabel.textColor = theme.secondary
        self.appLabel.text = app
        self.appLabel.textColor = theme.secondary
        self.appLabel.isHidden = app == nil
        // アプリの ID(com.example.app など)のままのときは、区別できる末尾を残す
        self.appLabel.lineBreakMode = (app ?? "").filter({ $0 == "." }).count >= 2 ? .byTruncatingMiddle : .byTruncatingTail
    }
}

/// 文章の一部だけをコピーするボタン。押している間と、コピーした直後に色がつく
final class ClippingPartButton: UIButton
{
    var isCopied = false {
        didSet { self.setNeedsUpdateConfiguration() }
    }
    
    func showCopied()
    {
        self.isCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.isCopied = false
        }
    }
}

class ClippingTableViewCell: UITableViewCell
{
    private let iconView = ClippingIconView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let thumbnailView = UIImageView()
    private let infoView = ClippingInfoView()
    private let lineView = UIView()
    private let partsView = UIScrollView()
    private let partsStackView = UIStackView()
    
    private var bottomWithParts: NSLayoutConstraint!
    private var bottomWithoutParts: NSLayoutConstraint!
    
    /// 今出している項目。画像の読み込みが終わったときに、まだ同じ項目かを確かめる
    private(set) var itemID: AnyHashable?
    private var partHandler: ((ClippingContent.Part) -> Bool)?
    private var hiddenViews = [UIView]()
    
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?)
    {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        
        self.backgroundColor = .clear
        self.contentView.backgroundColor = .clear
        self.clipsToBounds = true // 件数の上限を超えた行は、高さ0で隠す
        self.multipleSelectionBackgroundView = UIView() // 選択中は左の丸にチェックが入るだけで、背景は変えない
        
        self.thumbnailView.contentMode = .scaleAspectFill
        self.thumbnailView.clipsToBounds = true
        self.thumbnailView.layer.cornerRadius = 8
        self.thumbnailView.layer.cornerCurve = .continuous
        self.thumbnailView.isAccessibilityElement = true
        self.thumbnailView.accessibilityLabel = "画像"
        self.subtitleLabel.font = .systemFont(ofSize: 12)
        self.subtitleLabel.lineBreakMode = .byTruncatingTail
        
        let textStackView = UIStackView(arrangedSubviews: [self.titleLabel, self.subtitleLabel, self.thumbnailView])
        textStackView.axis = .vertical
        textStackView.alignment = .leading
        
        self.partsView.showsHorizontalScrollIndicator = false
        self.partsView.contentInset = UIEdgeInsets(top: 0, left: 58, bottom: 0, right: 12)
        self.partsStackView.spacing = 8
        self.partsView.addSubview(self.partsStackView)
        
        // アイコン・中身・時刻の1段。高さは中身に合わせて決まり、56 より低くはならない
        let row = UILayoutGuide()
        self.contentView.addLayoutGuide(row)
        
        for view in [self.iconView, textStackView, self.infoView, self.partsView, self.lineView]
        {
            view.translatesAutoresizingMaskIntoConstraints = false
            self.contentView.addSubview(view)
        }
        self.partsStackView.translatesAutoresizingMaskIntoConstraints = false
        
        self.titleLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        self.subtitleLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        self.titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        self.subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        
        let content = self.contentView
        self.bottomWithoutParts = row.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        self.bottomWithParts = self.partsView.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -4)
        // 高さを0にして隠すときに、ほかの決まりとぶつからないようにする
        self.bottomWithoutParts.priority = UILayoutPriority(999)
        self.bottomWithParts.priority = UILayoutPriority(999)
        
        let lowest = row.heightAnchor.constraint(equalToConstant: 56)
        lowest.priority = .defaultLow
        
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: content.topAnchor),
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            row.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 56),
            lowest,
            
            self.iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            self.iconView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            
            textStackView.leadingAnchor.constraint(equalTo: self.iconView.trailingAnchor, constant: 12),
            textStackView.trailingAnchor.constraint(equalTo: self.infoView.leadingAnchor, constant: -12),
            textStackView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            textStackView.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: 6),
            textStackView.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -6),
            
            self.infoView.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            self.infoView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            
            self.thumbnailView.widthAnchor.constraint(equalToConstant: 80),
            self.thumbnailView.heightAnchor.constraint(equalToConstant: 46)
        ])
        NSLayoutConstraint.activate([
            // 見た目は高さ 32、押せる範囲は 44
            self.partsView.topAnchor.constraint(equalTo: row.bottomAnchor, constant: -4),
            self.partsView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            self.partsView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            self.partsView.heightAnchor.constraint(equalToConstant: 44),
            self.partsStackView.topAnchor.constraint(equalTo: self.partsView.contentLayoutGuide.topAnchor),
            self.partsStackView.bottomAnchor.constraint(equalTo: self.partsView.contentLayoutGuide.bottomAnchor),
            self.partsStackView.leadingAnchor.constraint(equalTo: self.partsView.contentLayoutGuide.leadingAnchor),
            self.partsStackView.trailingAnchor.constraint(equalTo: self.partsView.contentLayoutGuide.trailingAnchor),
            self.partsStackView.heightAnchor.constraint(equalTo: self.partsView.frameLayoutGuide.heightAnchor),
            
            self.lineView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            self.lineView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            self.lineView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            self.lineView.heightAnchor.constraint(equalToConstant: 1)
        ])
        self.bottomWithoutParts.isActive = true
        self.partsView.isHidden = true
    }
    
    required init?(coder: NSCoder)
    {
        fatalError("init(coder:) has not been implemented")
    }
    
    func configure(itemID: AnyHashable, content: ClippingContent, thumbnail: UIImage?, date: String?, app: String?,
                   isCopied: Bool, isSelecting: Bool, theme: ClippingTheme, partHandler: @escaping (ClippingContent.Part) -> Bool)
    {
        self.restoreContents()
        
        let isSameItem = self.itemID == itemID
        self.itemID = itemID
        self.partHandler = partHandler
        self.selectionStyle = isSelecting ? .default : .none
        
        self.iconView.configure(kind: content.kind, isCopied: isCopied, isFilled: false, theme: theme)
        self.infoView.configure(date: date, app: app, theme: theme)
        self.lineView.backgroundColor = theme.line
        
        let isImage = content.kind == .image
        self.thumbnailView.isHidden = !isImage
        self.thumbnailView.image = thumbnail
        self.thumbnailView.backgroundColor = theme.surface
        self.titleLabel.isHidden = isImage
        let titleFont: UIFont = content.isLong ? .systemFont(ofSize: 15) : .systemFont(ofSize: 17, weight: .semibold)
        self.titleLabel.attributedText = ClippingContent.attributedText(content.title, font: titleFont, color: theme.ink, markColor: theme.secondary)
        self.titleLabel.numberOfLines = content.isLong ? 2 : 1
        self.titleLabel.lineBreakMode = .byTruncatingTail
        self.subtitleLabel.isHidden = content.subtitle == nil
        self.subtitleLabel.text = content.subtitle
        self.subtitleLabel.textColor = theme.secondary
        
        self.configureParts(content.parts, theme: theme)
        // 選択中は、ボタンの場所を押しても行が選ばれるようにする
        self.partsView.isUserInteractionEnabled = !isSelecting
        self.partsView.alpha = isSelecting ? 0.4 : 1
        if !isSameItem
        {
            self.partsView.contentOffset.x = -self.partsView.contentInset.left
        }
    }
    
    /// 削除する前に、行の中身(選択の丸や区切り線も)を見えなくする。アニメーションの中で呼ぶ。
    /// 行の背景は透明なので、見えたまま消すと、詰まってくる行と文字が重なる
    func hideContents()
    {
        self.hiddenViews = self.subviews
        self.hiddenViews.forEach { $0.alpha = 0 }
    }
    
    private func restoreContents()
    {
        self.hiddenViews.forEach { $0.alpha = 1 }
        self.hiddenViews.removeAll()
    }
    
    override func prepareForReuse()
    {
        super.prepareForReuse()
        self.restoreContents()
    }
    
    func setCopied(_ isCopied: Bool, kind: ClippingContent.Kind, theme: ClippingTheme)
    {
        self.iconView.configure(kind: kind, isCopied: isCopied, isFilled: false, theme: theme)
    }
    
    func setThumbnail(_ image: UIImage?)
    {
        self.thumbnailView.image = image
    }
    
    func setDate(_ date: String?)
    {
        guard self.infoView.dateLabel.text != date else { return }
        self.infoView.dateLabel.text = date
    }
    
    private func configureParts(_ parts: [ClippingContent.Part], theme: ClippingTheme)
    {
        self.partsStackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        self.partsView.isHidden = parts.isEmpty
        
        // 両方が同時に有効にならないように、先に外す
        if parts.isEmpty
        {
            self.bottomWithParts.isActive = false
            self.bottomWithoutParts.isActive = true
        }
        else
        {
            self.bottomWithoutParts.isActive = false
            self.bottomWithParts.isActive = true
        }
        
        for part in parts
        {
            var configuration = UIButton.Configuration.plain()
            configuration.image = UIImage(systemName: part.kind.symbol)
            configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            configuration.imagePadding = 5
            configuration.attributedTitle = AttributedString(part.title, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 14, weight: .semibold)]))
            configuration.titleLineBreakMode = .byTruncatingMiddle
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 12)
            configuration.baseForegroundColor = theme.accent
            configuration.background.backgroundColor = theme.surface
            configuration.background.strokeColor = theme.line
            configuration.background.strokeWidth = 1
            configuration.background.cornerRadius = 16
            configuration.background.backgroundInsets = NSDirectionalEdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)
            configuration.cornerStyle = .fixed
            
            let button = ClippingPartButton(configuration: configuration, primaryAction: UIAction { [weak self] (action) in
                // メニューを閉じるために押したときなど、コピーしなかったときは色をつけない
                guard self?.partHandler?(part) == true else { return }
                (action.sender as? ClippingPartButton)?.showCopied()
            })
            button.configurationUpdateHandler = { (button) in
                let isActive = button.isHighlighted || (button as? ClippingPartButton)?.isCopied == true
                var configuration = button.configuration
                configuration?.baseForegroundColor = isActive ? theme.onFill : theme.accent
                configuration?.background.backgroundColor = isActive ? theme.fill : theme.surface
                configuration?.background.strokeColor = isActive ? theme.fill : theme.line
                button.configuration = configuration
            }
            button.accessibilityLabel = "\(part.title) だけをコピー"
            button.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
            self.partsStackView.addArrangedSubview(button)
        }
    }
}
