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

/// ウィジェットの設定の項目(背景・写真・出すカレンダーは、どのウィジェットにも効くので入れていない)
enum WidgetItem {
    case size, autoSize, time, hours, plate, titleWrap, monthRange, monthAlign, weekRange, ahead, twoWeekLayout, twoWeekPlace
}

/// ホーム画面のウィジェットの種類。それぞれで選べる項目も、ここで決める
enum DuoWidgetKind: String, CaseIterable, Identifiable {
    case todaySmall
    case todayMonth
    case timetable
    case weekCalendar
    case monthXL
    case twoWeeksTodayXL
    case twoWeeksXL

    var id: String { rawValue }

    var label: String {
        switch self {
        case .todaySmall: return "今日の予定"
        case .todayMonth: return "今日と今月"
        case .timetable: return "今日の時間割"
        case .weekCalendar: return "週カレンダー"
        case .monthXL: return "月カレンダー"
        case .twoWeeksTodayXL: return "2週間と今日"
        case .twoWeeksXL: return "2週間カレンダー"
        }
    }

    /// 置ける大きさ
    var sizeLabel: String {
        switch self {
        case .todaySmall: return "小"
        case .todayMonth, .timetable, .weekCalendar: return "中"
        case .monthXL, .twoWeeksTodayXL, .twoWeeksXL: return "特大"
        }
    }

    /// 背景の写真を切り抜く形。"small" = ほぼ正方形、"wide" = 横長(中)、"tall" = 縦長(特大)。
    /// 特大のウィジェットは「大」でも置けるので、ほぼ正方形の形も持つ
    var shapes: [String] {
        switch self {
        case .todaySmall: return ["small"]
        case .todayMonth, .timetable, .weekCalendar: return ["wide"]
        case .monthXL, .twoWeeksTodayXL, .twoWeeksXL: return ["tall", "small"]
        }
    }

    /// その項目が、このウィジェットの見え方を変えるか。
    /// 設定の項目はどのウィジェットでも同じものを出し、性質上当てはまらないものだけを「変わらない」とする
    func uses(_ item: WidgetItem) -> Bool {
        switch item {
        case .size:
            return true
        case .autoSize:
            // 時間割は、予定の箱の高さが時刻で決まるので、「全部入るいちばん大きい文字」が決まらない
            return self != .twoWeeksTodayXL
        case .time:
            // 時間割の形のものは、位置や時刻の欄で時刻を示すので変えない(2 週間と今日は、上のカレンダーにだけ効く)
            return self != .timetable
        case .hours:
            // 時刻の軸があるものだけ(今日の予定・今日と今月は 1 日の帯)
            return self == .todaySmall || self == .todayMonth || self == .twoWeeksTodayXL
        case .plate:
            // 2 週間と今日は、上のカレンダーにだけ効く
            return true
        case .titleWrap:
            return self == .timetable
        case .monthRange, .monthAlign:
            return self == .monthXL
        case .weekRange:
            return self == .weekCalendar
        case .ahead:
            return self == .twoWeeksTodayXL
        case .twoWeekLayout:
            return self == .twoWeeksXL
        case .twoWeekPlace:
            return self == .twoWeeksXL || self == .twoWeeksTodayXL
        }
    }

    /// 文字の大きさを、全体の拡大・縮小で変えるウィジェットか(小と中の 3 種類)
    var zooms: Bool {
        switch self {
        case .todaySmall, .todayMonth, .timetable: return true
        case .weekCalendar, .monthXL, .twoWeeksTodayXL, .twoWeeksXL: return false
        }
    }

    /// 「標準」のときの予定名の大きさ(pt)。全体の拡大・縮小で大きさを変えるウィジェットで、数字の指定を倍率に直すのに使う
    var baseText: Double {
        switch self {
        case .todaySmall, .todayMonth: return 11
        case .timetable: return 10
        case .weekCalendar, .monthXL, .twoWeeksXL: return 8
        case .twoWeeksTodayXL: return 11
        }
    }

    /// 数字で決めるときの下限と上限(pt)
    var minPoints: Double {
        switch self {
        case .todaySmall, .todayMonth, .twoWeeksTodayXL: return 8
        case .timetable: return 7
        case .weekCalendar, .monthXL, .twoWeeksXL: return 6
        }
    }

