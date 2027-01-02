import SwiftUI
import UIKit

// 「2 週間カレンダー」(特大)。
// 2 週間のカレンダーと、今日・明日・あさっての 3 日間のリスト。
// 並べ方は「3 日間を縦に並べる」と「今日を大きく」、2 週間の位置は上か下を選べる。
// 2 週間も 3 日間も全部入る組み合わせのうち、文字が一番大きいものを使う。

final class TwoWeeksXLBuilder {
    struct Options {
        /// 並べ方。"list" = 3 日間を縦に並べる、"focus" = 今日を大きく
        var layout: String = "list"
        /// 2 週間のカレンダーの位置。"top" = 上、"bottom" = 下
        var place: String = "top"
        /// 文字の大きさ("小"・"標準"・"大"・"特大"・"数字で指定")
        var size: String = "標準"
        var points: Double = 8
        /// 背景。"標準" か、色の名前か、"写真"
        var background: String = "標準"
        /// 写真の背景のとき、文字を白にするか(false は黒)
        var photoWhite: Bool = true
        /// 写真の上の文字の濃さ(0.4〜1)
        var photoText: Double = 1
    }

    static let SIZES: [String: Double] = ["小": 7, "標準": 8, "大": 9, "特大": 10]
    static let DAY_LABELS: [String] = ["今日", "明日", "あさって"]

    /// 予定の帯の大きさ。size = 文字、chip = 1 件の高さ、gap = 予定の間
    struct Fit {
        let size: Double
        let chip: Double
        let gap: Double
    }

    struct DayItem {
        let d: Date
        let list: [WEvent]
    }

    /// リストの 1 行。size = 文字、h = 行の高さ、double = 2 行(予定名の下に時刻)で出すか
    struct Row {
        let size: Double
        let h: Double
        var double: Bool = false
    }

    /// 3 日間のリストの入れ方の候補。cost が小さいほど文字が大きい
    struct Plan {
        var row: Row
        var left: Row
        var right: Row
        var sides: [Double] = []
        let cost: Double
        let height: Double
    }

    /// 1 段ぶん。card = 枠の角の丸み(0 は枠なし)、gap = 下のすき間
    final class Section {
        var height: Double
        var gap: Double = 0
        var card: Double = 0
        var draw: (DrawContext, DrawContext, Double, Double, Double) -> Void
        // 左右に分ける段(「今日を大きく」)
        var left: Section? = nil
        var right: [Section] = []
        var leftShare: Double = 0.54
        var columnGap: Double = 7

        init(height: Double, draw: @escaping (DrawContext, DrawContext, Double, Double, Double) -> Void) {
            self.height = height
            self.draw = draw
        }
    }

    let env: WEnv
    let options: Options
    let look: XLLook
    /// 枠の地の色
    let cardColor: WColor
    /// 今日の大きな日付を、文字の色のままにするか(標準の背景)
    let plainToday: Bool
    let PAST: Double
    let textSize: Double

    let FIRST_DAY: Int = 0
    let SIDE_MARGIN: Double = 11
    let NAME_H: Double = 13
    let DATE_H: Double = 17
    /// 線と日付の分。この下に予定を並べる
    let WEEK_TOP: Double = 20
    let CARD_GAP: Double = 5
    let CARD_PAD: Double = 5
    let CARD_MIN: Double = 50
    let TODAY_HEAD: Double = 50
    let SIDE_HEAD: Double = 25
    let FOCUS_PAD: Double = 9
    /// 上の余白。下は 8
    let TOP: Double = 10
    let SECTION_GAP: Double = 7

    /// 今週の 7 日
    let days: [Date]

