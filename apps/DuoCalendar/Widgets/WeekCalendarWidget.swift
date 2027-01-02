import SwiftUI
import UIKit

// 「週カレンダー」(中)。
// 今日から 7 日間の予定を、1 日 1 列で出す(今日がいちばん左)。
// 終日の予定は色の帯、時刻つきの予定は色の点と予定名。入りきらない分は「+3」。
// 「これから1週間」は、役割が同じなのでこちらに統合した(2027-01-01)。祝日の赤い日付、丸 1 日かかる予定の帯、
// 押すとアプリを週の表示で開くことは、そこから移したもの。

final class WeekCalendarBuilder {
    // MARK: 選べる項目

    /// 文字と帯の大きさ。text = 予定、chip = 帯の高さ、week = 曜日、date = 日付
    struct Sizes {
        let text: Double
        let chip: Double
        let week: Double
        let date: Double
    }

    struct Options {
        /// 文字の大きさ("小"・"標準"・"大"・"特大")。points を使うときは "数字で指定"
        var size: String = "標準"
        var points: Double = 9
        /// 開始時刻の見せ方。"off" = 出さない、"B" = 予定名の前に時刻、"C" = 時刻が上、"D" =「時」だけ
        var time: String = "off"
        /// 表示する 7 日間。"today" = 今日から 7 日間(今日がいちばん左)、"week" = 今週(日曜から)
        var range: String = "today"
        /// 背景。"標準" か、色の名前
        var background: String = "標準"
        /// 時刻つきの予定に敷く半透明の板の濃さ(%)。0 = 敷かない
        var plate: Int = 0
        /// 写真の背景のとき、文字を白にするか(false は黒)
        var photoWhite: Bool = true
        /// 写真の上の文字の濃さ(0〜1)
        var photoText: Double = 1
    }

    static let SIZES: [String: Sizes] = [
        "小": Sizes(text: 7, chip: 10.5, week: 9, date: 12),
        "標準": Sizes(text: 8, chip: 11.5, week: 9, date: 12),
        "大": Sizes(text: 9, chip: 13, week: 10, date: 13),
        "特大": Sizes(text: 10, chip: 14, week: 11, date: 14),
    ]

    /// 予定名の pt から、帯の高さと曜日・日付の大きさを決める
    static func sizeFor(_ points: Double) -> Sizes {
        let week = min(11, max(9, points.rounded() + 1))
        return Sizes(text: points, chip: ((points * 1.2 + 2) * 2).rounded() / 2, week: week, date: week + 3)
    }

    /// 背景の色。[背景の上, 背景の下, 文字, 今日の丸, 日曜, 土曜]
    struct Theme {
        /// ライトでも濃い背景か
        let deep: Bool
        var light: [String]
        var dark: [String]
        /// 設定で文字の色を決めたとき、それが明るい色か(決めていなければ nil)
        var inkIsLight: Bool? = nil

        /// 文字が明るい色か(ライトのとき・ダークのとき)。下に敷く板などの明るさを決めるのに使う
        var whiteOnLight: Bool { inkIsLight ?? deep }
        var whiteOnDark: Bool { inkIsLight ?? true }
    }

    /// 背景の色の名前から配色を出す。設定で文字の色を決めてあれば、文字の色だけ入れ替える
    static func theme(_ name: String) -> Theme? {
        guard var found = THEMES[name], found.light.count >= 6, found.dark.count >= 6 else { return nil }
        if let hex = WK.THEME_INK {
            found.light[2] = hex
            found.dark[2] = hex
            found.inkIsLight = WK.brightness(hex) > 140
        }
        return found
    }

