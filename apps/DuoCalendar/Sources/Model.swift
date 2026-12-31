import EventKit
import UIKit

// MARK: - カレンダーと予定

/// iPhone のカレンダー 1 つ分
struct CalInfo: Identifiable, Equatable {
    let id: String
    var title: String
    /// 表示に使う色(このアプリの中だけの色があれば、その色)
    var color: UIColor
    /// iPhone 側の色
    var baseColor: UIColor
    var writable: Bool
    var holiday: Bool
}

/// iPhone のカレンダーから読んだままの予定
struct RawEvent {
    let key: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let calID: String
    let place: String
    let memo: String
    let rep: Bool
    let ek: EKEvent
}

/// 画面で使いやすい形にした予定
struct CalEvent: Identifiable, Equatable {
    /// 予定の ID と開始時刻をつないだもの(繰り返しの予定は、回ごとに別の key になる)
    let key: String
    let title: String
    let start: Date
    let end: Date
    /// 始まりの日・終わりの日(どちらも 0 時)
    let sd: Date
    let ed: Date
    let allDay: Bool
    /// 2 日以上にまたがるか
    let span: Bool
    /// 色の帯で出すか(終日、または数日にまたがる予定)
    let solid: Bool
    /// 始まりと終わりの時刻(時の小数)
    let from: Double
    let to: Double
    let calID: String
    let color: UIColor
    let calTitle: String
    let holiday: Bool
    let writable: Bool
    let place: String
    let memo: String
    /// 繰り返しの予定か
    let rep: Bool

    var id: String { key }

    /// 時刻つきで日をまたぐ予定(夜から翌朝までなど、24 時間未満のもの)。時間割の中に、日ごとに分けて描く
    var overnight: Bool {
        !allDay && span && end.timeIntervalSince(start) < D.daySeconds
    }

    /// 1 日の中での並び順: 祝日 → 終日 → 始まりの早い順
    static func dayOrder(_ p: CalEvent, _ q: CalEvent) -> Bool {
        if p.holiday != q.holiday { return p.holiday }
        if p.allDay != q.allDay { return p.allDay }
        if p.start != q.start { return p.start < q.start }
        return p.key < q.key
    }
}

// MARK: - 繰り返しの決まり

/// 繰り返しの決まり。入力画面で選べる範囲のものだけを表す
struct RepeatRule: Equatable {
    enum Freq: String {
        case none, keep, daily, weekly, monthly, yearly
    }

    enum By: String {
        case dates, nth
    }

    enum End: String {
        case never, date, count
    }

    var freq: Freq = .none
    /// 間隔(2 なら 1 つおき)
    var every: Int = 1
    /// 毎週: 曜日(0 = 日曜 〜 6 = 土曜)
    var days: [Int] = []
    /// 毎月: 日付で選ぶか、第 n ◯曜日で選ぶか
    var by: By = .dates
    /// 毎月: 日付(1〜31)
    var dates: [Int] = []
    /// 毎月: 第 n(1〜5)。-1 は最終
    var nth: Int = 1
    /// 毎月: 曜日(0〜6)。nil は「日」(nth 日。-1 なら月末)
    var wd: Int? = nil
    /// 毎年: 月(0〜11)
    var months: [Int] = []
    var end: End = .never
    var until: Date? = nil
    var count: Int = 10

    static func name(_ f: Freq) -> String {
        switch f {
        case .none: return "なし"
        case .keep: return "変更しない"
        case .daily: return "毎日"
        case .weekly: return "毎週"
        case .monthly: return "毎月"
        case .yearly: return "毎年"
        }
    }

    static func unit(_ f: Freq) -> String {
        switch f {
        case .daily: return "日ごと"
        case .weekly: return "週間ごと"
        case .monthly: return "か月ごと"
        case .yearly: return "年ごと"
        case .none, .keep: return ""
        }
    }

    /// 保存する形に整える。開始日は必ず繰り返しに含める(含めないと、最初の 1 回だけ別の日になるため)
    func normalized(start: Date) -> RepeatRule {
        var r = RepeatRule()
        r.freq = freq
        if freq == .none || freq == .keep {
            return r
        }
        r.every = max(1, every)
        let p = D.parts(start)
        switch freq {
        case .weekly:
            let all = days.filter { $0 >= 0 && $0 <= 6 } + [D.weekday(start)]
            r.days = Array(Set(all)).sorted()
        case .monthly:
            if by == .nth {
                r.by = .nth
                r.nth = nth
                r.wd = wd
            } else {
                let all = dates.filter { $0 >= 1 && $0 <= 31 } + [p.d]
                let list = Array(Set(all)).sorted()
                r.by = .dates
                r.dates = list.count > 1 ? list : []
            }
        case .yearly:
            let all = months.filter { $0 >= 0 && $0 <= 11 } + [p.m - 1]
            let list = Array(Set(all)).sorted()
            r.months = list.count > 1 ? list : []
        case .daily, .none, .keep:
            break
        }
        r.end = end
        if end == .date {
            r.until = until.map { D.day($0) }
        }
        if end == .count {
            r.count = max(1, count)
        }
        return r
    }

