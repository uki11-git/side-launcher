import EventKit
import SwiftUI
import UIKit
import WidgetKit

// ウィジェットに出す予定を読むところと、どのウィジェットでも使う小さな道具。

// MARK: - 予定

/// 予定の入っているカレンダー
struct WCalendar {
    let identifier: String
    let title: String
    let isSubscribed: Bool
}

/// ウィジェットで使う予定 1 件
struct WEvent {
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendar: WCalendar
    /// 予定の色("#rrggbb")。アプリで「このアプリだけの色」にしたカレンダーは、その色
    let hex: String
}

enum WidgetLoader {
    /// カレンダーを読む許可があるか(許可は、アプリを開いて行う)
    static func canRead() -> Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    /// 今日の前後の予定を読む(いちばん広いウィジェットでも足りる範囲)
    static func load(around now: Date, settings: AppSettings) -> [WEvent] {
        guard canRead() else { return [] }
        let store = EKEventStore()
        let today = D.day(now)
        let from = D.addDays(today, -45)
        let to = D.addDays(today, 75)
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: nil)
        let found = store.events(matching: predicate)

        var out: [WEvent] = []
        out.reserveCapacity(found.count)
        var calendars: [String: WCalendar] = [:]
        var colors: [String: String] = [:]
        for e in found {
            let startDate: Date? = e.startDate
            let endDate: Date? = e.endDate
            let calendar: EKCalendar? = e.calendar
            guard let s = startDate, let en = endDate, let c = calendar else { continue }
            let id = c.calendarIdentifier
            if calendars[id] == nil {
                calendars[id] = WCalendar(identifier: id, title: c.title, isSubscribed: c.isSubscribed)
                let cg: CGColor? = c.cgColor
                let base: String = cg.map { UIColor(cgColor: $0).hexString } ?? "#8e8e93"
                colors[id] = settings.colors[id] ?? base
            }
            guard let info = calendars[id] else { continue }
            let titleText: String? = e.title
            out.append(WEvent(
                title: titleText ?? "",
                startDate: s,
                endDate: max(s, en),
                isAllDay: e.isAllDay,
                calendar: info,
                hex: colors[id] ?? "#8e8e93"))
        }
        out.sort { p, q in
            if p.startDate != q.startDate { return p.startDate < q.startDate }
            return p.endDate < q.endDate
        }
        return out
    }
}

// MARK: - 表示の予定表(いつ、何を出すか)

struct DuoEntry: TimelineEntry {
    let date: Date
    let events: [WEvent]
    let settings: AppSettings
    let canRead: Bool
    /// ウィジェットの大きさ
    let size: CGSize
}

struct DuoProvider: TimelineProvider {
    /// 表示を作り直す間隔(秒)。今の時刻の線が細かく動くウィジェットは短く、絵を大きく描くウィジェットは長くする
    /// (先に作っておく表示の枚数が増えると、そのぶんメモリを使うため)
    var step: TimeInterval = 300

    func placeholder(in context: Context) -> DuoEntry {
        DuoEntry(date: Date(), events: [], settings: AppSettings(), canRead: true, size: context.displaySize)
    }

    func getSnapshot(in context: Context, completion: @escaping (DuoEntry) -> Void) {
        let now = Date()
        let settings = AppSettings.loadShared()
        let entry = DuoEntry(
            date: now,
            events: WidgetLoader.load(around: now, settings: settings),
            settings: settings,
            canRead: WidgetLoader.canRead(),
            size: context.displaySize)
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DuoEntry>) -> Void) {
        let now = Date()
        let settings = AppSettings.loadShared()
        let canRead = WidgetLoader.canRead()
        let events = WidgetLoader.load(around: now, settings: settings)

        // これから 1 時間ぶんの表示を先に作っておく。
        // 決めた間隔ごと(今の時刻の線を進める)と、予定の始まり・終わり、日付の変わり目で表示を変える
        let horizon = now.addingTimeInterval(3600)
        var times: [Date] = [now]
        let step: TimeInterval = max(60, self.step)
        var t = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / step).rounded(.down) * step + step)
        while t < horizon {
            times.append(t)
            t = t.addingTimeInterval(step)
        }
        for e in events {
            if e.startDate > now && e.startDate < horizon {
                times.append(e.startDate.addingTimeInterval(1))
            }
            if e.endDate > now && e.endDate < horizon {
                times.append(e.endDate.addingTimeInterval(1))
            }
        }
        let midnight = D.addDays(D.day(now), 1)
        if midnight < horizon {
            times.append(midnight.addingTimeInterval(1))
        }
        times.sort()

        var entries: [DuoEntry] = []
        var last: Date? = nil
        for time in times {
            if let l = last, time.timeIntervalSince(l) < 20 {
                continue
            }
            last = time
            entries.append(DuoEntry(date: time, events: events, settings: settings, canRead: canRead, size: context.displaySize))
            if entries.count >= 40 {
                break
            }
        }
        completion(Timeline(entries: entries, policy: .after(horizon)))
    }
}

