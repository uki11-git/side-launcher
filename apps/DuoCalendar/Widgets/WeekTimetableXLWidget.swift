import SwiftUI
import UIKit

// 「週の時間割」(特大)。
// 横が曜日・縦が時刻の時間割。終日の予定は上の帯に、時刻のある予定はその時刻の高さに並ぶ。
// 時間が重なる予定は横に並べる。日付を押すと、その日を開く。

final class WeekTimetableXLBuilder {
    struct Options {
        /// 表示する 7 日間。"week" = 今週、"today" = 今日から 7 日間
        var range: String = "week"
        /// 時間帯。"auto" = 予定に合わせる。ほかは "7-22" のように書く
        var hours: String = "auto"
        /// 予定名の大きさ("小"・"標準"・"大"・"特大"・"数字で指定")
        var size: String = "標準"
        var points: Double = 8.5
        /// 背景。"標準" か、色の名前か、"写真"
        var background: String = "標準"
        /// 写真の背景のとき、文字を白にするか(false は黒)
        var photoWhite: Bool = true
        /// 写真の上の文字の濃さ(0.4〜1)
        var photoText: Double = 1
    }

    static let SIZES: [String: Double] = ["小": 7.5, "標準": 8.5, "大": 9.5, "特大": 10.5]

    /// 背景に合わせた色
    struct Look {
        var groundTop: WColor
        var groundBottom: WColor
        var ink: WColor
        var accent: String
        var onAccent: String
        var sunday: String
        var saturday: String
        /// 写真の背景か。photoWhite = そのとき文字が白か
        var photo: Bool = false
        var photoWhite: Bool = true
    }

    static func makeLook(_ background: String, photoWhite: Bool = true, photoText: Double = 1) -> Look {
        if background == WidgetPrefs.photo {
            // 写真の上: 文字は白か黒のどちらか(ライト・ダークで変えない)。今日の目印は文字の色
            let inkHex = photoWhite ? "#ffffff" : "#1c1c1e"
            return Look(
                groundTop: WColor("#000000"),
                groundBottom: WColor("#000000"),
                ink: WColor(inkHex, alpha: max(0.4, min(1, photoText))),
                accent: inkHex,
                onAccent: photoWhite ? "#1c1c1e" : "#ffffff",
                sunday: photoWhite ? "#ffb3b8" : "#a3122a",
                saturday: photoWhite ? "#bcd0ff" : "#1b3a94",
                photo: true,
                photoWhite: photoWhite)
        }
        if let theme = WeekCalendarBuilder.THEMES[background], theme.light.count >= 6, theme.dark.count >= 6 {
            let deep = theme.deep
            return Look(
                groundTop: WColor(theme.light[0], theme.dark[0]),
                groundBottom: WColor(theme.light[1], theme.dark[1]),
                ink: WColor(theme.light[2], theme.dark[2]),
                accent: XL.ACCENTS[background] ?? "#1f6fd6",
                onAccent: deep ? "#1c2950" : "#ffffff",
                sunday: deep ? "#ffa3ab" : "#dd3f4a",
                saturday: deep ? "#a9c4ff" : "#4a72e0")
        }
        // 今日の目印は、アプリと同じ青
        return Look(
            groundTop: WColor("#ffffff", "#242426"),
            groundBottom: WColor("#ffffff", "#242426"),
            ink: WColor("#1c1c1e", "#ffffff"),
            accent: "#1f6fd6",
            onAccent: "#ffffff",
            sunday: "#e5484d",
            saturday: "#4f78e6")
    }

    let env: WEnv
    let options: Options
    let look: Look
    let PAST: Double

    let FIRST_DAY: Int = 0
    /// 終日の帯の段数。これより多い分は「+2」のように出す
    let MAX_LANES: Int = 3
    /// 左の時刻の欄
    let GUTTER: Double = 22
    /// 終日の帯の上端
    let LANE_TOP: Double = 42
    /// 終日の帯の文字
    let BAR_SIZE: Double = 8.5

    init(env: WEnv, options: Options) {
        self.env = env
        self.options = options
        look = WeekTimetableXLBuilder.makeLook(options.background, photoWhite: options.photoWhite, photoText: options.photoText)
        PAST = env.settings.dimPast ? 0.5 : 1
    }

    /// 時刻つきの予定の、その日にかかる分。a・b = 始まりと終わり(時の小数)、k = 何列目か、n = 重なりが全部で何列か
    private struct Seg {
        let e: WEvent
        var a: Double
        var b: Double
        var k: Int = 0
        var n: Int = 1
    }

