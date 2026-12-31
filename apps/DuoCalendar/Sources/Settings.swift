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

// MARK: - 設定

/// 設定ひとそろい。アプリの中のファイル(calendar-app-settings.json)にしまう。
/// 項目の名前は、以前の画面(HTML 版)のものと同じ
struct AppSettings: Codable, Equatable {
    static let sizeMin = 7
    static let sizeMax = 16
    static let plates: [Int] = [30, 40, 50, 60, 70, 80, 90]

    var monthStart: MonthStart = .month
    var todayMark: TodayMark = .circle
    var otherMonth: OtherMonth = .badge
    var setTabs: TabsPlace = .top
    var dimPast: Bool = true
    var dock: DockPlace = .bottom
    var dockHide: Bool = false
    var theme: ThemeChoice = .auto
    var bgMode: BgMode = .auto
    var bgAuto: Int = 55
    var plate: Bool = false
    var plateAlpha: Int = 70
    /// 色の帯の文字の色(カレンダーごと。light = 白 / dark = 黒。無ければ自動)
    var inks: [String: InkChoice] = [:]
    var looks: Looks = Looks()
    /// 文字の大きさ
    var month: Int = 10
    var week: Int = 11
    var day: Int = 13
    var list: Int = 15
    var sheet: Int = 15
    var showTime: Bool = false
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

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        monthStart = (try? c.decodeIfPresent(MonthStart.self, forKey: .monthStart)) ?? .month
        todayMark = (try? c.decodeIfPresent(TodayMark.self, forKey: .todayMark)) ?? .circle
        otherMonth = (try? c.decodeIfPresent(OtherMonth.self, forKey: .otherMonth)) ?? .badge
        setTabs = (try? c.decodeIfPresent(TabsPlace.self, forKey: .setTabs)) ?? .top
        dimPast = (try? c.decodeIfPresent(Bool.self, forKey: .dimPast)) ?? true
        dock = (try? c.decodeIfPresent(DockPlace.self, forKey: .dock)) ?? .bottom
        dockHide = (try? c.decodeIfPresent(Bool.self, forKey: .dockHide)) ?? false
        theme = (try? c.decodeIfPresent(ThemeChoice.self, forKey: .theme)) ?? .auto
        bgMode = (try? c.decodeIfPresent(BgMode.self, forKey: .bgMode)) ?? .auto
        bgAuto = AppSettings.percent((try? c.decodeIfPresent(Int.self, forKey: .bgAuto)) ?? 55)
        plate = (try? c.decodeIfPresent(Bool.self, forKey: .plate)) ?? false
        let alpha = (try? c.decodeIfPresent(Int.self, forKey: .plateAlpha)) ?? 70
        plateAlpha = AppSettings.plates.contains(alpha) ? alpha : 70
        let rawInks = (try? c.decodeIfPresent([String: InkChoice].self, forKey: .inks)) ?? [:]
        inks = rawInks.filter { $0.value != .auto }
        looks = (try? c.decodeIfPresent(Looks.self, forKey: .looks)) ?? Looks()
        month = AppSettings.size((try? c.decodeIfPresent(Int.self, forKey: .month)) ?? 10, 10)
        week = AppSettings.size((try? c.decodeIfPresent(Int.self, forKey: .week)) ?? 11, 11)
        day = AppSettings.size((try? c.decodeIfPresent(Int.self, forKey: .day)) ?? 13, 13)
        sheet = AppSettings.size((try? c.decodeIfPresent(Int.self, forKey: .sheet)) ?? 15, 15)
        list = AppSettings.size((try? c.decodeIfPresent(Int.self, forKey: .list)) ?? sheet, sheet)
        showTime = (try? c.decodeIfPresent(Bool.self, forKey: .showTime)) ?? false
        hidden = (try? c.decodeIfPresent([String].self, forKey: .hidden)) ?? []
        work = (try? c.decodeIfPresent([String].self, forKey: .work)) ?? []
        always = (try? c.decodeIfPresent([String].self, forKey: .always)) ?? []
        calMode = (try? c.decodeIfPresent(CalMode.self, forKey: .calMode)) ?? .all
        let rawColors = (try? c.decodeIfPresent([String: String].self, forKey: .colors)) ?? [:]
        colors = rawColors.filter { AppSettings.isHex($0.value) }
        lastCal = (try? c.decodeIfPresent(String.self, forKey: .lastCal)) ?? ""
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
