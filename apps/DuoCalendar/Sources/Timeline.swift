import SwiftUI
import UIKit

// 時間割(週・日)。
// 日が横にずっと続く 1 枚の帯を、iOS 標準のスクロールで動かす。週は 7 日ぶん、日は 1 日ぶんが見える。
// 縦と横のどちらか一方にだけ動き(斜めには動かない)、横は日の境目でぴたりと止まる。
// 上の段(日付・終日の予定)と左の時刻の目盛りは、スクロールしても動かない。

// MARK: - 予定の箱

final class EventBlockView: UIView {
    private(set) var key: String = ""
    private let stripe = UIView()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        stripe.isUserInteractionEnabled = false
        addSubview(stripe)
        label.numberOfLines = 0
        label.lineBreakMode = .byCharWrapping
        addSubview(label)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ s: DayBlock, mode: ViewMode, fontSize: CGFloat, theme: Theme, past: Bool) {
        let e = s.event
        let dayMode = mode == .day
        key = e.key
        backgroundColor = theme.blockFill(e.color)
        alpha = past ? 0.5 : 1

        // 日をまたぐ予定: 翌日へ続く側・前日から続く側は、角を落としてつながりを示す
        layer.cornerRadius = dayMode ? 6 : 4
        var corners: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        if s.cont {
            corners.remove(.layerMinXMinYCorner)
            corners.remove(.layerMaxXMinYCorner)
        }
        if s.go {
            corners.remove(.layerMinXMaxYCorner)
            corners.remove(.layerMaxXMaxYCorner)
        }
        layer.maskedCorners = corners

        let stripeW: CGFloat = dayMode ? 4 : 3
        stripe.backgroundColor = e.color
        stripe.frame = CGRect(x: 0, y: 0, width: stripeW, height: bounds.height)

        let ink = theme.blockInk
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byCharWrapping
        let titleFont = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
        let text = NSMutableAttributedString(
            string: e.title,
            attributes: [.font: titleFont, .foregroundColor: ink, .paragraphStyle: para])

        // 日ビューは 1 列を幅いっぱいに使えるので、予定名のほかに時刻と場所も出す。背が低いものは 1 行にまとめる
        var small = ""
        let endText = D.hm(D.hours(e.end))
        if dayMode {
            if s.go {
                small = D.hm(e.from) + "〜翌" + endText
            } else if s.cont {
                small = "前日" + D.hm(e.from) + "〜" + endText
            } else {
                small = D.hm(e.from) + "〜" + endText
            }
            if !e.place.isEmpty {
                small += "　" + e.place
            }
        } else if s.go {
            small = D.hm(e.from) + "〜翌"
        } else if s.cont {
            small = "〜" + endText
        }
        if !small.isEmpty {
            let short = dayMode && bounds.height < fontSize * 2.5
            let smallFont = UIFont.systemFont(ofSize: fontSize * (dayMode ? 0.82 : 0.85), weight: .medium)
            let smallColor: UIColor = (dayMode && !theme.photo) ? theme.sub : ink.withAlphaComponent(0.8)
            text.append(NSAttributedString(
                string: (short ? "  " : "\n") + small,
                attributes: [.font: smallFont, .foregroundColor: smallColor, .paragraphStyle: para]))
        }
        label.attributedText = text

        let left: CGFloat = stripeW + (dayMode ? 7 : 3)
        let right: CGFloat = dayMode ? 6 : 2
        let top: CGFloat = dayMode ? 2 : 1
        let availW = max(0, bounds.width - left - right)
        let availH = max(0, bounds.height - top)
        let fit = label.sizeThatFits(CGSize(width: availW, height: CGFloat.greatestFiniteMagnitude))
        label.frame = CGRect(x: left, y: top, width: availW, height: min(availH, ceil(fit.height)))
    }
}

// MARK: - 1 日ぶんの列

