import SwiftUI
import UIKit

// 「今日の時間割」(中)。以前は「件名表示」を別のウィジェットにしていたが、設定で切り替える形に統合した(2027-01-01)。
// 今日の予定を 1 件 1 行で、左の列から上に詰めて並べる(入りきらないぶんが右の列へ)。
// 先に終日の予定: 時刻の所に「終日」、レールの位置に色の印、予定名は薄い色の札。
// 続いて時刻つきの予定: 時刻・色のカプセル・予定名・長さ。カプセルの長さが予定の長さで、空き時間は詰めて小さな点を置く。
// 今の予定は、カプセルの中に今の時刻の青い線。入りきらない日は、まず長さの差を縮め、それでもだめなら終わった予定から外す。
// 設定で「長い予定名を折り返して全部出す」をオンにすると、予定名が 1 行に入りきらないとき、余白がある間は折り返して出す(6 行まで)。

final class TimetableBuilder {
    let env: WEnv
    /// 入りきらなかった予定の数(文字の大きさ「自動」で使う)
    var overflow: Int = 0
    /// 長い予定名を折り返して出すか(設定で選ぶ)
    let wrap: Bool

    let PAD_TOP: Double = 11
    let W: Double
    let H: Double

    let ROW_MIN: Double = 11.5
    let TIME_W: Double = 27
    let RAIL_W: Double = 8
    let CAP_W: Double = 6
    let COL_GAP: Double = 8
    let COLW: Double
    let NAME: Double = 10
    let SMALL: Double = 7.5
    /// 予定を並べる場所の高さ
    let AREA: Double
    /// 終日の行の高さ・行の間・札の左右の余白・終日と時刻つきの間
    let ALL_H: Double = 13
    let ALL_GAP: Double = 2
    let ALL_PAD: Double = 5
    let SECTION_GAP: Double = 5
    /// 縮めて入れるのに要る高さ、点々にする部分の高さ
    let CUT_MIN: Double = 15
    let CUT_TAIL: Double = 7
    /// 終わりの時刻の行の高さ、最後の予定とのすき間
    let END_H: Double = 9
    let END_GAP: Double = 1
    let DOT = WColor("#c9c9d0", "#55555a")
    /// 予定名の 1 行の高さ、予定名に使える幅、予定名に使う行数の上限
    let NAME_LINE: Double = 12
    let ROOM: Double
    let MAX_LINES: Int = 6

    init(env: WEnv, wrap: Bool) {
        self.env = env
        self.wrap = wrap
        let w = max(160, env.width - 24)
        let h = max(80, env.height - 22)
        W = w
        H = h
        AREA = h
        let colw = (w - 8) / 2
        COLW = colw
        ROOM = colw - 27 - 3 - 8 - 4
    }

    // MARK: 小さな道具

    private func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double {
        max(a, min(b, v))
    }

    /// 実機の文字は見積もりより少し広いので、余裕を見た幅
    private func wide(_ text: String, _ size: Double) -> Double {
        WK.textWidth(text, size) * 1.08 + 2
    }

    private func durText(_ e: WEvent) -> String {
        let m = Int((e.endDate.timeIntervalSince(e.startDate) / 60).rounded())
        if m < 60 {
            return String(m) + "分"
        }
        return String(m / 60) + "時間" + (m % 60 != 0 ? String(m % 60) + "分" : "")
    }

    /// 予定の長さに合わせたカプセルの高さ。30 分 12、1 時間 20、2 時間 36
    private func baseH(_ e: WEvent) -> Double {
        let hours = e.endDate.timeIntervalSince(e.startDate) / 3600
        return clamp(12 + (hours - 0.5) * 16, ROW_MIN, 36)
    }

    /// 2 つの予定の間が 15 分以上空いているか
    private func isFree(_ a: WEvent, _ b: WEvent) -> Bool {
        b.startDate.timeIntervalSince(a.endDate) >= 15 * 60
    }

    /// 予定名をぜんぶ出すのに要る行数
    private func needOf(_ e: WEvent) -> Int {
        let n = (WK.textWidth(WK.title(e), NAME) * 1.08 / ROOM).rounded(.up)
        return Int(clamp(n, 1, Double(MAX_LINES)))
    }

    // MARK: 並べ方を決める

    private struct Row {
        let e: WEvent
        var all: Bool = false
        var end: Bool = false
        /// 行の高さ
        var h: Double
        /// カプセルの高さ(行より短いことがある)
        var cap: Double
        /// 次の行とのすき間
        var gap: Double
        /// 次の予定まで時間が空いているか
        var free: Bool = false
        /// 縮めて入れたか
        var cut: Bool = false
    }

    private struct Plan {
        let split: Int
        let rows: [Row]
        let k: Double
    }

