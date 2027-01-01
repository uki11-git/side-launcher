import SwiftUI
import UIKit

// 月表示。
// 横に長い 1 本の帯にページを並べ、iOS 標準のスクロール(ページ送り)でめくる。指の速さの引き継ぎや、
// 端でのはね返り、めくっている途中でのつかみ直しは、すべて iOS に任せる。
// ページの中身(日付・予定の帯)は 1 枚の絵として描くので、めくっている間は絵を横にずらすだけで済む。

/// 月表示の 1 週間ぶん(描くのに必要なものを、あらかじめ計算しておく)
struct MonthWeekData {
    let start: Date
    let items: [LaneItem]
}

// MARK: - 1 ページの絵

/// 1 ページぶんの日付と予定を描く
final class MonthCanvasView: UIView {
    var desc: MonthPageDesc?
    var weeks: [MonthWeekData] = []
    weak var store: CalendarStore?
    var selected: Date?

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

    private func drawText(_ text: String, at point: CGPoint, font: UIFont, color: UIColor) {
        (text as NSString).draw(at: point, withAttributes: [.font: font, .foregroundColor: color])
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let desc = desc, let store = store, desc.weeks > 0 else { return }
        let theme = store.theme
        let s = store.settings
        let width = bounds.width
        let height = bounds.height
        if width < 20 || height < 20 { return }

        let colW = (width - 4) / 7
        let rowH = height / CGFloat(desc.weeks)
        let fm = CGFloat(s.month)
        let today = store.today
        let refMonth = D.parts(desc.ref).m
        let badge = s.otherMonth.badge
        let gray = s.otherMonth.gray
        let lineW: CGFloat = 0.5

        let numFont = UIFont.systemFont(ofSize: 13, weight: .regular)
        let numBold = UIFont.systemFont(ofSize: 13, weight: .bold)
        let barFont = UIFont.systemFont(ofSize: fm, weight: .semibold)
        let hourFont = UIFont.systemFont(ofSize: fm, weight: .medium)
        let moreFont = UIFont.systemFont(ofSize: fm * 0.95, weight: .semibold)
        let darkInk = UIColor(hex: "#1c1c1e")
        // 1 日のマスの幅が、文字の大きさの 9 倍以上あれば「9:00」、狭ければ「9」と出す
        let wideCell = colW >= fm * 9

        for (rowIndex, week) in weeks.enumerated() {
            let y0 = CGFloat(rowIndex) * rowH
            let ws = week.start

            // ---- マスの地(ほかの月を薄いグレーに)と日付 ----
            for i in 0..<7 {
                let day = D.addDays(ws, i)
                let p = D.parts(day)
                let x0 = 2 + CGFloat(i) * colW
                let isOther = p.m != refMonth && p.m != desc.also
                let isToday = day == today
                let isFirst = p.d == 1 && badge

                if gray && isOther && day != selected {
                    theme.other2.setFill()
                    ctx.fill(CGRect(x: x0, y: y0, width: colW, height: rowH))
                }

                let text = isFirst ? "\(p.m)/1" : "\(p.d)"
                let font = (isToday || isFirst) ? numBold : numFont
                let textW = text.drawnWidth(font)
                var boxH: CGFloat = 20
                var minW: CGFloat = 20
                var top = y0 + 5
                var radius: CGFloat = 10
                if isToday {
                    // 今日の印は、ひと回り大きくする(文字の大きさは、ほかの日付と同じ)
                    boxH = 25
                    top = y0 + 2
                    if s.todayMark == .square {
                        minW = 29
                        radius = 7
                    } else {
                        minW = 25
                        radius = 12.5
                    }
                }
                let boxW = max(minW, textW + (isFirst ? 12 : 0))
                let box = CGRect(x: x0 + (colW - boxW) / 2, y: top, width: boxW, height: boxH)

                var color = theme.ink
                var shadowed = theme.shadow != nil
                if isToday {
                    theme.accent.setFill()
                    UIBezierPath(roundedRect: box, cornerRadius: radius).fill()
                    color = .white
                    shadowed = false
                } else if isFirst {
                    theme.ink.setFill()
                    UIBezierPath(roundedRect: box, cornerRadius: radius).fill()
                    if theme.photo {
                        color = theme.inkDark ? .white : darkInk
                    } else {
                        color = theme.bg
                    }
                    shadowed = false
                } else if gray && isOther {
                    color = theme.sub.withAlphaComponent(theme.sub.rgba.a * 0.6)
                } else if i == 0 || store.holidays.contains(D.key(day)) {
                    color = theme.sun
                } else if i == 6 {
                    color = theme.sat
                }

                if shadowed, let shadow = theme.shadow {
                    ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 2, color: shadow.cgColor)
                }
                drawText(text, at: CGPoint(x: box.midX - textW / 2, y: box.midY - font.lineHeight / 2), font: font, color: color)
                if shadowed {
                    ctx.setShadow(offset: .zero, blur: 0, color: nil)
                }
            }

            // ---- 週の下の線 ----
            theme.line.setFill()
            ctx.fill(CGRect(x: 2, y: y0 + rowH - lineW, width: width - 4, height: lineW))

            // ---- 予定 ----
            // 予定を何段出せるか。ふつうの行間で数え、少し詰めればもう 1 段入るときは、その週だけ行間を詰めて 1 段増やす
            let room = rowH - 30
            func rowsAt(_ rh: CGFloat, _ gap: CGFloat) -> Int {
                Int(((room + gap) / (rh + gap)).rounded(.down))
            }
            var maxRows = max(1, rowsAt(fm * 1.5, 1.5))
            let tight = week.items.contains(where: { $0.lane >= maxRows }) && rowsAt(fm * 1.3, 1) > maxRows
            if tight {
                maxRows += 1
            }
            let rh: CGFloat = tight ? fm * 1.3 : fm * 1.5
            let gap: CGFloat = tight ? 1 : 1.5
            let top = y0 + 28

            // 入りきらない日だけ、いちばん下の段を「+2」に使う。入りきる日は、いちばん下の段まで予定を出す
            var over = [Bool](repeating: false, count: 7)
            for item in week.items where item.lane >= maxRows {
                for d in item.a...item.b {
                    over[d] = true
                }
            }
            var hiddenCount = [Int](repeating: 0, count: 7)

            for item in week.items {
                var fits = item.lane < maxRows - 1
                if !fits && item.lane == maxRows - 1 {
                    fits = true
                    for d in item.a...item.b where over[d] {
                        fits = false
                    }
                }
                if !fits {
                    for d in item.a...item.b {
                        hiddenCount[d] += 1
                    }
                    continue
                }

                let e = item.event
                let x = 2 + CGFloat(item.a) * colW
                let w = CGFloat(item.b - item.a + 1) * colW
                let y = top + CGFloat(item.lane) * (rh + gap)
                let past = s.dimPast && D.addDays(ws, item.b) < today

                ctx.saveGState()
                if past {
                    ctx.setAlpha(0.5)
                }

                if e.solid {
                    // 色の帯。前の週から続く側・次の週へ続く側は、角を落としてつながりを示す
                    let cont = e.sd < ws
                    let go = e.ed > D.addDays(ws, 6)
                    let left = x + (cont ? 0 : 1)
                    let right = x + w - (go ? 0 : 1)
                    let bar = CGRect(x: left, y: y, width: max(0, right - left), height: rh)
                    var corners: UIRectCorner = []
                    if !cont {
                        corners.insert(.topLeft)
                        corners.insert(.bottomLeft)
                    }
                    if !go {
                        corners.insert(.topRight)
                        corners.insert(.bottomRight)
                    }
                    e.color.setFill()
                    UIBezierPath(roundedRect: bar, byRoundingCorners: corners, cornerRadii: CGSize(width: 3, height: 3)).fill()
                    ctx.clip(to: bar)
                    let ink: UIColor = store.darkText(e) ? darkInk : .white
                    drawText(e.title, at: CGPoint(x: bar.minX + 3, y: y + (rh - barFont.lineHeight) / 2), font: barFont, color: ink)
                } else {
                    // 時刻つきの予定: 背景なし。カレンダーの色は左の点だけに使う(終日の帯と見分けやすくする)
                    let area = CGRect(x: x + 1, y: y, width: max(0, w - 4), height: rh)
                    var useShadow = theme.shadow != nil
                    if let plate = theme.plate {
                        plate.setFill()
                        UIBezierPath(roundedRect: CGRect(x: x + 1, y: y, width: max(0, w - 2), height: rh), cornerRadius: 3).fill()
                        useShadow = false
                    }
                    let dot = fm * 0.5
                    let dotRect = CGRect(x: area.minX + fm * 0.15, y: y + (rh - dot) / 2, width: dot, height: dot)
                    e.color.setFill()
                    ctx.fillEllipse(in: dotRect)
                    theme.ink.withAlphaComponent(0.35).setStroke()
                    ctx.setLineWidth(0.5)
                    ctx.strokeEllipse(in: dotRect.insetBy(dx: -0.25, dy: -0.25))

                    ctx.clip(to: area)
                    if useShadow, let shadow = theme.shadow {
                        ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 2, color: shadow.cgColor)
                    }
                    var tx = area.minX + fm * 0.9
                    let ty = y + (rh - barFont.lineHeight) / 2
                    if s.showTime {
                        let h = D.cal.component(.hour, from: e.start)
                        let m = D.cal.component(.minute, from: e.start)
                        let label = wideCell ? "\(h):" + (m < 10 ? "0\(m)" : "\(m)") : "\(h)"
                        drawText(label, at: CGPoint(x: tx, y: ty), font: hourFont, color: theme.sub)
                        tx += label.drawnWidth(hourFont) + 3
                    }
                    drawText(e.title, at: CGPoint(x: tx, y: ty), font: barFont, color: theme.ink)
                }
                ctx.restoreGState()
            }

