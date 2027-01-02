import Foundation

// MARK: - 設定の選択肢

enum MonthStart: String, Codable, CaseIterable {
    /// 今月を 1 日から
    case month
    /// 今日のある週から 5 週間
    case weeks
    /// 先週から 5 週間
    case last
}

enum TodayMark: String, Codable, CaseIterable {
    case circle, square
}

/// 月の切り替わりの見せ方。badge = 1 日を「1/1」の札にする / gray = ほかの月を薄いグレーにする
enum OtherMonth: String, Codable {
    case badge, gray, both, none

    var badge: Bool { self == .badge || self == .both }
    var gray: Bool { self == .gray || self == .both }

    static func make(badge: Bool, gray: Bool) -> OtherMonth {
        if badge && gray { return .both }
        if badge { return .badge }
        if gray { return .gray }
        return .none
    }
}

enum TabsPlace: String, Codable, CaseIterable {
    case top, bottom
}

/// 表示の切り替え・今日・＋ の置き場所
enum DockPlace: String, Codable, CaseIterable {
    case bottom, top, menu
}

enum ThemeChoice: String, Codable, CaseIterable {
    case auto, light, dark
}

/// ウィジェットを押したときに開く表示。match = ウィジェットに合わせる(月・週・日) / month = いつも月
enum WidgetOpen: String, Codable, CaseIterable {
    case match, month
}

/// 背景の写真の明るさの決め方
enum BgMode: String, Codable, CaseIterable {
    case auto, manual
}

/// 文字の色
enum InkChoice: String, Codable, CaseIterable {
    case auto, light, dark
}

/// 仕事と、それ以外の切り替え
enum CalMode: String, Codable, CaseIterable {
    case all, work, home

    var label: String {
        switch self {
        case .all: return "両方"
        case .work: return "仕事"
        case .home: return "ほか"
        }
    }

    var next: CalMode {
        switch self {
        case .all: return .work
        case .work: return .home
        case .home: return .all
        }
    }
}

/// 背景の写真の明るさ(シャドウ・白のレイヤー・文字の色)
struct Look: Codable, Equatable {
    var shade: Int
    var white: Int
    var ink: InkChoice

    init(shade: Int, white: Int, ink: InkChoice) {
        self.shade = shade
        self.white = white
        self.ink = ink
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shade = AppSettings.percent((try? c.decodeIfPresent(Int.self, forKey: .shade)) ?? 0)
        white = AppSettings.percent((try? c.decodeIfPresent(Int.self, forKey: .white)) ?? 0)
        ink = (try? c.decodeIfPresent(InkChoice.self, forKey: .ink)) ?? .auto
    }
}

struct Looks: Codable, Equatable {
    var light: Look
    var dark: Look

    init() {
        light = Look(shade: 0, white: 45, ink: .auto)
        dark = Look(shade: 55, white: 0, ink: .auto)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        light = (try? c.decodeIfPresent(Look.self, forKey: .light)) ?? Look(shade: 0, white: 45, ink: .auto)
        dark = (try? c.decodeIfPresent(Look.self, forKey: .dark)) ?? Look(shade: 55, white: 0, ink: .auto)
    }
}

// MARK: - ウィジェットの設定

/// ウィジェットの設定のうち、一部のウィジェットだけで使う項目。使わないウィジェットの画面には出さない
enum WidgetItem {
    case autoSize, time, titleWrap, monthRange, monthAlign, weekRange, ahead, twoWeekPlace
}

/// ホーム画面のウィジェットの種類。それぞれで選べる項目も、ここで決める
enum DuoWidgetKind: String, CaseIterable, Identifiable {
    case todaySmall
    case todayMonth
    case timetable
    case weekCalendar
    case monthXL
    case twoWeeksTodayXL

    var id: String { rawValue }

    var label: String {
        switch self {
        case .todaySmall: return "今日の予定"
        case .todayMonth: return "今日と今月"
        case .timetable: return "今日の時間割"
        case .weekCalendar: return "週カレンダー"
        case .monthXL: return "月カレンダー"
        case .twoWeeksTodayXL: return "2週間と今日"
        }
    }

    /// 置ける大きさ
    var sizeLabel: String {
        switch self {
        case .todaySmall: return "小"
        case .todayMonth, .timetable, .weekCalendar: return "中"
        case .monthXL, .twoWeeksTodayXL: return "特大"
        }
    }

