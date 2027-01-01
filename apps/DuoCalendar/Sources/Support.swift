import SwiftUI
import UIKit

// MARK: - 表示の種類

/// 画面の種類。並び順は、切り替えボタンの並び(リスト・日・週・月)と同じ
enum ViewMode: String, CaseIterable, Identifiable {
    case list, day, week, month

    var id: String { rawValue }

    var label: String {
        switch self {
        case .list: return "リスト"
        case .day: return "日"
        case .week: return "週"
        case .month: return "月"
        }
    }
}

// MARK: - 日付の道具

/// 日付まわりの小さな道具。週は日曜始まり、暦は西暦で固定(iPhone の設定が和暦でも年がずれないように)
enum D {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.current
        c.firstWeekday = 1
        return c
    }()

    static let wd: [String] = ["日", "月", "火", "水", "木", "金", "土"]
    static let daySeconds: TimeInterval = 86_400

    /// その日の 0 時
    static func day(_ date: Date) -> Date {
        cal.startOfDay(for: date)
    }

    static func make(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        var c = DateComponents()
        c.year = y
        c.month = m
        c.day = d
        c.hour = h
        c.minute = mi
        return cal.date(from: c) ?? Date()
    }

    static func parts(_ d: Date) -> (y: Int, m: Int, d: Int) {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return (c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }

    static func addDays(_ d: Date, _ n: Int) -> Date {
        cal.date(byAdding: .day, value: n, to: d) ?? d.addingTimeInterval(Double(n) * daySeconds)
    }

    static func addMonths(_ d: Date, _ n: Int) -> Date {
        cal.date(byAdding: .month, value: n, to: d) ?? d
    }

    static func firstOfMonth(_ d: Date) -> Date {
        let p = parts(d)
        return make(p.y, p.m, 1)
    }

    static func daysInMonth(_ d: Date) -> Int {
        cal.range(of: .day, in: .month, for: d)?.count ?? 30
    }

    /// 曜日。0 = 日曜 〜 6 = 土曜
    static func weekday(_ d: Date) -> Int {
        cal.component(.weekday, from: d) - 1
    }

    /// その週の日曜
    static func sunday(_ d: Date) -> Date {
        addDays(day(d), -weekday(d))
    }

    /// a から b まで何日あるか(日付だけで数える)
    static func days(from a: Date, to b: Date) -> Int {
        cal.dateComponents([.day], from: day(a), to: day(b)).day ?? 0
    }

    /// 日付を 1 つの数にしたもの(並べ替えや、同じ日かどうかの判定に使う)
    static func key(_ d: Date) -> Int {
        let p = parts(d)
        return p.y * 10000 + p.m * 100 + p.d
    }

    /// 年月を 1 つの数にしたもの(月の差を数えるのに使う)
    static func monthIndex(_ d: Date) -> Int {
        let p = parts(d)
        return p.y * 12 + (p.m - 1)
    }

    static func sameMonth(_ a: Date, _ b: Date) -> Bool {
        monthIndex(a) == monthIndex(b)
    }

    /// 時刻を「時」の小数で表したもの(9:30 → 9.5)
    static func hours(_ d: Date) -> Double {
        let c = cal.dateComponents([.hour, .minute], from: d)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
    }

    /// その日の、指定した時刻(時の小数)
    static func at(_ dayStart: Date, hours: Double) -> Date {
        day(dayStart).addingTimeInterval((hours * 3600).rounded())
    }

    /// 9.5 → "9:30"
    static func hm(_ h: Double) -> String {
        let whole = Int((h + 1e-6).rounded(.down))
        let minutes = Int(((h - Double(whole)) * 60).rounded()) % 60
        let safe = max(0, minutes)
        return "\(whole):" + (safe < 10 ? "0\(safe)" : "\(safe)")
    }

    static func hm(_ date: Date) -> String {
        hm(hours(date))
    }

    /// "1/5"
    static func md(_ d: Date) -> String {
        let p = parts(d)
        return "\(p.m)/\(p.d)"
    }

    /// 西暦に添える和暦: 2026 → 「令和8年」
    static func wareki(_ y: Int) -> String {
        let name: String
        let from: Int
        if y >= 2019 {
            name = "令和"
            from = 2018
        } else if y >= 1989 {
            name = "平成"
            from = 1988
        } else {
            name = "昭和"
            from = 1925
        }
        let n = y - from
        return name + (n == 1 ? "元" : "\(n)") + "年"
    }

    /// 「2026年(令和8年)」
    static func yearLabel(_ y: Int) -> String {
        "\(y)年(\(wareki(y)))"
    }

    /// 「2026年12月31日(木)」
    static func longDay(_ d: Date) -> String {
        let p = parts(d)
        return "\(p.y)年\(p.m)月\(p.d)日(\(wd[weekday(d)]))"
    }
}