// MARK: - ウィジェットを組み立てるときの材料

struct WEnv {
    /// 表示の上での「今」
    let now: Date
    let today: Date
    let tomorrow: Date
    /// 読んである予定(表示しないカレンダーのものも含む)
    let events: [WEvent]
    let settings: AppSettings
    /// 表示しないカレンダー
    let hidden: Set<String>
    /// ウィジェットの大きさ
    let width: Double
    let height: Double
    let dark: Bool
    /// 画面の倍率
    let scale: Double
    /// このウィジェットの設定(アプリの設定画面で決めたもの)
    let prefs: WidgetPrefs
    /// 背景。"標準"・色の名前・"写真"(写真が無いときは "標準" に直してある)
    let background: String
    /// 写真の上の文字が明るい色か
    let photoWhite: Bool
    /// 写真の上の文字の濃さ(0〜1)
    let photoText: Double

    /// zoom = 全体の拡大・縮小の倍率。1 以外のときは、幅と高さを zoom で割った場所に組み立てる(出すときに zoom 倍する)
    init(entry: DuoEntry, dark: Bool, scale: Double, prefs: WidgetPrefs, background: String, zoom: Double = 1) {
        now = entry.date
        today = D.day(entry.date)
        tomorrow = D.addDays(D.day(entry.date), 1)
        events = entry.events
        settings = entry.settings
        self.prefs = prefs
        self.background = background
        photoWhite = prefs.photoInkIsLight
        photoText = Double(max(0, min(100, prefs.photoText))) / 100
        // ウィジェットに出さないカレンダー。アプリと同じにするか、ウィジェットだけの決め方にするか
        hidden = Set(prefs.sameCalendars ? entry.settings.hidden : prefs.hidden)
        let z = max(0.5, min(2, zoom))
        width = Double(entry.size.width) / z
        height = Double(entry.size.height) / z
        self.dark = dark
        // 拡大して出すときは、絵をそのぶん細かく描いておく
        self.scale = scale * max(1, z)
    }

    /// a から b までにかかる予定(表示しないカレンダーのものは除く)
    func between(_ a: Date, _ b: Date) -> [WEvent] {
        events.filter { $0.startDate < b && $0.endDate >= a && !hidden.contains($0.calendar.identifier) }
    }

    /// 今日の中での時刻(時の小数)。今日より前は 0、明日以降は 24
    func hours(_ d: Date) -> Double {
        if d <= today { return 0 }
        if d >= tomorrow { return 24 }
        return D.hours(d)
    }

    /// アプリを開く先。day = 開く日、view = 開く表示("week"・"day"・"list"。nil は月)
    func appURL(day: Date? = nil, view: String? = nil) -> URL? {
        var text = "duocal://open"
        // ウィジェットから開いた印(アプリの設定「押したときに開く画面」で使う)
        var parts: [String] = ["from=widget"]
        if let d = day {
            let ms = Int64((d.timeIntervalSince1970 * 1000).rounded())
            parts.append("day=" + String(ms))
        }
        if let v = view {
            parts.append("view=" + v)
        }
        if !parts.isEmpty {
            text += "?" + parts.joined(separator: "&")
        }
        return URL(string: text)
    }
}

// MARK: - どのウィジェットでも使う色と道具