    static let THEMES: [String: Theme] = [
        "ピンク": Theme(
            deep: false,
            light: ["#fde3e9", "#f7c6d2", "#4a1d2c", "#c13f68", "#c81e3a", "#3a55b5"],
            dark: ["#43202d", "#2b131c", "#fdeaf0", "#f48fae", "#ff8d9b", "#a9bcff"]),
        "ティファニーブルー系": Theme(
            deep: false,
            light: ["#c4ece8", "#8fd8d1", "#0e3b3b", "#0b6f6b", "#c02338", "#2447a8"],
            dark: ["#12403f", "#0a2928", "#e3f8f6", "#7fdcd4", "#ff9a9f", "#a9c3ff"]),
        "ラベンダー": Theme(
            deep: false,
            light: ["#ece7fb", "#cfc4f1", "#2d2350", "#6750b5", "#c2274a", "#2f4fbf"],
            dark: ["#332a55", "#1f1938", "#f0ecff", "#b9a7f7", "#ff96a6", "#a8bfff"]),
        "ネイビー": Theme(
            deep: true,
            light: ["#33477f", "#1c2950", "#ffffff", "#ffd074", "#ffa3ab", "#a9c4ff"],
            dark: ["#1b2747", "#0d1429", "#f2f5ff", "#ffd074", "#ff97a1", "#9db9ff"]),
        "アプリコット": Theme(
            deep: false,
            light: ["#ffe7d3", "#ffc79f", "#4a2810", "#b9501a", "#c41f35", "#2f50b0"],
            dark: ["#452a19", "#2a180d", "#fff0e4", "#ffb27d", "#ff9696", "#aec3ff"]),
        "セージグリーン": Theme(
            deep: false,
            light: ["#e0edda", "#b9d4b0", "#20361d", "#3a7035", "#bf2639", "#2a4cad"],
            dark: ["#243921", "#152413", "#ecf6e8", "#a3d298", "#ff9b9b", "#adc4ff"]),
    ]

    /// 今の背景に合わせた色
    struct Look {
        /// 色の背景か(標準は false)
        var styled: Bool = false
        var deepLight: Bool = false
        var deepDark: Bool = false
        var top: WColor? = nil
        var bottom: WColor? = nil
        var ink: WColor
        var accent: WColor
        var onAccent: WColor
        var sunday: WColor
        var saturday: WColor
        var soft: WColor
        var chip: WColor? = nil
        var ground: WColor? = nil
        var line: WColor? = nil
        var plate: WColor? = nil
        /// 写真の背景か
        var photo: Bool = false
        /// 文字の色の札(月が替わる日)の上に書く文字の色
        var onInk: WColor? = nil
        /// 今日の曜日の色(写真の背景のとき)
        var todayName: WColor? = nil
    }

    // MARK: 持ち物

    let env: WEnv
    let options: Options
    let sizes: Sizes
    /// 表示する 7 日間の最初の日
    let START: Date
    /// 入りきらなかった予定の数(文字の大きさ「自動」で使う)
    var overflow: Int = 0
    let look: Look
    let INK: WColor
    let GRAY: WColor
    /// 左右の余白
    let SIDE_MARGIN: Double = 12
    let days: [Date]

    init(env: WEnv, options: Options) {
        self.env = env
        self.options = options
        if options.size == "数字で指定" {
            sizes = WeekCalendarBuilder.sizeFor(options.points)
        } else {
            sizes = WeekCalendarBuilder.SIZES[options.size] ?? Sizes(text: 8, chip: 11.5, week: 9, date: 12)
        }
        let made = WeekCalendarBuilder.makeLook(options)
        look = made
        INK = made.ink
        GRAY = made.soft
        let first: Date = options.range == "week" ? D.addDays(env.today, -D.weekday(env.today)) : env.today
        START = first
        var list: [Date] = []
        for i in 0..<7 {
            list.append(D.addDays(first, i))
        }
        days = list
    }

    private static func white(_ alpha: Double) -> UIColor {
        UIColor(white: 1, alpha: CGFloat(alpha))
    }

    private static func black(_ alpha: Double) -> UIColor {
        UIColor(white: 0, alpha: CGFloat(alpha))
    }