    /// iPhone のカレンダーの形式にする
    func ekRule() throws -> EKRecurrenceRule {
        let interval = max(1, every)

        var recEnd: EKRecurrenceEnd? = nil
        switch end {
        case .date:
            if let u = until {
                recEnd = EKRecurrenceEnd(end: D.day(u).addingTimeInterval(86_399))
            }
        case .count:
            recEnd = EKRecurrenceEnd(occurrenceCount: max(1, count))
        case .never:
            break
        }

        let frequency: EKRecurrenceFrequency
        switch freq {
        case .daily: frequency = .daily
        case .weekly: frequency = .weekly
        case .monthly: frequency = .monthly
        case .yearly: frequency = .yearly
        case .none, .keep: throw AppError("この繰り返しは設定できません")
        }

        var daysOfWeek: [EKRecurrenceDayOfWeek]? = nil
        var daysOfMonth: [NSNumber]? = nil
        var monthsOfYear: [NSNumber]? = nil
        var positions: [NSNumber]? = nil

        // 画面の曜日は 0 = 日曜 〜 6 = 土曜、月は 0〜11。カレンダー側は 1 始まり
        if freq == .weekly, !days.isEmpty {
            daysOfWeek = days.compactMap { EKWeekday(rawValue: $0 + 1) }.map { EKRecurrenceDayOfWeek($0) }
        } else if freq == .monthly, by == .dates, !dates.isEmpty {
            daysOfMonth = dates.map { NSNumber(value: $0) }
        } else if freq == .monthly, by == .nth {
            if let w = wd {
                if let weekday = EKWeekday(rawValue: w + 1) {
                    daysOfWeek = [EKRecurrenceDayOfWeek(weekday)]
                    positions = [NSNumber(value: nth)]
                }
            } else {
                daysOfMonth = [NSNumber(value: nth)]
            }
        } else if freq == .yearly, !months.isEmpty {
            monthsOfYear = months.map { NSNumber(value: $0 + 1) }
        }

        if daysOfWeek != nil || daysOfMonth != nil || monthsOfYear != nil || positions != nil {
            return EKRecurrenceRule(
                recurrenceWith: frequency, interval: interval,
                daysOfTheWeek: daysOfWeek, daysOfTheMonth: daysOfMonth, monthsOfTheYear: monthsOfYear,
                weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: positions, end: recEnd)
        }
        return EKRecurrenceRule(recurrenceWith: frequency, interval: interval, end: recEnd)
    }

    /// iPhone のカレンダーの決まりを読む。入力画面で表せない決まりのときは nil
    static func from(_ rules: [EKRecurrenceRule]?, start: Date) -> RepeatRule? {
        guard let rules = rules, rules.count == 1, let rule = rules.first else { return nil }

        var r = RepeatRule()
        r.every = max(1, rule.interval)
        if let e = rule.recurrenceEnd {
            if let d = e.endDate {
                r.end = .date
                r.until = D.day(d)
            } else if e.occurrenceCount > 0 {
                r.end = .count
                r.count = e.occurrenceCount
            }
        }

        let dow: [EKRecurrenceDayOfWeek] = rule.daysOfTheWeek ?? []
        let dom: [Int] = (rule.daysOfTheMonth ?? []).map { $0.intValue }
        let moy: [Int] = (rule.monthsOfTheYear ?? []).map { $0.intValue }
        let pos: [Int] = (rule.setPositions ?? []).map { $0.intValue }
        let woy: [NSNumber] = rule.weeksOfTheYear ?? []
        let doy: [NSNumber] = rule.daysOfTheYear ?? []
        if !woy.isEmpty || !doy.isEmpty {
            return nil
        }
        let p = D.parts(start)

        switch rule.frequency {
        case .daily:
            if !dow.isEmpty || !dom.isEmpty || !moy.isEmpty || !pos.isEmpty { return nil }
            r.freq = .daily
        case .weekly:
            if !dom.isEmpty || !moy.isEmpty || !pos.isEmpty { return nil }
            if dow.contains(where: { $0.weekNumber != 0 }) { return nil }
            r.freq = .weekly
            if dow.isEmpty {
                r.days = [D.weekday(start)]
            } else {
                r.days = dow.map { $0.dayOfTheWeek.rawValue - 1 }.sorted()
            }
        case .monthly:
            if !moy.isEmpty { return nil }
            r.freq = .monthly
            if dow.isEmpty {
                if !pos.isEmpty { return nil }
                if dom.count == 1, dom[0] < 0 {
                    if dom[0] != -1 { return nil }
                    r.by = .nth
                    r.nth = -1
                    r.wd = nil
                } else if dom.allSatisfy({ $0 >= 1 }) {
                    r.by = .dates
                    r.dates = dom.isEmpty ? [p.d] : dom.sorted()
                } else {
                    return nil
                }
            } else {
                if !dom.isEmpty || dow.count != 1 { return nil }
                let one = dow[0]
                let n: Int
                if one.weekNumber != 0 && pos.isEmpty {
                    n = one.weekNumber
                } else if one.weekNumber == 0 && pos.count == 1 {
                    n = pos[0]
                } else {
                    return nil
                }
                if !(n == -1 || (n >= 1 && n <= 5)) { return nil }
                r.by = .nth
                r.nth = n
                r.wd = one.dayOfTheWeek.rawValue - 1
            }
        case .yearly:
            if !dow.isEmpty || !dom.isEmpty || !pos.isEmpty { return nil }
            r.freq = .yearly
            r.months = moy.isEmpty ? [p.m - 1] : moy.map { $0 - 1 }.sorted()
        @unknown default:
            return nil
        }
        return r
    }