    /// 背景の写真を切り抜く形。"small" = ほぼ正方形、"wide" = 横長(中)、"tall" = 縦長(特大)。
    /// 特大のウィジェットは「大」でも置けるので、ほぼ正方形の形も持つ
    var shapes: [String] {
        switch self {
        case .todaySmall: return ["small"]
        case .todayMonth, .timetable, .weekCalendar: return ["wide"]
        case .monthXL, .twoWeeksTodayXL: return ["tall", "small"]
        }
    }

    /// その項目が、このウィジェットの見え方を変えるか。
    /// 変えないものは、設定画面に出さない
    func uses(_ item: WidgetItem) -> Bool {
        switch item {
        case .autoSize:
            // 時間割は、予定の箱の高さが時刻で決まるので、「全部入るいちばん大きい文字」が決まらない
            return self != .twoWeeksTodayXL
        case .time:
            // 時間割の形のものは、位置や時刻の欄で時刻を示すので変えない(2 週間と今日は、上のカレンダーにだけ効く)
            return self != .timetable
        case .titleWrap:
            return self == .timetable
        case .monthRange, .monthAlign:
            return self == .monthXL
        case .weekRange:
            return self == .weekCalendar
        case .ahead:
            return self == .twoWeeksTodayXL
        case .twoWeekPlace:
            return self == .twoWeeksTodayXL
        }
    }

    /// 文字の大きさを、全体の拡大・縮小で変えるウィジェットか(小と中の 3 種類)
    var zooms: Bool {
        switch self {
        case .todaySmall, .todayMonth, .timetable: return true
        case .weekCalendar, .monthXL, .twoWeeksTodayXL: return false
        }
    }

    /// 「標準」のときの予定名の大きさ(pt)。全体の拡大・縮小で大きさを変えるウィジェットで、数字の指定を倍率に直すのに使う
    var baseText: Double {
        switch self {
        case .todaySmall, .todayMonth: return 11
        case .timetable: return 10
        case .weekCalendar, .monthXL: return 8
        case .twoWeeksTodayXL: return 11
        }
    }

    /// 数字で決めるときの下限と上限(pt)
    var minPoints: Double {
        switch self {
        case .todaySmall, .todayMonth, .twoWeeksTodayXL: return 8
        case .timetable: return 7
        case .weekCalendar, .monthXL: return 6
        }
    }

    var maxPoints: Double {
        switch self {
        case .todaySmall, .todayMonth: return 17
        case .timetable, .twoWeeksTodayXL: return 16
        case .weekCalendar, .monthXL: return 20
        }
    }
}

/// ホーム画面のウィジェット 1 種類の設定
struct WidgetPrefs: Codable, Equatable {
    static let themes: [String] = ["ピンク", "ティファニーブルー系", "ラベンダー", "ネイビー", "アプリコット", "セージグリーン"]
    static let standard = "標準"
    /// 描くときに使う、写真の背景の名前(設定では usePhoto で持つ)
    static let photo = "写真"
    static let auto = "自動"
    static let custom = "数字で指定"
    static let sizes: [String] = ["小", "標準", "大", "特大"]
    static let times: [String] = ["auto", "off", "B", "C", "D"]

