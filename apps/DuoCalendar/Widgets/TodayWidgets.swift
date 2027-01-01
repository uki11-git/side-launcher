import SwiftUI
import UIKit

// 「今日の予定」(小)と「今日と今月」(中)。
// 中は、左が小と同じ「今日の予定」、右が今月のカレンダー(予定のある日に点)。

final class TodayBuilder {
    let env: WEnv
    /// 中サイズ(右に今月のカレンダーを出す)か
    let wide: Bool

    /// 小サイズの一辺(= 中サイズの高さ)
    let SIDE: Double
    let PAD_X: Double = 12
    let PAD_TOP: Double = 11
    /// 左側(今日の予定)の中身の横幅
    let WIDTH: Double
    /// 予定 1 行の高さ。時刻を予定名の上に出すときは 2 行ぶん
    let ROW_H: Double
    let CHIP_H: Double = 14
    /// 帯に出す時間(設定の「時間帯」。自動は 7〜22 時)。外にはみ出す予定がある日は、自動で広げる
    let DAY_FROM: Int
    let DAY_TO: Int
    /// 開始時刻の見せ方("off"・"B"・"C"・"D")。おまかせは「予定名の前に時刻」
    let TIME: String
    /// 時刻つきの予定に敷く半透明の板(敷かないときは nil)
    let PLATE: WColor?
    /// 入りきらなかった予定の数(文字の大きさ「自動」で使う)
    var overflow: Int = 0

    /// 右のカレンダーの週の始まり。0 = 日曜、1 = 月曜
    let FIRST_DAY: Int = 0
    /// 左と右のあいだ(線と、その両側の余白)
    let SEP: Double = 15
    let CAL_W: Double
    let COL_W: Double

    init(env: WEnv, wide: Bool) {
        self.env = env
        self.wide = wide
        SIDE = env.height
        let left = (wide ? env.height : min(env.width, env.height)) - 24
        WIDTH = max(60, left)
        let cal = max(126, env.width - 24 - max(60, left) - 15)
        CAL_W = cal
        COL_W = (cal / 7).rounded(.down)
        let style = WK.timeStyle(env, "B")
        TIME = style
        ROW_H = style == "C" ? 26 : 15.5
        PLATE = WK.plate(env)
        var from = 7
        var to = 22
        let span = env.prefs.hours.split(separator: "-")
        if span.count == 2, let a = Int(span[0]), let b = Int(span[1]), b > a {
            from = a
            to = b
        }
        DAY_FROM = from
        DAY_TO = to
    }

    // MARK: 部品

    /// 横いっぱいの 1 行
    private func addLine(_ parent: WNode, _ height: Double) -> WNode {
        let s = parent.addStack()
        s.layoutHorizontally()
        s.centerAlignContent()
        s.size = WSize(WIDTH, height)
        return s
    }

    /// 幅と高さを決めた箱のまんなかに、中身を置く
    private func centered(_ parent: WNode, _ width: Double, _ height: Double) -> WNode {
        let s = parent.addStack()
        s.layoutHorizontally()
        s.centerAlignContent()
        s.size = WSize(width, height)
        return s
    }

    // MARK: 1 日の帯

    private struct Span {
        let index: Int
        let a: Double
        let b: Double
    }

    private struct Segment {
        let index: Int
        let a: Double
        var b: Double
    }

