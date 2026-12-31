import SwiftUI
import UIKit
import WidgetKit

// ホーム画面のウィジェットの一覧と、その出し方。

/// どのウィジェットか
enum DuoWidgetKind {
    case todaySmall
    case todayMonth
    case nextWeek
    case timetable
    case timetableTitles
    case weekCalendar
    case monthXL
    case weekTimetableXL
    case twoWeeksTodayXL
    case twoWeeksXL
}

/// ウィジェット 1 つを画面に出す
struct DuoWidgetView: View {
    let entry: DuoEntry
    let kind: DuoWidgetKind

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let root = makeRoot()
        let isDark = scheme == .dark
        let background: UIColor = (root.backgroundColor ?? WK.BG).ui(isDark)
        // 背景は 1 色か、上から下へ色を変えて塗る
        let top: UIColor = root.backgroundGradient.first?.ui(isDark) ?? background
        let bottom: UIColor = root.backgroundGradient.last?.ui(isDark) ?? background
        ListWidgetView(root: root)
            .widgetURL(root.url)
            .containerBackground(for: .widget) {
                LinearGradient(colors: [Color(uiColor: top), Color(uiColor: bottom)], startPoint: .top, endPoint: .bottom)
            }
    }

    private func makeRoot() -> WNode {
        let env = WEnv(entry: entry, dark: scheme == .dark, scale: Double(displayScale))
        if !entry.canRead {
            return WK.message("カレンダーを読めません。\nDuoカレンダーを開いて、カレンダーへのアクセスを許可してください。", url: env.appURL())
        }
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
            return WeekCalendarBuilder(env: env, options: WeekCalendarBuilder.Options()).build()
        case .monthXL:
            return MonthXLBuilder(env: env, options: MonthXLBuilder.Options()).build()
        case .weekTimetableXL:
            return WeekTimetableXLBuilder(env: env, options: WeekTimetableXLBuilder.Options()).build()
        case .twoWeeksTodayXL:
            return TwoWeeksTodayXLBuilder(env: env, options: TwoWeeksTodayXLBuilder.Options()).build()
        case .twoWeeksXL:
            return TwoWeeksXLBuilder(env: env, options: TwoWeeksXLBuilder.Options()).build()
        }
    }
}

// MARK: - ウィジェットの定義

struct TodaySmallWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DuoTodaySmall", provider: DuoProvider()) { entry in
            DuoWidgetView(entry: entry, kind: .todaySmall)
        }
        .configurationDisplayName("今日の予定")
        .description("今日の予定を、1日の帯と一覧で出します。")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

struct TodayMonthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DuoTodayMonth", provider: DuoProvider()) { entry in
            DuoWidgetView(entry: entry, kind: .todayMonth)
        }
        .configurationDisplayName("今日と今月")
        .description("左に今日の予定、右に今月のカレンダーを出します。予定のある日には点が付きます。")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

struct NextWeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DuoNextWeek", provider: DuoProvider()) { entry in
            DuoWidgetView(entry: entry, kind: .nextWeek)
        }
        .configurationDisplayName("これから1週間")
        .description("今日から7日ぶんの予定を、日ごとに並べて出します。")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

struct TimetableWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DuoTimetable", provider: DuoProvider()) { entry in
            DuoWidgetView(entry: entry, kind: .timetable)
        }
        .configurationDisplayName("今日の時間割")
        .description("今日の予定を1件1行で並べます。色のカプセルの長さが、予定の長さです。")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

struct TimetableTitlesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DuoTimetableTitles", provider: DuoProvider()) { entry in
            DuoWidgetView(entry: entry, kind: .timetableTitles)
        }
        .configurationDisplayName("今日の時間割・件名表示")
        .description("今日の時間割で、長い予定名を余白がある間は折り返して全部出します。")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

struct WeekCalendarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DuoWeekCalendar", provider: DuoProvider()) { entry in
            DuoWidgetView(entry: entry, kind: .weekCalendar)
        }
        .configurationDisplayName("週カレンダー")
        .description("今日から7日間の予定を、1日1列で出します。")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

struct MonthXLWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DuoMonthXL", provider: DuoProvider(step: 1800)) { entry in
            DuoWidgetView(entry: entry, kind: .monthXL)
        }
        .configurationDisplayName("月カレンダー")
        .description("今週から4週間ぶんの予定を、まとめて出します。日付を押すと、その日を開きます。")
        .supportedFamilies(duoExtraLargeFamilies)
        .contentMarginsDisabled()
    }
}

struct WeekTimetableXLWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DuoWeekTimetableXL", provider: DuoProvider(step: 900)) { entry in
            DuoWidgetView(entry: entry, kind: .weekTimetableXL)
        }
        .configurationDisplayName("週の時間割")
        .description("横が曜日、縦が時刻の時間割です。終日の予定は上の帯に並びます。")
        .supportedFamilies(duoExtraLargeFamilies)
        .contentMarginsDisabled()
    }
}

struct TwoWeeksTodayXLWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DuoTwoWeeksTodayXL", provider: DuoProvider(step: 900)) { entry in
            DuoWidgetView(entry: entry, kind: .twoWeeksTodayXL)
        }
        .configurationDisplayName("2週間と今日")
        .description("上に2週間のカレンダー、下に今日の時間割を出します。")
        .supportedFamilies(duoExtraLargeFamilies)
        .contentMarginsDisabled()
    }
}

struct TwoWeeksXLWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DuoTwoWeeksXL", provider: DuoProvider(step: 1800)) { entry in
            DuoWidgetView(entry: entry, kind: .twoWeeksXL)
        }
        .configurationDisplayName("2週間カレンダー")
        .description("2週間のカレンダーと、今日・明日・あさっての予定のリストを出します。")
        .supportedFamilies(duoExtraLargeFamilies)
        .contentMarginsDisabled()
    }
}

// MARK: - 一覧

/// 今日の予定まわりのウィジェット
struct TodayWidgetGroup: WidgetBundle {
    var body: some Widget {
        TodaySmallWidget()
        TodayMonthWidget()
        TimetableWidget()
        TimetableTitlesWidget()
    }
}

/// 何日かぶんを並べるウィジェット
struct WeekWidgetGroup: WidgetBundle {
    var body: some Widget {
        NextWeekWidget()
        WeekCalendarWidget()
    }
}

/// 特大のウィジェット
struct LargeWidgetGroup: WidgetBundle {
    var body: some Widget {
        MonthXLWidget()
        WeekTimetableXLWidget()
        TwoWeeksTodayXLWidget()
        TwoWeeksXLWidget()
    }
}

// 1 つの一覧に並べられる数には限りがあるので、まとまりごとに分けて入れ子にする
@main
struct DuoCalendarWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidgetGroup().body
        WeekWidgetGroup().body
        LargeWidgetGroup().body
    }
}