    var maxPoints: Double {
        switch self {
        case .todaySmall, .todayMonth: return 17
        case .timetable, .twoWeeksTodayXL: return 16
        case .weekCalendar, .monthXL: return 20
        case .twoWeeksXL: return 14
        }
    }
}

/// ホーム画面のウィジェットの設定 1 組。「一括設定」と、ウィジェットごとの設定の両方に使う
struct WidgetPrefs: Codable, Equatable {
    static let themes: [String] = ["ピンク", "ティファニーブルー系", "ラベンダー", "ネイビー", "アプリコット", "セージグリーン"]
    static let standard = "標準"
    static let photo = "写真"
    /// 文字の大きさ。「自動」は月カレンダーだけ、「数字で指定」は週カレンダー・月カレンダー・2 週間カレンダーだけで使う
    static let auto = "自動"
    static let custom = "数字で指定"
    static let sizes: [String] = ["小", "標準", "大", "特大"]
    static let times: [String] = ["auto", "off", "B", "C", "D"]
    static let hourRanges: [String] = ["auto", "7-22", "8-20", "9-19", "0-24"]
    static let plates: [Int] = [0, 30, 40, 50, 60, 70, 80, 90]

    /// 背景。"標準"(白・黒)か、色の名前か、"写真"
    var background: String = "標準"
    /// 色の背景のときの文字の色。"auto" = 背景に合わせる、"white"・"black"、"custom" = themeInkHex の色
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
    /// 時間割に出す時間帯。"auto" = 予定に合わせる。ほかは "7-22" のように書く
    var hours: String = "auto"
    /// 色や写真の背景のとき、時刻つきの予定に敷く半透明の板の濃さ(%)。0 = 敷かない
    var plate: Int = 80
    /// 写真の上の文字の色。"white" か "black"
    var photoInk: String = "white"
    /// 写真を暗く(黒い文字のときは明るく)する強さ(%)
    var photoShade: Int = 40
    /// 写真の上の文字の濃さ(%)。40〜100
    var photoText: Int = 100
    /// 写真の切り抜き方。形の名前 → [左, 上, 幅, 高さ](写真の幅と高さを 1 とした割合)。無い形は、まんなかを切り抜く
    var photoCrops: [String: [Double]] = [:]
    /// アプリと同じカレンダーを出すか。false のときは hidden を使う
    var sameCalendars: Bool = true
    /// ウィジェットに出さないカレンダー(sameCalendars が false のとき)
    var hidden: [String] = []
    /// 月カレンダー: 表示する期間。"weeks" = 今週から 4 週間、"month" = 今月
    var monthRange: String = "weeks"
    /// 月カレンダー: 文字の大きさのそろえ方。"week"・"month"・"fixed"・"day"
    var monthAlign: String = "week"
    /// 今日の時間割: 長い予定名を、余白がある間は折り返して全部出すか
    var titleWrap: Bool = false
    /// 週カレンダー: 表示する 7 日間。"today" = 今日から 7 日間、"week" = 今週
    var weekRange: String = "today"
    /// 2 週間と今日: 下に出す日。0 = 今日 … 6 = 6 日後
    var ahead: Int = 0
    /// 2 週間カレンダー: 並べ方。"list" = 3 日間を縦に並べる、"focus" = 今日を大きく
    var twoWeekLayout: String = "list"
    /// 2 週間カレンダー: 2 週間のカレンダーの位置。"top" か "bottom"
    var twoWeekPlace: String = "top"

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let bg = (try? c.decodeIfPresent(String.self, forKey: .background)) ?? "標準"
        background = (bg == WidgetPrefs.photo || WidgetPrefs.themes.contains(bg)) ? bg : "標準"
        let ink = (try? c.decodeIfPresent(String.self, forKey: .themeInk)) ?? "auto"
        themeInk = ["auto", "white", "black", "custom"].contains(ink) ? ink : "auto"
        let inkHex = (try? c.decodeIfPresent(String.self, forKey: .themeInkHex)) ?? "#ffffff"
        themeInkHex = AppSettings.isHex(inkHex) ? inkHex : "#ffffff"
        darkBlack = (try? c.decodeIfPresent(Bool.self, forKey: .darkBlack)) ?? false
        let sz = (try? c.decodeIfPresent(String.self, forKey: .size)) ?? "標準"
        size = (WidgetPrefs.sizes.contains(sz) || sz == WidgetPrefs.auto || sz == WidgetPrefs.custom) ? sz : "標準"
        let pt = (try? c.decodeIfPresent(Double.self, forKey: .points)) ?? 9
        points = max(6, min(20, (pt * 2).rounded() / 2))
        let tm = (try? c.decodeIfPresent(String.self, forKey: .time)) ?? "D"
        time = WidgetPrefs.times.contains(tm) ? tm : "D"
        let hr = (try? c.decodeIfPresent(String.self, forKey: .hours)) ?? "auto"
        hours = WidgetPrefs.hourRanges.contains(hr) ? hr : "auto"
        let pl = (try? c.decodeIfPresent(Int.self, forKey: .plate)) ?? 80
        plate = WidgetPrefs.plates.contains(pl) ? pl : 80
        photoInk = ((try? c.decodeIfPresent(String.self, forKey: .photoInk)) ?? "white") == "black" ? "black" : "white"
        let shade = (try? c.decodeIfPresent(Int.self, forKey: .photoShade)) ?? 40
        photoShade = max(0, min(80, shade))
        let strength = (try? c.decodeIfPresent(Int.self, forKey: .photoText)) ?? 100
        photoText = max(40, min(100, strength))
        photoCrops = (try? c.decodeIfPresent([String: [Double]].self, forKey: .photoCrops)) ?? [:]
        sameCalendars = (try? c.decodeIfPresent(Bool.self, forKey: .sameCalendars)) ?? true
        hidden = (try? c.decodeIfPresent([String].self, forKey: .hidden)) ?? []
        monthRange = ((try? c.decodeIfPresent(String.self, forKey: .monthRange)) ?? "weeks") == "month" ? "month" : "weeks"
        let align = (try? c.decodeIfPresent(String.self, forKey: .monthAlign)) ?? "week"
        monthAlign = ["week", "month", "fixed", "day"].contains(align) ? align : "week"
        titleWrap = (try? c.decodeIfPresent(Bool.self, forKey: .titleWrap)) ?? false
        weekRange = ((try? c.decodeIfPresent(String.self, forKey: .weekRange)) ?? "today") == "week" ? "week" : "today"
        let ah = (try? c.decodeIfPresent(Int.self, forKey: .ahead)) ?? 0
        ahead = max(0, min(6, ah))
        twoWeekLayout = ((try? c.decodeIfPresent(String.self, forKey: .twoWeekLayout)) ?? "list") == "focus" ? "focus" : "list"
        twoWeekPlace = ((try? c.decodeIfPresent(String.self, forKey: .twoWeekPlace)) ?? "top") == "bottom" ? "bottom" : "top"
    }
}

