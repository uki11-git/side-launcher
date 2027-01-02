import UIKit

/// 一覧の上に固定で出す「現在のクリップボード」。
/// クリップボードの中身は読まず(読むと「○○からペースト」が出る)、一番新しい履歴を出す
final class CurrentClippingView: UIView
{
    /// 上の面と、一覧との間
    static let height: CGFloat = 62
    static let spacing: CGFloat = 6
    
    private let panel = UIView()
    private let iconView = ClippingIconView()
    private let captionLabel = UILabel()
    private let textLabel = UILabel()
    private let thumbnailView = UIImageView()
    private let infoView = ClippingInfoView()
    
    private var leading: NSLayoutConstraint!
    private var trailing: NSLayoutConstraint!
    
    /// 今出している項目
    private(set) var itemID: AnyHashable?
    
    override init(frame: CGRect)
    {
        super.init(frame: frame)
        
        self.panel.layer.cornerRadius = 20
        self.panel.layer.cornerCurve = .continuous
        self.panel.layer.borderWidth = 1.5
        self.captionLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        self.textLabel.font = .systemFont(ofSize: 19, weight: .semibold)
        self.textLabel.lineBreakMode = .byTruncatingTail
        self.thumbnailView.contentMode = .scaleAspectFill
        self.thumbnailView.clipsToBounds = true
        self.thumbnailView.layer.cornerRadius = 6
        
        let textStackView = UIStackView(arrangedSubviews: [self.captionLabel, self.textLabel, self.thumbnailView])
        textStackView.axis = .vertical
        textStackView.alignment = .leading
        textStackView.spacing = 1
        
        self.panel.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(self.panel)
        for view in [self.iconView, textStackView, self.infoView]
        {
            view.translatesAutoresizingMaskIntoConstraints = false
            self.panel.addSubview(view)
        }
        for label in [self.captionLabel, self.textLabel]
        {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        
        self.leading = self.panel.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 14)
        self.trailing = self.panel.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -14)
        NSLayoutConstraint.activate([
            self.leading, self.trailing,
            self.panel.bottomAnchor.constraint(equalTo: self.bottomAnchor, constant: -Self.spacing),
            self.panel.heightAnchor.constraint(equalToConstant: Self.height),
            
            self.iconView.leadingAnchor.constraint(equalTo: self.panel.leadingAnchor, constant: 11),
            self.iconView.centerYAnchor.constraint(equalTo: self.panel.centerYAnchor),
            textStackView.leadingAnchor.constraint(equalTo: self.iconView.trailingAnchor, constant: 12),
            textStackView.trailingAnchor.constraint(equalTo: self.infoView.leadingAnchor, constant: -12),
            textStackView.centerYAnchor.constraint(equalTo: self.panel.centerYAnchor),
            self.infoView.trailingAnchor.constraint(equalTo: self.panel.trailingAnchor, constant: -12),
            self.infoView.centerYAnchor.constraint(equalTo: self.panel.centerYAnchor),
            self.thumbnailView.widthAnchor.constraint(equalToConstant: 52),
            self.thumbnailView.heightAnchor.constraint(equalToConstant: 30)
        ])
        
        self.panel.isAccessibilityElement = true
        self.panel.accessibilityTraits = .staticText
    }
    
    required init?(coder: NSCoder)
    {
        fatalError("init(coder:) has not been implemented")
    }
    
    /// 時計や電池、アプリの列がある側は、その手前まで広げる。ない側は 14 空ける
    func setSideInsets(_ insets: UIEdgeInsets)
    {
        self.leading.constant = insets.left >= 40 ? insets.left - 2 : insets.left + 14
        self.trailing.constant = -(insets.right >= 40 ? insets.right - 2 : insets.right + 14)
    }
    
    func configure(itemID: AnyHashable, content: ClippingContent, thumbnail: UIImage?, date: String?, app: String?, isCopied: Bool, theme: ClippingTheme)
    {
        self.itemID = itemID
        self.backgroundColor = theme.background
        self.panel.backgroundColor = theme.surface
        self.panel.layer.borderColor = theme.fill.cgColor
        
        self.iconView.configure(kind: content.kind, isCopied: isCopied, isFilled: true, theme: theme)
        self.captionLabel.text = isCopied ? "コピーしました" : "現在のクリップボード"
        self.captionLabel.textColor = theme.accent
        self.textLabel.attributedText = ClippingContent.attributedText(content.line, font: .systemFont(ofSize: 19, weight: .semibold), color: theme.ink, markColor: theme.secondary)
        self.textLabel.lineBreakMode = .byTruncatingTail
        self.infoView.configure(date: date, app: app, theme: theme)
        
        let isImage = content.kind == .image
        self.textLabel.isHidden = isImage
        self.thumbnailView.isHidden = !isImage
        self.thumbnailView.image = thumbnail
        self.thumbnailView.backgroundColor = theme.line
        
        self.panel.accessibilityLabel = ["現在のクリップボード", content.line, date, app].compactMap { $0 }.joined(separator: "、")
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
}