    /// 1 日の帯。今の時刻の所に線(青に白いふち)を置く
    private func addDayBar(_ w: WNode, _ all: [WEvent], _ rest: [WEvent]) {
        var from = DAY_FROM
        var to = DAY_TO
        for e in all {
            from = min(from, Int(env.hours(e.startDate).rounded(.down)))
            to = max(to, Int(env.hours(e.endDate).rounded(.up)))
        }
        // 目盛りが整数になるようにする
        while (to - from) % 3 != 0 {
            if to < 24 {
                to += 1
            } else {
                from -= 1
            }
        }
        let fromH = Double(from)
        let range = Double(to - from)
        let total = WIDTH
        let xOf: (Double) -> Double = { h in (h - fromH) / range * total }

        // 予定を帯の区間に直す。重なる時間は、あとから始まる予定の色を出す
        var spans: [Span] = []
        for (i, e) in rest.enumerated() {
            let a = xOf(env.hours(e.startDate))
            let b = max(xOf(env.hours(e.endDate)), a + 3)
            spans.append(Span(index: i, a: a, b: b))
        }
        var cutSet = Set<Double>()
        for p in spans {
            cutSet.insert(p.a)
            cutSet.insert(p.b)
        }
        let cuts = cutSet.sorted()
        var segments: [Segment] = []
        var i = 0
        while i + 1 < cuts.count {
            let lo = cuts[i]
            let hi = cuts[i + 1]
            i += 1
            let over = spans.filter { $0.a <= lo && $0.b >= hi }
            guard let top = over.last else { continue }
            if let last = segments.last, last.index == top.index, last.b == lo {
                segments[segments.count - 1].b = hi
            } else {
                segments.append(Segment(index: top.index, a: lo, b: hi))
            }
        }

        // 帯は 1 本の箱にして、端の丸みはこの箱で切り抜く。中の予定と今の時刻の線は四角のまま並べる
        let line = addLine(w, 17)
        let bar = WK.addBox(line, total, 13, WK.LINE, 4)
        bar.layoutHorizontally()
        let h = D.hours(env.now)
        // 今の時刻の線の左端。-1 = 出さない
        let mark: Double = (h >= fromH && h <= Double(to)) ? max(0, min(total - 2, xOf(h) - 1)) : -1
        let edgeW = WK.NOW_EDGE_W

        // p〜q を color で塗る。今の時刻がこの中なら、線(2pt)とその左右の細いふちで分ける。狭くてふちが入らないときは線だけ
        func fill(_ parent: WNode, _ p: Double, _ q: Double, _ color: WColor?) {
            let inside = mark >= 0 && mark + 1 >= p && mark + 1 < q
            if !inside {
                if q - p > 0 {
                    WK.addBox(parent, q - p, 13, color)
                }
                return
            }
            let e: Double = (q - p >= 2 + edgeW * 2) ? edgeW : 0
            let x = max(p + e, min(q - 2 - e, mark))
            if x - e > p {
                WK.addBox(parent, x - e - p, 13, color)
            }
            if e > 0 {
                WK.addBox(parent, e, 13, WK.NOW_EDGE)
            }
            WK.addBox(parent, 2, 13, WK.NOW)
            if e > 0 {
                WK.addBox(parent, e, 13, WK.NOW_EDGE)
            }
            if q - x - 2 - e > 0 {
                WK.addBox(parent, q - x - 2 - e, 13, color)
            }
        }

        var cursor: Double = 0
        for seg in segments {
            let p = max(cursor, seg.a)
            let q = min(total, seg.b)
            if q - p < 1 { continue }
            fill(bar, cursor, p, nil)
            // 予定の角の丸みも、外側の箱で切り抜く(今の時刻の線をまたいでも 1 つの形に見える)
            let box = WK.addBox(bar, q - p, 13, nil, min(2.5, (q - p) / 2))
            box.layoutHorizontally()
            fill(box, p, q, WK.colorOf(rest[seg.index]))
            cursor = q
        }
        fill(bar, cursor, total, nil)

        let ticks = addLine(w, 10)
        for n in 0..<4 {
            if n > 0 {
                ticks.addSpacer()
            }
            let value = from + (to - from) / 3 * n
            WK.addText(ticks, String(value), WFont.systemFont(8), WK.SUB)
        }
    }

    // MARK: 終日の予定の札

    private struct Chip {
        let event: WEvent
        let width: Double
    }