    private static func makeLook(_ options: Options) -> Look {
        if let theme = WeekCalendarBuilder.theme(options.background) {
            let at: (Int) -> WColor = { i in WColor(theme.light[i], theme.dark[i]) }
            var look = Look(
                ink: at(2),
                accent: at(3),
                onAccent: WColor(theme.deep ? theme.light[1] : "#ffffff", theme.dark[1]),
                sunday: at(4),
                saturday: at(5),
                soft: WColor(theme.light[2], theme.dark[2], alpha: 0.72))
            look.styled = true
            // 点の色は、すぐ下の面(板を敷くなら板、敷かないなら背景)に合わせる
            look.deepLight = options.plate > 0 ? theme.whiteOnLight : theme.deep
            look.deepDark = options.plate > 0 ? theme.whiteOnDark : true
            if let light = theme.inkIsLight {
                look.onInk = WColor(light ? "#1c1c1e" : "#ffffff")
            }
            look.top = at(0)
            look.bottom = at(1)
            look.chip = WColor(light: white(theme.deep ? 0.14 : 0.72), dark: white(0.14))
            // 時刻つきの予定に敷く半透明の板。文字が白いところは暗い板、黒いところは白い板
            if options.plate > 0 {
                let a = Double(options.plate) / 100
                look.plate = WColor(light: theme.whiteOnLight ? black(a) : white(a), dark: theme.whiteOnDark ? black(a) : white(a))
            }
            return look
        }
        if options.background == WidgetPrefs.photo {
            // 写真の上: 文字の色は、ライト・ダークで変えない
            let isWhite = options.photoWhite
            let inkHex = WK.THEME_INK ?? "#ffffff"
            let strength = max(0, min(1, options.photoText))
            var look = Look(
                ink: WColor(inkHex, alpha: strength),
                // 今日はアプリと同じ青(白い文字のときは、暗い写真の上でも見える明るい青)
                accent: WColor(isWhite ? "#4c8dff" : "#1f6fd6"),
                onAccent: WColor("#ffffff"),
                sunday: WColor(isWhite ? "#ffb3b8" : "#a3122a", alpha: strength),
                saturday: WColor(isWhite ? "#bcd0ff" : "#1b3a94", alpha: strength),
                soft: WColor(inkHex, alpha: 0.85 * strength))
            look.styled = true
            look.photo = true
            look.deepLight = isWhite
            look.deepDark = isWhite
            look.onInk = WColor(isWhite ? "#1c1c1e" : "#ffffff")
            look.todayName = WColor(isWhite ? "#a9c8ff" : "#1f6fd6")
            look.chip = WColor(isWhite ? black(0.38) : white(0.78))
            look.ground = WColor("#000000")
            if options.plate > 0 {
                let a = Double(options.plate) / 100
                look.plate = WColor(isWhite ? black(a) : white(a))
            }
            return look
        }
        var look = Look(
            ink: WK.INK,
            // 今日の目印(アプリと同じ青)
            accent: WColor("#1f6fd6", "#4c8dff"),
            onAccent: WColor("#ffffff"),
            sunday: WColor("#d2333a", "#f0565b"),
            saturday: WColor("#2f5bd0", "#7191f0"),
            soft: WK.THEME_INK == nil ? WColor("#6e6e73", "#98989d") : WK.SUB)
        if let hex = WK.THEME_INK {
            look.onInk = WColor(WK.brightness(hex) > 140 ? "#1c1c1e" : "#ffffff")
        }
        look.ground = WColor("#ffffff", WK.DARK_BG_LARGE)
        look.line = WColor("#e3e3e8", "#48484a")
        return look
    }

    private var timeSize: Double {
        min(13, max(6.5, sizes.text - 1))
    }

    // MARK: 色の計算

    private static func mix(_ a: [Double], _ b: [Double], _ t: Double) -> [Double] {
        var out: [Double] = []
        for i in 0..<min(a.count, b.count) {
            out.append(a[i] * (1 - t) + b[i] * t)
        }
        return out
    }

    private static func luminance(_ rgb: [Double]) -> Double {
        let weights: [Double] = [0.2126, 0.7152, 0.0722]
        var sum: Double = 0
        for i in 0..<min(3, rgb.count) {
            let v = rgb[i] / 255
            let linear = v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            sum += linear * weights[i]
        }
        return sum
    }