final class DayColumnView: UIView {
    private(set) var day: Date?
    private var version = -1
    private var builtWidth: CGFloat = 0
    private var blocks: [EventBlockView] = []
    private let sep = UIView()
    private let nowLine = UIView()
    private let nowDot = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        sep.isUserInteractionEnabled = false
        addSubview(sep)
        nowLine.isUserInteractionEnabled = false
        nowLine.isHidden = true
        nowLine.layer.borderWidth = 0.5
        nowDot.isUserInteractionEnabled = false
        nowDot.isHidden = true
        nowDot.layer.cornerRadius = 4
        nowDot.layer.borderWidth = 0.5
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(day d: Date, frame f: CGRect, mode: ViewMode, hourH: CGFloat, store: CalendarStore, version v: Int) {
        if frame != f {
            frame = f
        }
        if day == d && version == v && builtWidth == f.width { return }
        day = d
        version = v
        builtWidth = f.width

        let theme = store.theme
        let isToday = d == store.today
        backgroundColor = isToday ? theme.accentBg : .clear
        sep.backgroundColor = theme.line.withAlphaComponent(theme.line.rgba.a * 0.4)
        sep.frame = CGRect(x: 0, y: 0, width: 0.5, height: f.height)

        for b in blocks {
            b.removeFromSuperview()
        }
        blocks = []

        let now = store.now
        let dim = store.settings.dimPast
        let weekMode = mode == .week
        let fontSize = CGFloat(weekMode ? store.settings.week : store.settings.day)
        let usable = weekMode ? f.width : f.width - 6
        // 時刻つきの予定。重なるものは列を分けて横に並べる
        for s in Arrange.blocks(store.eventsBetween(d, d), day: d) {
            let w = usable / CGFloat(max(1, s.n))
            let x = CGFloat(s.k) * w + 1
            let width = w - (weekMode ? 2 : 3)
            let y = CGFloat(s.a) * hourH + (s.cont ? 0 : 1)
            let h = CGFloat(s.b - s.a) * hourH - (s.go ? 0 : 2)
            let block = EventBlockView(frame: CGRect(x: x, y: y, width: max(4, width), height: max(6, h)))
            block.configure(s, mode: mode, fontSize: fontSize, theme: theme, past: dim && s.event.end <= now)
            addSubview(block)
            blocks.append(block)
        }

        // 今の時刻の線: 基調色の青に、細いふち。ふちは地の色で、予定の色の上でも線を見分けられるようにする
        if isToday {
            let y = CGFloat(D.hours(now)) * hourH
            nowLine.backgroundColor = theme.accent
            nowLine.layer.borderColor = theme.nowEdge.cgColor
            nowLine.frame = CGRect(x: -0.5, y: y - 1.5, width: f.width + 1, height: 3)
            nowDot.backgroundColor = theme.accent
            nowDot.layer.borderColor = theme.nowEdge.cgColor
            nowDot.frame = CGRect(x: -4, y: y - 4, width: 8, height: 8)
            nowLine.isHidden = false
            nowDot.isHidden = false
            addSubview(nowLine)
            addSubview(nowDot)
        } else {
            nowLine.isHidden = true
            nowDot.isHidden = true
        }
    }
}

// MARK: - 時刻の目盛り

final class TimelineGutterView: UIView {
    var hourH: CGFloat = 44
    var weekMode = true
    var color: UIColor = .gray

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        let font = UIFont.systemFont(ofSize: weekMode ? 10 : 11, weight: .regular)
        let right = bounds.width - (weekMode ? 4 : 6)
        for h in 1..<24 {
            let text = weekMode ? "\(h)" : "\(h):00"
            let w = text.drawnWidth(font)
            let y = CGFloat(h) * hourH - font.lineHeight / 2
            (text as NSString).draw(at: CGPoint(x: right - w, y: y), withAttributes: [.font: font, .foregroundColor: color])
        }
    }
}

// MARK: - 上の段(日付と、終日の予定)

/// 上の段に出す色の帯 1 本ぶん
struct HeaderBar {
    let rect: CGRect
    let event: CalEvent?
    /// 押したときに開く日
    let day: Date
    let past: Bool
    /// 入りきらない分をまとめた行のときの文字(「ほか 2 件」)
    let moreText: String?
}