    /// 終日の予定を、横に詰めて並べる。rows 段に入らない分は「+1」にする
    private func packChips(_ list: [WEvent], _ rows: Int) -> (lines: [[Chip]], more: Int) {
        let total = WIDTH
        let widthOf: (WEvent) -> Double = { e in
            min(total, WK.textWidth(WK.title(e), 10).rounded(.up) + 11)
        }
        var lines: [[Chip]] = []
        var i = 0
        while i < list.count && lines.count < rows {
            var line: [Chip] = []
            var used: Double = 0
            while i < list.count {
                let last = lines.count == rows - 1
                // 最後の段では、残りがあるときに「+1」を置く場所を空けておく
                let room = total - ((last && i < list.count - 1) ? 18 : 0)
                let need = widthOf(list[i]) + (line.isEmpty ? 0 : 2.5)
                if !line.isEmpty && used + need > room { break }
                line.append(Chip(event: list[i], width: min(widthOf(list[i]), room)))
                used += need
                i += 1
            }
            lines.append(line)
        }
        return (lines, list.count - i)
    }

    private func addChips(_ w: WNode, _ lines: [[Chip]], _ more: Int) {
        for (n, line) in lines.enumerated() {
            if n > 0 {
                w.addSpacer(2.5)
            }
            let row = addLine(w, CHIP_H)
            row.spacing = 2.5
            for c in line {
                let hex = c.event.hex
                let chip = WK.addBox(row, c.width, CHIP_H, WColor(hex), 4)
                chip.layoutHorizontally()
                chip.centerAlignContent()
                chip.addSpacer()
                let t = WK.addText(chip, WK.title(c.event), WFont.boldSystemFont(10), WK.inkOn(hex))
                t.minimumScaleFactor = 0.8
                chip.addSpacer()
            }
            if more > 0 && n == lines.count - 1 {
                WK.addText(row, "+" + String(more), WFont.boldSystemFont(9.5), WK.SUB)
            }
            row.addSpacer()
        }
    }

    // MARK: 時刻つきの予定の 1 行(点・時刻・予定名)

    private func addEvent(_ w: WNode, _ e: WEvent, _ more: Int) {
        let row = addLine(w, ROW_H)
        if let plate = PLATE {
            row.backgroundColor = plate
            row.cornerRadius = 4
        }
        WK.addBox(row, 6, 6, WK.colorOf(e), 3)
        row.addSpacer(4)
        // 昨日から続いている予定は、終わる時刻を出す
        let carried = e.startDate < env.today
        var label: String = carried ? "〜" + WK.clock(e.endDate) : WK.clock(e.startDate)
        if TIME == "D" && !carried {
            // 「時」だけ
            label = String(Int(D.hours(e.startDate).rounded(.down)))
        }
        // 予定名が長くても「+2」が押し出されないよう、予定名の幅を決めておく
        let moreW: Double = more > 0 ? 24 : 0
        if TIME == "C" {
            // 上に時刻、下に予定名
            let room = WIDTH - 10 - moreW
            let box = WK.addBox(row, room, ROW_H)
            box.layoutVertically()
            WK.addFlushText(box, room, 11, label, WFont.systemFont(9), WK.SUB)
            WK.addFlushText(box, room, 14, WK.fitText(WK.title(e), 11, room), WFont.semiboldSystemFont(11), WK.INK)
        } else {
            var used: Double = 10
            if TIME != "off" {
                let timeW: Double = (TIME == "D" && !carried) ? 15 : 29
                let time = WK.addBox(row, timeW, ROW_H)
                time.layoutHorizontally()
                time.centerAlignContent()
                WK.addText(time, label, WFont.systemFont(10), WK.SUB).minimumScaleFactor = 0.7
                time.addSpacer()
                row.addSpacer(3)
                used += timeW + 3
            }
            let name = WK.addBox(row, WIDTH - used - moreW, ROW_H)
            name.layoutHorizontally()
            name.centerAlignContent()
            WK.addText(name, WK.title(e), WFont.semiboldSystemFont(11), WK.INK)
            name.addSpacer()
        }
        if more > 0 {
            row.addSpacer()
            WK.addText(row, "+" + String(more), WFont.boldSystemFont(9.5), WK.SUB)
        }
    }

    // MARK: 右側(今月のカレンダー。予定のある日に点、今日は青い丸、祝日は赤)

