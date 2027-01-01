import SwiftUI
import UIKit

// 「月カレンダー」(特大)。
// 今週から 4 週間ぶん(または今月の 1 か月ぶん)の予定を、まとめて出す。
// 予定の多い週ほど高くし、入りきらないときは文字を少しずつ小さくする。日付を押すと、その日を開く。

final class MonthXLBuilder {
    struct Options {
        /// 文字の大きさ("自動"・"小"・"標準"・"大"・"特大"・"数字で指定")
        var size: String = "標準"
        var points: Double = 9
        /// 表示する期間。"weeks" = 今週から 4 週間、"month" = 今月
        var range: String = "weeks"
        /// 文字の大きさのそろえ方。"week" = 週ごと、"month" = 月全体、"fixed" = 設定の大きさで固定、"day" = 日ごと
        var align: String = "week"
        /// 開始時刻の見せ方。"off"・"B"・"C"・"D"
        var time: String = "off"
        /// 背景。"標準" か、色の名前か、"写真"
        var background: String = "標準"
        /// 写真の背景のとき、文字を白にするか(false は黒)
        var photoWhite: Bool = true
        /// 写真の上の文字の濃さ(0.4〜1)
        var photoText: Double = 1
    }

    /// 予定の入れ方。size = 文字、chip = 1 件の高さ、time = 時刻の文字、gap = 予定の間、tight = 詰めた形か
    struct Fit {
        let size: Double
        let chip: Double
        let time: Double
        let gap: Double
        let tight: Bool
    }

    struct DayCell {
        let d: Date
        let list: [WEvent]
    }

    let env: WEnv
    let options: Options
    let sizes: WeekCalendarBuilder.Sizes

    // 色
    let GROUND: WColor
    let GROUND_PAIR: [WColor]
    let INK: WColor
    let TODAY_COLOR: UIColor
    /// 日曜と土曜の日付の色
    let SUNDAY: UIColor
    let SATURDAY: UIColor
    let GRAY: WColor
    /// 写真の背景か
    let usePhoto: Bool
    /// 今日の丸や札の上に書く文字の色(写真の背景のとき)
    let ON_TODAY: UIColor
    /// 過ぎた予定の濃さ
    let PAST: Double

    // 日付
    let FIRST_DAY: Int = 0
    let SIDE_MARGIN: Double = 12
    let byWeeks: Bool
    let gridStart: Date
    let weekCount: Int

    let DATE_H: Double = 14.5
    let DATE_TOP: Double = 1.5
    /// 線と日付の分。この下に予定を並べる
    let WEEK_TOP: Double = 17