final class TimelineHeaderView: UIView {
    weak var store: CalendarStore?
    var mode: ViewMode = .week
    var baseDay: Date = Date()
    var colW: CGFloat = 50
    /// 終日の予定を何段出すか
    var rows: Int = 0
    var offsetX: CGFloat = 0 {
        didSet {
            if offsetX != oldValue {
                setNeedsDisplay()
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func day(_ index: Int) -> Date {
        D.addDays(baseDay, index)
    }

    private func visibleRange() -> (lo: Int, hi: Int)? {
        if colW <= 0 || bounds.width <= 0 { return nil }
        let lo = Int((offsetX / colW).rounded(.down))
        let hi = Int(((offsetX + bounds.width - 0.5) / colW).rounded(.down))
        return (lo, max(lo, hi))
    }

    /// 日ビューの、終日の予定 1 行の高さ
    static func dayRowHeight(_ fontSize: CGFloat) -> CGFloat {
        ceil(UIFont.systemFont(ofSize: fontSize, weight: .semibold).lineHeight) + 6
    }

    /// 見えている範囲の色の帯を並べる(描くときと、押した場所を調べるときの両方で使う)
    func layoutBars() -> [HeaderBar] {
        guard let store = store, let range = visibleRange(), rows > 0 else { return [] }
        let s = store.settings
        let from = day(range.lo)
        let to = day(range.hi)
        var out: [HeaderBar] = []

        if mode == .week {
            // 終日・数日にまたがる予定は、日付の下に帯で出す
            let rowH = CGFloat(s.week) + 7
            for e in store.eventsBetween(from, to) where e.solid && !e.overnight {
                guard let lane = store.laneOf[e.key], lane < rows else { continue }
                let a = D.days(from: baseDay, to: e.sd)
                let b = D.days(from: baseDay, to: e.ed)
                let x = CGFloat(a) * colW - offsetX
                let w = CGFloat(b - a + 1) * colW - 2
                let rect = CGRect(x: x + 1, y: 52 + CGFloat(lane) * (rowH + 1.5), width: w, height: rowH)
                out.append(HeaderBar(rect: rect, event: e, day: max(e.sd, from), past: s.dimPast && e.ed < store.today, moreText: nil))
            }
        } else {
            // 日ビュー: その日の終日の予定を、1 件ずつ全文で出す
            let rowH = TimelineHeaderView.dayRowHeight(CGFloat(s.day))
            for index in range.lo...range.hi {
                let d = day(index)
                let list = store.eventsOn(d).filter { $0.solid && !$0.overnight }
                if list.isEmpty { continue }
                let x = CGFloat(index) * colW - offsetX
                let showAll = list.count <= rows
                let count = showAll ? list.count : max(0, rows - 1)
                for k in 0..<count {
                    let rect = CGRect(x: x, y: 5 + CGFloat(k) * (rowH + 3), width: colW - 8, height: rowH)
                    out.append(HeaderBar(rect: rect, event: list[k], day: d, past: s.dimPast && d < store.today, moreText: nil))
                }
                if !showAll {
                    let rect = CGRect(x: x, y: 5 + CGFloat(count) * (rowH + 3), width: colW - 8, height: rowH)
                    out.append(HeaderBar(rect: rect, event: nil, day: d, past: false, moreText: "ほか \(list.count - count) 件"))
                }
            }
        }
        return out
    }

    /// 押した場所にある日(週ビューの日付の段)
    func dayCell(at point: CGPoint) -> Date? {
        if mode != .week || point.y >= 50 || colW <= 0 { return nil }
        return day(Int(((point.x + offsetX) / colW).rounded(.down)))
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let store = store, let range = visibleRange() else { return }
        let theme = store.theme
        let s = store.settings
        let darkInk = UIColor(hex: "#1c1c1e")

        if mode == .week {
            let wdFont = UIFont.systemFont(ofSize: 10.5, weight: .regular)
            let numFont = UIFont.systemFont(ofSize: 14, weight: .medium)
            let numBold = UIFont.systemFont(ofSize: 14, weight: .bold)
            let monthFont = UIFont.systemFont(ofSize: 9, weight: .bold)
            for index in range.lo...range.hi {
                let d = day(index)
                let p = D.parts(d)
                let w = D.weekday(d)
                let x = CGFloat(index) * colW - offsetX
                let isToday = d == store.today
                let holiday = store.holidays.contains(D.key(d))

                if isToday {
                    theme.accentBg.setFill()
                    ctx.fill(CGRect(x: x, y: 0, width: colW, height: 50))
                    theme.accent.setFill()
                    ctx.fill(CGRect(x: x, y: 0, width: colW, height: 3))
                }

                var wdColor = theme.sub
                var numColor = theme.ink
                if w == 0 {
                    wdColor = theme.sun
                    numColor = theme.sun
                } else if w == 6 {
                    wdColor = theme.sat
                    numColor = theme.sat
                } else if holiday {
                    numColor = theme.sun
                }

                if let shadow = theme.shadow {
                    ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 2, color: shadow.cgColor)
                }
                let wdText = D.wd[w]
                let wdW = wdText.drawnWidth(wdFont)
                (wdText as NSString).draw(
                    at: CGPoint(x: x + (colW - wdW) / 2, y: 4),
                    withAttributes: [.font: wdFont, .foregroundColor: wdColor])
                if p.d == 1 {
                    let monthText: String = "\(p.m)月"
                    (monthText as NSString).draw(
                        at: CGPoint(x: x + 2, y: 3),
                        withAttributes: [.font: monthFont, .foregroundColor: theme.accent])
                }
                if theme.shadow != nil && isToday {
                    ctx.setShadow(offset: .zero, blur: 0, color: nil)
                }

                let circle = CGRect(x: x + (colW - 24) / 2, y: 18, width: 24, height: 24)
                var font = numFont
                if isToday {
                    theme.accent.setFill()
                    ctx.fillEllipse(in: circle)
                    numColor = .white
                    font = numBold
                }
                let numText = "\(p.d)"
                let numW = numText.drawnWidth(font)
                (numText as NSString).draw(
                    at: CGPoint(x: circle.midX - numW / 2, y: circle.midY - font.lineHeight / 2),
                    withAttributes: [.font: font, .foregroundColor: numColor])
                if theme.shadow != nil {
                    ctx.setShadow(offset: .zero, blur: 0, color: nil)
                }
            }
        }

        let barSize = CGFloat(mode == .week ? s.week : s.day)
        let barFont = UIFont.systemFont(ofSize: barSize, weight: .semibold)
        let smallFont = UIFont.systemFont(ofSize: barSize * 0.82, weight: .medium)
        let radius: CGFloat = mode == .week ? 3 : 5
        let pad: CGFloat = mode == .week ? 3 : 8
        for bar in layoutBars() {
            ctx.saveGState()
            if bar.past {
                ctx.setAlpha(0.5)
            }
            if let e = bar.event {
                e.color.setFill()
                UIBezierPath(roundedRect: bar.rect, cornerRadius: radius).fill()
                ctx.clip(to: bar.rect)
                let ink: UIColor = store.darkText(e) ? darkInk : .white
                // 帯の始まりが左に隠れていても、予定名は見えるところから書く
                let tx = max(bar.rect.minX, 0) + pad
                let ty = bar.rect.midY - barFont.lineHeight / 2
                (e.title as NSString).draw(at: CGPoint(x: tx, y: ty), withAttributes: [.font: barFont, .foregroundColor: ink])
                if mode == .day && e.span {
                    let spanText = D.md(e.sd) + "〜" + D.md(e.ed)
                    let titleW = e.title.drawnWidth(barFont)
                    (spanText as NSString).draw(
                        at: CGPoint(x: tx + titleW + 6, y: bar.rect.midY - smallFont.lineHeight / 2),
                        withAttributes: [.font: smallFont, .foregroundColor: ink.withAlphaComponent(0.85)])
                }
            } else if let more = bar.moreText {
                (more as NSString).draw(
                    at: CGPoint(x: bar.rect.minX + pad, y: bar.rect.midY - smallFont.lineHeight / 2),
                    withAttributes: [.font: smallFont, .foregroundColor: theme.sub])
            }
            ctx.restoreGState()
        }
    }
}

// MARK: - 時間割の本体

final class TimelineView: UIView, UIScrollViewDelegate {
    /// 前後およそ 13 年ぶんの日を、あらかじめ並べたことにしておく(実際に作るのは、見えている前後の列だけ)
    private static let dayCount = 10001

    private let store: CalendarStore
    private let mode: ViewMode
    private let baseDay: Date
    private let scroll = UIScrollView()
    private let header = TimelineHeaderView()
    private let headerLine = UIView()
    private let gutter = UIView()
    private let gutterContent = TimelineGutterView()
    private let cornerLabel = UILabel()
    private let lines = UIView()
    private var lineViews: [UIView] = []
    private var columns: [Int: DayColumnView] = [:]

    private var colW: CGFloat = 50
    private var headerH: CGFloat = 0
    private var leftIndex: Int
    private var reportedIndex: Int
    private var dragStartIndex = 0
    private var laidSize: CGSize = .zero
    private var didInitialScroll = false
    private var quiet = false
    private var contentVersion = -1
    private var navVersion = -1

    // 長押ししてなぞっている間に出す「新しい予定」の枠
    private var ghost: UIView?
    private let ghostLabel = UILabel()
    private var ghostIndex = 0
    private var ghostAnchor: Double = 0
    private var ghostA: Double = 0
    private var ghostB: Double = 1
    private var ghostStartY: CGFloat = 0
    private var ghostMoved = false

    private var weekMode: Bool { mode == .week }
    private var hourH: CGFloat { weekMode ? 44 : 56 }
    private var gutterW: CGFloat { weekMode ? 30 : 46 }
    private var visibleDays: Int { weekMode ? 7 : 1 }
    private var contentH: CGFloat { 24 * hourH + 110 }

    init(store: CalendarStore, mode: ViewMode, start: Date) {
        self.store = store
        self.mode = mode
        let base = D.addDays(store.today, -5000)
        self.baseDay = base
        let index = min(TimelineView.dayCount - 7, max(0, D.days(from: base, to: start)))
        self.leftIndex = index
        self.reportedIndex = index
        super.init(frame: .zero)
        backgroundColor = .clear
        clipsToBounds = true

        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.scrollsToTop = false
        scroll.isDirectionalLockEnabled = true
        scroll.alwaysBounceVertical = true
        scroll.alwaysBounceHorizontal = true
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.backgroundColor = .clear
        scroll.decelerationRate = weekMode ? .normal : .fast
        scroll.delegate = self
        addSubview(scroll)

        lines.isUserInteractionEnabled = false
        scroll.addSubview(lines)
        for _ in 0...24 {
            let v = UIView()
            v.isUserInteractionEnabled = false
            lines.addSubview(v)
            lineViews.append(v)
        }

        gutter.clipsToBounds = true
        gutter.isUserInteractionEnabled = false
        gutterContent.hourH = hourH
        gutterContent.weekMode = weekMode
        gutter.addSubview(gutterContent)
        addSubview(gutter)

        header.store = store
        header.mode = mode
        header.baseDay = base
        addSubview(header)

        cornerLabel.text = "終日"
        cornerLabel.font = UIFont.systemFont(ofSize: weekMode ? 9 : 10)
        cornerLabel.textAlignment = weekMode ? .center : .right
        cornerLabel.isHidden = true
        addSubview(cornerLabel)

        headerLine.isUserInteractionEnabled = false
        addSubview(headerLine)

        ghostLabel.numberOfLines = 2
        ghostLabel.font = UIFont.systemFont(ofSize: 11, weight: .bold)

        // 上の段や目盛りの上を引いても、時間割が動くようにする
        addGestureRecognizer(scroll.panGestureRecognizer)
        scroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        header.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(headerTapped(_:))))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.42
        scroll.addGestureRecognizer(hold)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func day(_ index: Int) -> Date {
        D.addDays(baseDay, index)
    }

    private func clampIndex(_ index: Int) -> Int {
        min(TimelineView.dayCount - visibleDays, max(0, index))
    }

    private var currentIndex: Int {
        colW > 0 ? clampIndex(Int((scroll.contentOffset.x / colW).rounded())) : leftIndex
    }

    // MARK: 配置

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        if size.width <= 0 || size.height <= 0 { return }
        if size != laidSize {
            laidSize = size
            relayout()
        }
    }