    /// 「毎週 月・水(2027年3月31日まで)」のような説明
    var label: String {
        if freq == .none { return "なし" }
        if freq == .keep { return "あり" }

        var base: String
        if freq == .weekly && every == 2 {
            base = "隔週"
        } else if every > 1 {
            base = "\(every)" + RepeatRule.unit(freq)
        } else {
            base = RepeatRule.name(freq)
        }

        if freq == .weekly, !days.isEmpty {
            let names = days.sorted().filter { $0 >= 0 && $0 <= 6 }.map { D.wd[$0] }
            base += " " + names.joined(separator: "・")
        }
        if freq == .monthly, by == .dates, !dates.isEmpty {
            base += " " + dates.map { "\($0)日" }.joined(separator: "・")
        }
        if freq == .monthly, by == .nth {
            if let w = wd, w >= 0, w <= 6 {
                base += " " + (nth < 0 ? "最終" : "第\(nth)") + D.wd[w] + "曜日"
            } else {
                base += " " + (nth < 0 ? "最終日" : "\(nth)日")
            }
        }
        if freq == .yearly, !months.isEmpty {
            base += " " + months.map { "\($0 + 1)月" }.joined(separator: "・")
        }

        if end == .date, let u = until {
            let p = D.parts(u)
            base += "(\(p.y)年\(p.m)月\(p.d)日まで)"
        } else if end == .count {
            base += "(\(count)回)"
        }
        return base
    }
}

// MARK: - 予定の保存

/// 繰り返しの予定を、どの範囲で変える・消すか
enum Scope: String {
    case one, future, all
}

/// 入力画面から保存に渡す内容
struct EventDraft {
    /// 編集のときは、元の予定の key。新しい予定のときは nil
    var key: String?
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var calID: String
    var place: String
    var memo: String
    /// 繰り返し。freq が keep のときは、iPhone 側の決まりには触らない
    var rule: RepeatRule
    var scope: Scope?
}

// MARK: - 予定を並べる計算

/// 月表示の 1 週間の中での、予定 1 件の置き場所。a・b = 何日目から何日目まで(0〜6)、lane = 上から何段目か
struct LaneItem {
    let event: CalEvent
    let a: Int
    let b: Int
    var lane: Int
}

/// 時間割の 1 日の中での、予定 1 件の置き場所。a・b = 始まりと終わりの時刻、k = 何列目か、n = 重なりが全部で何列か
struct DayBlock {
    let event: CalEvent
    let a: Double
    let b: Double
    /// 前の日から続いているか
    let cont: Bool
    /// 次の日へ続くか
    let go: Bool
    var k: Int
    var n: Int
}

