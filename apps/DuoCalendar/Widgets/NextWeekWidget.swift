import SwiftUI
import UIKit

// 「これから 1 週間」(中)。
// 今日から 7 日ぶんを 7 列で出す。日ごとに、予定名を小さな札で上から並べる。
// 色で塗った札 = 終日の予定。時刻つきの予定は箱にせず「始まる時(色つきの数字)+予定名」。入りきらない分は「+2」。

final class NextWeekBuilder {
    let env: WEnv

    let PAD_TOP: Double = 11
    /// 中身の横幅と高さ
    let W: Double
    let H: Double
    let DAYS: Int = 7
    let COL_W: Double
    let HEAD_H: Double = 27
    let CHIP_H: Double = 12
    let CHIP_GAP: Double = 1.2
    let CHIP_SIZE: Double = 8.5
    /// 時刻つきの予定の「時」の幅と文字、予定名の文字
    let HOUR_W: Double = 10
    let HOUR_GAP: Double = 1
    let HOUR_SIZE: Double = 7.5
    let NAME_SIZE: Double = 8
    let BODY_H: Double
    /// 開始時刻の見せ方("off"・"B"・"C"・"D")。おまかせは「時」だけ
    let TIME: String
    /// 時刻つきの予定に敷く半透明の板(敷かないときは nil)
    let PLATE: WColor?
    /// 入りきらなかった予定の数(文字の大きさ「自動」で使う)
    var overflow: Int = 0

    init(env: WEnv) {
        self.env = env
        let w = max(140, env.width - 24)
        let h = max(80, env.height - 22)
        W = w
        H = h
        COL_W = (w / 7).rounded(.down)
        let bodyH = h - 27 - 2
        BODY_H = bodyH
        TIME = WK.timeStyle(env, "D")
        PLATE = WK.plate(env)
    }

    /// 予定 1 件の高さ。時刻を予定名の上に出すときは、時刻つきの予定が 2 行ぶんになる
    private func heightOf(_ item: Item) -> Double {
        (!item.whole && TIME == "C") ? CHIP_H * 2 - 3 : CHIP_H
    }

    private struct Item {
        let e: WEvent
        let whole: Bool
        let holiday: Bool
    }

    /// その日の予定(祝日 → 終日 → 時刻つき。長い予定を先に、同じなら始まりの早い順)
    private func eventsOn(_ events: [WEvent], _ day: Date) -> [Item] {
        let next = D.addDays(day, 1)
        let list = events.filter { e in
            e.startDate < next && (e.endDate > day || e.startDate >= day)
        }
        var out: [Item] = []
        for e in list {
            let whole = e.isAllDay || (e.startDate <= day && e.endDate >= next)
            out.append(Item(e: e, whole: whole, holiday: WK.isHoliday(e.calendar)))
        }
        let rank: (Item) -> Int = { p in
            if p.holiday { return 0 }
            return p.whole ? 1 : 2
        }
        let long: (Item) -> Int = { p in
            p.e.endDate.timeIntervalSince(p.e.startDate) > 36 * 3600 ? 1 : 0
        }
        // 同じ順位のものは、もとの並び(始まりの早い順)を保つ
        var indexed: [(Int, Item)] = []
        for (i, p) in out.enumerated() {
            indexed.append((i, p))
        }
        indexed.sort { a, b in
            let ra = rank(a.1)
            let rb = rank(b.1)
            if ra != rb { return ra < rb }
            let la = long(a.1)
            let lb = long(b.1)
            if la != lb { return la > lb }
            if a.1.e.startDate != b.1.e.startDate { return a.1.e.startDate < b.1.e.startDate }
            return a.0 < b.0
        }
        return indexed.map { $0.1 }
    }

    /// 予定の札
    private func addChip(_ col: WNode, _ item: Item, _ day: Date) {
        let e = item.e
        let title = WK.title(e)
        let width = COL_W - 2
        if item.whole {
            let hex = e.hex
            let chip = WK.addBox(col, width, CHIP_H, WColor(hex), 3)
            chip.layoutHorizontally()
            chip.centerAlignContent()
            chip.addSpacer(3)
            WK.addFlushText(chip, width - 3, CHIP_H, WK.fitText(title, CHIP_SIZE, width - 4), WFont.boldSystemFont(CHIP_SIZE), WK.inkOn(hex), minScale: 0.85)
            return
        }
        // 時刻つきの予定は箱にしない(終日の札と見分けるため)。終わった予定は薄くする
        let done = e.endDate <= env.now
        let carried = e.startDate < day
        let timeInk: WColor = WK.inkOf(e, done ? 0.45 : 1)
        let nameInk: WColor = done ? WK.SUB : WK.INK
        if TIME == "C" {
            // 上に時刻、下に予定名
            let box = WK.addBox(col, COL_W, CHIP_H * 2 - 3)
            box.layoutVertically()
            if let plate = PLATE {
                box.backgroundColor = plate
                box.cornerRadius = 2.5
            }
            WK.addFlushText(box, COL_W, CHIP_H - 3, carried ? "0:00" : WK.clock(e.startDate), WFont.heavySystemFont(HOUR_SIZE), timeInk, minScale: 0.8)
            WK.addFlushText(box, COL_W, CHIP_H, WK.fitText(title, NAME_SIZE, COL_W), WFont.semiboldSystemFont(NAME_SIZE), nameInk, minScale: 0.85)
            return
        }
        let row = WK.addBox(col, COL_W, CHIP_H)
        row.layoutHorizontally()
        row.centerAlignContent()
        if let plate = PLATE {
            row.backgroundColor = plate
            row.cornerRadius = 2.5
        }
        var room = COL_W
        if TIME == "B" {
            // 予定名の前に時刻
            let timeW: Double = 21
            WK.addFlushText(row, timeW, CHIP_H, carried ? "0:00" : WK.clock(e.startDate), WFont.heavySystemFont(HOUR_SIZE), timeInk, right: true, minScale: 0.7)
            row.addSpacer(HOUR_GAP)
            room = COL_W - timeW - HOUR_GAP
        } else if TIME == "D" {
            // 始まる「時」は幅を決めた場所に右寄せ、予定名はその右の決まった位置から左寄せ。どの行も予定名の始まりがそろう。
            // 前の日から続く予定の「時」は 0
            let hour: String = carried ? "0" : String(Int(D.hours(e.startDate).rounded(.down)))
            WK.addFlushText(row, HOUR_W, CHIP_H, hour, WFont.heavySystemFont(HOUR_SIZE), timeInk, right: true, minScale: 0.8)
            row.addSpacer(HOUR_GAP)
            room = COL_W - HOUR_W - HOUR_GAP
        }
        WK.addFlushText(row, room, CHIP_H, WK.fitText(title, NAME_SIZE, room), WFont.semiboldSystemFont(NAME_SIZE), nameInk, minScale: 0.85)
    }