            // ---- 入りきらない分の「+2」 ----
            for i in 0..<7 where hiddenCount[i] > 0 {
                let text = "+\(hiddenCount[i])"
                let textW = text.drawnWidth(moreFont)
                let x = 2 + CGFloat(i) * colW + (colW - textW) / 2
                let y = top + CGFloat(maxRows - 1) * (rh + gap) + (rh - moreFont.lineHeight) / 2
                drawText(text, at: CGPoint(x: x, y: y), font: moreFont, color: theme.sub)
            }
        }
    }
}

// MARK: - 1 ページ

/// 月表示の 1 ページ。絵の下に、押した日の地(淡い水色)を敷く。押す日を替えると、地がすべるように移る
final class MonthTileView: UIView {
    private let canvas = MonthCanvasView()
    private let selView = UIView()
    private var desc: MonthPageDesc?
    private var version = -1
    private var selected: Date?
    private weak var store: CalendarStore?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        selView.isUserInteractionEnabled = false
        selView.isHidden = true
        selView.layer.cornerRadius = 5
        addSubview(selView)
        canvas.frame = bounds
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(canvas)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ d: MonthPageDesc, store: CalendarStore, version v: Int) {
        if desc == d && version == v { return }
        desc = d
        version = v
        self.store = store

        var weeks: [MonthWeekData] = []
        let all = store.eventsBetween(d.start, D.addDays(d.start, d.weeks * 7 - 1))
        for w in 0..<max(0, d.weeks) {
            let ws = D.addDays(d.start, w * 7)
            let we = D.addDays(ws, 6)
            let list = all.filter { $0.ed >= ws && $0.sd <= we }
            weeks.append(MonthWeekData(start: ws, items: Arrange.lanes(list, weekStart: ws)))
        }
        canvas.desc = d
        canvas.weeks = weeks
        canvas.store = store
        canvas.selected = selected
        canvas.setNeedsDisplay()
        placeSelection(animated: false)
    }

    /// その場所にある日
    func day(at point: CGPoint) -> Date? {
        guard let d = desc, d.weeks > 0, bounds.width > 4, bounds.height > 0 else { return nil }
        let colW = (bounds.width - 4) / 7
        let rowH = bounds.height / CGFloat(d.weeks)
        let col = Int(((point.x - 2) / colW).rounded(.down))
        let row = Int((point.y / rowH).rounded(.down))
        if col < 0 || col > 6 || row < 0 || row >= d.weeks { return nil }
        return D.addDays(d.start, row * 7 + col)
    }

    private func cellRect(for day: Date?) -> CGRect? {
        guard let day = day, let d = desc, d.weeks > 0, bounds.width > 4 else { return nil }
        let i = D.days(from: d.start, to: day)
        if i < 0 || i >= d.weeks * 7 { return nil }
        let colW = (bounds.width - 4) / 7
        let rowH = bounds.height / CGFloat(d.weeks)
        return CGRect(x: 2 + CGFloat(i % 7) * colW, y: CGFloat(i / 7) * rowH, width: colW, height: rowH)
            .insetBy(dx: 0.5, dy: 0.5)
    }

    func setSelected(_ day: Date?, animated: Bool) {
        if selected == day { return }
        selected = day
        canvas.selected = day
        if store?.settings.otherMonth.gray == true {
            // グレーの地は、押した日のマスには塗らない
            canvas.setNeedsDisplay()
        }
        placeSelection(animated: animated)
    }

    private func placeSelection(animated: Bool) {
        guard let target = cellRect(for: selected) else {
            selView.isHidden = true
            return
        }
        selView.backgroundColor = store?.theme.selBg
        let wasHidden = selView.isHidden
        selView.isHidden = false
        if animated && !wasHidden {
            UIView.animate(
                withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction],
                animations: {
                    self.selView.frame = target
                },
                completion: nil)
        } else if animated {
            selView.frame = target
            selView.alpha = 0
            UIView.animate(withDuration: 0.18) {
                self.selView.alpha = 1
            }
        } else {
            selView.frame = target
            selView.alpha = 1
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let target = cellRect(for: selected) {
            selView.frame = target
        }
    }
}