    /// 背景色。"標準"(白・黒)か、色の名前
    var background: String = "標準"
    /// 背景に写真を出すか。出している間は背景色を使わず、やめると背景色に戻る
    var usePhoto: Bool = false
    /// 文字の色。標準・色・写真のどの背景でも使う。"auto" = 背景に合わせる、"white"・"black"、"custom" = themeInkHex の色
    var themeInk: String = "auto"
    var themeInkHex: String = "#ffffff"
    /// 標準の背景を、ダークモードで真っ黒にするか(false はグレー)
    var darkBlack: Bool = false
    /// 文字の大きさ("小"・"標準"・"大"・"特大"・"自動"・"数字で指定")
    var size: String = "標準"
    /// 「数字で指定」のときの大きさ(pt)。0.5 きざみ
    var points: Double = 9
    /// 開始時刻の見せ方。"auto" = おまかせ(ウィジェットごとの標準)、"off" = 出さない、"B" = 予定名の前に時刻、"C" = 時刻が上、"D" =「時」だけ
    var time: String = "D"
    /// 色や写真の背景のとき、時刻つきの予定の文字の後ろに敷く色の濃さ(%)。0 = 敷かない。設定画面では、透明度(100 から引いた数)で出す
    var plate: Int = 80
    /// 写真を暗く(文字が暗い色のときは白っぽく)する強さ(%)
    var photoShade: Int = 40
    /// 写真の上の文字の濃さ(%)。設定画面では、透明度(100 から引いた数)で出す
    var photoText: Int = 100
    /// 写真の切り抜き方。形の名前 → [左, 上, 幅, 高さ](写真の幅と高さを 1 とした割合)。無い形は、まんなかを切り抜く
    var photoCrops: [String: [Double]] = [:]
    /// アプリと同じカレンダーを出すか。false のときは hidden を使う
    var sameCalendars: Bool = true
    /// ウィジェットに出さないカレンダー(sameCalendars が false のとき)
    var hidden: [String] = []
    /// 月カレンダー: 表示する期間。"weeks" = 今週から 4 週間、"month" = 今月
    var monthRange: String = "month"
    /// 月カレンダー: 文字の大きさのそろえ方。"week"・"month"・"fixed"・"day"
    var monthAlign: String = "week"
    /// 今日の時間割: 長い予定名を、余白がある間は折り返して全部出すか
    var titleWrap: Bool = true
    /// 週カレンダー: いちばん左に出す日。"today" = 今日、"week" = 日曜日
    var weekRange: String = "today"
    /// 2 週間と今日: 下に出す日。0 = 今日 … 6 = 6 日後
    var ahead: Int = 0
    /// 2 週間と今日: 2 週間のカレンダーの位置。"top" か "bottom"
    var twoWeekPlace: String = "top"

    init() {}

    /// 初めて使うときの設定
    static func initial(_ kind: DuoWidgetKind) -> WidgetPrefs {
        var prefs = WidgetPrefs()
        switch kind {
        case .todaySmall, .todayMonth:
            // 1 件 1 行で幅に余裕があるので、「12:30」のように分まで出す
            prefs.time = "B"
        case .timetable, .weekCalendar, .monthXL, .twoWeeksTodayXL:
            break
        }
        return prefs
    }

    /// 以前の版(写真を背景の色の 1 つとして持ち、写真の上の文字の色を別に持っていた)の項目
    private enum OldKeys: String, CodingKey {
        case photoInk
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let bg = (try? c.decodeIfPresent(String.self, forKey: .background)) ?? "標準"
        background = WidgetPrefs.themes.contains(bg) ? bg : "標準"
        let ink = (try? c.decodeIfPresent(String.self, forKey: .themeInk)) ?? "auto"
        themeInk = ["auto", "white", "black", "custom"].contains(ink) ? ink : "auto"
        if bg == WidgetPrefs.photo {
            // 以前の版で写真を選んでいたとき。写真の上の文字の色を引き継ぐ(白は「自動」と同じ)
            usePhoto = true
            let old = try? decoder.container(keyedBy: OldKeys.self)
            let photoInk = (try? old?.decodeIfPresent(String.self, forKey: .photoInk)) ?? "white"
            themeInk = photoInk == "black" ? "black" : "auto"
        } else {
            usePhoto = (try? c.decodeIfPresent(Bool.self, forKey: .usePhoto)) ?? false
            if !c.contains(.usePhoto) && background == "標準" {
                // 以前の版では、標準の背景のとき文字の色の設定は効かなかった。見え方が変わらないよう「自動」にする
                themeInk = "auto"
            }
        }
        let inkHex = (try? c.decodeIfPresent(String.self, forKey: .themeInkHex)) ?? "#ffffff"
        themeInkHex = AppSettings.isHex(inkHex) ? inkHex : "#ffffff"
        darkBlack = (try? c.decodeIfPresent(Bool.self, forKey: .darkBlack)) ?? false
        let sz = (try? c.decodeIfPresent(String.self, forKey: .size)) ?? "標準"
        size = (WidgetPrefs.sizes.contains(sz) || sz == WidgetPrefs.auto || sz == WidgetPrefs.custom) ? sz : "標準"
        let pt = (try? c.decodeIfPresent(Double.self, forKey: .points)) ?? 9
        points = max(6, min(20, (pt * 2).rounded() / 2))
        let tm = (try? c.decodeIfPresent(String.self, forKey: .time)) ?? "D"
        time = WidgetPrefs.times.contains(tm) ? tm : "D"
        plate = WidgetPrefs.percent((try? c.decodeIfPresent(Int.self, forKey: .plate)) ?? 80)
        photoShade = WidgetPrefs.percent((try? c.decodeIfPresent(Int.self, forKey: .photoShade)) ?? 40)
        photoText = WidgetPrefs.percent((try? c.decodeIfPresent(Int.self, forKey: .photoText)) ?? 100)
        photoCrops = (try? c.decodeIfPresent([String: [Double]].self, forKey: .photoCrops)) ?? [:]
        sameCalendars = (try? c.decodeIfPresent(Bool.self, forKey: .sameCalendars)) ?? true
        hidden = (try? c.decodeIfPresent([String].self, forKey: .hidden)) ?? []
        monthRange = ((try? c.decodeIfPresent(String.self, forKey: .monthRange)) ?? "month") == "weeks" ? "weeks" : "month"
        let align = (try? c.decodeIfPresent(String.self, forKey: .monthAlign)) ?? "week"
        monthAlign = ["week", "month", "fixed", "day"].contains(align) ? align : "week"
        titleWrap = (try? c.decodeIfPresent(Bool.self, forKey: .titleWrap)) ?? true
        weekRange = ((try? c.decodeIfPresent(String.self, forKey: .weekRange)) ?? "today") == "week" ? "week" : "today"
        let ah = (try? c.decodeIfPresent(Int.self, forKey: .ahead)) ?? 0
        ahead = max(0, min(6, ah))
        twoWeekPlace = ((try? c.decodeIfPresent(String.self, forKey: .twoWeekPlace)) ?? "top") == "bottom" ? "bottom" : "top"
    }