    /// 上の段・時間割・目盛りの枠を置く(スクロールの位置は変えない)
    private func layoutFrames() {
        let width = bounds.width
        let height = bounds.height
        let scrollW = max(0, width - gutterW)
        header.frame = CGRect(x: gutterW, y: 0, width: scrollW, height: headerH)
        headerLine.frame = CGRect(x: 0, y: headerH, width: width, height: 0.5)
        if weekMode {
            cornerLabel.frame = CGRect(x: 0, y: 54, width: gutterW, height: 12)
        } else {
            cornerLabel.frame = CGRect(x: 0, y: 9, width: gutterW - 6, height: 13)
        }
        quiet = true
        scroll.frame = CGRect(x: gutterW, y: headerH, width: scrollW, height: max(0, height - headerH))
        quiet = false
        gutter.frame = CGRect(x: 0, y: headerH, width: gutterW, height: max(0, height - headerH))
        gutter.bounds.origin = CGPoint(x: 0, y: scroll.contentOffset.y)
    }

    /// 画面の大きさや向きが変わったとき: 列の幅を決め直し、同じ日が左端に来るよう位置を合わせる
    private func relayout() {
        colW = max(30, (bounds.width - gutterW) / CGFloat(visibleDays))
        header.colW = colW
        layoutFrames()

        quiet = true
        scroll.contentSize = CGSize(width: colW * CGFloat(TimelineView.dayCount), height: contentH)
        var y = scroll.contentOffset.y
        if !didInitialScroll {
            // 最初は、朝(今が朝 8 時より前なら今の時刻)のあたりから見せる
            didInitialScroll = true
            y = max(0, CGFloat(min(8, D.hours(store.now)) - 0.5) * hourH)
        }
        y = min(y, max(0, contentH - scroll.bounds.height))
        scroll.contentOffset = CGPoint(x: CGFloat(leftIndex) * colW, y: y)
        quiet = false

        gutterContent.frame = CGRect(x: 0, y: 0, width: gutterW, height: contentH)
        for (h, v) in lineViews.enumerated() {
            v.frame = CGRect(x: 0, y: CGFloat(h) * hourH, width: scroll.bounds.width, height: 0.5)
        }
        syncPinned()
        updateColumns()
        updateHeaderHeight(animated: false)
        header.setNeedsDisplay()
    }