    /// 時刻つきの予定の点の色。カレンダーの色を、地の上でも見分けられる濃さにする
    private func dotColor(_ hex: String) -> WColor {
        let base = WK.rgbOf(hex)
        let whiteRGB: [Double] = [255, 255, 255]
        let blackRGB: [Double] = [0, 0, 0]
        if look.styled {
            var mark = base
            var i = 0
            while i < 30 && WeekCalendarBuilder.luminance(mark) < 0.1 {
                mark = WeekCalendarBuilder.mix(mark, whiteRGB, 0.06)
                i += 1
            }
            i = 0
            while i < 40 && 1.05 / (WeekCalendarBuilder.luminance(mark) + 0.05) < 4 {
                mark = WeekCalendarBuilder.mix(mark, blackRGB, 0.05)
                i += 1
            }
            // 暗い背景では明るくして見分けやすくする
            var glow = base
            i = 0
            while i < 40 && WeekCalendarBuilder.luminance(glow) < 0.36 {
                glow = WeekCalendarBuilder.mix(glow, whiteRGB, 0.05)
                i += 1
            }
            let dim = WK.hexOf(mark)
            let lit = WK.hexOf(glow)
            return WColor(look.deepLight ? lit : dim, look.deepDark ? lit : dim)
        }
        // 白地でも見える濃さにする
        var line = base
        var t: Double = 0
        while t <= 1 && 1.05 / (WeekCalendarBuilder.luminance(line) + 0.05) < 2 {
            line = WeekCalendarBuilder.mix(base, blackRGB, t)
            t += 0.05
        }
        return WColor(WK.hexOf(line), WK.hexOf(base))
    }

    /// 色の帯の上に書く文字の色。アプリで選んであればその色、なければ明るい色の上は黒・それ以外は白
    private func inkFor(_ e: WEvent) -> WColor {
        if let choice = env.settings.inks[e.calendar.identifier] {
            if choice == .light { return WColor("#ffffff") }
            if choice == .dark { return WColor("#1c1c1e") }
        }
        return WColor(WK.brightness(e.hex) > 165 ? "#1c1c1e" : "#ffffff")
    }

    // MARK: 文字の幅

    /// 文字ごとの幅(文字の大きさの何倍か)。英字は M と i で大きく違うので分けて見積もる
    private static let CHAR_WIDTHS: [Character: Double] = [
        "W": 1.02, "M": 0.92, "@": 0.98, "%": 0.9, "m": 0.9, "w": 0.82, "I": 0.3, "J": 0.6, "L": 0.62, "E": 0.64, "F": 0.62,
        "i": 0.29, "j": 0.29, "l": 0.29, "f": 0.39, "t": 0.4, "r": 0.42, "1": 0.52,
        " ": 0.26, ".": 0.31, ",": 0.31, ":": 0.31, ";": 0.31, "'": 0.3, "!": 0.33, "|": 0.3, "(": 0.4, ")": 0.4, "[": 0.4, "]": 0.4, "-": 0.47, "/": 0.4,
    ]

    private static func charWidth(_ u: Unicode.Scalar) -> Double {
        if let w = CHAR_WIDTHS[Character(u)] {
            return w
        }
        let code = u.value
        // 半角カナ
        if code >= 0xff61 && code <= 0xff9f { return 0.55 }
        // かな
        if code >= 0x3041 && code <= 0x30ff { return 0.96 }
        // 絵文字など
        if code > 0xffff { return 1.3 }
        // 漢字・全角記号
        if code >= 0x2e80 { return 1 }
        if code >= 0x41 && code <= 0x5a { return 0.74 }
        return (code >= 0x30 && code <= 0x39) ? 0.65 : 0.61
    }

    private func widthOf(_ text: String, _ size: Double) -> Double {
        var sum: Double = 0
        for u in text.unicodeScalars {
            sum += size * WeekCalendarBuilder.charWidth(u)
        }
        return sum
    }

    /// 「…」で場所を取らないよう、入る分だけに切る
    private func fit(_ text: String, _ width: Double, _ size: Double) -> String {
        var used: Double = 0
        var out = String.UnicodeScalarView()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for u in trimmed.unicodeScalars {
            used += size * WeekCalendarBuilder.charWidth(u)
            if used > width + 0.01 { break }
            out.append(u)
        }
        return String(out)
    }