    /// 終日の帯。a・b = 何日目から何日目まで、lane = 上から何段目か
    private struct Bar {
        let title: String
        let hex: String
        let ink: String
        var a: Int
        var b: Int
        var lane: Int = 0
        let order: Int
    }

    private func titleOf(_ e: WEvent) -> String {
        e.title.isEmpty ? "(無題)" : e.title
    }

    /// 文字の色に、濃さを掛けた色
    private func ink(_ alpha: Double) -> UIColor {
        let base = look.ink.ui(env.dark)
        return base.withAlphaComponent(base.rgba.a * CGFloat(max(0, min(1, alpha))))
    }

    private func color(_ hex: String, _ alpha: Double = 1) -> UIColor {
        UIColor(hex: hex, alpha: CGFloat(max(0, min(1, alpha))))
    }

    /// 時刻つきの予定の地の色。写真の上では、写真にまぎれないよう黒(白)の幕にする
    private func softFill(_ hex: String, _ a: Double) -> UIColor {
        if look.photo {
            return look.photoWhite ? color("#000000", 0.4 * a) : color("#ffffff", 0.72 * a)
        }
        return color(hex, 0.3 * a)
    }

    func build() -> WNode {
        let w = WNode.listWidget()
        w.setPadding(0, 0, 0, 0)
        w.backgroundColor = look.groundTop
        w.backgroundGradient = [look.groundTop, look.groundBottom]
        // すき間を押したときは今日を開く
        w.url = env.appURL(day: env.today)

        let W = env.width
        let H = env.height
        let colW = ((W - GUTTER - 4) / 7).rounded(.down)
        let today = env.today
        let now = env.now
        let start: Date = options.range == "today" ? today : D.addDays(today, -((D.weekday(today) - FIRST_DAY + 7) % 7))
        var days: [Date] = []
        for i in 0..<7 {
            days.append(D.addDays(start, i))
        }
        let events = env.between(start, D.addDays(start, 7))
        var todayAt = -1
        for (i, d) in days.enumerated() where d == today {
            todayAt = i
        }
        let size: Double = options.size == "数字で指定" ? max(6, min(14, options.points)) : (WeekTimetableXLBuilder.SIZES[options.size] ?? 8.5)
        let gutter = GUTTER
        let xOf: (Int) -> Double = { i in gutter + Double(i) * colW }
        let past = PAST
        // 過ぎた日は薄く(アプリの設定で切れる)
        let dim: (Int) -> Double = { i in (todayAt >= 0 && i < todayAt) ? past : 1 }

        // 予定を、終日と時刻つきに分ける。日をまたぐ予定は、その日にかかる分だけ
        var timed: [[Seg]] = [[Seg]](repeating: [], count: 7)
        var allDay: [(Int, WEvent)] = []
        for (i, d) in days.enumerated() {
            let from = d
            let to = D.addDays(d, 1)
            for e in events {
                let a = e.startDate
                let b = e.endDate
                if !((a >= from && a < to) || (a < from && b > from)) { continue }
                let s = max(a, from)
                let t = max(s, min(b, to))
                if e.isAllDay || t.timeIntervalSince(s) >= 23 * 3600 {
                    allDay.append((i, e))
                } else {
                    timed[i].append(Seg(e: e, a: s.timeIntervalSince(from) / 3600, b: t.timeIntervalSince(from) / 3600))
                }
            }
        }

        // 表示する時間帯
        var h0: Double = 8
        var h1: Double = 20
        if options.hours == "auto" {
            // 8〜20 時を基本に、6〜23 時の間で予定に合わせて広げる(深夜の予定は端に寄せる)
            var lo: Double = 8
            var hi: Double = 20
            for list in timed {
                for s in list {
                    lo = min(lo, s.a.rounded(.down))
                    hi = max(hi, s.b.rounded(.up))
                }
            }
            h0 = max(6, lo)
            h1 = min(23, hi)
        } else {
            let parts = options.hours.split(separator: "-")
            if parts.count == 2, let p = Double(parts[0]), let q = Double(parts[1]), q > p {
                h0 = p
                h1 = q
            }
        }

        // 終日: 同じ予定が続く日は 1 本の帯につなぎ、重ならない段に入れる
        var runs: [String: Int] = [:]
        var bars: [Bar] = []
        for item in allDay {
            let i = item.0
            let e = item.1
            let key = e.calendar.identifier + "|" + titleOf(e)
            if let index = runs[key], bars[index].b >= i - 1 {
                bars[index].b = max(bars[index].b, i)
            } else {
                runs[key] = bars.count
                bars.append(Bar(title: titleOf(e), hex: e.hex, ink: XL.inkFor(e, env.settings), a: i, b: i, order: bars.count))
            }
        }
        bars.sort { p, q in
            if p.a != q.a { return p.a < q.a }
            let lp = p.b - p.a
            let lq = q.b - q.a
            if lp != lq { return lp > lq }
            return p.order < q.order
        }
        var lanes: [Int] = []
        for index in bars.indices {
            var k = -1
            for (j, end) in lanes.enumerated() where end < bars[index].a {
                k = j
                break
            }
            if k < 0 {
                lanes.append(-1)
                k = lanes.count - 1
            }
            lanes[k] = bars[index].b
            bars[index].lane = k
        }
        // 入りきらない帯は、最後の段を「+2」にする
        let over = lanes.count > MAX_LANES
        let laneCount = min(lanes.count, MAX_LANES)

        // 帯に名前が入りきらない予定があるときは、帯を 2 行の高さにする
        let barWidth: (Bar) -> Double = { bar in Double(bar.b - bar.a + 1) * colW - 2 }
        var twoLines = false
        for bar in bars {
            if over && bar.lane >= MAX_LANES - 1 { continue }
            if XL.widthOf(bar.title, BAR_SIZE) > barWidth(bar) - 6 {
                twoLines = true
            }
        }
        let LANE_H: Double = twoLines ? 23 : 13.5
        let top = LANE_TOP + Double(laneCount) * (LANE_H + 1.5) + 7
        let perHour = (H - 9 - top) / max(1, h1 - h0)
        let yOf: (Double) -> Double = { h in top + (min(h1, max(h0, h)) - h0) * perHour }

        // back = 色のついたもの、ink = 文字と線。back を先に描き、ink をその上に重ねる
        let width = GUTTER + colW * 7
        let back = DrawContext(width, H, scale: env.scale)
        let inkLayer = DrawContext(width, H, scale: env.scale)

        // 時刻の線と数字
        let step: Int = perHour >= 30 ? 1 : (perHour >= 15 ? 2 : 3)
        var hour = Int(h0)
        while Double(hour) <= h1 {
            let y = yOf(Double(hour))
            XL.drawBox(inkLayer, GUTTER, y, colW * 7, 0.5, 0, ink(hour % 3 == 0 ? 0.1 : 0.045))
            if hour % step == 0 {
                XL.drawText(inkLayer, String(hour), 0, y - 6, GUTTER - 4, 12, false, 8.5, ink(0.6), 2)
            }
            hour += 1
        }

        // 曜日と日付
        for (i, d) in days.enumerated() {
            let x = xOf(i)
            let a = dim(i)
            let isToday = i == todayAt
            let wd = D.weekday(d)
            let p = D.parts(d)
            // 月が替わる日(1 日)は「1/1」のように書き、札にする
            let first = p.d == 1
            let number = first ? String(p.m) + "/1" : String(p.d)
            let pill: Double = first ? 30 : 20
            XL.drawText(inkLayer, WK.DAY_NAMES[wd], x, 7, colW, 12, isToday, 9.5, ink((isToday ? 1 : 0.65) * a), 1)
            if isToday {
                XL.drawBox(back, x + (colW - pill) / 2, 19, pill, 20, 10, color(look.accent))
                XL.drawText(back, number, x, 19, colW, 20, true, first ? 11.5 : 13, color(look.onAccent), 1)
            } else if first {
                // 札の色は、ライトでもダークでも読める濃いグレー
                XL.drawBox(back, x + (colW - pill) / 2, 19, pill, 20, 10, color(look.photo ? look.accent : "#3a3a3c", a))
                XL.drawText(back, number, x, 19, colW, 20, true, 11.5, color(look.photo ? look.onAccent : "#ffffff", a), 1)
            } else if wd == 0 || wd == 6 {
                XL.drawText(back, number, x, 19, colW, 20, true, 13, color(wd == 0 ? look.sunday : look.saturday, a), 1)
            } else {
                XL.drawText(inkLayer, number, x, 19, colW, 20, true, 13, ink(a), 1)
            }
        }
        XL.drawBox(inkLayer, GUTTER, LANE_TOP - 2.5, colW * 7, 0.5, 0, ink(0.18))

        // 終日の帯
        if laneCount > 0 {
            XL.drawText(inkLayer, "終日", 0, LANE_TOP, GUTTER - 3, LANE_H, false, 7.5, ink(0.6), 2)
        }
        var hiddenOn = [Int](repeating: 0, count: 7)
        for bar in bars {
            if over && bar.lane >= MAX_LANES - 1 {
                var i = bar.a
                while i <= bar.b && i < 7 {
                    hiddenOn[i] += 1
                    i += 1
                }
                continue
            }
            let x = xOf(bar.a) + 1
            let bw = barWidth(bar)
            let y = LANE_TOP + Double(bar.lane) * (LANE_H + 1.5)
            let a: Double = (todayAt >= 0 && bar.b < todayAt) ? PAST : 1
            XL.drawBox(back, x, y, bw, LANE_H, 4, color(bar.hex, a))
            let lines = XL.wrapLines(bar.title, bw - 6, BAR_SIZE, twoLines ? 2 : 1)
            let lineH: Double = lines.count > 1 ? BAR_SIZE * 1.18 : LANE_H
            let firstY = y + (LANE_H - Double(lines.count) * lineH) / 2
            for (k, line) in lines.enumerated() {
                XL.drawText(back, line, x + 4, firstY + Double(k) * lineH, bw - 6, lineH, true, BAR_SIZE, color(bar.ink, a), 0)
            }
        }
        for (i, n) in hiddenOn.enumerated() where n > 0 {
            XL.drawText(inkLayer, "+" + String(n), xOf(i), LANE_TOP + Double(MAX_LANES - 1) * (LANE_H + 1.5), colW, LANE_H, true, BAR_SIZE, ink(0.62 * dim(i)), 1)
        }

        // 時刻つきの予定。短い予定も、1 行は読める高さにする
        let minHours = 10 / max(0.01, perHour)
        for i in 0..<7 {
            var list: [Seg] = []
            for s in timed[i] {
                var a = min(h1, max(h0, s.a))
                var b = min(h1, max(h0, s.b))
                if b - a < minHours {
                    b = a + minHours
                    if b > h1 {
                        b = h1
                        a = h1 - minHours
                    }
                }
                list.append(Seg(e: s.e, a: a, b: b))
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
                let bw = colW / Double(max(1, s.n))
                let x = xOf(i) + Double(s.k) * bw + 0.8
                let y = yOf(s.a) + 0.6
                let h = (s.b - s.a) * perHour - 1.2
                // 今日の終わった予定は薄く
                let done = i == todayAt && s.e.endDate <= now
                let a = dim(i) * (done ? PAST : 1)
                XL.drawBox(back, x, y, bw - 1.6, h, 3.5, softFill(s.e.hex, a))
                XL.drawBox(back, x, y, 2.5, h, 1.2, color(s.e.hex, a))
                let lineH = size * 1.17
                let maxLines = max(1, Int(((h - 1) / lineH).rounded(.down)))
                let lines = XL.wrapLines(titleOf(s.e), bw - 6.6, size, maxLines)
                let pad = min(1.5, (h - Double(lines.count) * lineH) / 2)
                for (k, line) in lines.enumerated() {
                    XL.drawText(inkLayer, line, x + 4, y + pad + Double(k) * lineH, size * 20, lineH, true, size, ink(a), 0)
                }
            }
        }

        // 今の時刻。線の色は、今日の目印と同じ色。その外側に細いふちを付けて、予定の色の上でも線を見分けられるようにする
        let nowHour = now.timeIntervalSince(today) / 3600
        if todayAt >= 0 && nowHour >= h0 && nowHour <= h1 {
            let y = yOf(nowHour)
            let nowColor = color(look.accent)
            let nowEdge = color(look.onAccent)
            XL.drawBox(back, xOf(todayAt), y - 1.3, colW, 2.6, 1.3, nowEdge)
            XL.drawBox(back, xOf(todayAt) - 3.5, y - 3.5, 7, 7, 3.5, nowEdge)
            XL.drawBox(back, xOf(todayAt), y - 0.8, colW, 1.6, 0.8, nowColor)
            XL.drawBox(back, xOf(todayAt) - 3, y - 3, 6, 6, 3, nowColor)
        }

        back.append(inkLayer)

        // まんなかに置く。左の時刻の欄と、1 日ずつの箱(押すと、その日を開く)に分ける
        let row = w.addStack()
        row.layoutHorizontally()
        row.spacing = 0
        row.addSpacer()
        let canvas = row.addStack()
        canvas.layoutHorizontally()
        canvas.spacing = 0
        canvas.size = WSize(width, H)
        canvas.backgroundImage = back.getImage()
        let side = canvas.addStack()
        side.size = WSize(GUTTER, H)
        for d in days {
            let cell = canvas.addStack()
            cell.size = WSize(colW, H)
            cell.url = env.appURL(day: d)
        }
        row.addSpacer()
        return w
    }
}
