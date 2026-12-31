import SwiftUI
import UIKit
import WidgetKit

// ホーム画面のウィジェットの一覧と、その出し方。

/// どのウィジェットか
enum DuoWidgetKind {
    case todaySmall
    case todayMonth
    case nextWeek
}

/// ウィジェット 1 つを画面に出す
struct DuoWidgetView: View {
    let entry: DuoEntry
    let kind: DuoWidgetKind

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let root = makeRoot()
        let background: UIColor = (root.backgroundColor ?? WK.BG).ui(scheme == .dark)
        ListWidgetView(root: root)
            .widgetURL(root.url)
            .containerBackground(for: .widget) {
                Color(uiColor: background)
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

// MARK: - 一覧

@main
struct DuoCalendarWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodaySmallWidget()
        TodayMonthWidget()
        NextWeekWidget()
    }
}