    // MARK: 部品

    private func centered(_ parent: WNode, _ width: Double, _ height: Double) -> WNode {
        let s = parent.addStack()
        s.layoutHorizontally()
        s.centerAlignContent()
        s.size = WSize(width, height)
        return s
    }

    /// 1 行の文字。shrink = 入りきらないときに縮めてよい割合(1 = 縮めない)
    private func addLabel(_ parent: WNode, _ text: String, _ font: WFont, _ color: WColor, _ shrink: Double = 0.8) {
        let t = parent.addText(text)
        t.font = font
        t.textColor = color
        t.lineLimit = 1
        t.minimumScaleFactor = shrink
    }

    /// 残りの幅を埋めて左にそろえる。長さを決めない余白は 8pt 以上を取るので、余裕があるときだけ使う
    private func fillRight(_ stack: WNode, _ rest: Double) {
        if rest >= 9 {
            stack.addSpacer()
        } else {
            stack.addSpacer(max(0, rest))
        }
    }

    /// 幅を決めた枠に予定名を入れる。枠の幅は変わらないので、左にあるマークや時刻は動かない
    private func addTitle(_ chip: WNode, _ title: String, _ width: Double, _ height: Double, _ size: Double, _ font: WFont, _ color: WColor) {
        let text = fit(title, width, size)
        let cell = chip.addStack()
        cell.layoutHorizontally()
        cell.centerAlignContent()
        cell.size = WSize(width, height)
        addLabel(cell, text, font, color)
        fillRight(cell, width - widthOf(text, size))
    }

    /// その日まる 1 日かかる予定か(終日の予定と、日をまたぐ予定の途中の日)
    private func isWhole(_ e: WEvent, _ day: Date) -> Bool {
        e.isAllDay || (e.startDate <= day && e.endDate >= D.addDays(day, 1))
    }

    /// その日に始まる、終日でない予定だけに時刻を付ける
    private func styleOf(_ e: WEvent, _ day: Date) -> String {
        (isWhole(e, day) || e.startDate < day) ? "off" : options.time
    }

    private func heightOf(_ e: WEvent, _ day: Date) -> Double {
        if styleOf(e, day) == "C" {
            return ((sizes.text + timeSize) * 1.2).rounded(.up) + 3
        }
        return sizes.chip
    }

    /// その日の予定(終日 → 始まりの早い順)
    private func eventsOn(_ events: [WEvent], _ day: Date) -> [WEvent] {
        let next = D.addDays(day, 1)
        let list = events.filter { e in
            (e.startDate >= day && e.startDate < next) || (e.startDate < day && e.endDate > day)
        }
        return list.sorted { p, q in
            let a = isWhole(p, day)
            let b = isWhole(q, day)
            if a != b { return a }
            return p.startDate < q.startDate
        }
    }

    /// 高さ room に入る分だけ選ぶ。入りきらないときは「+3」の行の分を空ける
    private func pickEvents(_ list: [WEvent], _ day: Date, _ room: Double, _ gap: Double) -> [WEvent] {
        let take: (Double) -> Int = { start in
            var space = start
            var n = 0
            while n < list.count && space >= self.heightOf(list[n], day) + gap {
                space -= self.heightOf(list[n], day) + gap
                n += 1
            }
            return n
        }
        let all = take(room)
        let count = all == list.count ? all : take(room - sizes.chip)
        return Array(list.prefix(count))
    }

    private func timeOf(_ d: Date) -> String {
        WK.clock(d)
    }

