import SwiftUI
import UIKit
import WidgetKit

// ホーム画面のウィジェットの一覧と、その出し方。
// 中身の組み立ては WidgetRender.swift(アプリの設定画面の見本でも同じものを使う)。

/// ウィジェット 1 つを画面に出す
struct DuoWidgetView: View {
    let entry: DuoEntry
    let kind: DuoWidgetKind

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let isDark: Bool = scheme == .dark
        let prefs: WidgetPrefs = entry.settings.widgetPrefs(for: kind)
        let root: WNode = DuoRender.root(entry: entry, kind: kind, prefs: prefs, photoScope: kind.rawValue, dark: isDark, scale: Double(displayScale))
        let colors: DuoFaceColors = DuoRender.colors(root, dark: isDark)
        ListWidgetView(root: root)
            .widgetURL(root.url)
            .containerBackground(for: .widget) {
                WidgetBackground(top: colors.top, bottom: colors.bottom, photo: root.backgroundPhoto, shade: root.backgroundShade)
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

struct TimetableWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DuoTimetable", provider: DuoProvider()) { entry in
            DuoWidgetView(entry: entry, kind: .timetable)
        }
        .configurationDisplayName("今日の時間割")
        .description("今日の予定を1件1行で並べます。色のカプセルの長さが、予定の長さです。余白がある間は、長い予定名を折り返して全部出します。")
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
        .description("今日から7日間の予定を、1日1列で出します。設定で、今週(日曜から)にもできます。")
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
        .description("今月の予定を、まとめて出します。設定で、今週から4週間にもできます。日付を押すと、その日を開きます。")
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

// MARK: - 一覧

/// 今日の予定まわりのウィジェット
struct TodayWidgetGroup: WidgetBundle {
    var body: some Widget {
        TodaySmallWidget()
        TodayMonthWidget()
        TimetableWidget()
    }
}

/// 何日かぶんを並べるウィジェット
struct WeekWidgetGroup: WidgetBundle {
    var body: some Widget {
        WeekCalendarWidget()
    }
}

/// 特大のウィジェット
struct LargeWidgetGroup: WidgetBundle {
    var body: some Widget {
        MonthXLWidget()
        TwoWeeksTodayXLWidget()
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