    /// 2 列に収まる並べ方を探す。終日 → 時刻つき の順に、1 列めを上から詰め、入りきらないぶんが 2 列めに回る。
    /// reserve = 2 列めの下に空けておく高さ(「ほか◯件」用)。caps = 予定ごとの、予定名に使ってよい行数
    private func layoutG(_ whole: [WEvent], _ timed: [WEvent], _ reserve: Double, _ caps: [Int]? = nil, _ ks: [Double]? = nil) -> Plan? {
        let tries: [Double] = ks ?? [1, 0.75, 0.5, 0.25, 0]
        for k in tries {
            var rows: [Row] = []
            for (i, e) in whole.enumerated() {
                let gap: Double = i + 1 < whole.count ? ALL_GAP : (timed.isEmpty ? 0 : SECTION_GAP)
                rows.append(Row(e: e, all: true, h: ALL_H, cap: ALL_H, gap: gap))
            }
            for (i, e) in timed.enumerated() {
                let capH = ROW_MIN + (baseH(e) - ROW_MIN) * k
                var h = capH
                if wrap {
                    var allowed = 1
                    if let c = caps, i < c.count {
                        allowed = c[i]
                    }
                    h = max(capH, Double(min(needOf(e), allowed)) * NAME_LINE)
                }
                let hasNext = i + 1 < timed.count
                let free = hasNext && isFree(e, timed[i + 1])
                let gap: Double = hasNext ? (free ? 2.5 + 2.5 * k : 1.5) : 0
                rows.append(Row(e: e, h: h, cap: capH, gap: gap, free: free))
            }
            // 時刻つきの予定の一覧のいちばん下に、いちばん遅く終わる予定の終わりの時刻を出す。
            // 入りきらずに「ほか◯件」を出す日は、見えている最後がその日の最後ではないので出さない
            if !timed.isEmpty && reserve == 0 {
                rows[rows.count - 1].gap = END_GAP
                var latest = timed[0]
                for e in timed where e.endDate > latest.endDate {
                    latest = e
                }
                rows.append(Row(e: latest, end: true, h: END_H, cap: END_H, gap: 0))
            }
            let sum: (Int, Int) -> Double = { a, b in
                var n: Double = 0
                var i = a
                while i < b {
                    n += rows[i].h + (i + 1 < b ? rows[i].gap : 0)
                    i += 1
                }
                return n
            }
            var split = 0
            while split < rows.count && sum(0, split + 1) <= AREA {
                split += 1
            }
            // 1 列めの下に余りがあり、次の時刻つきの予定が「長くて入らない」だけなら、カプセルを余りの高さまで縮めて 1 列めに入れる。
            // 縮めた予定は、カプセルの下を点々にして見分けられるようにする
            if split > 0 && split < rows.count && !rows[split].all && !rows[split].end {
                let nextIsEnd = split + 1 < rows.count && rows[split + 1].end
                if !nextIsEnd {
                    let room = AREA - sum(0, split) - rows[split - 1].gap
                    if room >= CUT_MIN && room < rows[split].h {
                        rows[split].h = room
                        rows[split].cap = room
                        rows[split].cut = true
                        split += 1
                    }
                }
            }
            // 終わりの時刻だけが 2 列めに回らないよう、最後の予定と一緒に送る
            if split > 0 && split < rows.count && rows[split].end {
                split -= 1
            }
            let done = rows
            var rest: Double = 0
            var j = split
            while j < done.count {
                rest += done[j].h + (j + 1 < done.count ? done[j].gap : 0)
                j += 1
            }
            if rest <= AREA - reserve {
                return Plan(split: split, rows: done, k: k)
            }
        }
        return nil
    }

    // MARK: 行

    /// 終日の行: 「終日」・色の印・薄い色の札に入れた予定名
    private func addAllRowG(_ col: WNode, _ e: WEvent) {
        let row = WK.addBox(col, COLW, ALL_H)
        row.layoutHorizontally()
        row.centerAlignContent()
        WK.addFlushText(row, TIME_W, ALL_H, "終日", WFont.boldSystemFont(7), WK.SUB, right: true)
        row.addSpacer(3 + (RAIL_W - CAP_W) / 2)
        WK.addBox(row, CAP_W, ALL_H, WK.colorOf(e), 1.5)
        row.addSpacer((RAIL_W - CAP_W) / 2 + 4)
        let room = COLW - TIME_W - 3 - RAIL_W - 4
        let title = WK.title(e)
        // 札の幅は、名前の長さに関係なく列いっぱいにそろえる
        let textW = room - ALL_PAD * 2
        let chip = WK.addBox(row, room, ALL_H, WK.colorOf(e, 0.24), 3.5)
        chip.layoutHorizontally()
        chip.centerAlignContent()
        chip.addSpacer(ALL_PAD)
        WK.addFlushText(chip, textW, ALL_H, WK.fitText(title, NAME, textW), WFont.boldSystemFont(NAME), WK.INK, minScale: 0.85)
        chip.addSpacer(ALL_PAD)
    }