    init(env: WEnv, options: Options) {
        self.env = env
        self.options = options
        look = XLLook.make(options.background, dark: env.dark, photoWhite: options.photoWhite, photoText: options.photoText)
        if options.background == WidgetPrefs.photo {
            let veil: UIColor = options.photoWhite ? UIColor(white: 0, alpha: 0.32) : UIColor(white: 1, alpha: 0.6)
            cardColor = WColor(veil)
            plainToday = false
        } else if let theme = WeekCalendarBuilder.theme(options.background) {
            let a: Double = theme.deep ? 0.13 : 0.62
            let b: Double = theme.deep ? 0.1 : 0.12
            var light = UIColor(white: 1, alpha: CGFloat(a))
            var dark = UIColor(white: 1, alpha: CGFloat(b))
            // 設定で決めた文字の色が背景と似た明るさのときは、札のほうを逆の明るさにして読めるようにする
            if theme.whiteOnLight && !theme.deep { light = UIColor(white: 0, alpha: 0.45) }
            if !theme.whiteOnLight && theme.deep { light = UIColor(white: 1, alpha: 0.72) }
            if !theme.whiteOnDark { dark = UIColor(white: 1, alpha: 0.72) }
            cardColor = WColor(light: light, dark: dark)
            plainToday = false
        } else {
            cardColor = WColor(light: UIColor(hex: "#8e8e93", alpha: 0.13), dark: UIColor(hex: "#8e8e93", alpha: 0.2))
            plainToday = true
        }
        PAST = env.settings.dimPast ? 0.5 : 1
        if options.size == "数字で指定" {
            textSize = max(6, min(14, options.points))
        } else {
            // 「自動」は、いちばん大きい文字から始める(入りきらないときは、もともと小さくしていく作り)
            textSize = options.size == "自動" ? 10 : (TwoWeeksXLBuilder.SIZES[options.size] ?? 8)
        }
        let start = D.addDays(env.today, -((D.weekday(env.today) + 7) % 7))
        var list: [Date] = []
        for i in 0..<7 {
            list.append(D.addDays(start, i))
        }
        days = list
    }

    // MARK: 小さな道具

    private func titleOf(_ e: WEvent) -> String {
        e.title.isEmpty ? "(無題)" : e.title
    }

    private func isToday(_ d: Date) -> Bool {
        d == env.today
    }

    private func ink(_ alpha: Double = 1) -> UIColor {
        let base = look.ink.ui(env.dark)
        return base.withAlphaComponent(base.rgba.a * CGFloat(max(0, min(1, alpha))))
    }

    private func color(_ hex: String, _ alpha: Double = 1) -> UIColor {
        UIColor(hex: hex, alpha: CGFloat(max(0, min(1, alpha))))
    }

    /// リスト用。入りきらないときは最後に「…」を付ける
    private func clip(_ text: String, _ width: Double, _ size: Double) -> String {
        let all = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if XL.widthOf(all, size) <= width {
            return all
        }
        return XL.fit(all, width - size * 0.9, size) + "…"
    }

    // MARK: 2 週間のカレンダー

    /// 予定の帯の大きさの候補。入りきるまで、後ろの小さいものを使う(最小 6pt)
    private func makeFits() -> [Fit] {
        let base = textSize
        var fits: [Fit] = [Fit(size: base, chip: ((base * 1.2 + 2) * 2).rounded() / 2, gap: 1)]
        let candidates: [Double] = [base, 8, 7, 6.5, 6]
        for size in candidates {
            if size > base { continue }
            var used = false
            for (i, f) in fits.enumerated() where i > 0 && f.size == size {
                used = true
            }
            if used { continue }
            fits.append(Fit(size: size, chip: ((size * 1.2 + 0.6) * 10).rounded() / 10, gap: 0.6))
        }
        return fits
    }

    private func totalHeight(_ list: [WEvent], _ f: Fit) -> Double {
        Double(list.count) * (f.chip + f.gap)
    }

