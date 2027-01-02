import EventKit
import Observation
import SwiftUI
import UIKit
import WidgetKit

// MARK: - 画面の状態を表す小さな型

/// 月表示の 1 ページ。start = 最初の日(日曜)、weeks = 何週間ぶんか、ref = 見出しに出す月
struct MonthPageDesc: Equatable {
    var start: Date
    var weeks: Int
    var ref: Date
    /// この月の日も「今月」として扱う(1〜12。無ければ -1)
    var also: Int
}

/// 「その日の予定」の状態。eventKey があれば、その予定の詳細を出している
struct PanelState: Equatable {
    var day: Date
    var eventKey: String?
    /// 詳細を、一覧を通らずに直接開いたか(週・日・リストの予定を押したとき)
    var direct: Bool
}

/// 予定の入力画面を開くときの指定
struct FormRequest: Identifiable {
    let id = UUID()
    var day: Date
    var event: CalEvent?
    /// 時間割を長押しして作るときの、始まりと終わりの時刻
    var from: Double?
    var to: Double?
}

/// 上に重ねて出す画面
enum Modal: Identifiable {
    case form(FormRequest)
    case settings
    case picker

    var id: String {
        switch self {
        case .form(let r): return "form-" + r.id.uuidString
        case .settings: return "settings"
        case .picker: return "picker"
        }
    }
}

struct ToastItem: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

enum Access {
    case unknown, granted, denied
}

// MARK: - アプリ全体の状態

/// 予定・設定・いま見ている場所をまとめて持つ。画面(SwiftUI)も、月や時間割の部品(UIKit)も、ここを見て描く。
/// どの処理も、画面と同じメインスレッドで呼ぶ
@Observable
final class CalendarStore {
    // MARK: 予定(画面の描き直しには関わらない、裏の持ち物)

    @ObservationIgnored let ek = EKEventStore()
    @ObservationIgnored private var ekCache: [String: EKEvent] = [:]
    @ObservationIgnored private var raw: [RawEvent] = []
    @ObservationIgnored private var loadedFrom: Date? = nil
    @ObservationIgnored private var loadedTo: Date? = nil
    @ObservationIgnored private var pendingFrom: Date? = nil
    @ObservationIgnored private var pendingTo: Date? = nil
    @ObservationIgnored private var loadSeq = 0
    @ObservationIgnored private var reloadWork: DispatchWorkItem? = nil
    @ObservationIgnored private var saveWork: DispatchWorkItem? = nil
    @ObservationIgnored private var dockWork: DispatchWorkItem? = nil
    @ObservationIgnored private var timer: Timer? = nil
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false
    /// ウィジェットの見た目に関わる設定を変えたか(設定をしまうときに、ウィジェットを描き直してもらう)
    @ObservationIgnored private var widgetsDirty = false
    /// 祝日の日(D.key の形)
    @ObservationIgnored private(set) var holidays: Set<Int> = []
    /// 週の時間割の上に出す色の帯の段
    @ObservationIgnored private(set) var laneOf: [String: Int] = [:]
    /// 月表示を、指でめくったときと同じ動きで 1 ページ送る(月の部品が入れる)。送れたら true
    @ObservationIgnored var monthSlide: ((Int) -> Bool)? = nil

    // MARK: 予定と設定

    /// カレンダーを読む許可
    private(set) var permission: Access = .unknown
    private(set) var calendars: [CalInfo] = []
    private(set) var events: [CalEvent] = []
    /// 中身(予定・設定・色・今の時刻)が変わるたびに進む数。月や時間割の部品は、これを見て描き直す
    private(set) var contentVersion: Int = 0
    /// 見ている場所を、ボタンなどで動かすたびに進む数(指でめくったときは進めない)
    private(set) var navVersion: Int = 0
    /// リストを「今日」の位置に合わせ直すたびに進む数
    private(set) var listToken: Int = 0
    private(set) var settings: AppSettings = AppSettings()

    // MARK: 見ている場所

    private(set) var view: ViewMode = .month
    /// 月・リストで見ている月(1 日)
    private(set) var shown: Date = D.firstOfMonth(Date())
    /// 週で、いちばん左に見えている日
    private(set) var anchor: Date = D.sunday(Date())
    /// 週へ移ったときに基準にした日。その日が見えている間は、見出しにその日の月を出す(月をまたぐ週で、前の月に戻って見えないように)
    private var weekRef: Date? = nil
    /// 日で見ている日
    private(set) var dayAt: Date = D.day(Date())
    private(set) var today: Date = D.day(Date())
    private(set) var now: Date = Date()
    /// いま、最初の表示の 1 枚(5 週間のページなど)を見ているか
    private(set) var roll: Bool = false
    /// 最初の表示の 1 枚の、最初の日(日曜)
    private(set) var mStart: Date = D.sunday(Date())
    /// 指で動かしている間だけ、見出しに出す月
    var previewTitle: Date? = nil

    // MARK: 重ねて出す画面

    private(set) var panel: PanelState? = nil
    var modal: Modal? = nil
    private(set) var toast: ToastItem? = nil
    /// 下の帯を小さく畳んでいるか
    private(set) var dockIn: Bool = false
    var menuOpen: Bool = false

    // MARK: 画面の形(いちばん外の画面が知らせる)

    /// iPhone Duo を開いた横向きなど、右側に「その日の予定」を並べられる広さか
    private(set) var isWide: Bool = false
    /// 右端(または左端)に、時計や電池が並ぶ列があるか
    private(set) var hasRail: Bool = false

    // MARK: 見た目

    private(set) var systemDark: Bool = false
    /// カレンダーの面の色(写真があれば、写真の上の色)
    private(set) var theme: Theme = Theme.plain(dark: false)
    /// 写真がないときの色(下から出る画面などに使う)
    private(set) var plainTheme: Theme = Theme.plain(dark: false)
    private(set) var bgImage: UIImage? = nil
    private(set) var bgLum: Double = 1