    /// スクロールしても動かないもの(目盛り・横の罫線・上の段)を、今の位置に合わせる
    private func syncPinned() {
        let offset = scroll.contentOffset
        gutter.bounds.origin = CGPoint(x: 0, y: offset.y)
        lines.frame = CGRect(x: offset.x, y: 0, width: scroll.bounds.width, height: contentH)
        header.offsetX = offset.x
    }

    /// 見えている日と、その両隣の列を用意する。離れた列は片づける
    private func updateColumns() {
        let w = scroll.bounds.width
        if colW <= 0 || w <= 0 { return }
        let x = scroll.contentOffset.x
        let lo = max(0, Int((x / colW).rounded(.down)) - 1)
        let hi = min(TimelineView.dayCount - 1, Int(((x + w) / colW).rounded(.down)) + 1)
        if lo > hi { return }
        for index in lo...hi {
            let column: DayColumnView
            if let found = columns[index] {
                column = found
            } else {
                column = DayColumnView(frame: .zero)
                columns[index] = column
                scroll.insertSubview(column, aboveSubview: lines)
            }
            let frame = CGRect(x: CGFloat(index) * colW, y: 0, width: colW, height: contentH)
            column.configure(day: day(index), frame: frame, mode: mode, hourH: hourH, store: store, version: contentVersion)
        }
        for (index, column) in columns where index < lo || index > hi {
            column.removeFromSuperview()
            columns[index] = nil
        }
    }