    private static func percent(_ value: Int) -> Int {
        max(0, min(100, value))
    }
}

extension WidgetPrefs {
    /// 設定で決めた文字の色("#rrggbb")。背景に合わせるときは nil
    var inkColor: String? {
        switch themeInk {
        case "white": return "#ffffff"
        case "black": return "#1c1c1e"
        case "custom": return themeInkHex
        default: return nil
        }
    }

    /// 写真の上の文字の色。「自動」は白
    var photoInkHex: String {
        inkColor ?? "#ffffff"
    }

    /// 写真の上の文字が明るい色か。明るければ写真を暗く、暗ければ白っぽくする
    var photoInkIsLight: Bool {
        WidgetPrefs.isLight(photoInkHex)
    }

    static func isLight(_ hex: String) -> Bool {
        let value = UInt64(hex.dropFirst(), radix: 16) ?? 0xffffff
        let red = Double((value >> 16) & 0xff)
        let green = Double((value >> 8) & 0xff)
        let blue = Double(value & 0xff)
        return 0.299 * red + 0.587 * green + 0.114 * blue > 140
    }

    /// そのウィジェットで使える形に直す(使えない「自動」は「標準」に、数字は使える範囲に)
    func fitted(_ kind: DuoWidgetKind) -> WidgetPrefs {
        var out = self
        if out.size == WidgetPrefs.auto && !kind.uses(.autoSize) {
            out.size = WidgetPrefs.standard
        }
        out.points = max(kind.minPoints, min(kind.maxPoints, out.points))
        return out
    }

    /// このウィジェット(from)の設定を、別のウィジェット(to)の設定 old に写したもの。
    /// 片方だけで使う項目と、写真の位置は写さない
    func copied(onto old: WidgetPrefs, from: DuoWidgetKind, to: DuoWidgetKind) -> WidgetPrefs {
        var out = old
        out.background = background
        out.usePhoto = usePhoto
        out.themeInk = themeInk
        out.themeInkHex = themeInkHex
        out.darkBlack = darkBlack
        out.size = size
        out.points = points
        out.plate = plate
        out.photoShade = photoShade
        out.photoText = photoText
        out.photoCrops = [:]
        out.sameCalendars = sameCalendars
        out.hidden = hidden
        if from.uses(.time) && to.uses(.time) {
            out.time = time
        }
        return out.fitted(to)
    }
}

// MARK: - 設定

/// 設定ひとそろい。アプリの中のファイル(calendar-app-settings.json)にしまう。
/// 項目の名前は、以前の画面(HTML 版)のものと同じ
struct AppSettings: Codable, Equatable {
    static let sizeMin = 7
    static let sizeMax = 16
    static let plates: [Int] = [30, 40, 50, 60, 70, 80, 90]