enum WK {
    // 色。背景の設定(標準・色・写真)に合わせて、組み立ての前に usePalette で入れ替える
    static var BG = WColor("#ffffff", "#1c1c1e")
    /// 標準の背景の、ダークモードの色(小・中と、特大)。設定で、グレーと真っ黒を選べる
    static var DARK_BG = "#1c1c1e"
    static var DARK_BG_LARGE = "#242426"
    /// 設定で決めた文字の色。「自動」のときは nil(背景に合わせた色)
    static var THEME_INK: String? = nil
    /// 背景を上から下へ色を変えて塗るときの、下の色
    static var BG_BOTTOM = WColor("#ffffff", "#1c1c1e")
    static var INK = WColor("#1c1c1e", "#ffffff")
    static var SUB = WColor("#6e6e73", "#a0a0a6")
    /// 今日の目印などに使う色(標準では、アプリの基調色と同じ青)
    static var MAIN = WColor("#1f6fd6", "#4c8dff")
    /// MAIN の上に書く文字の色
    static var ON_MAIN = WColor("#ffffff")
    static var SUN = WColor("#d2333a", "#ff7177")
    static var SAT = WColor("#2f5bd0", "#8ea8ff")
    static var LINE = WColor("#ececf0", "#36363a")
    /// 今の時刻の線: 目印の色に、細いふち。ふちは地の色で、予定の色の上でも線を見分けられるようにする
    static var NOW: WColor { MAIN }
    static var NOW_EDGE = WColor("#ffffff", "#1c1c1e")
    static let NOW_EDGE_W: Double = 0.5

    /// 背景に合わせて色を入れ替える。background = "標準"・色の名前・"写真"、photoWhite = 写真の上の文字が明るい色か、photoText = その濃さ(0〜1)、
    /// darkBlack = 標準の背景を、ダークモードで真っ黒にするか
    static func usePalette(_ background: String, photoWhite: Bool, photoText: Double, darkBlack: Bool, themeInk: String?) {
        THEME_INK = themeInk
        DARK_BG = darkBlack ? "#000000" : "#1c1c1e"
        DARK_BG_LARGE = darkBlack ? "#000000" : "#242426"
        if let theme = WeekCalendarBuilder.theme(background) {
            BG = WColor(theme.light[0], theme.dark[0])
            BG_BOTTOM = WColor(theme.light[1], theme.dark[1])
            INK = WColor(theme.light[2], theme.dark[2])
            SUB = WColor(theme.light[2], theme.dark[2], alpha: 0.68)
            MAIN = WColor(theme.light[3], theme.dark[3])
            ON_MAIN = WColor(theme.deep ? theme.light[1] : "#ffffff", theme.dark[1])
            SUN = WColor(theme.light[4], theme.dark[4])
            SAT = WColor(theme.light[5], theme.dark[5])
            LINE = WColor(theme.light[2], theme.dark[2], alpha: 0.14)
            NOW_EDGE = BG
        } else if background == WidgetPrefs.photo {
            let ink = themeInk ?? "#ffffff"
            BG = WColor("#000000")
            BG_BOTTOM = WColor("#000000")
            INK = WColor(ink, alpha: photoText)
            SUB = WColor(ink, alpha: 0.82 * photoText)
            MAIN = WColor(photoWhite ? "#4c8dff" : "#1f6fd6")
            ON_MAIN = WColor("#ffffff")
            SUN = WColor(photoWhite ? "#ffb3b8" : "#a3122a")
            SAT = WColor(photoWhite ? "#bcd0ff" : "#1b3a94")
            LINE = WColor(ink, alpha: 0.28)
            NOW_EDGE = WColor(photoWhite ? "#1c1c1e" : "#ffffff")
        } else {
            BG = WColor("#ffffff", DARK_BG)
            BG_BOTTOM = WColor("#ffffff", DARK_BG)
            if let ink = themeInk {
                INK = WColor(ink)
                SUB = WColor(ink, alpha: 0.68)
            } else {
                INK = WColor("#1c1c1e", "#ffffff")
                SUB = WColor("#6e6e73", "#a0a0a6")
            }
            MAIN = WColor("#1f6fd6", "#4c8dff")
            ON_MAIN = WColor("#ffffff")
            SUN = WColor("#d2333a", "#ff7177")
            SAT = WColor("#2f5bd0", "#8ea8ff")
            LINE = WColor("#ececf0", "#36363a")
            NOW_EDGE = WColor("#ffffff", DARK_BG)
        }
    }