    init(env: WEnv, options: Options) {
        self.env = env
        self.options = options
        if options.size == "自動" {
            sizes = WeekCalendarBuilder.Sizes(text: 10, chip: 14, week: 10, date: 13)
        } else if options.size == "数字で指定" {
            sizes = WeekCalendarBuilder.sizeFor(options.points)
        } else {
            sizes = WeekCalendarBuilder.SIZES[options.size] ?? WeekCalendarBuilder.Sizes(text: 8, chip: 11.5, week: 9, date: 12)
        }

        if let theme = WeekCalendarBuilder.THEMES[options.background], theme.light.count >= 6, theme.dark.count >= 6 {
            GROUND = WColor(theme.light[0], theme.dark[0])
            GROUND_PAIR = [WColor(theme.light[0], theme.dark[0]), WColor(theme.light[1], theme.dark[1])]
            INK = WColor(theme.light[2], theme.dark[2])
            TODAY_COLOR = UIColor(hex: XL.ACCENTS[options.background] ?? "#1f6fd6")
            GRAY = WColor(theme.light[2], theme.dark[2], alpha: 0.62)
            usePhoto = false
            ON_TODAY = UIColor.white
            SUNDAY = UIColor(hex: env.dark ? theme.dark[4] : theme.light[4])
            SATURDAY = UIColor(hex: env.dark ? theme.dark[5] : theme.light[5])
        } else if options.background == WidgetPrefs.photo {
            // 写真の上: 文字は白か黒のどちらか(ライト・ダークで変えない)
            let inkHex = options.photoWhite ? "#ffffff" : "#1c1c1e"
            GROUND = WColor("#000000")
            GROUND_PAIR = []
            let strength = max(0.4, min(1, options.photoText))
            INK = WColor(inkHex, alpha: strength)
            TODAY_COLOR = UIColor(hex: inkHex)
            GRAY = WColor(inkHex, alpha: 0.8 * strength)
            usePhoto = true
            ON_TODAY = UIColor(hex: options.photoWhite ? "#1c1c1e" : "#ffffff")
            SUNDAY = UIColor(hex: options.photoWhite ? "#ffb3b8" : "#a3122a")
            SATURDAY = UIColor(hex: options.photoWhite ? "#bcd0ff" : "#1b3a94")
        } else {
            GROUND = WColor("#ffffff", WK.DARK_BG_LARGE)
            GROUND_PAIR = []
            INK = WColor("#1c1c1e", "#ffffff")
            // 今日の目印(アプリと同じ青)
            TODAY_COLOR = UIColor(hex: "#1f6fd6")
            GRAY = WColor("#6e6e73", "#98989d")
            usePhoto = false
            ON_TODAY = UIColor.white
            SUNDAY = UIColor(hex: env.dark ? "#ff7177" : "#d2333a")
            SATURDAY = UIColor(hex: env.dark ? "#8ea8ff" : "#2f5bd0")
        }
        PAST = env.settings.dimPast ? 0.5 : 1

        let today = env.today
        let weeks = options.range != "month"
        byWeeks = weeks
        let monthStart = D.firstOfMonth(today)
        let lead = (D.weekday(monthStart) + 7) % 7
        if weeks {
            gridStart = D.addDays(today, -((D.weekday(today) + 7) % 7))
            weekCount = 4
        } else {
            gridStart = D.addDays(monthStart, -lead)
            // 今月のときは 4〜6 週
            weekCount = Int((Double(lead + D.daysInMonth(monthStart)) / 7).rounded(.up))
        }
    }

    // MARK: 小さな道具

    private var timeSize: Double {
        min(13, max(6.5, sizes.text - 1))
    }

    /// 文字の色に、濃さを掛けた色
    private func inkColor(_ alpha: Double) -> UIColor {
        let base = INK.ui(env.dark)
        return base.withAlphaComponent(base.rgba.a * CGFloat(max(0, min(1, alpha))))
    }

    /// 日付の数字を薄くする日(今月のときの、今月以外の日)
    private func isFaint(_ d: Date) -> Bool {
        !byWeeks && !D.sameMonth(d, env.today)
    }

    /// その日に始まる、終日でない予定だけに時刻を付ける
    private func styleOf(_ e: WEvent, _ day: Date) -> String {
        (e.isAllDay || e.startDate < day) ? "off" : options.time
    }

    // MARK: 入れ方を決める

    /// 予定の入れ方の候補。前から順に試し、全部の予定が入るものを使う。
    /// 1 つ目は設定どおり。2 つ目からは時刻も 1 行に収め、文字を少しずつ小さくする(最小 6pt)
    private func makeFits() -> [Fit] {
        let base = sizes.text
        var fits: [Fit] = [Fit(size: base, chip: sizes.chip, time: timeSize, gap: 1, tight: false)]
        let candidates: [Double] = [base, 10, 9, 8, 7, 6.5, 6]
        for size in candidates {
            if size > base { continue }
            if fits.contains(where: { $0.tight && $0.size == size }) { continue }
            fits.append(Fit(size: size, chip: ((size * 1.2 + 0.6) * 10).rounded() / 10, time: max(5, size * 0.85), gap: 0.6, tight: true))
        }
        return fits
    }

    private func heightOf(_ e: WEvent, _ day: Date, _ f: Fit) -> Double {
        if !f.tight && styleOf(e, day) == "C" {
            return ((f.size + f.time) * 1.2).rounded(.up) + 3
        }
        return f.chip
    }

    private func totalHeight(_ list: [WEvent], _ day: Date, _ f: Fit) -> Double {
        var sum: Double = 0
        for e in list {
            sum += heightOf(e, day, f) + f.gap
        }
        return sum
    }