    /// 時刻つきの予定の行。rowH = 行の高さ、height = カプセルの高さ(行より短いことがある)
    private func addRowG(_ col: WNode, _ e: WEvent, _ rowH: Double, _ height: Double, _ cut: Bool) {
        let now = env.now
        let done = e.endDate <= now
        let live = e.startDate <= now && e.endDate > now
        let row = WK.addBox(col, COLW, rowH)
        row.layoutHorizontally()
        WK.addFlushText(row, TIME_W, ROW_MIN, WK.clock(e.startDate), WFont.systemFont(8), WK.SUB, right: true)
        row.addSpacer(3)
        let rail = WK.addBox(row, RAIL_W, rowH)
        rail.layoutHorizontally()
        rail.addSpacer((RAIL_W - CAP_W) / 2)
        // 縮めた予定は、下の 7pt を点々にする
        let capH = cut ? height - CUT_TAIL : height
        let capCol = WK.addBox(rail, CAP_W, height)
        capCol.layoutVertically()
        let tone: WColor = WK.colorOf(e, done ? 0.4 : 1)
        let cap = WK.addBox(capCol, CAP_W, capH, live ? nil : tone, 3)
        if cut {
            let parts: [Double] = [2.5, 1.5]
            for part in parts {
                capCol.addSpacer(1.5)
                WK.addBox(capCol, CAP_W, part, tone, 0.75)
            }
        }
        if live {
            // 今の予定: 過ぎたぶんは薄く、今の時刻に青い線
            cap.layoutVertically()
            let lineH = 2 + WK.NOW_EDGE_W * 2
            let length = max(1, e.endDate.timeIntervalSince(e.startDate))
            let passed = now.timeIntervalSince(e.startDate) / length
            let y = clamp(passed * capH - lineH / 2, 0, max(0, capH - lineH))
            if y > 0 {
                WK.addBox(cap, CAP_W, y, WK.colorOf(e, 0.4))
            }
            WK.addBox(cap, CAP_W, WK.NOW_EDGE_W, WK.NOW_EDGE)
            WK.addBox(cap, CAP_W, 2, WK.NOW)
            WK.addBox(cap, CAP_W, WK.NOW_EDGE_W, WK.NOW_EDGE)
            if capH - y - lineH > 0 {
                WK.addBox(cap, CAP_W, capH - y - lineH, WK.colorOf(e))
            }
        }
        rail.addSpacer((RAIL_W - CAP_W) / 2)
        row.addSpacer(4)
        let room = COLW - TIME_W - 3 - RAIL_W - 4
        let title = WK.title(e)
        let ink: WColor = done ? WK.SUB : WK.INK
        if wrap {
            let need = needOf(e)
            let fitLines = Int(((rowH + 0.5) / NAME_LINE).rounded(.down))
            let lines = max(1, min(MAX_LINES, min(need, fitLines)))
            if lines > 1 {
                // 折り返して出す(上から詰める)。要る行数が取れたときは、名前をまるごと渡す。足りないときだけ、入る所までで切る
                let whole = lines >= need && need < MAX_LINES
                let text = whole ? title : WK.fitText(title, NAME, room * Double(lines) * 0.97)
                // 時刻つきの予定の名前には、半透明の板を敷ける(色や写真の背景のとき。敷かないときは色なしの箱)
                let holder = WK.addBox(row, room, Double(lines) * NAME_LINE, WK.plate(env), 2.5)
                WK.addFlushText(holder, room, Double(lines) * NAME_LINE, text, WFont.boldSystemFont(NAME), ink, top: true, lines: lines, minScale: 0.9)
                return
            }
        }
        let nameW = min(wide(title, NAME), room)
        let nameHolder = WK.addBox(row, nameW, ROW_MIN, WK.plate(env), 2.5)
        WK.addFlushText(nameHolder, nameW, ROW_MIN, WK.fitText(title, NAME, nameW), WFont.boldSystemFont(NAME), ink, minScale: 0.85)
        var used = nameW
        let note = durText(e) + (live ? "・いま" : "")
        let nw = wide(note, SMALL)
        if room - nameW >= nw + 3 {
            row.addSpacer(3)
            WK.addFlushText(row, nw, ROW_MIN, note, live ? WFont.boldSystemFont(SMALL) : WFont.systemFont(SMALL), live ? WK.MAIN : WK.SUB)
            used += 3 + nw
        }
        if room - used > 0 {
            row.addSpacer(room - used)
        }
    }