    /// 色や写真の背景のとき、時刻つきの予定に敷く半透明の板の色。敷かないとき(標準の背景、設定が「背景なし」)は nil
    static func plate(_ env: WEnv) -> WColor? {
        let value = env.prefs.plate
        if value <= 0 { return nil }
        let a = CGFloat(Double(value) / 100)
        let black = UIColor(white: 0, alpha: a)
        let white = UIColor(white: 1, alpha: a)
        if env.background == WidgetPrefs.photo {
            // 文字が白いところは暗い板、黒いところは白い板
            return WColor(env.photoWhite ? black : white)
        }
        if let theme = WeekCalendarBuilder.theme(env.background) {
            return WColor(light: theme.whiteOnLight ? black : white, dark: theme.whiteOnDark ? black : white)
        }
        return nil
    }

    /// 開始時刻の見せ方("off"・"B"・"C"・"D")。設定が「おまかせ」のときは、そのウィジェットの標準 standard にする
    static func timeStyle(_ env: WEnv, _ standard: String) -> String {
        let chosen = env.prefs.time
        if chosen == "off" || chosen == "B" || chosen == "C" || chosen == "D" {
            return chosen
        }
        return standard
    }

    /// 背景の写真を読む。ウィジェットの形(ほぼ正方形・横長・縦長)に合わせて切り抜いたものを、アプリが共有の置き場所に置いている。
    /// scope = ウィジェットの種類の名前。その写真が無ければ、以前の版の一括設定の写真を使う(アプリを開いて分け直すまでの間)
    static func loadPhoto(scope: String, width: Double, height: Double) -> UIImage? {
        var shape = "small"
        if height > width * 1.25 {
            shape = "tall"
        } else if width > height * 1.5 {
            shape = "wide"
        }
        if let url = AppSettings.widgetPhotoURL(scope: scope, shape: shape),
           let picture = UIImage(contentsOfFile: url.path) {
            return picture
        }
        if scope != AppSettings.photoScopeAll,
           let url = AppSettings.widgetPhotoURL(scope: AppSettings.photoScopeAll, shape: shape) {
            return UIImage(contentsOfFile: url.path)
        }
        return nil
    }

    static let DAY_NAMES: [String] = ["日", "月", "火", "水", "木", "金", "土"]

    /// "#rrggbb" → 赤・緑・青(0〜255)
    static func rgbOf(_ hex: String) -> [Double] {
        let c = UIColor(hex: hex).rgba
        return [Double(c.r) * 255, Double(c.g) * 255, Double(c.b) * 255]
    }

    static func hexOf(_ rgb: [Double]) -> String {
        let part: (Double) -> Int = { Int(max(0, min(255, $0)).rounded()) }
        guard rgb.count >= 3 else { return "#8e8e93" }
        return String(format: "#%02x%02x%02x", part(rgb[0]), part(rgb[1]), part(rgb[2]))
    }