    /// その入れ方で、1 週間のうち一番予定の多い日に必要な高さ
    private func need(_ week: [DayCell], _ f: Fit) -> Double {
        var m: Double = 0
        for cell in week {
            m = max(m, totalHeight(cell.list, cell.d, f))
        }
        return m
    }

    private func total(_ list: [Double]) -> Double {
        var sum: Double = 0
        for v in list {
            sum += v
        }
        return sum
    }

    /// 予定の多い週ほど高くなるように、使える高さ room を週に分ける
    private func shareHeights(_ weeks: [[DayCell]], _ room: Double, _ fits: [Fit]) -> [Double] {
        var needs: [[Double]] = []
        for week in weeks {
            var row: [Double] = []
            for f in fits {
                row.append(max(fits[0].chip, need(week, f)))
            }
            needs.append(row)
        }
        var level = [Int](repeating: 0, count: weeks.count)
        let heights: ([Int]) -> [Double] = { levels in
            var out: [Double] = []
            for i in 0..<needs.count {
                var m = needs[i][0]
                var j = 1
                while j <= levels[i] && j < needs[i].count {
                    m = min(m, needs[i][j])
                    j += 1
                }
                out.append(m)
            }
            return out
        }
        // 入りきるまで、一番高い週から詰めていく
        while total(heights(level)) > room {
            let now = heights(level)
            var pick = -1
            for i in 0..<now.count {
                if level[i] < fits.count - 1 && (pick < 0 || now[i] > now[pick]) {
                    pick = i
                }
            }
            if pick < 0 { break }
            level[pick] += 1
        }
        var result = heights(level)
        if total(result) > room {
            // 全部詰めても入らないときは、高い週の上をそろえて切る
            var low: Double = 0
            var high: Double = result.max() ?? 0
            for _ in 0..<30 {
                let mid = (low + high) / 2
                var cut: [Double] = []
                for h in result {
                    cut.append(min(h, mid))
                }
                if total(cut) > room {
                    high = mid
                } else {
                    low = mid
                }
            }
            var clipped: [Double] = []
            for h in result {
                clipped.append(min(h, low))
            }
            result = clipped
        }
        let extra = max(0, room - total(result)) / Double(max(1, weeks.count))
        var out: [Double] = []
        for h in result {
            out.append(h + extra)
        }
        return out
    }

    /// 1 日分: 全部入る入れ方を選ぶ。どれでも入らなければ、一番詰めた形で入る分だけ
    private func pickFit(_ list: [WEvent], _ day: Date, _ room: Double, _ fits: [Fit]) -> (f: Fit, shown: [WEvent]) {
        var f = fits[fits.count - 1]
        for x in fits {
            if totalHeight(list, day, x) <= room + 0.05 {
                f = x
                break
            }
        }
        var n = 0
        var left = room + 0.05
        while n < list.count && left >= heightOf(list[n], day, f) + f.gap {
            left -= heightOf(list[n], day, f) + f.gap
            n += 1
        }
        return (f, Array(list.prefix(n)))
    }

    // MARK: 1 週間ぶんを絵に描く