    private func addEvent(_ parent: WNode, _ e: WEvent, _ day: Date, _ width: Double) {
        let style = styleOf(e, day)
        let height = heightOf(e, day)
        let size = sizes.text
        let bold = WFont.boldSystemFont(size)
        let title = e.title.isEmpty ? "(無題)" : e.title

        let chip = parent.addStack()
        chip.layoutHorizontally()
        chip.centerAlignContent()
        chip.size = WSize(width, height)

        if isWhole(e, day) {
            // 終日: カレンダーの色で塗り、文字は白か黒(アプリで選んだ色)
            chip.backgroundColor = WColor(e.hex)
            chip.cornerRadius = 3
            chip.addSpacer(2)
            addTitle(chip, title, width - 2, height, size, bold, inkFor(e))
            return
        }
        // 時刻つき: 色の点と文字(アプリの月表示と同じ)。設定で選んだときだけ、半透明の板を敷く
        if let plate = look.plate {
            chip.backgroundColor = plate
            chip.cornerRadius = 3
        }
        let dot = (size * 6.5).rounded() / 10
        chip.spacing = 1.5
        addLabel(chip, "●", WFont.systemFont(dot), dotColor(e.hex), 1)
        var room = width - dot - 3
        if style == "C" {
            // 2 行: 上に時刻、下に予定名
            let cell = chip.addStack()
            cell.layoutHorizontally()
            cell.centerAlignContent()
            cell.size = WSize(room, height)
            let lines = cell.addStack()
            lines.layoutVertically()
            let timeText = timeOf(e.startDate)
            addLabel(lines, timeText, WFont.systemFont(timeSize), GRAY)
            let name = fit(title, room, size)
            addLabel(lines, name, bold, INK)
            fillRight(cell, room - max(widthOf(name, size), widthOf(timeText, timeSize)))
            return
        }
        // 時刻を出す設定のときは、点のあとに時刻(「時だけ」は数字だけ)を書く
        var time = ""
        if style == "B" {
            time = timeOf(e.startDate)
        } else if style == "D" {
            time = String(Int(D.hours(e.startDate).rounded(.down)))
        }
        if !time.isEmpty {
            let small = min(timeSize, (width * 0.5) / 3.1)
            let w = widthOf(time, small).rounded(.up) + 2
            addLabel(centered(chip, w, height), time, WFont.systemFont(small), GRAY, 1)
            room -= w + 1.5
        }
        addTitle(chip, title, room, height, size, bold, INK)
    }

    private func addMore(_ parent: WNode, _ count: Int, _ width: Double) {
        overflow += count
        let more = centered(parent, width, sizes.chip).addText("+" + String(count))
        more.font = WFont.boldSystemFont(sizes.text)
        more.textColor = GRAY
    }

    /// 日付。今日は青い丸、月が替わる日(1 日)は「1/1」のように書いた札
    private func addDateCircle(_ parent: WNode, _ d: Date, _ colW: Double, _ holiday: Bool) {
        let isToday = d == env.today
        let p = D.parts(d)
        let first = p.d == 1
        let size = first ? min(sizes.date, 11) : (look.photo ? min(sizes.date + 1, 14) : sizes.date)
        let text = first ? String(p.m) + "/1" : String(p.d)
        let w: Double = first ? min(colW - 2, widthOf(text, size).rounded(.up) + 9) : 18
        let circle = centered(centered(parent, colW, 18), w, 18)
        if isToday {
            circle.backgroundColor = look.accent
            circle.cornerRadius = 9
        } else if first {
            circle.backgroundColor = INK
            circle.cornerRadius = 9
        }
        let wd = D.weekday(d)
        let color: WColor
        if isToday {
            color = look.onAccent
        } else if first {
            color = look.onInk ?? (look.styled ? look.onAccent : (look.ground ?? WColor("#ffffff", WK.DARK_BG_LARGE)))
        } else if wd == 0 || holiday {
            color = look.sunday
        } else if wd == 6 {
            color = look.saturday
        } else {
            color = INK
        }
        addLabel(circle, text, (isToday || first || look.photo) ? WFont.boldSystemFont(size) : WFont.systemFont(size), color)
    }

    // MARK: 組み立て