    /// 上の段に必要な高さと、終日の予定の段の数。
    /// margin = 見えている範囲の前後、何日ぶんまで含めて数えるか(広めに数えておくと、横に動かしても高さが変わりにくい)
    private func neededHeader(margin: Int) -> (height: CGFloat, rows: Int) {
        let s = store.settings
        if colW <= 0 || scroll.bounds.width <= 0 {
            return (weekMode ? 52 : 0, 0)
        }
        if weekMode {
            let x = scroll.contentOffset.x
            let lo = Int((x / colW).rounded(.down)) - margin
            let hi = Int(((x + scroll.bounds.width - 0.5) / colW).rounded(.down)) + margin
            var maxLane = -1
            for e in store.eventsBetween(day(lo), day(max(lo, hi))) where e.solid && !e.overnight {
                if let lane = store.laneOf[e.key] {
                    maxLane = max(maxLane, lane)
                }
            }
            // 終日の予定は 4 段まで
            let rows = min(4, maxLane + 1)
            let rowH = CGFloat(s.week) + 7
            let extra: CGFloat = rows > 0 ? CGFloat(rows) * (rowH + 1.5) + 4 : 0
            return (52 + extra, rows)
        }
        let count = store.eventsOn(day(currentIndex)).filter { $0.solid && !$0.overnight }.count
        if count == 0 {
            return (0, 0)
        }
        let rowH = TimelineHeaderView.dayRowHeight(CGFloat(s.day))
        // 終日の予定が多い日でも、上の段は画面の 4 割弱まで
        let cap = max(1, Int(((bounds.height * 0.38 - 10) / (rowH + 3)).rounded(.down)))
        let rows = min(count, cap)
        return (10 + CGFloat(rows) * (rowH + 3) - 3, rows)
    }