    private func drawEvent(_ back: DrawContext, _ ink: DrawContext, _ e: WEvent, _ day: Date, _ x: Double, _ y: Double, _ width: Double, _ f: Fit) {
        let style = styleOf(e, day)
        let h = heightOf(e, day, f)
        let size = f.size
        let small = f.time
        let title = e.title.isEmpty ? "(無題)" : e.title
        // 過ぎた日は薄く(アプリの設定で切れる)
        let a: Double = day < env.today ? PAST : 1
        let tone = UIColor(hex: e.hex, alpha: CGFloat(a))
        if e.isAllDay {
            // 終日: カレンダーの色で塗り、文字は白か黒
            XL.drawBox(back, x, y, width, h, f.tight ? 2 : 3, tone)
            let inkHex = XL.inkFor(e, env.settings)
            XL.drawLine(back, XL.fit(title, width - 1, size), x + 1, y, size * 20, h, true, size, UIColor(hex: inkHex, alpha: CGFloat(a)))
            return
        }
        // 時刻つき: 色の点と文字(アプリの月表示と同じ)。色や写真の背景のときは、設定で半透明の板を敷ける
        if let plate = WK.plate(env)?.ui(env.dark) {
            XL.drawBox(back, x, y, width, h, 2.5, plate)
        }
        let solid = inkColor(a)
        let soft = inkColor(0.62 * a)
        let dot = size * 0.5
        let pad = size * 0.9
        if style == "C" && !f.tight {
            // 2 行: 上に時刻、下に予定名
            let first = small * 1.2 + 1
            XL.drawBox(back, x + size * 0.15, y + first + (size * 1.2 - dot) / 2, dot, dot, dot / 2, tone)
            XL.drawLine(ink, XL.timeOf(e.startDate), x + pad, y, width - pad, first, false, small, soft)
            XL.drawLine(ink, XL.fit(title, width - pad, size), x + pad, y + first, size * 20, size * 1.2, true, size, solid)
            return
        }
        XL.drawBox(back, x + size * 0.15, y + (h - dot) / 2, dot, dot, dot / 2, tone)
        var left = x + pad
        var room = width - pad
        // 時刻を出す設定のときは、点のあとに時刻(「時だけ」は数字だけ)を書く
        var time = ""
        if style == "D" {
            time = String(XL.hourOf(e.startDate))
        } else if style == "B" && !f.tight {
            time = XL.timeOf(e.startDate)
        } else if style == "B" || style == "C" {
            time = XL.shortTime(e.startDate)
        }
        if !time.isEmpty {
            let w = XL.widthOf(time, small) + 2
            XL.drawLine(ink, time, left, y, w, h, false, small, soft)
            left += w
            room -= w
        }
        XL.drawLine(ink, XL.fit(title, room, size), left, y, size * 20, h, true, size, solid)
    }

    private func drawDate(_ back: DrawContext, _ ink: DrawContext, _ d: Date, _ x: Double, _ width: Double, _ y: Double, _ h: Double) {
        let size = sizes.date - 1
        let p = D.parts(d)
        // 月が替わる日(1 日)は「1/1」のように書き、札にする
        let first = p.d == 1
        let text = first ? String(p.m) + "/1" : String(p.d)
        let isToday = d == env.today
        let inMonth = !isFaint(d)
        let wd = D.weekday(d)
        let pill: Double = first ? min(width - 2, XL.widthOf(text, size).rounded(.up) + 9) : h
        if isToday {
            XL.drawBox(back, x + (width - pill) / 2, y, pill, h, h / 2, TODAY_COLOR)
            XL.drawLine(back, text, x, y, width, h, true, size, usePhoto ? ON_TODAY : UIColor.white, center: true)
        } else if first {
            // 札の色は、ライトでもダークでも読める濃いグレー(写真の背景では文字の色)
            XL.drawBox(back, x + (width - pill) / 2, y, pill, h, h / 2, usePhoto ? TODAY_COLOR : UIColor(hex: "#3a3a3c"))
            XL.drawLine(back, text, x, y, width, h, true, size, usePhoto ? ON_TODAY : UIColor.white, center: true)
        } else if inMonth && (wd == 0 || wd == 6) {
            XL.drawLine(back, text, x, y, width, h, false, size, wd == 0 ? SUNDAY : SATURDAY, center: true)
        } else {
            XL.drawLine(ink, text, x, y, width, h, false, size, inkColor(inMonth ? 1 : 0.32), center: true)
        }
    }