    private func weekNeed(_ week: [DayItem], _ f: Fit, _ fits: [Fit]) -> Double {
        var m = fits[0].chip
        for item in week {
            m = max(m, totalHeight(item.list, f))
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
    private func shareHeights(_ weeks: [[DayItem]], _ room: Double, _ fits: [Fit]) -> [Double] {
        var needs: [[Double]] = []
        for week in weeks {
            var row: [Double] = []
            for f in fits {
                row.append(weekNeed(week, f, fits))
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
    private func pickFit(_ list: [WEvent], _ room: Double, _ fits: [Fit]) -> (f: Fit, shown: [WEvent]) {
        var f = fits[fits.count - 1]
        for x in fits {
            if totalHeight(list, x) <= room + 0.05 {
                f = x
                break
            }
        }
        var n = 0
        var left = room + 0.05
        while n < list.count && left >= f.chip + f.gap {
            left -= f.chip + f.gap
            n += 1
        }
        return (f, Array(list.prefix(n)))
    }

    private func drawNames(_ ink2: DrawContext, _ x: Double, _ y: Double, _ colW: Double) {
        let todayWd = D.weekday(env.today)
        for (i, d) in days.enumerated() {
            let wd = D.weekday(d)
            let on = wd == todayWd
            XL.drawText(ink2, WK.DAY_NAMES[wd], x + colW * Double(i), y, colW, NAME_H - 1, on, 9, ink(on ? 1 : 0.65), 1)
        }
    }

    private func drawWeek(_ back: DrawContext, _ ink2: DrawContext, _ week: [DayItem], _ x: Double, _ y: Double, _ colW: Double, _ room: Double, _ fits: [Fit]) {
        ink2.setFillColor(ink(0.16))
        ink2.fillRect(WRect(x, y, colW * 7, 0.5))
        for (i, item) in week.enumerated() {
            let d = item.d
            let cx = x + colW * Double(i)
            let dy = y + 2
            // 月が替わる日(1 日)は「1/1」のように書き、札にする。今日は日付の丸だけで示す
            let p = D.parts(d)
            let first = p.d == 1
            let number = first ? String(p.m) + "/1" : String(p.d)
            let numSize: Double = first ? 10 : 12
            let pill: Double = first ? 26 : 16
            let wd = D.weekday(d)
            if isToday(d) {
                XL.drawBox(back, cx + (colW - pill) / 2, dy + 1.5, pill, 16, 8, color(look.accent))
                XL.drawText(back, number, cx, dy + 1, colW, DATE_H, true, numSize, color(look.onAccent), 1)
            } else if first {
                // 札の色は、ライトでもダークでも読める濃いグレー
                XL.drawBox(back, cx + (colW - pill) / 2, dy + 1.5, pill, 16, 8, color(look.photo ? look.accent : "#3a3a3c"))
                XL.drawText(back, number, cx, dy + 1, colW, DATE_H, true, numSize, color(look.photo ? look.onAccent : "#ffffff"), 1)
            } else if wd == 0 || wd == 6 {
                XL.drawText(back, number, cx, dy, colW, DATE_H, false, numSize, color(wd == 0 ? look.sunday : look.saturday), 1)
            } else {
                XL.drawText(ink2, number, cx, dy, colW, DATE_H, false, numSize, ink(), 1)
            }
            let picked = pickFit(item.list, room, fits)
            let f = picked.f
            if item.list.count > picked.shown.count {
                XL.drawText(ink2, "+" + String(item.list.count - picked.shown.count), cx + colW - 14, dy, 13, DATE_H, true, 7, ink(0.62), 1)
            }
            var ty = y + WEEK_TOP
            for e in picked.shown {
                if e.isAllDay {
                    // 終日: カレンダーの色で塗り、文字は白か黒(アプリで選んだ色)
                    XL.drawBox(back, cx + 1.2, ty, colW - 2.4, f.chip, 2.5, color(e.hex))
                    XL.drawText(back, XL.fit(titleOf(e), colW - 5, f.size), cx + 3, ty, f.size * 20, f.chip, true, f.size, color(XL.inkFor(e, env.settings)), 0)
                } else {
                    // 時刻つき: 色の点と文字(アプリの月表示と同じ)
                    let dot = f.size * 0.5
                    let pad = f.size * 0.9
                    // 色や写真の背景のときは、設定で半透明の板を敷ける
                    if let plate = WK.plate(env)?.ui(env.dark) {
                        XL.drawBox(back, cx + 1.2, ty, colW - 2.4, f.chip, 2.5, plate)
                    }
                    XL.drawBox(back, cx + 1.2 + f.size * 0.15, ty + (f.chip - dot) / 2, dot, dot, dot / 2, color(e.hex))
                    var left = cx + 1.2 + pad
                    var width = colW - 2.4 - pad
                    // 時刻を出す設定のときは、点のあとに時刻(「時だけ」は数字だけ)を書く。その日に始まる予定だけ。
                    // ます目が小さいので、「時刻が上」も予定名の前に短く書く(おまかせは「出さない」)
                    let timeStyle = WK.timeStyle(env, "off")
                    var time = ""
                    if e.startDate >= d {
                        if timeStyle == "D" {
                            time = String(XL.hourOf(e.startDate))
                        } else if timeStyle == "B" || timeStyle == "C" {
                            time = XL.shortTime(e.startDate)
                        }
                    }
                    if !time.isEmpty {
                        let timeW = XL.widthOf(time, f.size - 1) + 2
                        XL.drawText(ink2, time, left, ty, timeW, f.chip, false, f.size - 1, ink(0.62), 0)
                        left += timeW
                        width -= timeW
                    }
                    XL.drawText(ink2, XL.fit(titleOf(e), width, f.size), left, ty, f.size * 20, f.chip, true, f.size, ink(), 0)
                }
                ty += f.chip + f.gap
            }
        }
    }

    // MARK: 3 日間のリスト

    /// その日の時刻。前の日から続く予定は「〜7:00」、一日中続くなら「終日」
    private func timesOf(_ e: WEvent, _ day: Date) -> (short: String, long: String) {
        let next = D.addDays(day, 1)
        let startsHere = e.startDate >= day
        let endsHere = e.endDate < next
        if e.isAllDay || (!startsHere && !endsHere) {
            return ("終日", "終日")
        }
        if !startsHere {
            let t = "〜" + XL.timeOf(e.endDate)
            return (t, t)
        }
        let from = XL.timeOf(e.startDate)
        if e.endDate <= e.startDate {
            return (from, from)
        }
        return (from, from + "–" + (endsHere ? XL.timeOf(e.endDate) : "翌日"))
    }

    /// 今日の終わった予定は薄くする
    private func fade(_ e: WEvent, _ day: Date) -> Double {
        (isToday(day) && !e.isAllDay && e.endDate < env.now) ? PAST : 1
    }

    /// 1 行の予定: 時刻・色の線・予定名
    private func drawRow(_ back: DrawContext, _ ink2: DrawContext, _ e: WEvent, _ day: Date, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ size: Double) {
        let a = fade(e, day)
        let small = size - 1.5
        // 開始時刻を「出さない」にしたときは、時刻の場所を詰める。「時だけ」は、その日に始まる予定の時刻を数字だけにする
        let style = env.prefs.time
        let tw: Double = style == "off" ? 0 : small * 3.05
        if style != "off" {
            var label = timesOf(e, day).short
            if style == "D" && !e.isAllDay && e.startDate >= day {
                label = String(XL.hourOf(e.startDate))
            }
            XL.drawText(ink2, label, x, y, tw, h, false, small, ink(0.75 * a), 2)
        }
        let bh = min(h - 2, size * 1.25)
        XL.drawBox(back, x + tw + (style == "off" ? 0 : 4.5), y + (h - bh) / 2, 3, bh, 1.5, color(e.hex, a))
        let left = tw + (style == "off" ? 7.5 : 12)
        XL.drawText(ink2, clip(titleOf(e), w - left, size), x + left, y, size * 20, h, true, size, ink(a), 0)
    }

    /// 2 行の予定: 予定名の下に時刻
    private func drawDouble(_ back: DrawContext, _ ink2: DrawContext, _ e: WEvent, _ day: Date, _ x: Double, _ y: Double, _ w: Double, _ row: Row) {
        let a = fade(e, day)
        let small = row.size - 3
        let h = row.size * 1.2 + small * 1.2
        XL.drawBox(back, x, y + 1, 3.5, h - 1, 1.7, color(e.hex, a))
        XL.drawText(ink2, clip(titleOf(e), w - 9, row.size), x + 9, y, row.size * 20, row.size * 1.2, true, row.size, ink(a), 0)
        if env.prefs.time != "off" {
            XL.drawText(ink2, timesOf(e, day).long, x + 9, y + row.size * 1.2, w - 9, small * 1.2, false, small, ink(0.7 * a), 0)
        }
    }

    /// 予定を上から並べる。入りきらないときは最後の行を「ほか3件」にする
    private func drawRows(_ back: DrawContext, _ ink2: DrawContext, _ item: DayItem, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ row: Row) {
        let list = item.list
        if list.isEmpty {
            XL.drawText(ink2, "予定なし", x + (row.double ? 0 : 6), y, w, min(h, row.size * 1.6), false, row.size - 1, ink(0.6), 0)
            return
        }
        let maxRows = max(1, Int(((h + 0.05) / row.h).rounded(.down)))
        let n = list.count > maxRows ? maxRows - 1 : list.count
        let step = min(row.h * 1.22, h / Double(max(1, min(maxRows, list.count))))
        var i = 0
        while i < n {
            let e = list[i]
            if row.double {
                drawDouble(back, ink2, e, item.d, x, y + step * Double(i), w, row)
            } else {
                drawRow(back, ink2, e, item.d, x, y + step * Double(i), w, step, row.size)
            }
            i += 1
        }
        if n < list.count {
            let indent: Double = row.double ? 9 : (row.size - 1.5) * 3.05 + 12
            XL.drawText(ink2, "ほか" + String(list.count - n) + "件", x + indent, y + step * Double(n), w, min(step, row.h), true, row.size - 1, ink(0.62), 0)
        }
    }

    private func rowOf(_ size: Double, _ k: Double) -> Row {
        let s = max(7, size)
        return Row(size: s, h: (s * k * 10).rounded() / 10)
    }

    private func doubleOf(_ size: Double, _ gap: Double) -> Row {
        Row(size: size, h: ((size * 1.2 + (size - 3) * 1.2 + gap) * 10).rounded() / 10, double: true)
    }

    /// 日付や「今日」の文字。今日は目印の色(標準の背景では文字の色のまま)、土日は赤と青
    private func drawDayText(_ back: DrawContext, _ ink2: DrawContext, _ text: String, _ d: Date, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ size: Double, _ align: Int = 0) {
        let wd = D.weekday(d)
        let colored = isToday(d) ? !plainToday : (wd == 0 || wd == 6)
        if colored {
            let tones = look.cardTones ?? [look.accentText, look.sunday, look.saturday]
            let hex = isToday(d) ? tones[0] : (wd == 0 ? tones[1] : tones[2])
            XL.drawText(back, text, x, y, w, h, true, size, color(hex), align)
        } else {
            XL.drawText(ink2, text, x, y, w, h, true, size, ink(), align)
        }
    }

    private func cardHeight(_ item: DayItem, _ row: Row) -> Double {
        max(CARD_MIN, Double(item.list.count) * row.h + CARD_PAD * 2)
    }

    /// 「3 日間を縦に並べる」の入れ方の候補
    private func listPlans(_ three: [DayItem]) -> [Plan] {
        let b = textSize + 4
        let rows: [Row] = [rowOf(b, 1.55), rowOf(b, 1.36), rowOf(b - 1, 1.34), rowOf(b - 2, 1.3), rowOf(b - 3, 1.26), rowOf(b - 4, 1.24)]
        var plans: [Plan] = []
        for (i, row) in rows.enumerated() {
            var height = CARD_GAP * 2
            for t in three {
                height += cardHeight(t, row)
            }
            plans.append(Plan(row: row, left: row, right: row, cost: Double(i), height: height))
        }
        return plans
    }

    /// 「3 日間を縦に並べる」: 1 日を 1 枚の枠に
    private func listSections(_ three: [DayItem], _ plan: Plan, _ height: Double) -> [Section] {
        // 余った高さは 3 枚に分け、足りないときは多い日から減らす
        var heights: [Double] = []
        for t in three {
            heights.append(cardHeight(t, plan.row))
        }
        let room = height - CARD_GAP * 2
        var rest = room - total(heights)
        if rest >= 0 {
            for i in heights.indices {
                heights[i] += rest / 3
            }
        } else {
            var guardCount = 0
            while rest < -0.01 && guardCount < 2000 {
                var big = 0
                for i in heights.indices where heights[i] > heights[big] {
                    big = i
                }
                let cut = min(-rest, 2)
                heights[big] -= cut
                rest += cut
                guardCount += 1
            }
        }
        for i in heights.indices {
            heights[i] = max(0, (heights[i] * 2).rounded(.down) / 2)
        }
        var out: [Section] = []
        for (i, item) in three.enumerated() {
            let h = heights[i]
            let label = i < TwoWeeksXLBuilder.DAY_LABELS.count ? TwoWeeksXLBuilder.DAY_LABELS[i] : ""
            let row = plan.row
            let section = Section(height: h) { back, ink2, x, y, w in
                let d = item.d
                self.drawDayText(back, ink2, label, d, x + 3, y + 4, 40, 11, 9, 1)
                self.drawDayText(back, ink2, String(D.parts(d).d), d, x + 3, y + 14, 40, 23, 21, 1)
                XL.drawText(ink2, WK.DAY_NAMES[D.weekday(d)], x + 3, y + 37, 40, 10, false, 8.5, self.ink(0.7), 1)
                ink2.setFillColor(self.ink(0.14))
                ink2.fillRect(WRect(x + 45, y + self.CARD_PAD, 0.5, h - self.CARD_PAD * 2))
                self.drawRows(back, ink2, item, x + 47, y + self.CARD_PAD, w - 53, h - self.CARD_PAD * 2, row)
            }
            section.gap = i < 2 ? CARD_GAP : 0
            section.card = 12
            out.append(section)
        }
        return out
    }

    /// 「今日を大きく」の入れ方の候補
    private func focusPlans(_ three: [DayItem]) -> [Plan] {
        let b = textSize + 4
        let lefts: [Row] = [doubleOf(b + 0.5, 5), doubleOf(b - 0.5, 3), doubleOf(b - 1.5, 2), rowOf(b, 1.4), rowOf(b - 1, 1.32), rowOf(b - 2, 1.28), rowOf(b - 3.5, 1.24)]
        let rights: [Row] = [rowOf(b - 2, 1.75), rowOf(b - 2, 1.45), rowOf(b - 2.5, 1.35), rowOf(b - 3, 1.3), rowOf(b - 4, 1.24), rowOf(b - 5, 1.2)]
        var plans: [Plan] = []
        for (i, left) in lefts.enumerated() {
            for (k, right) in rights.enumerated() {
                let a = TODAY_HEAD + Double(max(1, three[0].list.count)) * left.h + 4
                let s1 = SIDE_HEAD + Double(max(1, three[1].list.count)) * right.h + 6
                let s2 = SIDE_HEAD + Double(max(1, three[2].list.count)) * right.h + 6
                let height = max(a, max(s1 + s2 + 7, 130))
                plans.append(Plan(row: left, left: left, right: right, sides: [s1, s2], cost: Double(i) + Double(k) * 0.9, height: height))
            }
        }
        return plans
    }

    /// 「今日を大きく」: 左に今日、右に明日とあさって
    private func focusSections(_ three: [DayItem], _ plan: Plan, _ height: Double) -> [Section] {
        let s1 = plan.sides.count >= 2 ? plan.sides[0] : 60
        let s2 = plan.sides.count >= 2 ? plan.sides[1] : 60
        let sum = s1 + s2
        let room = height - 7
        let wanted: Double = sum <= room ? s1 + (room - sum) / 2 : room * s1 / max(1, sum)
        let first = min(room - 50, max(50, wanted)).rounded()
        let d = three[0].d
        let rightRow = plan.right
        let leftRow = plan.left

        var sides: [Section] = []
        let sideHeights: [Double] = [first, room - first]
        for k in 1...2 {
            let item = three[k]
            let h = max(0, sideHeights[k - 1])
            let label = TwoWeeksXLBuilder.DAY_LABELS[k]
            let side = Section(height: h) { back, ink2, x, y, w in
                let text = String(D.parts(item.d).d)
                self.drawDayText(back, ink2, text, item.d, x + 8, y + 4, 30, 20, 16)
                XL.drawText(ink2, label + " " + WK.DAY_NAMES[D.weekday(item.d)], x + 11 + XL.widthOf(text, 16), y + 6, 70, 18, false, 10, self.ink(0.7), 0)
                self.drawRows(back, ink2, item, x + 4, y + self.SIDE_HEAD, w - 9, h - self.SIDE_HEAD - 5, rightRow)
            }
            side.card = 14
            side.gap = k == 1 ? 7 : 0
            sides.append(side)
        }
        let main = Section(height: height) { back, ink2, x, y, w in
            let p = D.parts(d)
            let number = String(p.d)
            self.drawDayText(back, ink2, number, d, x + self.FOCUS_PAD, y + 5, 50, 40, 36)
            let nx = x + self.FOCUS_PAD + XL.widthOf(number, 36) + 5
            self.drawDayText(back, ink2, "今日", d, nx, y + 11, 60, 15, 12)
            XL.drawText(ink2, String(p.m) + "月 " + WK.DAY_NAMES[D.weekday(d)] + "曜日", nx, y + 26, 80, 13, false, 10, self.ink(0.7), 0)
            self.drawRows(back, ink2, three[0], x + self.FOCUS_PAD, y + self.TODAY_HEAD, w - self.FOCUS_PAD * 2, height - self.TODAY_HEAD - 4, leftRow)
        }
        main.card = 14
        // 左に今日、右に 2 枚を縦に
        let holder = Section(height: height) { _, _, _, _, _ in }
        holder.left = main
        holder.right = sides
        return [holder]
    }

    // MARK: 全体の割り付け

    private func makeSections(_ events: [WEvent], _ width: Double) -> [Section] {
        let colW = width / 7
        var weeks: [[DayItem]] = []
        for k in 0..<2 {
            var row: [DayItem] = []
            for d in days {
                let day = D.addDays(d, k * 7)
                row.append(DayItem(d: day, list: XL.eventsOn(events, day)))
            }
            weeks.append(row)
        }
        var three: [DayItem] = []
        for i in 0..<3 {
            let day = D.addDays(env.today, i)
            three.append(DayItem(d: day, list: XL.eventsOn(events, day)))
        }
        let fits = makeFits()
        let focus = options.layout == "focus"
        let plans = focus ? focusPlans(three) : listPlans(three)
        let all = env.height - TOP - 8 - SECTION_GAP
        let fixed = NAME_H + WEEK_TOP * 2

        // 2 週間も 3 日間も全部入る組み合わせのうち、文字が一番大きいもの
        var bestPlan: Plan? = nil
        var bestGrid: Double = 0
        var bestCost: Double = 0
        for (g, f) in fits.enumerated() {
            var grid = fixed
            for week in weeks {
                grid += weekNeed(week, f, fits)
            }
            for plan in plans {
                let cost = plan.cost + Double(g) * 1.2
                if grid + plan.height <= all && (bestPlan == nil || cost < bestCost) {
                    bestPlan = plan
                    bestGrid = grid
                    bestCost = cost
                }
            }
        }
        var listH: Double
        let chosen: Plan
        if let best = bestPlan {
            chosen = best
            listH = best.height + (all - best.height - bestGrid) / 2
        } else {
            // どうしても入らないときは一番詰めた形にして、入りきらない件数を出す
            var tight = plans[0]
            for p in plans {
                if p.height < tight.height || (p.height == tight.height && p.cost < tight.cost) {
                    tight = p
                }
            }
            chosen = tight
            var smallest = fixed
            for week in weeks {
                smallest += weekNeed(week, fits[fits.count - 1], fits)
            }
            listH = min(tight.height, max(all * 0.55, all - smallest))
        }
        listH = listH.rounded()
        let shared = shareHeights(weeks, all - listH - fixed, fits)
        var rooms: [Double] = []
        for h in shared {
            rooms.append(max(0, (h * 2).rounded(.down) / 2))
        }

        var grid: [Section] = []
        for (i, week) in weeks.enumerated() {
            let room = rooms[i]
            let nameH: Double = i == 0 ? NAME_H : 0
            let section = Section(height: nameH + WEEK_TOP + room) { back, ink2, x, y, _ in
                if i == 0 {
                    self.drawNames(ink2, x, y, colW)
                }
                self.drawWeek(back, ink2, week, x, y + nameH, colW, room, fits)
            }
            grid.append(section)
        }
        let list = focus ? focusSections(three, chosen, listH) : listSections(three, chosen, listH)
        let top = options.place != "bottom"
        let firstPart = top ? grid : list
        let secondPart = top ? list : grid
        if let last = firstPart.last {
            last.gap = SECTION_GAP
        }
        return firstPart + secondPart
    }

    /// 1 段を絵にして置く。枠のある段は、枠の色を後ろに敷く
    private func addSection(_ parent: WNode, _ s: Section, _ width: Double) {
        let back = DrawContext(width, s.height, scale: env.scale)
        let ink2 = DrawContext(width, s.height, scale: env.scale)
        s.draw(back, ink2, 0, 0, width)
        back.append(ink2)
        var place = parent
        if s.card > 0 {
            let box = parent.addStack()
            box.size = WSize(width, s.height)
            box.backgroundColor = cardColor
            box.cornerRadius = s.card
            place = box
        }
        let row = place.addStack()
        row.size = WSize(width, s.height)
        row.backgroundImage = back.getImage()
    }

    func build() -> WNode {
        let w = WNode.listWidget()
        w.setPadding(TOP, 0, 0, 0)
        w.backgroundColor = look.groundTop
        w.backgroundGradient = [look.groundTop, look.groundBottom]
        w.url = env.appURL()

        let width = max(140, env.width - SIDE_MARGIN * 2)
        let start = days.first ?? env.today
        let events = env.between(start, D.addDays(start, 14))
        let sections = makeSections(events, width)

        let outer = w.addStack()
        outer.layoutHorizontally()
        outer.addSpacer()
        let body = outer.addStack()
        body.layoutVertically()
        outer.addSpacer()
        for s in sections {
            if let left = s.left {
                let leftW = (width * s.leftShare).rounded()
                let rightW = width - leftW - s.columnGap
                let row = body.addStack()
                row.layoutHorizontally()
                row.topAlignContent()
                addSection(row, left, leftW)
                row.addSpacer(s.columnGap)
                let right = row.addStack()
                right.layoutVertically()
                for part in s.right {
                    addSection(right, part, rightW)
                    if part.gap > 0 {
                        right.addSpacer(part.gap)
                    }
                }
            } else {
                addSection(body, s, width)
            }
            if s.gap > 0 {
                body.addSpacer(s.gap)
            }
        }
        w.addSpacer()
        return w
    }
}
