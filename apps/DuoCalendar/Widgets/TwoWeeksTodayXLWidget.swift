import SwiftUI
import UIKit

// 「2 週間と今日」(特大)。
// 上に 2 週間のカレンダー、下に今日(または明日・あさって…)の時間割。
// 予定は時刻の高さに並び、時間が重なる予定は横に並ぶ。日付を押すと、その日を開く。

final class TwoWeeksTodayXLBuilder {
    struct Options {
        /// 下に出す日。0 = 今日、1 = 明日、2 = あさって … 6 = 6 日後
        var ahead: Int = 0
        /// 時間帯。"auto" = 予定に合わせる。ほかは "7-22" のように書く
        var hours: String = "auto"
        /// 文字の大きさ("小"・"標準"・"大"・"特大"・"数字で指定")
        var size: String = "標準"
        var points: Double = 11
        /// 2 週間のカレンダーの位置。"top" = 上、"bottom" = 下
        var place: String = "top"
        /// 背景。"標準" か、色の名前か、"写真"
        var background: String = "標準"
        /// 写真の背景のとき、文字を白にするか(false は黒)
        var photoWhite: Bool = true
        /// 写真の上の文字の濃さ(0.4〜1)
        var photoText: Double = 1
    }

    /// 文字の大きさ。[時間割の予定名, 2 週間のカレンダーの予定名]
    static let SIZES: [String: [Double]] = ["小": [10, 7], "標準": [11, 7.5], "大": [12, 8], "特大": [13, 8.5]]
    static let AHEAD: [String] = ["今日", "明日", "あさって", "3日後", "4日後", "5日後", "6日後"]

    let env: WEnv
    let options: Options
    let look: WeekTimetableXLBuilder.Look
    let PAST: Double
    let FIRST_DAY: Int = 0
    /// 時間割の左の、時刻の欄
    let GUTTER: Double = 26

    init(env: WEnv, options: Options) {
        self.env = env
        self.options = options
        look = WeekTimetableXLBuilder.makeLook(options.background, photoWhite: options.photoWhite, photoText: options.photoText)
        PAST = env.settings.dimPast ? 0.5 : 1
    }

    /// 時刻つきの予定の、その日にかかる分。a・b = 描く位置(時の小数)、from・to = 本当の時刻、k = 何列目か、n = 全部で何列か
    private struct Seg {
        let e: WEvent
        var a: Double
        var b: Double
        var from: Double
        var to: Double
        var k: Int = 0
        var n: Int = 1
    }

    private struct Parts {
        var allDay: [WEvent] = []
        var timed: [Seg] = []
    }

    private func titleOf(_ e: WEvent) -> String {
        e.title.isEmpty ? "(無題)" : e.title
    }

    private func ink(_ alpha: Double) -> UIColor {
        let base = look.ink.ui(env.dark)
        return base.withAlphaComponent(base.rgba.a * CGFloat(max(0, min(1, alpha))))
    }

    private func color(_ hex: String, _ alpha: Double = 1) -> UIColor {
        UIColor(hex: hex, alpha: CGFloat(max(0, min(1, alpha))))
    }

    /// その日にかかる予定。日をまたぐ予定は、その日の分だけ
    private func partsOn(_ events: [WEvent], _ d: Date) -> Parts {
        let from = d
        let to = D.addDays(d, 1)
        var out = Parts()
        for e in events {
            let a = e.startDate
            let b = e.endDate
            if !((a >= from && a < to) || (a < from && b > from)) { continue }
            let s = max(a, from)
            let t = max(s, min(b, to))
            if e.isAllDay || t.timeIntervalSince(s) >= 23 * 3600 {
                out.allDay.append(e)
            } else {
                let p = s.timeIntervalSince(from) / 3600
                let q = t.timeIntervalSince(from) / 3600
                out.timed.append(Seg(e: e, a: p, b: q, from: p, to: q))
            }
        }
        out.timed.sort { p, q in
            if p.a != q.a { return p.a < q.a }
            return p.b > q.b
        }
        return out
    }