    private func addMonth(_ w: WNode) {
        let p = D.parts(env.now)
        let first = D.make(p.y, p.m, 1)
        let nextFirst = D.addMonths(first, 1)
        let count = D.daysInMonth(first)
        let lead = (D.weekday(first) - FIRST_DAY + 7) % 7
        let weeks = Int((Double(lead + count) / 7).rounded(.up))
        let found = env.between(first, nextFirst)
        var busy = Set<Int>()
        var holidays = Set<Int>()
        for e in found {
            for d in 1...count {
                let a = D.addDays(first, d - 1)
                let b = D.addDays(first, d)
                if e.startDate < b && (e.endDate > a || e.startDate >= a) {
                    if WK.isHoliday(e.calendar) {
                        holidays.insert(d)
                    } else {
                        busy.insert(d)
                    }
                }
            }
        }
        let NUM_H: Double = 14
        let DOT: Double = 3
        let fitH = ((SIDE - PAD_TOP * 2 - 12 - 2 - 11) / Double(weeks)).rounded(.down)
        let rowH = max(NUM_H + DOT, min(21, fitH))
        // 日付と、予定ありの点のあいだ。今日の丸に点がくっついて見えないよう、すき間を入れる。6 週ある月は 1pt
        let GAP = max(0, min(2, rowH - NUM_H - DOT))

        let head = w.addStack()
        head.layoutHorizontally()
        head.centerAlignContent()
        head.size = WSize(COL_W * 7, 12)
        head.addSpacer((COL_W - 15) / 2)
        WK.addText(head, String(p.m) + "月", WFont.semiboldSystemFont(9.5), WK.SUB)
        head.addSpacer()
        w.addSpacer(2)

        let firstDay = FIRST_DAY
        let colorAt: (Int) -> WColor? = { i in
            let wd = (i + firstDay) % 7
            if wd == 0 { return WK.SUN }
            if wd == 6 { return WK.SAT }
            return nil
        }
        let names = w.addStack()
        names.layoutHorizontally()
        for i in 0..<7 {
            let cell = centered(names, COL_W, 11)
            WK.addText(cell, WK.DAY_NAMES[(i + FIRST_DAY) % 7], WFont.semiboldSystemFont(8), colorAt(i) ?? WK.SUB)
        }
        for r in 0..<weeks {
            let row = w.addStack()
            row.layoutHorizontally()
            for i in 0..<7 {
                let d = r * 7 + i - lead + 1
                let cell = row.addStack()
                cell.layoutVertically()
                cell.size = WSize(COL_W, rowH)
                if d < 1 || d > count { continue }
                let isToday = d == p.d
                let num = centered(cell, COL_W, NUM_H)
                if isToday {
                    // 丸は行の高さより少し小さくして、下の点から離す
                    let mark = centered(num, NUM_H + 1, NUM_H - 1)
                    mark.backgroundColor = WK.MAIN
                    mark.cornerRadius = (NUM_H - 1) / 2
                    WK.addText(mark, String(d), WFont.boldSystemFont(9.5), WK.ON_MAIN)
                } else {
                    let color: WColor = holidays.contains(d) ? WK.SUN : (colorAt(i) ?? WK.INK)
                    WK.addText(num, String(d), WFont.semiboldSystemFont(9.5), color)
                }
                if GAP > 0 {
                    cell.addSpacer(GAP)
                }
                let dot = centered(cell, COL_W, DOT)
                if busy.contains(d) {
                    WK.addBox(dot, DOT, DOT, WK.MAIN, DOT / 2)
                }
                if rowH > NUM_H + GAP + DOT {
                    cell.addSpacer(rowH - NUM_H - GAP - DOT)
                }
            }
        }
    }

    // MARK: 組み立て

