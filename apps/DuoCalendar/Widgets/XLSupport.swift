import SwiftUI
import UIKit
import WidgetKit

// 特大のウィジェット(月カレンダー・2 週間カレンダー・2 週間と今日)で共通に使う道具。

/// 特大のウィジェットを置ける大きさ。
/// iPhone の「特大」(4×6。1 ページをほぼ埋める縦長)は iOS 27 からで、iOS 27 の開発キットでビルドしたときだけ使える
var duoExtraLargeFamilies: [WidgetFamily] {
    #if compiler(>=6.4)
    if #available(iOS 27.0, *) {
        return [.systemExtraLargePortrait, .systemLarge]
    }
    #endif
    return [.systemLarge]
}

enum XL {
    // MARK: 文字の幅の見積もり

    /// 文字ごとの幅(文字の大きさの何倍か)。英字は M と i で大きく違うので分けて見積もる
    static let CHAR_WIDTHS: [Character: Double] = [
        "W": 1.02, "M": 0.92, "@": 0.98, "%": 0.9, "m": 0.9, "w": 0.82, "I": 0.3, "J": 0.6, "L": 0.62, "E": 0.64, "F": 0.62,
        "i": 0.29, "j": 0.29, "l": 0.29, "f": 0.39, "t": 0.4, "r": 0.42, "1": 0.56,
        " ": 0.26, ".": 0.31, ",": 0.31, ":": 0.31, ";": 0.31, "'": 0.3, "!": 0.33, "|": 0.3, "(": 0.4, ")": 0.4, "[": 0.4, "]": 0.4, "-": 0.47, "/": 0.4,
    ]

    static func charWidth(_ u: Unicode.Scalar) -> Double {
        if let w = CHAR_WIDTHS[Character(u)] {
            return w
        }
        let code = u.value
        // 半角カナ
        if code >= 0xff61 && code <= 0xff9f { return 0.55 }
        // かな
        if code >= 0x3041 && code <= 0x30ff { return 0.94 }
        // 絵文字など
        if code > 0xffff { return 1.3 }
        // 漢字・全角記号
        if code >= 0x2e80 { return 1 }
        if code >= 0x41 && code <= 0x5a { return 0.78 }
        return (code >= 0x30 && code <= 0x39) ? 0.69 : 0.64
    }

    static let EMOJI_WIDTH: Double = 1.25

    /// 絵文字か(色のついた絵として出る文字)
    static func isEmoji(_ ch: Character) -> Bool {
        let scalars = ch.unicodeScalars
        for u in scalars {
            if u.properties.isEmojiPresentation { return true }
            if u.value == 0x20E3 { return true }
        }
        if let first = scalars.first, first.properties.isEmoji {
            for u in scalars where u.value == 0xFE0F {
                return true
            }
        }
        return false
    }

    static func partWidth(_ ch: Character) -> Double {
        if isEmoji(ch) {
            return EMOJI_WIDTH
        }
        var sum: Double = 0
        for u in ch.unicodeScalars {
            sum += charWidth(u)
        }
        return sum
    }

    static func widthOf(_ text: String, _ size: Double) -> Double {
        var sum: Double = 0
        for ch in text {
            sum += size * partWidth(ch)
        }
        return sum
    }

    /// 「…」で場所を取らないよう、入る分だけに切る
    static func fit(_ text: String, _ width: Double, _ size: Double) -> String {
        var used: Double = 0
        var out = ""
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for ch in trimmed {
            used += size * partWidth(ch)
            if used > width + 0.01 { break }
            out.append(ch)
        }
        return out
    }