    var monthStart: MonthStart = .month
    var todayMark: TodayMark = .circle
    var otherMonth: OtherMonth = .both
    var setTabs: TabsPlace = .bottom
    var dimPast: Bool = true
    var dock: DockPlace = .bottom
    var dockHide: Bool = false
    var theme: ThemeChoice = .auto
    var bgMode: BgMode = .auto
    var bgAuto: Int = 55
    var plate: Bool = true
    var plateAlpha: Int = 70
    /// 色の帯の文字の色(カレンダーごと。light = 白 / dark = 黒。無ければ自動)
    var inks: [String: InkChoice] = [:]
    var looks: Looks = Looks()
    /// 文字の大きさ
    var month: Int = 9
    var week: Int = 9
    var day: Int = 12
    var list: Int = 14
    var sheet: Int = 14
    var showTime: Bool = true
    /// 表示しないカレンダー
    var hidden: [String] = []
    /// 仕事のカレンダー
    var work: [String] = []
    /// 常に表示するカレンダー
    var always: [String] = []
    var calMode: CalMode = .all
    /// このアプリの中だけの色(iPhone 側の色を変えられないカレンダー用)
    var colors: [String: String] = [:]
    /// 前回、予定を追加したカレンダー
    var lastCal: String = ""
    /// ウィジェットを押したときに開く表示(どのウィジェットにも効く)
    var widgetOpen: WidgetOpen = .match
    /// ホーム画面のウィジェットの設定(ウィジェットの種類の名前 → 設定)。まだ変えていない種類は入っていない
    var widgetEach: [String: WidgetPrefs] = [:]

    /// 以前の版の「一括設定」(widgets)と、一括設定を使わない種類(widgetOwn)
    private enum OldKeys: String, CodingKey {
        case widgets, widgetOwn
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        monthStart = (try? c.decodeIfPresent(MonthStart.self, forKey: .monthStart)) ?? .month
        todayMark = (try? c.decodeIfPresent(TodayMark.self, forKey: .todayMark)) ?? .circle
        otherMonth = (try? c.decodeIfPresent(OtherMonth.self, forKey: .otherMonth)) ?? .both
        setTabs = (try? c.decodeIfPresent(TabsPlace.self, forKey: .setTabs)) ?? .bottom
        dimPast = (try? c.decodeIfPresent(Bool.self, forKey: .dimPast)) ?? true
        dock = (try? c.decodeIfPresent(DockPlace.self, forKey: .dock)) ?? .bottom
        dockHide = (try? c.decodeIfPresent(Bool.self, forKey: .dockHide)) ?? false
        theme = (try? c.decodeIfPresent(ThemeChoice.self, forKey: .theme)) ?? .auto
        bgMode = (try? c.decodeIfPresent(BgMode.self, forKey: .bgMode)) ?? .auto
        bgAuto = AppSettings.percent((try? c.decodeIfPresent(Int.self, forKey: .bgAuto)) ?? 55)
        plate = (try? c.decodeIfPresent(Bool.self, forKey: .plate)) ?? true
        let alpha = (try? c.decodeIfPresent(Int.self, forKey: .plateAlpha)) ?? 70
        plateAlpha = AppSettings.plates.contains(alpha) ? alpha : 70
        let rawInks = (try? c.decodeIfPresent([String: InkChoice].self, forKey: .inks)) ?? [:]
        inks = rawInks.filter { $0.value != .auto }
        looks = (try? c.decodeIfPresent(Looks.self, forKey: .looks)) ?? Looks()
        month = AppSettings.size((try? c.decodeIfPresent(Int.self, forKey: .month)) ?? 9, 9)
        week = AppSettings.size((try? c.decodeIfPresent(Int.self, forKey: .week)) ?? 9, 9)
        day = AppSettings.size((try? c.decodeIfPresent(Int.self, forKey: .day)) ?? 12, 12)
        sheet = AppSettings.size((try? c.decodeIfPresent(Int.self, forKey: .sheet)) ?? 14, 14)
        list = AppSettings.size((try? c.decodeIfPresent(Int.self, forKey: .list)) ?? sheet, sheet)
        showTime = (try? c.decodeIfPresent(Bool.self, forKey: .showTime)) ?? true
        hidden = (try? c.decodeIfPresent([String].self, forKey: .hidden)) ?? []
        work = (try? c.decodeIfPresent([String].self, forKey: .work)) ?? []
        always = (try? c.decodeIfPresent([String].self, forKey: .always)) ?? []
        calMode = (try? c.decodeIfPresent(CalMode.self, forKey: .calMode)) ?? .all
        let rawColors = (try? c.decodeIfPresent([String: String].self, forKey: .colors)) ?? [:]
        colors = rawColors.filter { AppSettings.isHex($0.value) }
        lastCal = (try? c.decodeIfPresent(String.self, forKey: .lastCal)) ?? ""
        widgetOpen = (try? c.decodeIfPresent(WidgetOpen.self, forKey: .widgetOpen)) ?? .match
        let each = (try? c.decodeIfPresent([String: WidgetPrefs].self, forKey: .widgetEach)) ?? [:]
        let old = try? decoder.container(keyedBy: OldKeys.self)
        if let shared = try? old?.decodeIfPresent(WidgetPrefs.self, forKey: .widgets) {
            // 以前の版の設定。一括設定を使っていた種類には、一括設定の内容を入れる
            let own = (try? old?.decodeIfPresent([String].self, forKey: .widgetOwn)) ?? []
            widgetEach = AppSettings.split(shared: shared, each: each, own: own)
        } else {
            widgetEach = each
        }
    }