    func build() -> WNode {
        let root = WNode.listWidget()
        root.backgroundColor = WK.BG
        root.setPadding(PAD_TOP, PAD_X, 0, PAD_X)
        root.url = env.appURL()

        // 中サイズは、左(今日の予定)・線・右(今月)を横に並べる。小サイズは左だけ
        var body: WNode? = nil
        let w: WNode
        if wide {
            let b = root.addStack()
            b.layoutHorizontally()
            b.topAlignContent()
            let left = b.addStack()
            left.layoutVertically()
            body = b
            w = left
        } else {
            w = root
        }

        let today = env.today
        let tomorrow = env.tomorrow
        let now = env.now
        let found = env.between(today, tomorrow).filter { e in
            e.startDate < tomorrow && (e.endDate > today || e.startDate >= today)
        }
        let isWhole: (WEvent) -> Bool = { e in
            e.isAllDay || (e.startDate <= today && e.endDate >= tomorrow)
        }
        let whole = found.filter { isWhole($0) }
        let timed = found.filter { !isWhole($0) }.sorted { p, q in
            if p.startDate != q.startDate { return p.startDate < q.startDate }
            return p.endDate < q.endDate
        }
        // 終わっていない予定だけ
        let rest = timed.filter { $0.endDate > now }

        // 西暦・和暦と、残りの件数
        let parts = D.parts(now)
        let year = addLine(w, 12)
        WK.addText(year, String(parts.y) + "年(令和" + WK.reiwa(parts.y) + "年)", WFont.semiboldSystemFont(9.5), WK.SUB)
        year.addSpacer()
        if !rest.isEmpty {
            WK.addText(year, "残り" + String(rest.count) + "件", WFont.semiboldSystemFont(9.5), WK.SUB)
        }
        w.addSpacer(1)
        // 日付と曜日
        let head = addLine(w, 21)
        WK.addText(head, String(parts.m) + "/" + String(parts.d), WFont.heavySystemFont(19), WK.MAIN)
        head.addSpacer(5)
        let wd = D.weekday(now)
        let wdColor: WColor = wd == 0 ? WK.SUN : (wd == 6 ? WK.SAT : WK.INK)
        WK.addText(head, WK.DAY_NAMES[wd], WFont.boldSystemFont(13), wdColor)
        head.addSpacer()
        w.addSpacer(4)

        addDayBar(w, timed, rest)
        w.addSpacer(3)

        // 終日は 1 段。時刻つきが少なくて場所が空くときは 2 段まで使う
        let free = SIDE - PAD_TOP * 2 - 68
        let rowH = ROW_H
        let chipH = CHIP_H
        let fit: (Int) -> Int = { chipRows in
            let chips: Double = chipRows > 0 ? Double(chipRows) * (chipH + 2.5) + 1.5 : 0
            return Int(((free - chips) / rowH).rounded(.down))
        }
        var chipRows = 0
        if !whole.isEmpty {
            var chips = packChips(whole, 1)
            if chips.more > 0 && max(1, rest.count) <= fit(2) {
                chips = packChips(whole, 2)
            }
            chipRows = chips.lines.count
            overflow += chips.more
            addChips(w, chips.lines, chips.more)
            w.addSpacer(4)
        }
        let rows = max(1, fit(chipRows))
        if !rest.isEmpty {
            let shown = Array(rest.prefix(rows))
            overflow += rest.count - shown.count
            for (i, e) in shown.enumerated() {
                addEvent(w, e, i == shown.count - 1 ? rest.count - shown.count : 0)
            }
        } else {
            w.addSpacer(3)
            let text: String
            if !timed.isEmpty {
                text = "このあとの予定はありません"
            } else if !whole.isEmpty {
                text = "時刻つきの予定はありません"
            } else {
                text = "今日の予定はありません"
            }
            WK.addText(addLine(w, ROW_H), text, WFont.semiboldSystemFont(10), WK.SUB).minimumScaleFactor = 0.8
        }

        if let b = body {
            b.addSpacer()
            WK.addBox(b, 1, SIDE - PAD_TOP * 2 - 4, WK.LINE)
            b.addSpacer()
            let right = b.addStack()
            right.layoutVertically()
            addMonth(right)
        }
        root.addSpacer()
        return root
    }
}