// MARK: - めくる部品

final class MonthPagerView: UIView, UIScrollViewDelegate {
    /// 前後 100 年ぶんのページを、あらかじめ並べたことにしておく(実際に作るのは、見えている前後の数枚だけ)
    private static let pageCount = 2401

    /// 帯を入れる箱。「その日の予定」で下が隠れるとき、これを上へずらす
    private let holder = UIView()
    private var shift: CGFloat = 0
    private var cover: CGFloat = 0
    private let scroll = UIScrollView()
    private var tiles: [Int: MonthTileView] = [:]
    private var current = 1200
    private var nearest = 1200
    private var laidSize: CGSize = .zero
    private var quiet = false
    private let store: CalendarStore
    private var contentVersion = -1
    private var navVersion = -1
    private var selected: Date?

    init(store: CalendarStore) {
        self.store = store
        super.init(frame: .zero)
        backgroundColor = .clear
        scroll.isPagingEnabled = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.scrollsToTop = false
        scroll.alwaysBounceHorizontal = true
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.backgroundColor = .clear
        scroll.delegate = self
        clipsToBounds = true
        addSubview(holder)
        holder.addSubview(scroll)
        scroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        store.monthSlide = { [weak self] n in
            self?.slide(by: n) ?? false
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func tileFrame(_ index: Int) -> CGRect {
        CGRect(x: CGFloat(index) * bounds.width, y: 0, width: bounds.width, height: bounds.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        if size != laidSize {
            // 画面の大きさや向きが変わった: 同じページが見えるよう、位置を合わせ直す
            laidSize = size
            quiet = true
            // ずらしている間は frame を使えないので、大きさと中心で決める
            holder.bounds = CGRect(origin: .zero, size: size)
            holder.center = CGPoint(x: size.width / 2, y: size.height / 2)
            scroll.frame = CGRect(origin: .zero, size: size)
            scroll.contentSize = CGSize(width: size.width * CGFloat(MonthPagerView.pageCount), height: size.height)
            scroll.contentOffset = CGPoint(x: CGFloat(current) * size.width, y: 0)
            quiet = false
            for (index, tile) in tiles {
                tile.frame = tileFrame(index)
            }
            updateShift(animated: false)
        }
        updateTiles()
    }

    /// 選んだ日の週が「その日の予定」に隠れないように、月を上へずらす。
    /// できれば前後の週も見えるようにし、今の位置のままで見えるなら動かさない
    private func updateShift(animated: Bool) {
        let height = bounds.height
        if height <= 0 { return }
        var next: CGFloat = 0
        if cover > 0 {
            next = min(shift, cover)
            let page = store.pageAt(0)
            if let day = selected, page.weeks > 0 {
                let i = D.days(from: page.start, to: day)
                if i >= 0 && i < page.weeks * 7 {
                    let row = i / 7
                    let rowH = height / CGFloat(page.weeks)
                    let visible = height - cover
                    let lowest = max(0, CGFloat(min(row + 2, page.weeks)) * rowH - visible)
                    let highest = CGFloat(max(0, row - 1)) * rowH
                    if lowest <= highest {
                        next = min(max(next, lowest), highest)
                    } else {
                        // 前後までは入らない: 選んだ週の上の端が切れない範囲で、次の週を優先する
                        next = min(lowest, CGFloat(row) * rowH)
                    }
                }
            }
        }
        if abs(next - shift) < 0.5 { return }
        shift = next
        let move = CGAffineTransform(translationX: 0, y: -next)
        if animated && window != nil {
            UIView.animate(
                withDuration: 0.36, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction],
                animations: {
                    self.holder.transform = move
                },
                completion: nil)
        } else {
            holder.transform = move
        }
    }

    /// 見えているページと、その両隣を用意する。離れたページは片づける
    private func updateTiles() {
        let w = bounds.width
        if w <= 0 || bounds.height <= 0 { return }
        let x = scroll.contentOffset.x
        let first = Int((x / w).rounded(.down))
        let last = Int(((x + w - 1) / w).rounded(.down))
        let lo = max(0, first - 1)
        let hi = min(MonthPagerView.pageCount - 1, last + 1)
        if lo > hi { return }

        for index in lo...hi {
            let tile: MonthTileView
            if let found = tiles[index] {
                tile = found
            } else {
                tile = MonthTileView(frame: tileFrame(index))
                tiles[index] = tile
                scroll.addSubview(tile)
            }
            tile.configure(store.pageAt(index - current), store: store, version: contentVersion)
            tile.setSelected(selected, animated: false)
        }
        for (index, tile) in tiles where index < lo || index > hi {
            tile.removeFromSuperview()
            tiles[index] = nil
        }
    }

    /// 画面(SwiftUI)から、中身や場所が変わったことを受け取る
    func apply(contentVersion cv: Int, navVersion nv: Int, selected sel: Date?, cover cov: CGFloat) {
        let navChanged = nv != navVersion
        let contentChanged = cv != contentVersion
        contentVersion = cv
        navVersion = nv

        if navChanged {
            // ボタンなどで場所が変わった: 位置はそのままに、ページの中身を入れ替える
            let w = bounds.width
            if w > 0 {
                let x = CGFloat(current) * w
                if abs(scroll.contentOffset.x - x) > 0.5 {
                    quiet = true
                    scroll.setContentOffset(CGPoint(x: x, y: 0), animated: false)
                    quiet = false
                }
            }
            nearest = current
        }
        if sel != selected {
            selected = sel
            for tile in tiles.values {
                tile.setSelected(sel, animated: true)
            }
        }
        cover = cov
        if navChanged || contentChanged {
            updateTiles()
        }
        updateShift(animated: true)
    }

    /// 指でめくったときと同じ動きで、n ページ送る
    private func slide(by n: Int) -> Bool {
        let w = bounds.width
        if w <= 0 || window == nil || scroll.isDragging || scroll.isDecelerating { return false }
        let target = current + n
        if target < 0 || target >= MonthPagerView.pageCount { return false }
        scroll.setContentOffset(CGPoint(x: CGFloat(target) * w, y: 0), animated: true)
        return true
    }

    /// めくり終えた: 見ている月を確定する
    private func settle() {
        let w = bounds.width
        if w <= 0 { return }
        let index = Int((scroll.contentOffset.x / w).rounded())
        let moved = index - current
        store.commitMonthSlide(moved)
        current = index
        nearest = index
        updateTiles()
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let w = bounds.width
        if w <= 0 { return }
        let point = gesture.location(in: scroll)
        let index = Int((point.x / w).rounded(.down))
        guard let tile = tiles[index], let day = tile.day(at: scroll.convert(point, to: tile)) else { return }
        store.contentTouched()
        store.openDay(day)
    }

    // MARK: UIScrollViewDelegate

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        store.contentTouched()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if quiet { return }
        updateTiles()
        let w = bounds.width
        if w <= 0 { return }
        // 見出しの月は、めくっている間も追いかける
        let index = Int((scroll.contentOffset.x / w).rounded())
        if index != nearest {
            nearest = index
            let next: Date? = index == current ? nil : store.pageAt(index - current).ref
            if store.previewTitle != next {
                store.previewTitle = next
            }
        }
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

struct MonthPager: UIViewRepresentable {
    let store: CalendarStore
    let contentVersion: Int
    let navVersion: Int
    let selected: Date?
    /// 下から出した「その日の予定」が隠している高さ
    let cover: CGFloat

    func makeUIView(context: Context) -> MonthPagerView {
        MonthPagerView(store: store)
    }

    func updateUIView(_ view: MonthPagerView, context: Context) {
        view.apply(contentVersion: contentVersion, navVersion: navVersion, selected: selected, cover: cover)
    }
}
