import SwiftUI
import UIKit
import WidgetKit

// ウィジェット 1 つの中身の組み立て。
// ホーム画面のウィジェットと、アプリの設定画面に出す見本の両方で、同じものを使う。

/// ウィジェットの背景。1 色か、上から下へ色を変えて塗る。写真があれば、その上に写真と、写真を暗く(明るく)する色を重ねる
struct WidgetBackground: View {
    let top: UIColor
    let bottom: UIColor
    let photo: UIImage?
    let shade: UIColor?

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(uiColor: top), Color(uiColor: bottom)], startPoint: .top, endPoint: .bottom)
            if let picture = photo {
                // 写真は、形を変えずにウィジェットいっぱいに広げ、はみ出す分は切る
                Color.clear
                    .overlay {
                        Image(uiImage: picture)
                            .resizable()
                            .widgetAccentedRenderingMode(.fullColor)
                            .aspectRatio(contentMode: .fill)
                    }
                    .clipped()
                Color(uiColor: shade ?? UIColor.clear)
            }
        }
    }
}

/// 背景の上と下の色
struct DuoFaceColors {
    let top: UIColor
    let bottom: UIColor
}

enum DuoRender {
    /// 文字の大きさの設定を、このウィジェットで使える形に直す。
    /// 「自動」は月カレンダーだけ、「数字で指定」は週カレンダー・月カレンダー・2 週間カレンダーだけ。使えないときは「標準」
    static func sizeName(_ prefs: WidgetPrefs, _ kind: DuoWidgetKind) -> String {
        if prefs.size == WidgetPrefs.auto {
            return kind.hasAutoSize ? WidgetPrefs.auto : "標準"
        }
        if prefs.size == WidgetPrefs.custom {
            return kind.hasPoints ? WidgetPrefs.custom : "標準"
        }
        return prefs.size
    }

    /// ウィジェットの中身を組み立てる。
    /// prefs = 使う設定。photoScope = 背景の写真の名前(ウィジェットごとの写真なら種類の名前、一括設定なら "all")
    static func root(entry: DuoEntry, kind: DuoWidgetKind, prefs: WidgetPrefs, photoScope: String, dark: Bool, scale: Double) -> WNode {
        let width = Double(entry.size.width)
        let height = Double(entry.size.height)
        // 背景。写真を選んでいても、写真が無いとき(まだ選んでいない、共有の置き場所を使えない)は標準にする
        var background = prefs.background
        var photo: UIImage? = nil
        if background == WidgetPrefs.photo {
            photo = WK.loadPhoto(scope: photoScope, width: width, height: height)
            if photo == nil {
                background = WidgetPrefs.standard
            }
        }
        let photoWhite = prefs.photoInk != "black"
        let photoText = Double(max(40, min(100, prefs.photoText))) / 100
        WK.usePalette(background, photoWhite: photoWhite, photoText: photoText)

        let env = WEnv(entry: entry, dark: dark, scale: scale, prefs: prefs, background: background)
        if !entry.canRead {
            return WK.message("カレンダーを読めません。\nDuoカレンダーを開いて、カレンダーへのアクセスを許可してください。", url: env.appURL())
        }
        let root = build(env, kind)
        if let picture = photo {
            root.backgroundPhoto = picture
            let strength = CGFloat(max(0, min(80, prefs.photoShade))) / 100
            root.backgroundShade = photoWhite ? UIColor(white: 0, alpha: strength) : UIColor(white: 1, alpha: strength)
        } else if !kind.hasSize {
            // 色を決めるだけで、大きさや開始時刻の設定を持たないウィジェット
            root.backgroundGradient = [WK.BG, WK.BG_BOTTOM]
        }
        return root
    }

    /// 背景の色。組み立てた直後に呼ぶ(そのウィジェットの配色が入っている間に)
    static func colors(_ root: WNode, dark: Bool) -> DuoFaceColors {
        let background: UIColor = (root.backgroundColor ?? WK.BG).ui(dark)
        // 背景は 1 色か、上から下へ色を変えて塗る
        let top: UIColor = root.backgroundGradient.first?.ui(dark) ?? background
        let bottom: UIColor = root.backgroundGradient.last?.ui(dark) ?? background
        return DuoFaceColors(top: top, bottom: bottom)
    }

    /// アプリの設定画面で決めた内容を、それぞれのウィジェットの組み立てに渡す
    static func build(_ env: WEnv, _ kind: DuoWidgetKind) -> WNode {
        let prefs = env.prefs
        switch kind {
        case .todaySmall:
            return TodayBuilder(env: env, wide: false).build()
        case .todayMonth:
            return TodayBuilder(env: env, wide: true).build()
        case .nextWeek:
            return NextWeekBuilder(env: env).build()
        case .timetable:
            return TimetableBuilder(env: env, wrap: false).build()
        case .timetableTitles:
            return TimetableBuilder(env: env, wrap: true).build()
        case .weekCalendar:
            var o = WeekCalendarBuilder.Options()
            o.size = sizeName(prefs, kind)
            o.points = max(6, min(kind.maxPoints, prefs.points))
            o.photoText = env.photoText
            o.time = prefs.time
            o.background = env.background
            o.plate = prefs.plate
            o.photoWhite = env.photoWhite
            return WeekCalendarBuilder(env: env, options: o).build()
        case .monthXL:
            var o = MonthXLBuilder.Options()
            o.size = sizeName(prefs, kind)
            o.points = max(6, min(kind.maxPoints, prefs.points))
            o.photoText = env.photoText
            o.range = prefs.monthRange
            o.align = prefs.monthAlign
            o.time = prefs.time
            o.background = env.background
            o.photoWhite = env.photoWhite
            return MonthXLBuilder(env: env, options: o).build()
        case .weekTimetableXL:
            var o = WeekTimetableXLBuilder.Options()
            o.range = prefs.weekRange
            o.hours = prefs.hours
            o.size = sizeName(prefs, kind)
            o.photoText = env.photoText
            o.background = env.background
            o.photoWhite = env.photoWhite
            return WeekTimetableXLBuilder(env: env, options: o).build()
        case .twoWeeksTodayXL:
            var o = TwoWeeksTodayXLBuilder.Options()
            o.ahead = prefs.ahead
            o.hours = prefs.hours
            o.size = sizeName(prefs, kind)
            o.photoText = env.photoText
            o.background = env.background
            o.photoWhite = env.photoWhite
            return TwoWeeksTodayXLBuilder(env: env, options: o).build()
        case .twoWeeksXL:
            var o = TwoWeeksXLBuilder.Options()
            o.layout = prefs.twoWeekLayout
            o.place = prefs.twoWeekPlace
            o.size = sizeName(prefs, kind)
            o.points = max(6, min(kind.maxPoints, prefs.points))
            o.photoText = env.photoText
            o.background = env.background
            o.photoWhite = env.photoWhite
            return TwoWeeksXLBuilder(env: env, options: o).build()
        }
    }
}

/// 中身と背景を重ねたもの。アプリの中で見本として出すときに使う(ホーム画面では、背景は iOS に渡す)
struct DuoWidgetFace: View {
    let root: WNode
    let colors: DuoFaceColors

    var body: some View {
        ZStack {
            WidgetBackground(top: colors.top, bottom: colors.bottom, photo: root.backgroundPhoto, shade: root.backgroundShade)
            ListWidgetView(root: root)
        }
    }
}