    // MARK: - 始める

    init() {
        settings = AppSettings.load()
        // ウィジェットが同じ設定(表示するカレンダー・色)を使えるよう、共有の置き場所に写しを置く
        // 以前の版の「一括設定」の写真があれば、先に、使っていたウィジェットごとに分けておく
        WidgetPhotoTools.splitShared(settings)
        settings.saveShared()
        let t = D.day(Date())
        today = t
        shown = D.firstOfMonth(t)
        anchor = D.sunday(t)
        dayAt = t
        mStart = D.sunday(t)
        loadBackground()
        refreshTheme()
        rollTo(t)
    }

    deinit {
        for o in observers {
            NotificationCenter.default.removeObserver(o)
        }
        timer?.invalidate()
    }

    /// 画面が出たら 1 回だけ呼ぶ
    func start() {
        if started { return }
        started = true
        let token = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: ek, queue: .main) { [weak self] _ in
            self?.scheduleReload()
        }
        observers.append(token)
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        requestAccess()
    }

    private func requestAccess() {
        ek.requestFullAccessToEvents { [weak self] granted, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.permission = granted ? .granted : .denied
                if granted {
                    #if DEBUG
                    self.seedForTests()
                    #endif
                    self.quickLoad()
                    self.reload()
                }
            }
        }
    }

    #if DEBUG
    /// シミュレータでの確認用に、仮の予定を入れる(TestFlight に出す版には入らない)
    private func seedForTests() {
        guard ProcessInfo.processInfo.arguments.contains("-seedEvents"), let cal = ek.defaultCalendarForNewEvents else { return }
        let first = D.firstOfMonth(Date())
        if !CalendarStore.fetch(ek, from: first, to: D.addDays(first, 28)).filter({ $0.title.hasPrefix("見本") }).isEmpty { return }
        for (offset, count) in [(9, 1), (10, 3), (11, 12), (17, 1), (18, 2), (23, 1)] {
            for k in 0..<count {
                let e = EKEvent(eventStore: ek)
                e.title = "見本 \(k + 1)"
                e.calendar = cal
                e.startDate = D.addDays(first, offset).addingTimeInterval(Double(8 + k) * 3600)
                e.endDate = e.startDate.addingTimeInterval(1800)
                try? ek.save(e, span: .thisEvent, commit: false)
            }
        }
        try? ek.commit()
    }
    #endif

    /// アプリを離れるとき。予定や設定を変えたかもしれないので、ホーム画面のウィジェットを描き直してもらう
    func wentBackground() {
        saveWork?.cancel()
        saveWork = nil
        settings.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// ウィジェットの背景の写真を変えたとき
    func widgetPhotoChanged() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// ほかのアプリから戻ってきたとき
    func becameActive() {
        if !started { return }
        tick()
        if permission == .granted {
            scheduleReload(after: 0.15)
        } else if permission == .denied, EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            // 設定アプリで許可してから戻ってきた
            permission = .granted
            quickLoad()
            reload()
        }
    }

    /// 日付や時刻が進んだら、今日の印や今の時刻の線を描き直す
    private func tick() {
        let n = Date()
        let t = D.day(n)
        if t != today {
            let wasRolling = rolling
            today = t
            now = n
            if wasRolling {
                rollTo(t)
            } else {
                mStart = early ? gridStart(nextFirst) : D.addDays(D.sunday(t), -leadWeeks * 7)
            }
            contentVersion += 1
            navVersion += 1
        } else if Int(n.timeIntervalSince1970 / 60) != Int(now.timeIntervalSince1970 / 60) {
            now = n
            contentVersion += 1
        }
    }

    // MARK: - 予定を読む

    /// まず見ている月の前後だけをすぐ読む(起動してすぐ予定が見えるように)
    private func quickLoad() {
        let first = D.firstOfMonth(seen)
        let from = D.addMonths(first, -1)
        let to = D.addMonths(first, 2).addingTimeInterval(-1)
        adopt(CalendarStore.fetch(ek, from: from, to: to), from: from, to: to)
    }

    /// 見ている月の 1 年前から 3 年先までを読み直す(1 回で読めるのは最長 4 年)。読むのは裏で行い、終わったら画面に反映する
    func reload(around center: Date? = nil, then: (() -> Void)? = nil) {
        guard permission == .granted else {
            then?()
            return
        }
        let first = D.firstOfMonth(center ?? seen)
        let from = D.addMonths(first, -12)
        let to = D.addMonths(first, 36).addingTimeInterval(-1)
        loadSeq += 1
        let seq = loadSeq
        pendingFrom = from
        pendingTo = to
        let store = ek
        let snapshot = settings
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let list = CalendarStore.fetch(store, from: from, to: to)
            // 画面で使う形にするところまで、裏で済ませる。
            // 予定が多いと時間がかかり、メインの流れでやると、その間だけ画面の動きが止まるため
            let infos = CalendarStore.makeCalendars(store, colors: snapshot.colors)
            let built = CalendarStore.build(raw: list, calendars: infos, settings: snapshot)
            DispatchQueue.main.async {
                guard let self = self else { return }
                // 後から始めた読み込みがあれば、古い結果は使わない
                if seq == self.loadSeq {
                    self.pendingFrom = nil
                    self.pendingTo = nil
                    // 読んでいる間に、表示するカレンダーや色の設定が変わっていたら、今の設定で作り直す
                    let same = CalendarStore.sameFilter(snapshot, self.settings)
                    self.adopt(list, from: from, to: to, built: same ? built : nil)
                }
                then?()
            }
        }
    }

    /// カレンダーが変わった知らせなどが続けて来ても、読み直しは 1 回にまとめる
    func scheduleReload(after delay: TimeInterval = 0.4) {
        reloadWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.reload()
        }
        reloadWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// 見ている場所の予定がまだ手元になければ読み込む
    func ensureLoaded() {
        guard permission == .granted else { return }
        let first = D.firstOfMonth(seen)
        let from = D.addMonths(first, -1)
        let to = D.addMonths(first, 2).addingTimeInterval(-1)
        if let a = loadedFrom, let b = loadedTo, from >= a, to <= b {
            return
        }
        if let a = pendingFrom, let b = pendingTo, from >= a, to <= b {
            return
        }
        reload()
    }

    private static func fetch(_ ek: EKEventStore, from: Date, to: Date) -> [RawEvent] {
        let predicate = ek.predicateForEvents(withStart: from, end: to, calendars: nil)
        let list = ek.events(matching: predicate)
        var out: [RawEvent] = []
        out.reserveCapacity(list.count)
        for e in list {
            let startDate: Date? = e.startDate
            let endDate: Date? = e.endDate
            guard let s = startDate, let en = endDate else { continue }
            let identifier: String? = e.eventIdentifier
            let titleText: String? = e.title
            let ms = Int64((s.timeIntervalSince1970 * 1000).rounded())
            let key = (identifier ?? UUID().uuidString) + "@" + String(ms)
            let calendar: EKCalendar? = e.calendar
            out.append(RawEvent(
                key: key,
                title: titleText ?? "",
                start: s,
                end: en,
                allDay: e.isAllDay,
                calID: calendar?.calendarIdentifier ?? "",
                place: e.location ?? "",
                memo: e.notes ?? "",
                rep: e.hasRecurrenceRules,
                ek: e))
        }
        out.sort { $0.start < $1.start }
        return out
    }

    /// 読んだ予定を取り込む。built = 裏で作っておいた、画面で使う形(無ければ、ここで作る)
    private func adopt(_ list: [RawEvent], from: Date, to: Date, built: Built? = nil) {
        raw = list
        loadedFrom = from
        loadedTo = to
        if let b = built {
            ekCache = b.cache
            calendars = b.calendars
            apply(b)
        } else {
            refreshCalendars()
            let b = CalendarStore.build(raw: list, calendars: calendars, settings: settings)
            ekCache = b.cache
            apply(b)
        }
    }

    private func refreshCalendars() {
        calendars = CalendarStore.makeCalendars(ek, colors: settings.colors)
    }

    /// 予定を、画面で使う形にしたもの
    private struct Built {
        let calendars: [CalInfo]
        let events: [CalEvent]
        let holidays: Set<Int>
        let laneOf: [String: Int]
        let cache: [String: EKEvent]
    }

    private func apply(_ b: Built) {
        events = b.events
        holidays = b.holidays
        laneOf = b.laneOf
        contentVersion += 1
    }

    /// 予定の出し方に関わる設定(表示するカレンダー・仕事の切り替え・色)が同じか
    private static func sameFilter(_ a: AppSettings, _ b: AppSettings) -> Bool {
        a.hidden == b.hidden && a.work == b.work && a.always == b.always && a.calMode == b.calMode && a.colors == b.colors
    }

    /// カレンダーの一覧を作る。colors = このアプリの中だけの色。裏で呼んでもよい
    private static func makeCalendars(_ ek: EKEventStore, colors: [String: String]) -> [CalInfo] {
        let list = ek.calendars(for: .event)
        var out: [CalInfo] = []
        for c in list {
            let title = c.title
            let holiday = title.contains("祝日") || (c.isSubscribed && title.range(of: "holiday", options: .caseInsensitive) != nil)
            let cg: CGColor? = c.cgColor
            let base: UIColor = cg.map { UIColor(cgColor: $0) } ?? UIColor(hex: "#8e8e93")
            var shownColor = base
            if let custom = colors[c.calendarIdentifier] {
                shownColor = UIColor(hex: custom)
            }
            out.append(CalInfo(
                id: c.calendarIdentifier,
                title: title,
                color: shownColor,
                baseColor: base,
                writable: c.allowsContentModifications,
                holiday: holiday))
        }
        return out
    }

    // 仕事と、それ以外。カレンダーごとに「仕事」の印(settings.work)と「常に表示」の印(settings.always)を持ち、
    // settings.calMode(all = 両方 / work = 仕事だけ / home = それ以外だけ)で出す予定を絞る。
    // 仕事のカレンダーが 1 つも決まっていない間は、切り替えそのものを出さない(modeOn)
    var modeOn: Bool {
        for id in settings.work {
            if settings.always.contains(id) || settings.hidden.contains(id) { continue }
            if calendars.contains(where: { $0.id == id }) { return true }
        }
        return false
    }

    var calMode: CalMode {
        modeOn ? settings.calMode : .all
    }

    /// 読んだままの予定を、今の設定に合わせて、画面で使う形にする(設定を変えたときに呼ぶ)
    private func normalize() {
        apply(CalendarStore.build(raw: raw, calendars: calendars, settings: settings))
    }

    /// 読んだままの予定を、設定(表示するカレンダー・色など)に合わせて、画面で使う形にする。裏で呼んでもよい
    private static func build(raw: [RawEvent], calendars: [CalInfo], settings: AppSettings) -> Built {
        let hidden = Set(settings.hidden)
        let work = Set(settings.work)
        let always = Set(settings.always)
        // 仕事のカレンダーが 1 つも決まっていない間は、切り替えを使わない(modeOn と同じ決め方)
        var mode: CalMode = .all
        for id in settings.work {
            if settings.always.contains(id) || settings.hidden.contains(id) { continue }
            if calendars.contains(where: { $0.id == id }) {
                mode = settings.calMode
                break
            }
        }
        var infos: [String: CalInfo] = [:]
        for c in calendars {
            infos[c.id] = c
        }
        let gray = UIColor(hex: "#8e8e93")

        var out: [CalEvent] = []
        out.reserveCapacity(raw.count)
        for r in raw {
            if hidden.contains(r.calID) { continue }
            if mode != .all && !always.contains(r.calID) && work.contains(r.calID) != (mode == .work) { continue }
            let s = r.start
            let e = max(r.start, r.end)
            let sd = D.day(s)
            let ed = D.day(e > s ? e.addingTimeInterval(-1) : e)
            let span = ed > sd
            let info = infos[r.calID]
            let endHours = D.hours(e)
            out.append(CalEvent(
                key: r.key,
                title: r.title.isEmpty ? "(名前なし)" : r.title,
                start: s,
                end: e,
                sd: sd,
                ed: ed,
                allDay: r.allDay,
                span: span,
                solid: r.allDay || span,
                from: D.hours(s),
                to: span ? 24 : (endHours == 0 ? 24 : endHours),
                calID: r.calID,
                color: info?.color ?? gray,
                calTitle: info?.title ?? "",
                holiday: info?.holiday ?? false,
                writable: info?.writable ?? false,
                place: r.place,
                memo: r.memo,
                rep: r.rep))
        }
        var days = Set<Int>()
        for e in out where e.holiday {
            days.insert(D.key(e.sd))
        }
        var cache: [String: EKEvent] = [:]
        cache.reserveCapacity(raw.count)
        for r in raw {
            cache[r.key] = r.ek
        }
        return Built(
            calendars: calendars,
            events: out,
            holidays: days,
            laneOf: Arrange.allDayLanes(out),
            cache: cache)
    }

    // MARK: - 予定を調べる

    /// from の日から to の日までにかかる予定
    func eventsBetween(_ from: Date, _ to: Date) -> [CalEvent] {
        events.filter { $0.ed >= from && $0.sd <= to }
    }

    /// その日の予定(祝日 → 終日 → 始まりの早い順)
    func eventsOn(_ d: Date) -> [CalEvent] {
        events.filter { $0.ed >= d && $0.sd <= d }.sorted(by: CalEvent.dayOrder)
    }

    func event(_ key: String) -> CalEvent? {
        events.first { $0.key == key }
    }

    func isHoliday(_ d: Date) -> Bool {
        holidays.contains(D.key(d))
    }

    /// 色の帯(終日・数日にまたがる予定)の文字を黒にするか。
    /// カレンダーごとの設定があればそれを使い、なければ帯の色の明るさで決める
    func darkText(_ e: CalEvent) -> Bool {
        if let k = settings.inks[e.calID], k != .auto {
            return k == .dark
        }
        return e.color.isLightColor
    }

    /// 繰り返しの決まり。繰り返しでない予定や、入力画面で表せない決まりのときは nil
    func rule(of e: CalEvent) -> RepeatRule? {
        guard e.rep, let item = ekCache[e.key] else { return nil }
        return RepeatRule.from(item.recurrenceRules, start: e.start)
    }

    func repeatLabel(_ e: CalEvent) -> String {
        if !e.rep { return "なし" }
        return rule(of: e)?.label ?? "あり"
    }

    func calendar(_ id: String) -> CalInfo? {
        calendars.first { $0.id == id }
    }

    // MARK: - 予定を保存する・消す

    /// 繰り返しの予定の、最初の回。見つからなければ nil
    private func firstOccurrence(of event: EKEvent) -> EKEvent? {
        let identifier: String? = event.eventIdentifier
        guard let id = identifier else { return nil }
        return ek.event(withIdentifier: id)
    }

    private func writeEvent(_ d: EventDraft) throws {
        let picked: EKEvent
        if let key = d.key {
            guard let found = ekCache[key] else {
                throw AppError("予定が見つかりません。画面を開き直してください")
            }
            picked = found
        } else {
            picked = EKEvent(eventStore: ek)
        }
        guard let calendar = ek.calendar(withIdentifier: d.calID) else {
            throw AppError("カレンダーが見つかりません")
        }

        // 繰り返しの予定だったかは、書き換える前に見ておく
        let wasRepeating = d.key != nil && picked.hasRecurrenceRules
        // 範囲の指定がない繰り返しの予定は、いちばん影響の小さい「この予定のみ」として扱う
        let scope: Scope = wasRepeating ? (d.scope ?? .one) : .one

        // 「すべての予定」のときは、最初の回を書き換える。日時は、選んだ回を動かした分だけ、同じようにずらす
        var event = picked
        var eventStart = d.start
        if scope == .all, let first = firstOccurrence(of: picked), first.hasRecurrenceRules {
            let firstStart: Date? = first.startDate
            let pickedStart: Date? = picked.startDate
            if let a = firstStart, let b = pickedStart {
                eventStart = a.addingTimeInterval(d.start.timeIntervalSince(b))
                event = first
            }
        }
        let eventEnd = eventStart.addingTimeInterval(d.end.timeIntervalSince(d.start))

        event.title = d.title
        event.isAllDay = d.allDay
        event.startDate = eventStart
        event.endDate = eventEnd
        event.location = d.place
        event.notes = d.memo
        let current: EKCalendar? = event.calendar
        if d.key == nil || current?.calendarIdentifier != calendar.calendarIdentifier {
            event.calendar = calendar
        }

        // 「変更しない」(keep)のときは、繰り返しには触らない。
        // 繰り返しの予定の 1 回分だけを変えるときも、繰り返しの決まりは変えない
        if d.rule.freq != .keep && !(wasRepeating && scope == .one) {
            if d.key != nil {
                event.recurrenceRules = nil
            }
            if d.rule.freq != .none {
                event.addRecurrenceRule(try d.rule.ekRule())
            }
        }

        try ek.save(event, span: (wasRepeating && scope != .one) ? .futureEvents : .thisEvent, commit: true)
    }

    private func deleteEvent(_ key: String, scope asked: Scope?) throws {
        guard let picked = ekCache[key] else {
            throw AppError("予定が見つかりません。画面を開き直してください")
        }
        let scope: Scope = picked.hasRecurrenceRules ? (asked ?? .one) : .one
        switch scope {
        case .one:
            try ek.remove(picked, span: .thisEvent, commit: true)
        case .future:
            try ek.remove(picked, span: .futureEvents, commit: true)
        case .all:
            // 最初の回から「これ以降すべて」を消すと、全部が消える
            try ek.remove(firstOccurrence(of: picked) ?? picked, span: .futureEvents, commit: true)
        }
        ekCache[key] = nil
    }

    /// 予定を保存して読み直す。done には、失敗したときだけ理由が入る
    func save(_ d: EventDraft, done: @escaping (String?) -> Void) {
        do {
            try writeEvent(d)
        } catch {
            done(error.localizedDescription)
            return
        }
        // 選んだカレンダーを、次に追加するときの最初の選択にする
        if settings.lastCal != d.calID {
            settings.lastCal = d.calID
            scheduleSave()
        }
        let day = D.day(d.start)
        reload { [weak self] in
            self?.afterSave(day)
            done(nil)
        }
    }

    /// 保存したあと、その予定の日が見えるようにして、その日の予定を開く
    private func afterSave(_ d1: Date) {
        switch view {
        case .day:
            dayAt = d1
        case .week:
            if d1 < anchor || d1 > D.addDays(anchor, 6) {
                anchor = D.sunday(d1)
                weekRef = d1
            }
        case .month:
            if rolling {
                if d1 < mStart || d1 >= D.addDays(mStart, homeWeeks * 7) {
                    rollTo(d1, byMonth: true)
                }
            } else {
                shown = D.firstOfMonth(d1)
            }
        case .list:
            shown = D.firstOfMonth(d1)
        }
        navVersion += 1
        modal = nil
        // 日ビューは、その日の時間割がそのまま答えになるので、一覧は出さない
        if view == .day {
            closePanel()
        } else {
            openDay(d1)
        }
    }

    /// 予定を消して読み直す。done には、失敗したときだけ理由が入る
    func remove(_ key: String, scope: Scope?, done: @escaping (String?) -> Void) {
        do {
            try deleteEvent(key, scope: scope)
        } catch {
            done(error.localizedDescription)
            return
        }
        reload { [weak self] in
            if let self = self, var p = self.panel {
                p.eventKey = nil
                p.direct = false
                self.panel = p
            }
            done(nil)
        }
    }

    /// iPhone のカレンダーそのものの色を変える。
    /// 変えられないカレンダー(照会しているものなど)は、このアプリの中だけ色を変える
    func setCalendarColor(_ id: String, hex: String) {
        guard let calendar = ek.calendar(withIdentifier: id) else { return }
        var changed = false
        if !calendar.isImmutable {
            let before: CGColor? = calendar.cgColor
            calendar.cgColor = UIColor(hex: hex).cgColor
            do {
                try ek.saveCalendar(calendar, commit: true)
                // 本当に変わったかを読み直して確かめる
                if let again = ek.calendar(withIdentifier: id) {
                    let cg: CGColor? = again.cgColor
                    let wanted = UIColor(hex: hex)
                    changed = cg.map { UIColor(cgColor: $0).isClose(to: wanted) } ?? false
                }
            } catch {
                changed = false
                // 保存できなかったときは、手元の色を元に戻しておく
                if let old = before {
                    calendar.cgColor = old
                }
            }
        }
        if changed {
            update { $0.colors[id] = nil }
            refreshCalendars()
            normalize()
        } else {
            update { $0.colors[id] = hex }
            showToast("このカレンダーは iPhone 側の色を変えられないため、このアプリの中だけ色を変えました。")
        }
    }

    /// このアプリの中だけの色をやめる
    func clearCalendarColor(_ id: String) {
        update { $0.colors[id] = nil }
    }

    // MARK: - 設定

    /// 設定を変える。変えたら、ファイルにしまって画面に反映する
    func update(_ change: (inout AppSettings) -> Void) {
        var s = settings
        change(&s)
        if s == settings { return }
        let old = settings
        settings = s
        if old.widgetEach != s.widgetEach || old.hidden != s.hidden || old.colors != s.colors || old.inks != s.inks || old.dimPast != s.dimPast {
            widgetsDirty = true
        }
        scheduleSave()

        if old.colors != s.colors {
            refreshCalendars()
        }
        refreshTheme()
        if old.monthStart != s.monthStart {
            // 切り替えたら、今日のある場所から見せる
            shown = D.firstOfMonth(today)
            rollTo(today)
            navVersion += 1
        }
        if old.dock != s.dock || old.dockHide != s.dockHide {
            menuOpen = false
            dockIn = false
            showDock()
        }
        if old.hidden != s.hidden || old.work != s.work || old.always != s.always || old.calMode != s.calMode || old.colors != s.colors {
            normalize()
        } else {
            contentVersion += 1
        }
    }

    /// 設定の 1 項目を、スイッチや選択の部品につなぐ
    func binding<T>(_ key: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { self.settings[keyPath: key] },
            set: { value in
                self.update { $0[keyPath: key] = value }
            })
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.settings.save()
            if self.widgetsDirty {
                self.widgetsDirty = false
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// 仕事と、それ以外の切り替え
    func setMode(_ m: CalMode) {
        if m == calMode { return }
        update { $0.calMode = m }
    }

    // MARK: - 見た目

    /// いま、ダークで出しているか(設定で固定していればそれ、なければ iPhone に合わせる)
    var darkNow: Bool {
        settings.theme == .dark || (settings.theme != .light && systemDark)
    }

    func setSystemDark(_ value: Bool) {
        if value == systemDark { return }
        systemDark = value
        refreshTheme()
        contentVersion += 1
    }

    /// 背景の写真に使う明るさ(シャドウ・白のレイヤー・文字の色)
    func look(dark: Bool) -> Look {
        if settings.bgMode == .auto {
            return dark
                ? Look(shade: settings.bgAuto, white: 0, ink: .auto)
                : Look(shade: 0, white: settings.bgAuto, ink: .auto)
        }
        return dark ? settings.looks.dark : settings.looks.light
    }

    /// 写真の上の文字を白にするか。「自動」は、シャドウなどをかけたあとの写真の明るさで決める
    func inkIsLight(dark: Bool) -> Bool {
        let k = look(dark: dark)
        if k.ink == .light { return true }
        if k.ink == .dark { return false }
        let lum = bgImage == nil ? 1.0 : bgLum
        let shade = Double(k.shade) / 100
        let white = Double(k.white) / 100
        return lum * (1 - shade) * (1 - white) + white < 0.56
    }

    private func refreshTheme() {
        let dark = darkNow
        var next = Theme.plain(dark: dark)
        if bgImage != nil {
            let alpha: CGFloat? = settings.plate ? CGFloat(settings.plateAlpha) / 100 : nil
            next = Theme.photo(dark: dark, inkLight: inkIsLight(dark: dark), plateAlpha: alpha)
        }
        if next != theme {
            theme = next
        }
        let plain = Theme.plain(dark: dark)
        if plain != plainTheme {
            plainTheme = plain
        }
    }

    // MARK: - 背景の写真(アプリの中のファイルにしまう)

    private static var bgURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("calendar-app-bg.jpg")
    }

    private func loadBackground() {
        guard let image = UIImage(contentsOfFile: CalendarStore.bgURL.path) else { return }
        bgImage = image
        let saved = UserDefaults.standard.object(forKey: "bgLum") as? Double
        bgLum = saved ?? 0.5
    }

    /// 写真を背景にする。image = 縮めた写真、jpeg = しまっておく形、lum = 写真の平均の明るさ(0〜1)
    func setBackground(image: UIImage, jpeg: Data, lum: Double) {
        do {
            try jpeg.write(to: CalendarStore.bgURL, options: .atomic)
        } catch {
            showToast("写真を保存できませんでした。開いている間だけ表示します。")
        }
        UserDefaults.standard.set(lum, forKey: "bgLum")
        bgImage = image
        bgLum = lum
        refreshTheme()
        contentVersion += 1
    }

    func clearBackground() {
        try? FileManager.default.removeItem(at: CalendarStore.bgURL)
        bgImage = nil
        bgLum = 1
        refreshTheme()
        contentVersion += 1
    }

    // MARK: - 月表示のページ

    // 月表示の「最初の表示」は 3 通り(設定で選ぶ)。起動したときと「今日」を押したときに、この形で出す
    //   month … 今月を 1 日から
    //   weeks … 今日のある週から 5 週間(過ぎた週は出さず、先の予定を多く見せる)
    //   last  … 先週から 5 週間。今日のある週は 2 段目に来る(先週の予定も見える)
    // 左右にはらったときは、どの設定でも、毎月 1 日から 1 か月ずつ

    private var nextFirst: Date {
        D.addMonths(D.firstOfMonth(today), 1)
    }

    /// その月のページの最初の日(1 日のある週の日曜)
    func gridStart(_ first: Date) -> Date {
        D.addDays(first, -D.weekday(first))
    }

    func monthPage(_ first: Date) -> MonthPageDesc {
        let cells = D.weekday(first) + D.daysInMonth(first)
        return MonthPageDesc(start: gridStart(first), weeks: (cells + 6) / 7, ref: first, also: -1)
    }

    /// 設定が month でも、今日が今月の最後の週にあるときは、最初の表示を「来月の 1 日から」にする。
    /// 今月のページだと今日がいちばん下の段に来て、ボタンに重なって見づらいため
    private var early: Bool {
        settings.monthStart == .month && today >= gridStart(nextFirst)
    }

    /// 最初の表示の 1 枚が、何週間ぶんか
    private var homeWeeks: Int {
        early ? monthPage(nextFirst).weeks : 5
    }

    /// 最初の表示が、ふつうの月のページと違うか
    private var rollSet: Bool {
        settings.monthStart != .month || early
    }

    private var rolling: Bool {
        roll && rollSet
    }

    /// 基準の週の前に、何週間ぶん出すか
    private var leadWeeks: Int {
        settings.monthStart == .last ? 1 : 0
    }

    /// 最初の表示の 1 枚の隣に出す月。間の日が抜けない範囲で、いちばん先(前)の月にする
    private func edgeMonth(_ n: Int) -> Date {
        let forward = n > 0
        let lim = forward ? D.addDays(mStart, homeWeeks * 7) : D.addDays(mStart, -1)
        var m = D.addMonths(D.firstOfMonth(lim), forward ? 1 : -1)
        var tries = 0
        while tries < 6 {
            let page = monthPage(m)
            let last = D.addDays(page.start, page.weeks * 7 - 1)
            let tooFar = forward ? (page.start > lim) : (last < lim)
            if !tooFar { break }
            m = D.addMonths(m, forward ? -1 : 1)
            tries += 1
        }
        return D.addMonths(m, n - (forward ? 1 : -1))
    }

    /// いま見ているページから n 枚先(前)のページ
    func pageAt(_ n: Int) -> MonthPageDesc {
        if !rolling {
            return monthPage(D.addMonths(shown, n))
        }
        if n != 0 {
            return monthPage(edgeMonth(n))
        }
        return MonthPageDesc(
            start: mStart,
            weeks: homeWeeks,
            ref: D.firstOfMonth(today),
            also: early ? D.parts(nextFirst).m : -1)
    }

    /// 月表示を、その日が見える形にする(日を省くと、見ている月が今月なら今日、ほかの月ならその月の 1 日)。
    /// byMonth を付けると、いつでも月(1 日から)にする
    private func rollTo(_ d: Date?, byMonth: Bool = false) {
        let day = d ?? (D.sameMonth(shown, today) ? today : shown)
        mStart = early ? gridStart(nextFirst) : D.addDays(D.sunday(today), -leadWeeks * 7)
        roll = !byMonth && rollSet && day >= mStart && day < D.addDays(mStart, homeWeeks * 7)
        if view == .month {
            shown = roll ? D.firstOfMonth(today) : D.firstOfMonth(day)
        }
    }

    /// 月表示を、指で n 枚めくり終えたとき(月の部品が呼ぶ)
    func commitMonthSlide(_ n: Int) {
        previewTitle = nil
        if n == 0 { return }
        let target = pageAt(n).ref
        shown = target
        roll = false
        ensureLoaded()
    }

    /// 時間割(週・日)を、指で動かし終えたとき(時間割の部品が呼ぶ)
    func timelineSettled(_ mode: ViewMode, day: Date) {
        previewTitle = nil
        if mode == .week {
            if anchor != day {
                anchor = day
                weekRef = nil
            }
        } else if mode == .day {
            if dayAt != day { dayAt = day }
        }
        ensureLoaded()
    }

    // MARK: - 見ている場所

    /// いま見ている場所(予定の読み込みや、年月を選ぶ画面の基準にする)
    var seen: Date {
        switch view {
        case .week: return weekTitleDay(anchor)
        case .day: return dayAt
        case .month, .list: return shown
        }
    }

    /// いま見ている場所を代表する日(予定を追加するときや、ほかの表示へ移るときの基準)。今日が見えていれば今日
    var focusDay: Date {
        switch view {
        case .day:
            return dayAt
        case .week:
            return (today >= anchor && today <= D.addDays(anchor, 6)) ? today : anchor
        case .month, .list:
            return D.sameMonth(shown, today) ? today : shown
        }
    }

    /// start から始まる 7 日間の見出しに、どの日の月を出すか。
    /// 週へ移ったときの基準の日 → 今日 → まん中の日 の順に、見えているものを使う
    func weekTitleDay(_ start: Date) -> Date {
        let end = D.addDays(start, 6)
        if let d = weekRef, d >= start, d <= end { return d }
        if today >= start && today <= end { return today }
        return D.addDays(start, 3)
    }

    /// 見出しに出す月
    var titleDate: Date {
        if let p = previewTitle { return p }
        switch view {
        case .day: return dayAt
        case .week: return weekTitleDay(anchor)
        case .month, .list: return shown
        }
    }

    /// 今日が、いま見ている範囲の外にあるか(畳んでいる間も「今日」を残すかどうかを決める)
    var away: Bool {
        switch view {
        case .day:
            return dayAt != today
        case .week:
            return today < anchor || today > D.addDays(anchor, 6)
        case .month:
            if rollSet {
                return !roll || today < mStart || today >= D.addDays(mStart, homeWeeks * 7)
            }
            return !D.sameMonth(shown, today)
        case .list:
            return !D.sameMonth(shown, today)
        }
    }

    var selected: Date? {
        panel?.day
    }

    /// その日が、いまの画面に見えているか
    private func isVisible(_ d: Date) -> Bool {
        switch view {
        case .day:
            return d == dayAt
        case .week:
            return d >= anchor && d <= D.addDays(anchor, 6)
        case .month:
            let page = pageAt(0)
            return d >= page.start && d < D.addDays(page.start, page.weeks * 7)
        case .list:
            return d >= shown && d < D.addMonths(shown, 2)
        }
    }

    func setView(_ v: ViewMode) {
        showDock()
        if v == view { return }
        let from = seen
        // 「その日の予定」を出していて、その日が見えているなら、その日へ移る
        let picked = panel.flatMap { isVisible($0.day) ? $0.day : nil }
        let focus = picked ?? focusDay
        let wasDay = view == .day
        if v == .week {
            anchor = D.sunday(focus)
            weekRef = focus
        } else if v == .day {
            // 前に見ていた日(月やリストで最後に押した日も含む)が、いま見ている週(月)の中にあれば、その日に戻る。なければ今日か、その週(月)の最初の日
            let keep: Bool
            if picked != nil {
                keep = false
            } else {
                keep = isVisible(dayAt)
            }
            if !keep {
                dayAt = focus
            }
        } else {
            shown = D.firstOfMonth(from)
        }
        view = v
        previewTitle = nil
        if v == .month {
            rollTo(wasDay ? from : nil)
        }
        // 右側(または下)の「その日の予定」は、月表示のときだけ出す
        if isWide {
            if v == .month {
                openDay(D.sameMonth(shown, today) ? today : shown)
            } else {
                closePanel()
            }
        } else if panel != nil {
            closePanel()
        }
        navVersion += 1
        listToken += 1
        ensureLoaded()
    }

    func goToday() {
        // 畳んだ形に残っている「今日」は、広げずにそのまま今日へ移る
        if !dockIn {
            showDock()
        }
        if isWide && panel != nil {
            openDay(today)
        }
        if view == .month && !rollSet {
            let diff = D.monthIndex(today) - D.monthIndex(shown)
            if abs(diff) == 1, let slide = monthSlide, slide(diff) {
                return
            }
        }
        shown = D.firstOfMonth(today)
        anchor = D.sunday(today)
        weekRef = nil
        dayAt = today
        rollTo(today)
        previewTitle = nil
        navVersion += 1
        listToken += 1
        ensureLoaded()
    }

    /// 年月を選ぶ画面で、月を選んだとき
    func pickMonth(year: Int, month: Int) {
        shown = D.make(year, month, 1)
        anchor = D.sunday(shown)
        weekRef = shown
        dayAt = D.sameMonth(shown, today) ? today : shown
        rollTo(shown, byMonth: true)
        previewTitle = nil
        navVersion += 1
        listToken += 1
        ensureLoaded()
    }

    /// 日ビューで、日付を押してその日へ移る
    func goDay(_ d: Date) {
        let day = D.day(d)
        if day == dayAt { return }
        dayAt = day
        previewTitle = nil
        navVersion += 1
        ensureLoaded()
    }

    /// リストで、前後の月へ
    func slideList(_ n: Int) {
        shown = D.addMonths(shown, n)
        navVersion += 1
        ensureLoaded()
    }

    // MARK: - その日の予定

    /// 月やリストで日を選んだとき(押した・はらった)。あとで日ビューに切り替えたら、その日を出す
    func pickDay(_ d: Date, key: String? = nil) {
        openDay(d, key: key)
        if view == .month || view == .list {
            dayAt = D.day(d)
        }
    }

    func openDay(_ d: Date, key: String? = nil) {
        let day = D.day(d)
        let next = PanelState(day: day, eventKey: key, direct: key != nil)
        if panel != next {
            panel = next
        }
    }

    /// 一覧から、予定の詳細へ
    func showDetail(_ key: String) {
        guard var p = panel else { return }
        p.eventKey = key
        p.direct = false
        panel = p
    }

    /// 詳細から、ひとつ前へ。一覧から開いたなら一覧へ、週やリストから直接開いたなら元の画面へ
    /// 詳細から、その日の一覧へ
    func showList() {
        guard var p = panel else { return }
        p.eventKey = nil
        p.direct = false
        panel = p
    }

    func backFromDetail() {
        guard var p = panel else { return }
        if p.direct && !isWide {
            closePanel()
        } else {
            p.eventKey = nil
            p.direct = false
            panel = p
        }
    }

    func closePanel() {
        if panel != nil {
            panel = nil
        }
    }

    /// 開いている「その日の予定」を、前後の日に替える。月表示で、その日が見えている範囲の外なら、月も送る
    func stepDay(_ n: Int) {
        guard let cur = panel?.day else { return }
        let d = D.addDays(cur, n)
        if view == .month {
            // 見えている範囲の外へ出たときだけでなく、月をまたいだときも、月表示と見出しをその月に替える
            let crossed = !D.sameMonth(cur, d) && !D.sameMonth(shown, d)
            if !isVisible(d) || crossed {
                let side = n > 0 ? 1 : -1
                if D.sameMonth(pageAt(side).ref, d), let slide = monthSlide, slide(side) {
                    // 指でめくったときと同じ動きで送る(見ている月は、送り終えたときに変わる)
                } else {
                    shown = D.firstOfMonth(d)
                    rollTo(d, byMonth: true)
                    navVersion += 1
                    ensureLoaded()
                }
            }
        }
        pickDay(d)
    }

    // MARK: - 重ねて出す画面

    /// 予定の入力・設定・年月の選択を出す。「その日の予定」が出ていても、その上に重ねる
    func present(_ m: Modal) {
        menuOpen = false
        modal = m
    }

    func dismissModal() {
        modal = nil
    }

    func openForm(day: Date? = nil, event: CalEvent? = nil, from: Double? = nil, to: Double? = nil) {
        showDock()
        let d = day ?? event?.sd ?? selected ?? focusDay
        present(.form(FormRequest(day: D.day(d), event: event, from: from, to: to)))
    }

    func showToast(_ text: String) {
        let item = ToastItem(text: text)
        toast = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.8) { [weak self] in
            if self?.toast?.id == item.id {
                self?.toast = nil
            }
        }
    }

    // MARK: - 下の帯を小さく畳む

    // 帯を広げてから 4 秒、帯を押さずにいると畳む。カレンダーに触れたときは、すぐ畳む。
    // 帯を押す(切り替え・今日・＋)たびに数え直す。畳んだあとは、表示名を押すと広がる

    var dockHides: Bool {
        settings.dockHide && settings.dock == .bottom && !hasRail
    }

    func showDock() {
        dockWork?.cancel()
        if dockIn {
            dockIn = false
        }
        if dockHides {
            let work = DispatchWorkItem { [weak self] in
                self?.hideDock()
            }
            dockWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
        }
    }

    func hideDock() {
        dockWork?.cancel()
        if dockHides && !dockIn {
            dockIn = true
        }
    }

    /// カレンダーの面に触れたとき(月や時間割の部品が呼ぶ)
    func contentTouched() {
        if dockHides {
            hideDock()
        }
        if menuOpen {
            menuOpen = false
        }
    }

    // MARK: - 画面の形

    func setLayout(wide: Bool, rail: Bool) {
        if rail != hasRail {
            hasRail = rail
            if rail {
                dockIn = false
                menuOpen = false
            }
        }
        if wide == isWide { return }
        isWide = wide
        if wide {
            // 広くなったら、月表示では右側に今日の予定を出す。下から出していた画面は、右側に移る
            if view == .month && panel == nil {
                openDay(today)
            }
        } else if let p = panel, p.eventKey == nil {
            closePanel()
        }
    }

    // MARK: - ウィジェットなどから開かれたとき

    /// duocal://open?day=<ミリ秒>&view=<week|day|list>
    func open(url: URL) {
        // 日や表示の指定が無いとき(ウィジェットの地の部分を押したとき)は、今日のある月を出す
        let items: [URLQueryItem] = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        var asked: Date? = nil
        if let text = items.first(where: { $0.name == "day" })?.value, let ms = Double(text), ms > 0 {
            asked = D.day(Date(timeIntervalSince1970: ms / 1000))
        }
        var first: ViewMode? = nil
        if let text = items.first(where: { $0.name == "view" })?.value, let mode = ViewMode(rawValue: text), mode != .month {
            first = mode
        }
        // 設定が「いつも月」なら、ウィジェットから開いたときは週や日の表示にしない
        if settings.widgetOpen == .month && items.contains(where: { $0.name == "from" && $0.value == "widget" }) {
            first = nil
        }

        dismissModal()
        closePanel()
        let base = asked ?? today
        shown = D.firstOfMonth(base)
        anchor = D.sunday(base)
        weekRef = base
        dayAt = base
        view = first ?? .month
        previewTitle = nil
        if view == .month {
            rollTo(base)
        }
        navVersion += 1
        listToken += 1
        ensureLoaded()

        // 月表示で日付つきのときは、その日の予定を開く
        if first == nil, let d = asked {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.openDay(d)
            }
        } else if isWide && view == .month {
            openDay(today)
        }
    }
}