    func build() -> WNode {
        let w = WNode.listWidget()
        w.setPadding(0, 0, 0, 0)
        w.spacing = 0
        w.backgroundColor = look.groundTop
        w.backgroundGradient = [look.groundTop, look.groundBottom]
        // すき間を押したときは今日を開く
        w.url = env.appURL(day: env.today)

        let W = env.width
        let H = env.height
        var pair: [Double] = TwoWeeksTodayXLBuilder.SIZES[options.size] ?? [11, 7.5]
        if options.size == "数字で指定" {
            // 数字は、時間割の予定名の大きさ。2 週間のカレンダーは、それに合わせて小さめにする
            let p = max(8, min(16, options.points))
            pair = [p, max(6, min(9.5, (p * 0.68 * 2).rounded() / 2))]
        }
        let size = pair.count >= 2 ? pair[0] : 11
        let gridSize = pair.count >= 2 ? pair[1] : 7.5
        let today = env.today
        let now = env.now
        let start = D.addDays(today, -((D.weekday(today) - FIRST_DAY + 7) % 7))
        var days: [Date] = []
        for i in 0..<14 {
            days.append(D.addDays(start, i))
        }
        let events = env.between(start, D.addDays(start, 14))
        var todayAt = -1
        for (i, d) in days.enumerated() where d == today {
            todayAt = i
        }
        let ahead = max(0, min(6, options.ahead))
        // 上のカレンダーに効く設定: 時刻つきの予定に敷く板と、開始時刻の見せ方(おまかせは「出さない」)
        let plateColor: UIColor? = WK.plate(env)?.ui(env.dark)
        let timeStyle: String = WK.timeStyle(env, "off")

        let back = DrawContext(W, H, scale: env.scale)
        let inkLayer = DrawContext(W, H, scale: env.scale)

        // ===== 上: 2 週間のカレンダー =====
        let colW = ((W - 12) / 7).rounded(.down)
        let gx = (W - colW * 7) / 2
        // 曜日の行
        let HEAD: Double = 20
        // 1 週間の高さ
        let weekH: Double = H >= 550 ? 96 : 89
        // 日付の数字
        let NUM_H: Double = 19
        // 予定 1 件の高さ
        let pitch = gridSize + 4.2
        let slots = Int(((weekH - NUM_H - 2) / pitch).rounded(.down))
        let gridBottom = HEAD + weekH * 2
        // 2 週間のカレンダーを下に置くとき: カレンダーは下へ、時間割は上へずらして描く
        let lower = options.place == "bottom"
        let calShift: Double = lower ? H - gridBottom - 1.2 : 0
        let tableShift: Double = lower ? -gridBottom : 0
        back.shiftY = CGFloat(calShift)
        inkLayer.shiftY = CGFloat(calShift)

        for i in 0..<7 {
            let wd = (FIRST_DAY + i) % 7
            let x = gx + Double(i) * colW
            if wd == 0 {
                XL.drawText(back, WK.DAY_NAMES[wd], x, 5, colW, 12, false, 9, color(look.sunday), 1)
            } else if wd == 6 {
                XL.drawText(back, WK.DAY_NAMES[wd], x, 5, colW, 12, false, 9, color(look.saturday), 1)
            } else {
                XL.drawText(inkLayer, WK.DAY_NAMES[wd], x, 5, colW, 12, false, 9, ink(0.62), 1)
            }
        }
        // 時間割に出している日が今日でないときは、その日のマスに水色を敷く(予定より先に描いて、下に敷く)
        let focusAt = todayAt + ahead
        if focusAt != todayAt && focusAt >= 0 && focusAt < 14 {
            XL.drawBox(back, gx + Double(focusAt % 7) * colW, HEAD + Double(focusAt / 7) * weekH + 0.5, colW, weekH - 0.5, 0, color("#1f6fd6", 0.2))
        }
        for (n, d) in days.enumerated() {
            let x = gx + Double(n % 7) * colW
            let y = HEAD + Double(n / 7) * weekH
            let isToday = n == todayAt
            // 過ぎた日は薄く(アプリの設定で切れる)
            let a: Double = n < todayAt ? PAST : 1
            let wd = D.weekday(d)
            if n % 7 == 0 {
                XL.drawBox(inkLayer, gx, y, colW * 7, 0.5, 0, ink(0.18))
            }
            // 今日は日付の丸だけで示し、月が替わる日は「1/1」の札にする(列に色は敷かない。アプリと同じ)
            let p = D.parts(d)
            let first = p.d == 1
            let number = first ? String(p.m) + "/1" : String(p.d)
            let numSize: Double = first ? 10 : 11.5
            if isToday {
                let bw: Double = first ? 26 : 17
                XL.drawBox(back, x + (colW - bw) / 2, y + 4, bw, 16, 8, color(look.accent))
                XL.drawText(back, number, x, y + 4, colW, 16, true, numSize, color(look.onAccent), 1)
            } else if first {
                // 札の色は、ライトでもダークでも読める濃いグレー
                XL.drawBox(back, x + (colW - 26) / 2, y + 4, 26, 16, 8, color(look.photo ? look.accent : "#3a3a3c", a))
                XL.drawText(back, number, x, y + 4, colW, 16, true, numSize, color(look.photo ? look.onAccent : "#ffffff", a), 1)
            } else if wd == 0 || wd == 6 {
                XL.drawText(back, number, x, y + 3, colW, 17, false, numSize, color(wd == 0 ? look.sunday : look.saturday, a), 1)
            } else {
                XL.drawText(inkLayer, number, x, y + 3, colW, 17, false, numSize, ink(a), 1)
            }

            let parts = partsOn(events, d)
            var items: [(WEvent, Bool)] = []
            for e in parts.allDay {
                items.append((e, true))
            }
            for s in parts.timed {
                items.append((s.e, false))
            }
            let show = items.count > slots ? max(0, slots - 1) : items.count
            var k = 0
            while k < show {
                let e = items[k].0
                let solid = items[k].1
                let iy = y + NUM_H + 3 + Double(k) * pitch
                let ih = pitch - 1.2
                if solid {
                    XL.drawBox(back, x + 1, iy, colW - 2, ih, 2.5, color(e.hex, a))
                    XL.drawText(back, XL.fit(titleOf(e), colW - 5, gridSize), x + 3, iy, colW - 5, ih, true, gridSize, color(XL.inkFor(e, env.settings), a), 0)
                } else {
                    // 時刻つき: 色の点と文字(アプリの月表示と同じ)
                    let dot = gridSize * 0.5
                    let pad = gridSize * 0.9
                    if let plate = plateColor {
                        XL.drawBox(back, x + 1, iy, colW - 2, ih, 2.5, plate)
                    }
                    XL.drawBox(back, x + 1 + gridSize * 0.15, iy + (ih - dot) / 2, dot, dot, dot / 2, color(e.hex, a))
                    var left = x + 1 + pad
                    var room = colW - 2 - pad
                    // 時刻を出す設定のときは、点のあとに時刻(「時だけ」は数字だけ)を書く。その日に始まる予定だけ。
                    // ます目が小さいので、「時刻が上」も予定名の前に短く書く
                    var time = ""
                    if e.startDate >= d {
                        if timeStyle == "D" {
                            time = String(XL.hourOf(e.startDate))
                        } else if timeStyle == "B" || timeStyle == "C" {
                            time = XL.shortTime(e.startDate)
                        }
                    }
                    if !time.isEmpty {
                        let timeW = XL.widthOf(time, gridSize - 1) + 2
                        XL.drawText(inkLayer, time, left, iy, timeW, ih, false, gridSize - 1, ink(0.62 * a), 0)
                        left += timeW
                        room -= timeW
                    }
                    XL.drawText(inkLayer, XL.fit(titleOf(e), room, gridSize), left, iy, gridSize * 20, ih, true, gridSize, ink(a), 0)
                }
                k += 1
            }
            if items.count > show {
                XL.drawText(inkLayer, "+" + String(items.count - show), x, y + NUM_H + 3 + Double(show) * pitch, colW, pitch - 1.2, true, gridSize, ink(0.6 * a), 1)
            }
        }
        // カレンダーと時間割の境の線(カレンダーが下のときは、カレンダーの上の端)
        XL.drawBox(inkLayer, gx, lower ? 0 : gridBottom, colW * 7, 1.2, 0, ink(0.85))

        // ===== 下: 今日の時間割 =====
        back.shiftY = CGFloat(tableShift)
        inkLayer.shiftY = CGFloat(tableShift)
        // 時間割に出す日
        let focus = D.addDays(today, ahead)
        let focusParts = partsOn(events, focus)
        let allDay = focusParts.allDay
        let timed = focusParts.timed
        let y0 = gridBottom + 1.2
        let right = W - 10
        // 時間割の幅
        let tw = right - GUTTER
        let label = TwoWeeksTodayXLBuilder.AHEAD[ahead]
        let dateX = 12 + XL.widthOf(label, 13) + 6
        XL.drawText(inkLayer, label, 12, y0 + 5, 60, 16, true, 13, ink(1), 0)
        let fp = D.parts(focus)
        XL.drawText(inkLayer, String(fp.m) + "/" + String(fp.d) + " " + WK.DAY_NAMES[D.weekday(focus)], dateX, y0 + 6, 80, 15, false, 11, ink(0.62), 0)
        if allDay.isEmpty && timed.isEmpty {
            XL.drawText(inkLayer, "予定なし", dateX + 66, y0 + 6, 80, 15, false, 11, ink(0.45), 0)
        }

        // 終日の予定は、時間割の上に横に並べる。4 件以上のときは 3 つめを「+2」にする
        var top = y0 + 25
        if !allDay.isEmpty {
            let n = min(allDay.count, 3)
            let bw = (tw - Double(n - 1) * 2) / Double(n)
            for k in 0..<n {
                let x = GUTTER + Double(k) * (bw + 2)
                if k == 2 && allDay.count > 3 {
                    XL.drawText(inkLayer, "+" + String(allDay.count - 2), x, top, bw, 13, true, 9, ink(0.62), 1)
                    continue
                }
                let e = allDay[k]
                XL.drawBox(back, x, top, bw, 13, 4, color(e.hex))
                XL.drawText(back, XL.fit(titleOf(e), bw - 9, 9), x + 5, top, bw - 9, 13, true, 9, color(XL.inkFor(e, env.settings)), 0)
            }
            top += 16
        }
        top += 7

        // 表示する時間帯
        var h0: Double = 8
        var h1: Double = 20
        if options.hours == "auto" {
            // 8〜20 時を基本に、6〜23 時の間で予定に合わせて広げる(深夜の予定は端に寄せる)
            var lo: Double = 8
            var hi: Double = 20
            for s in timed {
                lo = min(lo, s.a.rounded(.down))
                hi = max(hi, s.b.rounded(.up))
            }
            h0 = max(6, lo)
            h1 = min(23, hi)
        } else {
            let pieces = options.hours.split(separator: "-")
            if pieces.count == 2, let p = Double(pieces[0]), let q = Double(pieces[1]), q > p {
                h0 = p
                h1 = q
            }
        }
        let tableTop = top
        let perHour = (H - 9 - tableTop) / max(1, h1 - h0)
        let yOf: (Double) -> Double = { h in tableTop + (min(h1, max(h0, h)) - h0) * perHour }
        let step: Int = perHour >= 20 ? 1 : (perHour >= 11 ? 2 : 3)
        var hour = Int(h0)
        while Double(hour) <= h1 {
            let y = yOf(Double(hour))
            XL.drawBox(inkLayer, GUTTER, y, tw, 0.5, 0, ink(hour % step == 0 ? 0.1 : 0.045))
            if hour % step == 0 {
                XL.drawText(inkLayer, String(hour), 0, y - 6, GUTTER - 5, 12, false, 9, ink(0.6), 2)
            }
            hour += 1
        }

        let lineH = size * 1.17
        let timeSize = max(8, size - 2.5)
        // 短い予定も、1 行は読める高さにする
        let minHours = (lineH + 1.5) / max(0.01, perHour)
        var list: [Seg] = []
        for s in timed {
            var a = min(h1, max(h0, s.a))
            var b = min(h1, max(h0, s.b))
            if b - a < minHours {
                b = a + minHours
                if b > h1 {
                    b = h1
                    a = h1 - minHours
                }
            }
            list.append(Seg(e: s.e, a: a, b: b, from: s.a, to: s.b))
        }
        list.sort { p, q in
            if p.a != q.a { return p.a < q.a }
            return p.b > q.b
        }

        // 時間が重なる予定は、列を分けて横に並べる
        var group: [Int] = []
        var ends: [Double] = []
        var groupEnd: Double = -1
        for index in list.indices {
            if !group.isEmpty && list[index].a >= groupEnd - 0.001 {
                for g in group {
                    list[g].n = ends.count
                }
                group = []
                ends = []
                groupEnd = -1
            }
            var k = -1
            for (j, end) in ends.enumerated() where end <= list[index].a + 0.001 {
                k = j
                break
            }
            if k < 0 {
                ends.append(0)
                k = ends.count - 1
            }
            ends[k] = list[index].b
            list[index].k = k
            group.append(index)
            groupEnd = max(groupEnd, list[index].b)
        }
        for g in group {
            list[g].n = max(1, ends.count)
        }

        for s in list {
            let bw = tw / Double(max(1, s.n))
            let x = GUTTER + Double(s.k) * bw + 0.8
            let y = yOf(s.a) + 0.6
            let h = (s.b - s.a) * perHour - 1.2
            // 終わった予定は薄く
            let a: Double = s.e.endDate <= now ? 0.5 : 1
            let fill: UIColor = look.photo ? (look.photoWhite ? color("#000000", 0.4 * a) : color("#ffffff", 0.72 * a)) : color(s.e.hex, 0.3 * a)
            XL.drawBox(back, x, y, bw - 1.6, h, 4, fill)
            XL.drawBox(back, x, y, 3, h, 1.5, color(s.e.hex, a))
            // 文字を書ける幅
            let inner = bw - 1.6 - 8
            let name = titleOf(s.e)
            let time = D.hm(s.from) + "–" + D.hm(s.to)
            let timeW = XL.widthOf(time, timeSize)
            let timeH = timeSize * 1.2
            if h >= lineH + timeH + 1 {
                // 高さがあるとき: 予定名を折り返し、その下に時刻
                let maxLines = max(1, Int(((h - timeH - 1) / lineH).rounded(.down)))
                let lines = XL.wrapLines(name, inner, size, maxLines)
                for (k, line) in lines.enumerated() {
                    XL.drawText(inkLayer, line, x + 6, y + 1 + Double(k) * lineH, size * 20, lineH, true, size, ink(a), 0)
                }
                XL.drawText(inkLayer, time, x + 6, y + 1 + Double(lines.count) * lineH, timeW, timeH, false, timeSize, ink(0.62 * a), 0)
            } else {
                // 1 行のとき: 予定名の右に時刻。入らなければ予定名だけ
                let rowH = min(h, lineH)
                let pad = (h - rowH) / 2
                let nameW = XL.widthOf(name, size)
                if nameW * 1.04 + 9 + timeW <= inner {
                    XL.drawText(inkLayer, name, x + 6, y + pad, size * 20, rowH, true, size, ink(a), 0)
                    XL.drawText(inkLayer, time, x + 6 + nameW * 1.04 + 8, y + pad, timeW, rowH, false, timeSize, ink(0.62 * a), 0)
                } else {
                    XL.drawText(inkLayer, XL.fit(name, inner, size), x + 6, y + pad, size * 20, rowH, true, size, ink(a), 0)
                }
            }
        }

        // 今の時刻(今日を出しているときだけ)。線の色は、今日の目印と同じ色。その外側に細いふちを付ける
        let nowHour = now.timeIntervalSince(today) / 3600
        if ahead == 0 && nowHour >= h0 && nowHour <= h1 {
            let y = yOf(nowHour)
            let nowColor = color(look.accent)
            let nowEdge = color(look.onAccent)
            XL.drawBox(back, GUTTER, y - 1.3, tw, 2.6, 1.3, nowEdge)
            XL.drawBox(back, GUTTER - 3.5, y - 3.5, 7, 7, 3.5, nowEdge)
            XL.drawBox(back, GUTTER, y - 0.8, tw, 1.6, 0.8, nowColor)
            XL.drawBox(back, GUTTER - 3, y - 3, 6, 6, 3, nowColor)
        }

        back.append(inkLayer)

        // 絵を敷いて、その上に押せる箱を置く。2 週間は 1 日ずつ、下は時間割に出している日
        let canvas = w.addStack()
        canvas.layoutVertically()
        canvas.spacing = 0
        canvas.size = WSize(W, H)
        canvas.backgroundImage = back.getImage()
        let edge: (Int) -> Double = { i in
            if i <= 0 { return 0 }
            if i >= 7 { return W }
            return gx + Double(i) * colW
        }
        let heights: [Double] = [HEAD + weekH, weekH]
        // 押せる箱も、絵と同じ順に並べる(0・1 = カレンダーの 1 週目と 2 週目、2 = 時間割)
        let order: [Int] = lower ? [2, 0, 1] : [0, 1, 2]
        for part in order {
            if part == 2 {
                let table = canvas.addStack()
                table.size = WSize(W, max(0, H - gridBottom))
                table.url = env.appURL(day: focus)
            } else {
                let row = canvas.addStack()
                row.layoutHorizontally()
                row.spacing = 0
                row.size = WSize(W, heights[part])
                for i in 0..<7 {
                    let cell = row.addStack()
                    cell.size = WSize(edge(i + 1) - edge(i), heights[part])
                    cell.url = env.appURL(day: days[part * 7 + i])
                }
            }
        }
        return w
    }
}