// MARK: - 色の道具

extension UIColor {
    /// "#1f6fd6" のような文字から色を作る
    convenience init(hex: String, alpha: CGFloat = 1) {
        let text = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let v = UInt64(text, radix: 16) ?? 0x8e8e93
        self.init(
            red: CGFloat((v >> 16) & 0xff) / 255,
            green: CGFloat((v >> 8) & 0xff) / 255,
            blue: CGFloat(v & 0xff) / 255,
            alpha: alpha)
    }

    /// 0〜255 の数で色を作る
    convenience init(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1) {
        self.init(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }

    var rgba: (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if getRed(&r, green: &g, blue: &b, alpha: &a) {
            return (r, g, b, a)
        }
        var w: CGFloat = 0
        if getWhite(&w, alpha: &a) {
            return (w, w, w, a)
        }
        return (0.55, 0.55, 0.57, 1)
    }

    var hexString: String {
        let c = rgba
        let part: (CGFloat) -> Int = { Int((max(0, min(1, $0)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", part(c.r), part(c.g), part(c.b))
    }

    /// 明るい色か(上に載せる文字を黒にするかどうかの判定に使う)
    var isLightColor: Bool {
        let c = rgba
        return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) * 255 > 165
    }

    /// この色を share の割合で、残りを other で混ぜた色
    func mixed(_ share: CGFloat, with other: UIColor) -> UIColor {
        let p = rgba
        let q = other.rgba
        let alpha = p.a * share + q.a * (1 - share)
        if alpha <= 0.0001 {
            return .clear
        }
        let r = (p.r * p.a * share + q.r * q.a * (1 - share)) / alpha
        let g = (p.g * p.a * share + q.g * q.a * (1 - share)) / alpha
        let b = (p.b * p.a * share + q.b * q.a * (1 - share)) / alpha
        return UIColor(red: r, green: g, blue: b, alpha: alpha)
    }

    /// ほぼ同じ色か(保存した色が、色の表し方の違いでわずかにずれても同じとみなす)
    func isClose(to other: UIColor) -> Bool {
        let p = rgba
        let q = other.rgba
        return abs(p.r - q.r) < 0.02 && abs(p.g - q.g) < 0.02 && abs(p.b - q.b) < 0.02
    }

    /// SwiftUI の色
    var su: Color {
        Color(uiColor: self)
    }
}

func isHexColor(_ text: String) -> Bool {
    guard text.count == 7, text.hasPrefix("#") else { return false }
    return UInt64(text.dropFirst(), radix: 16) != nil
}

// MARK: - 見た目の色ひとそろい

/// 画面の色ひとそろい。ライト・ダーク・写真の上(白い文字)・写真の上(黒い文字)の 4 通り
struct Theme: Equatable {
    var dark: Bool
    /// 背景に写真があるか
    var photo: Bool
    /// 写真の上で、文字を黒にしているか
    var inkDark: Bool

    var bg: UIColor
    var ink: UIColor
    var sub: UIColor
    var line: UIColor
    var other: UIColor
    var other2: UIColor
    var accent: UIColor
    /// ガラスや、基調色を薄く敷いた面の上に置く、基調色の文字。基調色のままだと面の明るさに近くて読めないので、ダークでは明るく、ライトでは濃くする
    var accentText: UIColor
    /// 白い文字を載せる、基調色の面
    var accentFill: UIColor
    /// ガラスの上に置く、削除などの赤い文字
    var warnText: UIColor
    var accentBg: UIColor
    var sun: UIColor
    var sat: UIColor
    var chip: UIColor
    var red: UIColor
    var selBg: UIColor
    var nowEdge: UIColor
    /// 写真の上で、文字を読みやすくする影の色
    var shadow: UIColor?
    /// 写真の上の時刻つき予定に敷く、半透明の板の色
    var plate: UIColor?

    /// カレンダーの面に直接書く、基調色の文字(今日の日付など)。写真の上では読みやすいほうの色にする
    var accentInk: UIColor {
        photo ? accentText : accent
    }

    /// 写真がないときの色(下から出る画面などは、写真があってもこちらを使う)
    static func plain(dark: Bool) -> Theme {
        if dark {
            return Theme(
                dark: true, photo: false, inkDark: false,
                bg: UIColor(hex: "#1c1c1e"), ink: .white, sub: UIColor(hex: "#98989d"),
                line: UIColor(hex: "#3a3a3c"), other: UIColor(hex: "#2a2a2d"), other2: UIColor(hex: "#242427"),
                accent: UIColor(hex: "#4c8dff"), accentText: UIColor(hex: "#c3d7ff"), accentFill: UIColor(hex: "#2f6fe4"),
                warnText: UIColor(hex: "#ffc4bf"), accentBg: UIColor(r: 76, g: 141, b: 255, a: 0.24),
                sun: UIColor(hex: "#f0565b"), sat: UIColor(hex: "#7191f0"),
                chip: UIColor(hex: "#3a3a3c"), red: UIColor(hex: "#e0392b"),
                selBg: UIColor(hex: "#1b2f4f"), nowEdge: UIColor(hex: "#1c1c1e"),
                shadow: nil, plate: nil)
        }
        return Theme(
            dark: false, photo: false, inkDark: false,
            bg: .white, ink: UIColor(hex: "#1c1c1e"), sub: UIColor(hex: "#6e6e73"),
            line: UIColor(hex: "#e3e3e8"), other: UIColor(hex: "#f1f1f3"), other2: UIColor(hex: "#f7f7f9"),
            accent: UIColor(hex: "#1f6fd6"), accentText: UIColor(hex: "#1457b8"), accentFill: UIColor(hex: "#1f6fd6"),
            warnText: UIColor(hex: "#b3261e"), accentBg: UIColor(r: 31, g: 111, b: 214, a: 0.10),
            sun: UIColor(hex: "#d2333a"), sat: UIColor(hex: "#2f5bd0"),
            chip: UIColor(hex: "#f1f1f4"), red: UIColor(hex: "#e0392b"),
            selBg: UIColor(hex: "#e6f0fd"), nowEdge: .white,
            shadow: nil, plate: nil)
    }

    /// 写真の上の色。inkLight = 文字を白にするか。plateAlpha = 板の濃さ(0〜1。板を使わないときは nil)
    static func photo(dark: Bool, inkLight: Bool, plateAlpha: CGFloat?) -> Theme {
        var t = plain(dark: dark)
        t.photo = true
        t.inkDark = !inkLight
        if inkLight {
            t.bg = UIColor(white: 1, alpha: 0.2)
            t.ink = .white
            t.sub = UIColor(white: 1, alpha: 0.8)
            t.line = UIColor(white: 1, alpha: 0.3)
            t.other = UIColor(white: 0, alpha: 0.24)
            t.other2 = UIColor(white: 0, alpha: 0.24)
            t.chip = UIColor(white: 1, alpha: 0.18)
            t.accentBg = UIColor(r: 31, g: 111, b: 214, a: 0.42)
            t.accentText = UIColor(hex: "#c3d7ff")
            t.sun = UIColor(hex: "#ff9a9d")
            t.sat = UIColor(hex: "#a9c0ff")
            t.shadow = UIColor(white: 0, alpha: 0.55)
            t.plate = plateAlpha.map { UIColor(white: 0, alpha: $0) }
        } else {
            t.bg = UIColor(white: 1, alpha: 0.6)
            t.ink = UIColor(hex: "#1c1c1e")
            t.sub = UIColor(white: 0, alpha: 0.66)
            t.line = UIColor(white: 0, alpha: 0.2)
            t.other = UIColor(white: 1, alpha: 0.3)
            t.other2 = UIColor(white: 1, alpha: 0.3)
            t.chip = UIColor(white: 1, alpha: 0.4)
            t.accentBg = UIColor(r: 31, g: 111, b: 214, a: 0.22)
            t.accentText = UIColor(hex: "#1457b8")
            t.sun = UIColor(hex: "#c4222a")
            t.sat = UIColor(hex: "#2449b8")
            t.shadow = UIColor(white: 1, alpha: 0.6)
            t.plate = plateAlpha.map { UIColor(white: 1, alpha: $0) }
        }
        t.selBg = UIColor(r: 110, g: 180, b: 255, a: 0.5)
        return t
    }

    /// 時間割の予定の箱の地の色
    func blockFill(_ color: UIColor) -> UIColor {
        if photo {
            return inkDark
                ? color.mixed(0.32, with: UIColor(white: 1, alpha: 0.75))
                : color.mixed(0.45, with: UIColor(white: 0, alpha: 0.5))
        }
        return color.mixed(0.28, with: bg)
    }

    /// 時間割の予定の箱の文字の色
    var blockInk: UIColor {
        if photo {
            return inkDark ? UIColor(hex: "#1c1c1e") : .white
        }
        return ink
    }
}

// MARK: - 文字を描く道具

extension String {
    /// 1 行で描いたときの幅
    func drawnWidth(_ font: UIFont) -> CGFloat {
        ceil((self as NSString).size(withAttributes: [.font: font]).width)
    }
}

/// エラーを、画面に出す文字と一緒に持つ
struct AppError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}