    /// 明るさ(0〜255)
    static func brightness(_ hex: String) -> Double {
        let c = rgbOf(hex)
        return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]
    }

    /// 白に近づける(k = 0〜1)
    static func lighten(_ hex: String, _ k: Double) -> String {
        hexOf(rgbOf(hex).map { $0 + (255 - $0) * k })
    }

    /// 黒に近づける(k = 0〜1)
    static func darken(_ hex: String, _ k: Double) -> String {
        hexOf(rgbOf(hex).map { $0 * (1 - k) })
    }

    /// 予定の色。黒に近い色は、ダークでは明るくして見えるようにする
    static func colorOf(_ e: WEvent, _ alpha: Double = 1) -> WColor {
        let hex = e.hex
        let darkHex = brightness(hex) < 70 ? lighten(hex, 0.4) : hex
        return WColor(hex, darkHex, alpha: alpha)
    }

    /// 色の上に書く文字の色
    static func inkOn(_ hex: String) -> WColor {
        WColor(brightness(hex) > 165 ? "#1c1c1e" : "#ffffff")
    }

    /// 地の上に文字として出す予定の色。明るい色はライトで濃く、暗い色はダークで明るくして読めるようにする
    static func inkOf(_ e: WEvent, _ alpha: Double = 1) -> WColor {
        let hex = e.hex
        let b = brightness(hex)
        return WColor(b > 150 ? darken(hex, 0.3) : hex, b < 110 ? lighten(hex, 0.45) : hex, alpha: alpha)
    }

    /// 祝日のカレンダーか(アプリ本体と同じ見分け方)
    static func isHoliday(_ c: WCalendar) -> Bool {
        c.title.contains("祝日") || (c.isSubscribed && c.title.range(of: "holiday", options: .caseInsensitive) != nil)
    }

    /// 令和の年(1 年は「元」)
    static func reiwa(_ y: Int) -> String {
        y - 2018 == 1 ? "元" : String(y - 2018)
    }

    /// "9:05"
    static func clock(_ d: Date) -> String {
        let c = D.cal.dateComponents([.hour, .minute], from: d)
        let h = c.hour ?? 0
        let m = c.minute ?? 0
        return String(h) + ":" + (m < 10 ? "0" + String(m) : String(m))
    }

    static func title(_ e: WEvent) -> String {
        e.title.isEmpty ? "(名前なし)" : e.title
    }

    /// 半角の文字か(幅の目安に使う)
    static func isHalf(_ u: Unicode.Scalar) -> Bool {
        (u.value >= 0x20 && u.value <= 0x7e) || (u.value >= 0xff61 && u.value <= 0xff9f)
    }

    /// 文字の幅の目安(半角は 0.62 文字ぶん)
    static func textWidth(_ text: String, _ size: Double) -> Double {
        var n: Double = 0
        for u in text.unicodeScalars {
            n += isHalf(u) ? 0.62 : 1
        }
        return n * size
    }

    /// 幅に入る所までで切る(「…」は付けない)
    static func fitText(_ text: String, _ size: Double, _ width: Double) -> String {
        var out = String.UnicodeScalarView()
        var used: Double = 0
        for u in text.unicodeScalars {
            let w = (isHalf(u) ? 0.62 : 1) * size
            if used + w > width + 0.01 { break }
            out.append(u)
            used += w
        }
        return String(out)
    }

    // 部品

    /// 1 行の文字を足す
    @discardableResult
    static func addText(_ parent: WNode, _ text: String, _ font: WFont, _ color: WColor) -> WNode {
        let t = parent.addText(text)
        t.font = font
        t.textColor = color
        t.lineLimit = 1
        return t
    }

    /// 大きさを決めた箱を足す
    @discardableResult
    static func addBox(_ parent: WNode, _ width: Double, _ height: Double, _ color: WColor? = nil, _ radius: Double = 0) -> WNode {
        let s = parent.addStack()
        s.size = WSize(width, height)
        if let c = color {
            s.backgroundColor = c
        }
        if radius > 0 {
            s.cornerRadius = radius
        }
        return s
    }

    /// 大きさを決めた箱の、上下左右のまんなかに文字を置く(丸の中の日付、色の札の中の予定名など)
    @discardableResult
    static func addCenterText(_ parent: WNode, _ width: Double, _ height: Double, _ text: String, _ font: WFont, _ color: WColor, _ background: WColor? = nil, _ radius: Double = 0) -> WNode {
        let box = addBox(parent, width, height, background, radius)
        box.layoutHorizontally()
        box.centerAlignContent()
        return addText(box, text, font, color)
    }

    /// 幅と高さを決めた場所に、文字を左寄せ(right なら右寄せ)で置く。
    /// 縦並びの入れ物に、幅いっぱいの見えない「ものさし」を先に入れて、その下に文字を置く
    @discardableResult
    static func addFlushText(_ parent: WNode, _ width: Double, _ height: Double, _ text: String, _ font: WFont, _ color: WColor, right: Bool = false, top: Bool = false, lines: Int = 0, minScale: Double = 0) -> WNode {
        let box = addBox(parent, width, height)
        box.layoutHorizontally()
        if !top {
            box.centerAlignContent()
        }
        let col = box.addStack()
        col.layoutVertically()
        if right {
            col.bottomAlignContent()
        }
        addBox(col, width, 0.5)
        let t = addText(col, text, font, color)
        if lines > 0 {
            t.lineLimit = lines
        }
        if minScale > 0 {
            t.minimumScaleFactor = minScale
        }
        return t
    }

    /// 文字だけのウィジェット(案内や、うまく作れなかったときの知らせ)
    static func message(_ text: String, url: URL?) -> WNode {
        let w = WNode.listWidget()
        w.backgroundColor = BG
        w.setPadding(14, 14, 14, 14)
        w.url = url
        let t = w.addText(text)
        t.font = WFont.systemFont(11)
        t.textColor = INK
        return w
    }
}