    func build() -> WNode {
        let root = WNode.listWidget()
        root.backgroundColor = WK.BG
        // 押すと、アプリを週の表示で開く
        root.url = env.appURL(view: "week")

        // 左右のまんなかに、幅 W の縦並びの入れ物を作る
        root.setPadding(PAD_TOP, 4, 0, 4)
        let outer = root.addStack()
        outer.layoutHorizontally()
        outer.addSpacer()
        let w = outer.addStack()
        w.layoutVertically()
        outer.addSpacer()

        let today = env.today
        let all = env.between(today, D.addDays(today, DAYS))
        var days: [Date] = []
        var lists: [[Item]] = []
        for i in 0..<DAYS {
            let d = D.addDays(today, i)
            days.append(d)
            lists.append(eventsOn(all, d))
        }

        // 曜日と日付
        let head = WK.addBox(w, COL_W * Double(DAYS), HEAD_H)
        head.layoutHorizontally()
        for (i, d) in days.enumerated() {
            let wd = D.weekday(d)
            let holiday = lists[i].contains { $0.holiday }
            var color: WColor? = nil
            if holiday || wd == 0 {
                color = WK.SUN
            } else if wd == 6 {
                color = WK.SAT
            }
            let col = WK.addBox(head, COL_W, HEAD_H)
            col.layoutVertically()
            WK.addCenterText(col, COL_W, 10, WK.DAY_NAMES[wd], WFont.semiboldSystemFont(8), color ?? WK.SUB)
            col.addSpacer(1)
            let dayText = String(D.parts(d).d)
            // 今日は青い丸の中に日付
            if i == 0 {
                let num = WK.addBox(col, COL_W, 16)
                num.layoutHorizontally()
                num.centerAlignContent()
                WK.addCenterText(num, 17, 16, dayText, WFont.boldSystemFont(10.5), WK.ON_MAIN, WK.MAIN, 8)
            } else {
                WK.addCenterText(col, COL_W, 16, dayText, WFont.semiboldSystemFont(11.5), color ?? WK.INK)
            }
        }
        w.addSpacer(2)

        // 予定
        let body = WK.addBox(w, COL_W * Double(DAYS), BODY_H)
        body.layoutHorizontally()
        for (i, d) in days.enumerated() {
            let col = WK.addBox(body, COL_W, BODY_H)
            col.layoutVertically()
            let list = lists[i]
            // 高さに入る分だけ並べる。入りきらないときは、最後に「+3」の行が入るように後ろから外す
            var count = 0
            var filled: Double = 0
            for (n, item) in list.enumerated() {
                let need = (n > 0 ? CHIP_GAP : 0) + heightOf(item)
                if filled + need > BODY_H + 0.05 { break }
                filled += need
                count += 1
            }
            if count < list.count {
                while count > 0 && filled + CHIP_GAP + CHIP_H > BODY_H + 0.05 {
                    count -= 1
                    filled -= heightOf(list[count]) + (count > 0 ? CHIP_GAP : 0)
                }
            }
            let shown: [Item] = Array(list.prefix(count))
            var used: Double = 0
            for (n, item) in shown.enumerated() {
                if n > 0 {
                    col.addSpacer(CHIP_GAP)
                    used += CHIP_GAP
                }
                addChip(col, item, d)
                used += heightOf(item)
            }
            if list.count > shown.count {
                if !shown.isEmpty {
                    col.addSpacer(CHIP_GAP)
                    used += CHIP_GAP
                }
                WK.addCenterText(col, COL_W - 2, CHIP_H, "+" + String(list.count - shown.count), WFont.boldSystemFont(8.5), WK.SUB)
                used += CHIP_H
                overflow += list.count - shown.count
            }
            if BODY_H - used > 0 {
                col.addSpacer(BODY_H - used)
            }
        }
        root.addSpacer()
        return root
    }
}