    /// 上の段の高さを合わせる。growOnly = 足りないときに広げるだけにする(動かしている途中で、縮めて中身を上下させない)
    private func updateHeaderHeight(animated: Bool, growOnly: Bool = false) {
        let need = neededHeader(margin: (weekMode && !growOnly) ? 14 : 0)
        if growOnly && need.rows <= header.rows { return }
        if header.rows != need.rows {
            header.rows = need.rows
            header.setNeedsDisplay()
        }
        cornerLabel.isHidden = need.rows == 0
        if abs(need.height - headerH) < 0.5 { return }
        headerH = need.height
        if animated && window != nil {
            UIView.animate(
                withDuration: 0.22, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction],
                animations: {
                    self.layoutFrames()
                },
                completion: nil)
        } else {
            layoutFrames()
        }
        header.setNeedsDisplay()
    }

    private func applyTheme() {
        let theme = store.theme
        gutterContent.color = theme.sub
        gutterContent.setNeedsDisplay()
        cornerLabel.textColor = theme.sub
        headerLine.backgroundColor = theme.line
        let lineColor = theme.line.withAlphaComponent(theme.line.rgba.a * 0.4)
        for v in lineViews {
            v.backgroundColor = lineColor
        }
    }

    // MARK: 画面(SwiftUI)から

    /// 中身や場所が変わったことを受け取る。target = 左端に出す日
    func apply(contentVersion cv: Int, navVersion nv: Int, target: Date) {
        let navChanged = nv != navVersion
        let contentChanged = cv != contentVersion
        contentVersion = cv
        navVersion = nv

        if contentChanged {
            applyTheme()
            updateColumns()
            header.setNeedsDisplay()
            if laidSize != .zero {
                updateHeaderHeight(animated: false)
            }
        }
        if navChanged {
            let index = clampIndex(D.days(from: baseDay, to: target))
            if index != leftIndex || scroll.isDecelerating {
                // 近い日へは、すべるように移る
                let near = abs(index - leftIndex) <= (weekMode ? 14 : 3)
                leftIndex = index
                if laidSize != .zero {
                    let point = CGPoint(x: CGFloat(index) * colW, y: scroll.contentOffset.y)
                    scroll.setContentOffset(point, animated: near && window != nil)
                }
            }
        }
    }

    // MARK: 操作

    private func blockView(from view: UIView) -> EventBlockView? {
        var cur: UIView? = view
        while let v = cur {
            if let block = v as? EventBlockView { return block }
            if v === scroll { return nil }
            cur = v.superview
        }
        return nil
    }

    /// 予定を押すと、その予定の詳細を開く
    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        store.contentTouched()
        let point = gesture.location(in: scroll)
        guard let hit = scroll.hitTest(point, with: nil),
              let block = blockView(from: hit),
              let column = block.superview as? DayColumnView,
              let d = column.day else { return }
        store.openDay(d, key: block.key)
    }

    /// 上の段: 日付を押すとその日の予定、終日の予定を押すとその詳細
    @objc private func headerTapped(_ gesture: UITapGestureRecognizer) {
        store.contentTouched()
        let point = gesture.location(in: header)
        if let d = header.dayCell(at: point) {
            store.openDay(d)
            return
        }
        for bar in header.layoutBars() where bar.rect.contains(point) {
            if let e = bar.event {
                store.openDay(bar.day, key: e.key)
            } else {
                store.openDay(bar.day)
            }
            return
        }
    }

    private func paintGhost() {
        guard let g = ghost else { return }
        let inset: CGFloat = weekMode ? 2 : 9
        g.frame = CGRect(
            x: CGFloat(ghostIndex) * colW + 1,
            y: CGFloat(ghostA) * hourH + 1,
            width: colW - inset,
            height: CGFloat(ghostB - ghostA) * hourH - 2)
        ghostLabel.frame = g.bounds.insetBy(dx: 4, dy: 2)
        ghostLabel.text = colW < 110
            ? D.hm(ghostA) + "\n" + D.hm(ghostB)
            : "新しい予定　" + D.hm(ghostA) + "〜" + D.hm(ghostB)
    }

    /// 時間割の空いたところを長押しして、そのままなぞると、その範囲で予定の追加画面を開く(時刻は 15 分単位)
    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        let point = gesture.location(in: scroll)
        switch gesture.state {
        case .began:
            if colW <= 0 || scroll.isDecelerating { return }
            // 予定の箱の上では始めない(押すと詳細が開くのは今までどおり)
            if let hit = scroll.hitTest(point, with: nil), blockView(from: hit) != nil { return }
            let index = Int((point.x / colW).rounded(.down))
            if index < 0 || index >= TimelineView.dayCount { return }
            if !weekMode && index != currentIndex { return }
            let hour = Double(point.y / hourH)
            ghostIndex = index
            ghostAnchor = min(23.75, max(0, (hour * 4).rounded(.down) / 4))
            ghostA = ghostAnchor
            ghostB = min(24, ghostAnchor + 1)
            ghostStartY = point.y
            ghostMoved = false

            let theme = store.theme
            let g = UIView()
            g.isUserInteractionEnabled = false
            g.layer.cornerRadius = 6
            g.layer.borderWidth = 1.5
            g.layer.borderColor = theme.accent.cgColor
            g.backgroundColor = theme.accentBg
            g.clipsToBounds = true
            ghostLabel.textColor = theme.accent
            g.addSubview(ghostLabel)
            scroll.addSubview(g)
            ghost = g
            paintGhost()

            // 枠が出たあとは、スクロールやページ送りをさせない
            scroll.panGestureRecognizer.isEnabled = false
            scroll.panGestureRecognizer.isEnabled = true
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .changed:
            if ghost == nil { return }
            // 少し揺れただけなら、1 時間の枠のまま
            if !ghostMoved && abs(point.y - ghostStartY) < 10 { return }
            ghostMoved = true
            let cur = min(24, max(0, (Double(point.y / hourH) * 4).rounded() / 4))
            if cur > ghostAnchor {
                ghostA = ghostAnchor
                ghostB = max(cur, ghostAnchor + 0.25)
            } else {
                ghostA = cur
                ghostB = ghostAnchor + 0.25
            }
            paintGhost()
        case .ended:
            guard let g = ghost else { return }
            ghost = nil
            store.openForm(day: day(ghostIndex), from: ghostA, to: ghostB)
            // 追加画面が出きってから消す
            UIView.animate(
                withDuration: 0.2, delay: 0.4, options: [],
                animations: {
                    g.alpha = 0
                },
                completion: { _ in
                    g.removeFromSuperview()
                })
        case .cancelled, .failed:
            ghost?.removeFromSuperview()
            ghost = nil
        default:
            break
        }
    }

    /// 動かし終えた: 左端の日を確定する
    private func settle() {
        if colW <= 0 { return }
        let index = currentIndex
        let x = CGFloat(index) * colW
        if abs(scroll.contentOffset.x - x) > 0.5 {
            // 日の境目からずれて止まったときは、境目に合わせる
            scroll.setContentOffset(CGPoint(x: x, y: scroll.contentOffset.y), animated: true)
            return
        }
        leftIndex = index
        reportedIndex = index
        store.timelineSettled(mode, day: day(index))
        updateHeaderHeight(animated: true)
    }

    // MARK: UIScrollViewDelegate

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        dragStartIndex = currentIndex
        store.contentTouched()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if quiet { return }
        syncPinned()
        updateColumns()
        let index = currentIndex
        if index != reportedIndex {
            reportedIndex = index
            // 見出しの月は、動かしている間も追いかける(週は、見えている 7 日のまん中の日の月)
            let shownDay = weekMode ? day(index + 3) : day(index)
            let next: Date? = index == leftIndex ? nil : shownDay
            if store.previewTitle != next {
                store.previewTitle = next
            }
            // 週は、動かしている間は足りないときに広げるだけ。日は、その日に合わせる
            updateHeaderHeight(animated: true, growOnly: weekMode)
        }
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        if colW <= 0 { return }
        var index: Int
        if weekMode {
            // 勢いはそのままに、日の境目で止める
            index = Int((targetContentOffset.pointee.x / colW).rounded())
        } else {
            // 日ビューは 1 日ずつめくる
            if velocity.x > 0.25 {
                index = dragStartIndex + 1
            } else if velocity.x < -0.25 {
                index = dragStartIndex - 1
            } else {
                index = Int((scrollView.contentOffset.x / colW).rounded())
            }
            index = min(dragStartIndex + 1, max(dragStartIndex - 1, index))
        }
        targetContentOffset.pointee.x = CGFloat(clampIndex(index)) * colW
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        settle()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            settle()
        }
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        settle()
    }
}

// MARK: - SwiftUI に載せる

struct TimelinePane: UIViewRepresentable {
    let store: CalendarStore
    let mode: ViewMode
    let contentVersion: Int
    let navVersion: Int
    /// 左端に出す日
    let target: Date

    func makeUIView(context: Context) -> TimelineView {
        TimelineView(store: store, mode: mode, start: target)
    }

    func updateUIView(_ view: TimelineView, context: Context) {
        view.apply(contentVersion: contentVersion, navVersion: navVersion, target: target)
    }
}