    private func addWeekImage(_ body: WNode, _ week: [DayCell], _ colW: Double, _ room: Double, _ fits: [Fit]) {
        let width = colW * 7
        let height = WEEK_TOP + room
        // back = 色のついたもの、ink = 文字と線。ink は 1 日ずつ、その日の幅の中だけに描く
        let back = DrawContext(width, height, scale: env.scale)
        let ink = DrawContext(width, height, scale: env.scale)
        for (i, cell) in week.enumerated() {
            let x = colW * Double(i)
            ink.beginClip(WRect(x, 0, colW, height))
            // 今日は日付の丸だけで示し、月が替わる日は「1/1」の札にする(列に色は敷かない。アプリと同じ)
            ink.setFillColor(inkColor(0.16))
            ink.fillRect(WRect(x, 0, colW, 0.5))
            let picked = pickFit(cell.list, cell.d, room, fits)
            drawDate(back, ink, cell.d, x, colW, DATE_TOP, DATE_H)
            if cell.list.count > picked.shown.count {
                let side = (colW - DATE_H) / 2
                XL.drawLine(ink, "+" + String(cell.list.count - picked.shown.count), x + colW - side, DATE_TOP, side, DATE_H, true, 7, inkColor(0.62), center: true)
            }
            var y = WEEK_TOP
            for e in picked.shown {
                drawEvent(back, ink, e, cell.d, x + 1, y, colW - 2, picked.f)
                y += heightOf(e, cell.d, picked.f) + picked.f.gap
            }
            ink.endClip()
        }
        back.append(ink)

        let row = body.addStack()
        row.layoutHorizontally()
        row.spacing = 0
        row.size = WSize(width, height)
        row.backgroundImage = back.getImage()
        for cell in week {
            // 押すと、その日を開く
            let box = row.addStack()
            box.size = WSize(colW, height)
            box.url = env.appURL(day: cell.d)
        }
    }

    // MARK: 組み立て

    private func centered(_ parent: WNode, _ width: Double, _ height: Double) -> WNode {
        let s = parent.addStack()
        s.layoutHorizontally()
        s.centerAlignContent()
        s.size = WSize(width, height)
        return s
    }

    func build() -> WNode {
        let w = WNode.listWidget()
        w.backgroundColor = GROUND
        if GROUND_PAIR.count == 2 {
            w.backgroundGradient = GROUND_PAIR
        }
        w.url = env.appURL(day: env.today)

        let all = env.between(gridStart, D.addDays(gridStart, weekCount * 7))

        let width = env.width
        let height = env.height
        let colW = ((width - SIDE_MARGIN * 2) / 7).rounded(.down)
        let nameH = sizes.week + 3

        w.setPadding(8, 0, 0, 0)
        let outer = w.addStack()
        outer.layoutHorizontally()
        outer.addSpacer()
        let body = outer.addStack()
        body.layoutVertically()
        outer.addSpacer()

        let names = body.addStack()
        names.layoutHorizontally()
        for i in 0..<7 {
            let t = centered(names, colW, nameH).addText(WK.DAY_NAMES[(FIRST_DAY + i) % 7])
            t.font = WFont.systemFont(sizes.week)
            t.textColor = GRAY
            t.lineLimit = 1
            t.minimumScaleFactor = 0.8
        }
        body.addSpacer(1)

        var weeks: [[DayCell]] = []
        for week in 0..<weekCount {
            var row: [DayCell] = []
            for i in 0..<7 {
                let d = D.addDays(gridStart, week * 7 + i)
                row.append(DayCell(d: d, list: XL.eventsOn(all, d)))
            }
            weeks.append(row)
        }

        // 上 8pt と下 6pt だけ残し、あとは全部使う
        let room = height - 8 - 6 - nameH - 1 - WEEK_TOP * Double(weekCount)
        let allFits = makeFits()
        var fits = allFits
        if options.align == "fixed" {
            fits = [allFits[0]]
        } else if options.align == "month" {
            // 全部の週が入る、一番大きい文字にそろえる
            var chosen = allFits[allFits.count - 1]
            for f in allFits {
                var sum: Double = 0
                for week in weeks {
                    sum += max(allFits[0].chip, need(week, f))
                }
                if sum <= room {
                    chosen = f
                    break
                }
            }
            fits = [chosen]
        }
        let shared = shareHeights(weeks, room, fits)
        for (i, week) in weeks.enumerated() {
            let h = max(0, (shared[i] * 2).rounded(.down) / 2)
            var one = fits
            if options.align == "week" {
                // 週ごと: その週の一番混んだ日に合わせる
                var chosen = fits[fits.count - 1]
                for f in fits {
                    if need(week, f) <= h + 0.05 {
                        chosen = f
                        break
                    }
                }
                one = [chosen]
            }
            addWeekImage(body, week, colW, h, one)
        }
        return w
    }
}