    /// 幅に合わせて折り返す。maxLines を超える分は切る
    static func wrapLines(_ str: String, _ width: Double, _ size: Double, _ maxLines: Int) -> [String] {
        var lines: [String] = []
        var line = ""
        var used: Double = 0
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        for ch in trimmed {
            let w = size * partWidth(ch)
            if !line.isEmpty && used + w > width + 0.01 {
                lines.append(line)
                if lines.count >= maxLines {
                    return lines
                }
                line = ""
                used = 0
                if ch == " " { continue }
            }
            line.append(ch)
            used += w
        }
        if !line.isEmpty {
            lines.append(line)
        }
        return lines
    }

    // MARK: 色

    static func mix(_ a: [Double], _ b: [Double], _ t: Double) -> [Double] {
        var out: [Double] = []
        for i in 0..<min(a.count, b.count) {
            out.append(a[i] * (1 - t) + b[i] * t)
        }
        return out
    }

    static func luminance(_ rgb: [Double]) -> Double {
        let weights: [Double] = [0.2126, 0.7152, 0.0722]
        var sum: Double = 0
        for i in 0..<min(3, rgb.count) {
            let v = rgb[i] / 255
            let linear = v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            sum += linear * weights[i]
        }
        return sum
    }

    /// 今日の目印の色(色の背景のとき)。明るい背景でも暗い背景でも見える濃さ
    static let ACCENTS: [String: String] = [
        "ピンク": "#d04a74", "ティファニーブルー系": "#14918a", "ラベンダー": "#7a62c9",
        "ネイビー": "#ffd074", "アプリコット": "#cc6022", "セージグリーン": "#4a8f45",
    ]

    /// 色の帯の上に書く文字の色("#rrggbb")。アプリで選んであればその色、なければ明るい色の上は黒・それ以外は白
    static func inkFor(_ e: WEvent, _ settings: AppSettings) -> String {
        if let choice = settings.inks[e.calendar.identifier] {
            if choice == .light { return "#ffffff" }
            if choice == .dark { return "#1c1c1e" }
        }
        return WK.brightness(e.hex) > 165 ? "#1c1c1e" : "#ffffff"
    }

    // MARK: 予定

    /// その日の予定(終日 → 始まりの早い順)
    static func eventsOn(_ events: [WEvent], _ day: Date) -> [WEvent] {
        let next = D.addDays(day, 1)
        let list = events.filter { e in
            (e.startDate >= day && e.startDate < next) || (e.startDate < day && e.endDate > day)
        }
        return list.sorted { p, q in
            if p.isAllDay != q.isAllDay { return p.isAllDay }
            return p.startDate < q.startDate
        }
    }

    static func timeOf(_ d: Date) -> String {
        WK.clock(d)
    }

    /// 「9:30」。ちょうどの時刻は「9」
    static func shortTime(_ d: Date) -> String {
        let c = D.cal.dateComponents([.hour, .minute], from: d)
        if (c.minute ?? 0) != 0 {
            return timeOf(d)
        }
        return String(c.hour ?? 0)
    }

    static func hourOf(_ d: Date) -> Int {
        D.cal.component(.hour, from: d)
    }

    // MARK: 絵に描く道具

    /// 角の丸い四角を塗る
    static func drawBox(_ c: DrawContext, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ radius: Double, _ color: UIColor) {
        c.addRoundedRect(WRect(x, y, w, h), radius)
        c.setFillColor(color)
        c.fillPath()
    }

    /// 高さ h の帯の中央に 1 行で書く。align = 0 左寄せ・1 まんなか・2 右寄せ。横は折り返さないよう広めに取る
    static func drawText(_ c: DrawContext, _ text: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ bold: Bool, _ size: Double, _ color: UIColor, _ align: Int = 0) {
        c.setFont(bold ? WFont.boldSystemFont(size) : WFont.systemFont(size))
        c.setTextColor(color)
        var before: Double = 0
        var after: Double = 40
        if align == 1 {
            c.setTextAlignedCenter()
            before = 12
            after = 12
        } else if align == 2 {
            c.setTextAlignedRight()
            before = 30
            after = 0
        } else {
            c.setTextAlignedLeft()
        }
        let lineH = size * 1.2
        c.drawTextInRect(text, WRect(x - before, y + (h - lineH) / 2, w + before + after, lineH + 4))
    }