    /// 色の背景: 1 日を 1 列にまとめる
    private func buildStyledWeek(_ body: WNode, _ events: [WEvent], _ colW: Double, _ nameH: Double, _ height: Double) {
        let colH = height - 8
        let room = colH - 27 - nameH
        let gap: Double = options.time == "C" ? 2 : 1
        let grid = body.addStack()
        grid.layoutHorizontally()
        grid.topAlignContent()
        for d in days {
            let isToday = d == env.today
            let col = grid.addStack()
            col.layoutVertically()
            col.size = WSize(colW, colH)
            col.addSpacer(3 + 1)
            // 写真の上では、曜日も太字で少し大きく。今日の曜日は青
            let week = sizes.week + (look.photo ? 1 : 0)
            let nameFont: WFont = (isToday || look.photo) ? WFont.boldSystemFont(week) : WFont.systemFont(week)
            var nameColor: WColor = isToday ? INK : GRAY
            if look.photo {
                nameColor = isToday ? (look.todayName ?? INK) : INK
            }
            addLabel(centered(col, colW, nameH), WK.DAY_NAMES[D.weekday(d)], nameFont, nameColor)
            col.addSpacer(2)
            let list = eventsOn(events, d)
            addDateCircle(col, d, colW, list.contains { WK.isHoliday($0.calendar) })
            col.addSpacer(3)

            let shown = pickEvents(list, d, room, gap)
            var rest = room
            for e in shown {
                let h = heightOf(e, d) + gap
                addEvent(centered(col, colW, h), e, d, colW - 3)
                rest -= h
            }
            if list.count > shown.count {
                addMore(col, list.count - shown.count, colW)
                rest -= sizes.chip
            }
            // 残りを決まった長さで埋めて上にそろえる
            col.addSpacer(max(0, rest))
        }
    }

    func build() -> WNode {
        let w = WNode.listWidget()
        if look.styled, let top = look.top, let bottom = look.bottom {
            w.backgroundGradient = [top, bottom]
            w.backgroundColor = top
        } else {
            w.backgroundColor = look.ground ?? WColor("#ffffff", WK.DARK_BG_LARGE)
        }
        // 押すと、アプリを週の表示で開く
        w.url = env.appURL(view: "week")

        let weekStart = START
        let events = env.between(weekStart, D.addDays(weekStart, 7))

        w.setPadding(look.styled ? 4 : 8, 0, look.styled ? 0 : 5, 0)
        // 両側に同じ余白を入れて中央に置く
        let outer = w.addStack()
        outer.layoutHorizontally()
        outer.addSpacer()
        let body = outer.addStack()
        body.layoutVertically()
        outer.addSpacer()

        let colW = ((env.width - SIDE_MARGIN * 2) / 7).rounded(.down)
        let nameH = sizes.week + 3
        let height = env.height
        if look.styled {
            // 上下の余白まで使うので、上下とも伸びる余白は入れない
            buildStyledWeek(body, events, colW, nameH, height)
            return w
        }
        let names = body.addStack()
        names.layoutHorizontally()
        for d in days {
            let t = centered(names, colW, nameH).addText(WK.DAY_NAMES[D.weekday(d)])
            t.font = WFont.systemFont(sizes.week)
            t.textColor = GRAY
        }
        body.addSpacer(2)
        let line = body.addStack()
        line.size = WSize(colW * 7, 0.5)
        line.backgroundColor = look.line

        let grid = body.addStack()
        grid.layoutHorizontally()
        grid.topAlignContent()
        // 残りの高さに入る行数だけ表示する
        let room = height - 43.5 - nameH
        let colH = 3 + 1 + 18 + 2 + room
        let gap: Double = options.time == "C" ? 2 : 1
        for d in days {
            let col = grid.addStack()
            col.layoutVertically()
            col.size = WSize(colW, colH)
            col.addSpacer(3 + 1)
            let list = eventsOn(events, d)
            addDateCircle(col, d, colW, list.contains { WK.isHoliday($0.calendar) })
            col.addSpacer(2)

            let shown = pickEvents(list, d, room, gap)
            var rest = room
            for e in shown {
                let h = heightOf(e, d) + gap
                addEvent(centered(col, colW, h), e, d, colW - 2)
                rest -= h
            }
            if list.count > shown.count {
                addMore(col, list.count - shown.count, colW)
                rest -= sizes.chip
            }
            // 残りを決まった長さで埋めて上にそろえる
            col.addSpacer(max(0, rest))
        }
        w.addSpacer()
        return w
    }
}