enum Arrange {
    /// 7 日分の予定を、重ならないように段に割り当てる
    static func lanes(_ list: [CalEvent], weekStart ws: Date) -> [LaneItem] {
        var rows: [LaneItem] = []
        for e in list {
            let a = max(0, D.days(from: ws, to: e.sd))
            let b = min(6, D.days(from: ws, to: e.ed))
            if a <= b {
                rows.append(LaneItem(event: e, a: a, b: b, lane: 0))
            }
        }

        // 並べる順: 数日にまたがる帯 → 祝日 → 1 日だけの帯 → 時刻つきの予定。
        // またがる帯を先にいちばん上へ置くと、帯の上に空きの段が残りにくい
        rows.sort { p, q in
            let mp = p.event.solid && p.b > p.a
            let mq = q.event.solid && q.b > q.a
            if mp != mq { return mp }
            if p.event.holiday != q.event.holiday { return p.event.holiday }
            if p.event.solid != q.event.solid { return p.event.solid }
            if p.a != q.a { return p.a < q.a }
            let lp = p.b - p.a
            let lq = q.b - q.a
            if lp != lq { return lp > lq }
            if p.event.start != q.event.start { return p.event.start < q.event.start }
            return p.event.key < q.event.key
        }

        // 色の帯(終日・数日にまたがる予定)は、その日の時刻つきの予定より必ず上に置く。
        // 帯は先に詰めて並べ、時刻つきの予定は「その日のいちばん下の帯」より下の段から探す
        var lanes: [[Int]] = []
        var floorOf = [Int](repeating: 0, count: 7)
        for i in rows.indices {
            let a = rows[i].a
            let b = rows[i].b
            let solid = rows[i].event.solid
            var from = 0
            if !solid {
                for d in a...b {
                    from = max(from, floorOf[d])
                }
            }
            var k = -1
            var j = from
            while j < lanes.count {
                var free = true
                for other in lanes[j] {
                    if !(rows[other].b < a || rows[other].a > b) {
                        free = false
                        break
                    }
                }
                if free {
                    k = j
                    break
                }
                j += 1
            }
            if k < 0 {
                while lanes.count < from {
                    lanes.append([])
                }
                lanes.append([])
                k = lanes.count - 1
            }
            lanes[k].append(i)
            rows[i].lane = k
            if solid {
                for d in a...b {
                    floorOf[d] = max(floorOf[d], k + 1)
                }
            }
        }
        return rows
    }

    /// その日の時間割に置く予定を返す。重なるものは列を分ける
    static func blocks(_ list: [CalEvent], day d: Date) -> [DayBlock] {
        var out: [DayBlock] = []
        for e in list {
            let timedToday = !e.solid && e.sd == d
            let overnightToday = e.overnight && e.sd <= d && e.ed >= d
            if !timedToday && !overnightToday {
                continue
            }
            // その日にかかる部分だけを切り出す(始まりの日は開始時刻から 24 時まで、終わりの日は 0 時から終了時刻まで)
            let a: Double = e.sd == d ? e.from : 0
            var b: Double = e.to
            if e.span {
                if e.ed == d {
                    let h = D.hours(e.end)
                    b = h == 0 ? 24 : h
                } else {
                    b = 24
                }
            }
            let shown = max(b, min(24, a + 0.42))
            out.append(DayBlock(event: e, a: a, b: shown, cont: e.sd < d, go: e.span && e.ed > d, k: 0, n: 1))
        }
        out.sort { p, q in
            if p.a != q.a { return p.a < q.a }
            if p.b != q.b { return p.b > q.b }
            return p.event.key < q.event.key
        }

        var group: [Int] = []
        var ends: [Double] = []
        var groupEnd: Double = -1
        for i in out.indices {
            if !group.isEmpty && out[i].a >= groupEnd - 0.001 {
                for g in group {
                    out[g].n = ends.count
                }
                group = []
                ends = []
                groupEnd = -1
            }
            var k = -1
            for (index, end) in ends.enumerated() where end <= out[i].a + 0.001 {
                k = index
                break
            }
            if k < 0 {
                ends.append(0)
                k = ends.count - 1
            }
            ends[k] = out[i].b
            out[i].k = k
            group.append(i)
            groupEnd = max(groupEnd, out[i].b)
        }
        for g in group {
            out[g].n = max(1, ends.count)
        }
        return out
    }

    /// 週の時間割の上に出す色の帯(終日・数日にまたがる予定)の段を、読み込んだ予定の全体で決める。
    /// 全体で決めておくと、横にスクロールしても帯の段が変わらない
    static func allDayLanes(_ events: [CalEvent]) -> [String: Int] {
        let bars = events.filter { $0.solid && !$0.overnight }.sorted { p, q in
            if p.sd != q.sd { return p.sd < q.sd }
            if p.holiday != q.holiday { return p.holiday }
            if p.ed != q.ed { return p.ed > q.ed }
            if p.start != q.start { return p.start < q.start }
            return p.key < q.key
        }
        var laneEnd: [Date] = []
        var out: [String: Int] = [:]
        for e in bars {
            var k = -1
            for (index, end) in laneEnd.enumerated() where end < e.sd {
                k = index
                break
            }
            if k < 0 {
                laneEnd.append(e.ed)
                k = laneEnd.count - 1
            } else {
                laneEnd[k] = e.ed
            }
            out[e.key] = k
        }
        return out
    }
}