    /// 高さ h の帯の中央に 1 行で書く。横は折り返さないよう広めに取る
    static func drawLine(_ c: DrawContext, _ text: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ bold: Bool, _ size: Double, _ color: UIColor, center: Bool = false) {
        c.setFont(bold ? WFont.boldSystemFont(size) : WFont.systemFont(size))
        c.setTextColor(color)
        if center {
            c.setTextAlignedCenter()
        } else {
            c.setTextAlignedLeft()
        }
        let extra: Double = center ? 10 : 0
        let lineH = size * 1.2
        c.drawTextInRect(text, WRect(x - extra, y + (h - lineH) / 2, w + (center ? extra * 2 : 40), lineH + 4))
    }
}

/// 特大のウィジェットの、背景に合わせた色
struct XLLook {
    var groundTop: WColor
    var groundBottom: WColor
    var ink: WColor
    var accent: String
    /// 目印の色の文字(accent は白い文字を載せる面の色なので、ダークの地に文字として書くと暗い)
    var accentText: String
    var onAccent: String
    var sunday: String
    var saturday: String
    /// 写真の背景か。photoWhite = そのとき文字が白か
    var photo: Bool = false
    var photoWhite: Bool = true
    /// 2 週間カレンダーの、日ごとの札の上に書く色(今日・日曜・土曜)。札の明るさが背景と違うときだけ入る
    var cardTones: [String]? = nil

    static func make(_ background: String, dark: Bool, photoWhite: Bool = true, photoText: Double = 1) -> XLLook {
        if background == WidgetPrefs.photo {
            // 写真の上: 文字は白か黒のどちらか(ライト・ダークで変えない)。今日の目印は文字の色
            let inkHex = photoWhite ? "#ffffff" : "#1c1c1e"
            return XLLook(
                groundTop: WColor("#000000"),
                groundBottom: WColor("#000000"),
                ink: WColor(inkHex, alpha: max(0.4, min(1, photoText))),
                accent: inkHex,
                accentText: inkHex,
                onAccent: photoWhite ? "#1c1c1e" : "#ffffff",
                sunday: photoWhite ? "#ffb3b8" : "#a3122a",
                saturday: photoWhite ? "#bcd0ff" : "#1b3a94",
                photo: true,
                photoWhite: photoWhite)
        }
        if let theme = WeekCalendarBuilder.theme(background) {
            let deep = theme.deep
            // 文字の色は、ライトとダークでそれぞれの地に合わせたもの
            let tones = dark ? theme.dark : theme.light
            var made = XLLook(
                groundTop: WColor(theme.light[0], theme.dark[0]),
                groundBottom: WColor(theme.light[1], theme.dark[1]),
                ink: WColor(theme.light[2], theme.dark[2]),
                accent: XL.ACCENTS[background] ?? "#1f6fd6",
                accentText: tones[3],
                onAccent: deep ? "#1c2950" : "#ffffff",
                sunday: tones[4],
                saturday: tones[5])
            if let light = theme.inkIsLight, light != (dark || deep) {
                made.cardTones = Array((light ? theme.dark : theme.light)[3...5])
            }
            return made
        }
        // 今日の目印は、アプリと同じ青
        return XLLook(
            groundTop: WColor("#ffffff", WK.DARK_BG_LARGE),
            groundBottom: WColor("#ffffff", WK.DARK_BG_LARGE),
            ink: WColor("#1c1c1e", "#ffffff"),
            accent: "#1f6fd6",
            accentText: dark ? "#8fb6ff" : "#1f6fd6",
            onAccent: "#ffffff",
            sunday: dark ? "#ff7177" : "#d2333a",
            saturday: dark ? "#8ea8ff" : "#2f5bd0")
    }
}