    /// 以前の版の一括設定を、ウィジェットごとの設定に分ける
    private static func split(shared: WidgetPrefs, each: [String: WidgetPrefs], own: [String]) -> [String: WidgetPrefs] {
        var out: [String: WidgetPrefs] = [:]
        for kind in DuoWidgetKind.allCases {
            let key = kind.rawValue
            if own.contains(key), var mine = each[key] {
                // そのウィジェットの写真が無いときは、一括設定の写真を使っていた。切り抜き方も一括設定のものにする
                if mine.usePhoto && !hasWidgetPhoto(kind) {
                    mine.photoCrops = shared.photoCrops
                }
                out[key] = mine.fitted(kind)
            } else {
                out[key] = shared.fitted(kind)
            }
        }
        return out
    }

    /// そのウィジェットのための写真が、共有の置き場所にあるか
    private static func hasWidgetPhoto(_ kind: DuoWidgetKind) -> Bool {
        guard let shape = kind.shapes.first,
              let url = widgetPhotoURL(scope: kind.rawValue, shape: shape) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// そのウィジェットに使う設定
    func widgetPrefs(for kind: DuoWidgetKind) -> WidgetPrefs {
        widgetEach[kind.rawValue] ?? WidgetPrefs.initial(kind)
    }

    static func size(_ v: Int, _ fallback: Int) -> Int {
        (v >= sizeMin && v <= sizeMax) ? v : fallback
    }

    /// 0〜90 の、5 きざみの数にそろえる
    static func percent(_ v: Int) -> Int {
        let stepped = Int((Double(v) / 5).rounded()) * 5
        return max(0, min(90, stepped))
    }

    static func isHex(_ text: String) -> Bool {
        guard text.count == 7, text.hasPrefix("#") else { return false }
        return UInt64(text.dropFirst(), radix: 16) != nil
    }

    // MARK: ファイルへの出し入れ

    static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("calendar-app-settings.json")
    }

    static func load() -> AppSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let value = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return value
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: AppSettings.fileURL, options: .atomic)
        // ウィジェットからも読めるよう、共有の置き場所にも同じものを置く
        if let shared = AppSettings.sharedURL {
            try? data.write(to: shared, options: .atomic)
        }
    }

    // MARK: ウィジェットとの共有

    /// アプリとウィジェットの両方から読める置き場所(App Group)の名前
    static let groupID = "group.com.uki11.duocalendar"

    /// 共有の置き場所にある設定ファイル。置き場所を使えないとき(署名に App Group が入っていないとき)は nil
    static var sharedURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appendingPathComponent("calendar-app-settings.json")
    }

    /// 以前の版の、一括設定の写真を表す名前(今は、写真もウィジェットごとに持つ)
    static let photoScopeAll = "all"

    /// ウィジェットの背景の写真(切り抜いたもの)の置き場所。
    /// scope = ウィジェットの種類の名前(以前の版の一括設定の写真は "all")。shape = "small"・"wide"・"tall"
    static func widgetPhotoURL(scope: String, shape: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appendingPathComponent("widget-photo-" + scope + "-" + shape + ".jpg")
    }

    /// 共有の置き場所に、今の設定の写しを置く
    func saveShared() {
        guard let shared = AppSettings.sharedURL,
              let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: shared, options: .atomic)
    }

    /// ウィジェットが使う設定を読む。共有の置き場所に無ければ、既定の設定
    static func loadShared() -> AppSettings {
        guard let shared = sharedURL,
              let data = try? Data(contentsOf: shared),
              let value = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return value
    }
}