    /// いちばん遅く終わる予定の、終わりの時刻。時刻の列に時刻、レールの位置に小さな点、その右に「終了」
    private func addEndRowG(_ col: WNode, _ e: WEvent) {
        let row = WK.addBox(col, COLW, END_H)
        row.layoutHorizontally()
        row.centerAlignContent()
        WK.addFlushText(row, TIME_W, END_H, WK.clock(e.endDate), WFont.systemFont(8), WK.SUB, right: true)
        row.addSpacer(3 + (RAIL_W - 3) / 2)
        WK.addBox(row, 3, 3, DOT, 1.5)
        row.addSpacer((RAIL_W - 3) / 2 + 4)
        WK.addFlushText(row, COLW - TIME_W - 3 - RAIL_W - 4, END_H, "終了", WFont.systemFont(7), WK.SUB)
    }

    /// 行と行のすき間。時間が空いているところには、小さな点を置く
    private func addGapG(_ col: WNode, _ height: Double, _ free: Bool) {
        let row = WK.addBox(col, COLW, height)
        if !free || height < 3 { return }
        row.layoutHorizontally()
        row.centerAlignContent()
        row.addSpacer(TIME_W + 3 + (RAIL_W - 2) / 2)
        WK.addBox(row, 2, 2, DOT, 1)
        row.addSpacer(COLW - TIME_W - 3 - (RAIL_W - 2) / 2 - 2)
    }

    // MARK: 組み立て

    func build() -> WNode {
        let root = WNode.listWidget()
        root.backgroundColor = WK.BG
        // 押すと、アプリを日の表示の今日で開く
        root.url = env.appURL(view: "day")

        root.setPadding(PAD_TOP, 4, 0, 4)
        let outer = root.addStack()
        outer.layoutHorizontally()
        outer.addSpacer()
        let w = outer.addStack()
        w.layoutVertically()
        outer.addSpacer()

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

        var all = whole
        var list = timed
        var more = 0
        var plan = layoutG(all, list, 0)
        while plan == nil && all.count + list.count > 1 {
            // 入りきらない: 終わった予定 → 後ろの時刻つき → 後ろの終日 の順に外す
            if let first = list.first, first.endDate <= now {
                list.removeFirst()
            } else if !list.isEmpty {
                list.removeLast()
                more += 1
            } else {
                all.removeLast()
                more += 1
            }
            plan = layoutG(all, list, more > 0 ? 11 : 0)
        }
        overflow = more
        // 余白があれば、予定名が 1 行に入りきらない予定を、上から順に 1 行ずつ増やす(2 列に入りきる間だけ)。
        // 「ほか◯件」が出る日は、余白がないので増やさない
        if wrap, more == 0, let first = plan {
            let k0 = first.k
            var caps = [Int](repeating: 1, count: list.count)
            for _ in 0..<(MAX_LINES - 1) {
                for (i, e) in list.enumerated() {
                    if needOf(e) <= caps[i] { continue }
                    caps[i] += 1
                    if let next = layoutG(all, list, 0, caps, [k0]) {
                        plan = next
                    } else {
                        caps[i] -= 1
                    }
                }
            }
        }

        let area = WK.addBox(w, W, AREA)
        area.layoutHorizontally()
        if let p = plan, !p.rows.isEmpty {
            let rows = p.rows
            let ranges: [(Int, Int)] = [(0, p.split), (p.split, rows.count)]
            for (k, range) in ranges.enumerated() {
                if k > 0 {
                    area.addSpacer(COL_GAP)
                }
                let col = WK.addBox(area, COLW, AREA)
                col.layoutVertically()
                var used: Double = 0
                var i = range.0
                while i < range.1 {
                    let r = rows[i]
                    if r.end {
                        addEndRowG(col, r.e)
                    } else if r.all {
                        addAllRowG(col, r.e)
                    } else {
                        addRowG(col, r.e, r.h, r.cap, r.cut)
                    }
                    used += r.h
                    if i + 1 < range.1 {
                        addGapG(col, r.gap, r.free)
                        used += r.gap
                    }
                    i += 1
                }
                if k > 0 && more > 0 {
                    let tail = WK.addBox(col, COLW, 11)
                    tail.layoutHorizontally()
                    tail.centerAlignContent()
                    tail.addSpacer(TIME_W + 3 + RAIL_W + 4)
                    WK.addFlushText(tail, COLW - TIME_W - 3 - RAIL_W - 4, 11, "ほか" + String(more) + "件", WFont.semiboldSystemFont(8.5), WK.SUB)
                    used += 11
                }
                if AREA - used > 0 {
                    col.addSpacer(AREA - used)
                }
            }
        } else {
            area.centerAlignContent()
            WK.addText(area, "今日の予定はありません", WFont.semiboldSystemFont(10), WK.SUB)
        }
        root.addSpacer()
        return root
    }
}