extension WidgetPrefs {
    /// 色の背景のときに使う文字の色("#rrggbb")。背景に合わせるときは nil
    var themeInkColor: String? {
        switch themeInk {
        case "white": return "#ffffff"
        case "black": return "#1c1c1e"
        case "custom": return themeInkHex
        default: return nil
        }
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
    /// ホーム画面のウィジェットの「一括設定」
    var widgets: WidgetPrefs = WidgetPrefs()
    /// ウィジェットごとの設定(ウィジェットの種類の名前 → 設定)
    var widgetEach: [String: WidgetPrefs] = [:]
    /// 一括設定を使わず、ウィジェットごとの設定で出す種類
    var widgetOwn: [String] = []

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
        widgets = (try? c.decodeIfPresent(WidgetPrefs.self, forKey: .widgets)) ?? WidgetPrefs()
        widgetEach = (try? c.decodeIfPresent([String: WidgetPrefs].self, forKey: .widgetEach)) ?? [:]
        widgetOwn = (try? c.decodeIfPresent([String].self, forKey: .widgetOwn)) ?? []
    }

    /// そのウィジェットに使う設定。ウィジェットごとの設定にしていればそれ、なければ一括設定
    func widgetPrefs(for kind: DuoWidgetKind) -> WidgetPrefs {
        if widgetOwn.contains(kind.rawValue), let own = widgetEach[kind.rawValue] {
            return own
        }
        return widgets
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

    /// 一括設定の写真を表す名前(ウィジェットごとの写真は、種類の名前を使う)
    static let photoScopeAll = "all"

    /// ウィジェットの背景の写真(切り抜いたもの)の置き場所。
    /// scope = "all"(一括設定)か、ウィジェットの種類の名前。shape = "small"・"wide"・"tall"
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
