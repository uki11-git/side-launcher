import SwiftUI
import UIKit

// 月・日・リストの面(週は、時間割の部品をそのまま置く)

// MARK: - 月

struct MonthPane: View {
    @Environment(CalendarStore.self) private var store

    var body: some View {
        VStack(spacing: 0) {
            WeekdayHeader()
            MonthPager(
                store: store,
                contentVersion: store.contentVersion,
                navVersion: store.navVersion,
                selected: store.selected,
                cover: store.panel != nil && !store.isWide ? store.panelCover : 0)
        }
    }
}

/// 日 月 火 水 木 金 土
struct WeekdayHeader: View {
    @Environment(CalendarStore.self) private var store

    var body: some View {
        let theme = store.theme
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                Text(D.wd[i])
                    .font(.system(size: 11))
                    .foregroundStyle(color(i, theme))
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 3)
        .padding(.bottom, 4)
        .padding(.horizontal, 2)
        .shadow(color: (theme.shadow ?? UIColor.clear).su, radius: 1, x: 0, y: 1)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.line.su)
                .frame(height: 0.5)
        }
    }

    private func color(_ i: Int, _ theme: Theme) -> Color {
        if i == 0 { return theme.sun.su }
        if i == 6 { return theme.sat.su }
        return theme.sub.su
    }
}

// MARK: - 日

/// 日ビュー: 1 日だけの時間割。左右にはらうと 1 日ずつめくれる。
/// 上の帯はその週の 7 日で、押すとその日に切り替わる。
/// iPhone Duo を開いた横向きでは、上の帯の代わりに、右に小さな月と翌日の予定を並べる
struct DayPane: View {
    @Environment(CalendarStore.self) private var store

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if !store.isWide {
                    DayStrip()
                }
                TimelinePane(
                    store: store, mode: .day,
                    contentVersion: store.contentVersion, navVersion: store.navVersion,
                    target: store.dayAt)
            }
            if store.isWide && store.panel == nil {
                Rectangle()
                    .fill(store.theme.line.su)
                    .frame(width: 0.5)
                DaySide()
                    .frame(width: 340)
            }
        }
    }
}

/// 日ビューの上の帯: その週の 7 日。日付の下の点は、予定のある日の目印(4 件まで)
struct DayStrip: View {
    @Environment(CalendarStore.self) private var store

    var body: some View {
        // めくっている間は、めくり先の日を追いかける
        let cur = D.day(store.previewTitle ?? store.dayAt)
        let start = D.sunday(cur)
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                cell(D.addDays(start, i), i, cur)
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 5)
        .animation(.snappy(duration: 0.22), value: cur)
    }

    private func cell(_ d: Date, _ i: Int, _ cur: Date) -> some View {
        let theme = store.theme
        let on = d == cur
        let isToday = d == store.today
        let dots = Array(store.eventsOn(d).filter { !$0.holiday }.prefix(4))
        let number = "\(D.parts(d).d)"
        return Button {
            store.goDay(d)
        } label: {
            VStack(spacing: 2) {
                Text(D.wd[i])
                    .font(.system(size: 11))
                    .foregroundStyle(labelColor(i, theme))
                Text(number)
                    .font(.system(size: 15, weight: (on || isToday) ? .bold : .medium))
                    .foregroundStyle(numberColor(d, i, on: on, isToday: isToday, theme))
                    .frame(width: 30, height: 30)
                    .background {
                        if on {
                            Circle()
                                .fill(isToday ? theme.accent.su : theme.ink.su)
                        }
                    }
                HStack(spacing: 2) {
                    ForEach(dots) { e in
                        Circle()
                            .fill(e.color.su)
                            .frame(width: 4, height: 4)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func labelColor(_ i: Int, _ theme: Theme) -> Color {
        if i == 0 { return theme.sun.su }
        if i == 6 { return theme.sat.su }
        return theme.sub.su
    }

    private func numberColor(_ d: Date, _ i: Int, on: Bool, isToday: Bool, _ theme: Theme) -> Color {
        if on {
            if isToday { return Color.white }
            if theme.photo {
                return theme.inkDark ? Color.white : UIColor(hex: "#1c1c1e").su
            }
            return theme.bg.su
        }
        if isToday { return theme.accent.su }
        if i == 0 || store.isHoliday(d) { return theme.sun.su }
        if i == 6 { return theme.sat.su }
        return theme.ink.su
    }
}

/// 日ビューの右側(横向きで出る): 小さな月と、翌日の予定
struct DaySide: View {
    @Environment(CalendarStore.self) private var store

    var body: some View {
        let theme = store.theme
        let cur = store.dayAt
        let first = D.firstOfMonth(cur)
        let start = D.sunday(first)
        let cells = ((D.weekday(first) + D.daysInMonth(first) + 6) / 7) * 7
        let p = D.parts(cur)
        let monthText = "\(p.m)月"
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(monthText)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(theme.ink.su)
                    Text(D.yearLabel(p.y))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.sub.su)
                }
                .padding(.vertical, 8)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                    ForEach(0..<7, id: \.self) { i in
                        Text(D.wd[i])
                            .font(.system(size: 10))
                            .foregroundStyle(theme.sub.su)
                    }
                    ForEach(0..<cells, id: \.self) { i in
                        miniCell(D.addDays(start, i), cur, theme)
                    }
                }

                nextDay(D.addDays(cur, 1), theme)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 90)
        }
        .scrollIndicators(.hidden)
        .simultaneousGesture(
            DragGesture(minimumDistance: 40).onEnded { value in
                // 左右にはらうと前後の日へ(左の時間割をはらったときと同じ)
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dx) > 60 && abs(dx) > abs(dy) * 2 {
                    store.goDay(D.addDays(cur, dx < 0 ? 1 : -1))
                }
            })
    }

    private func miniCell(_ d: Date, _ cur: Date, _ theme: Theme) -> some View {
        let w = D.weekday(d)
        let on = d == cur
        let isToday = d == store.today
        let other = !D.sameMonth(d, cur)
        let number = "\(D.parts(d).d)"
        var color = theme.ink.su
        if on {
            if isToday {
                color = Color.white
            } else if theme.photo {
                color = theme.inkDark ? Color.white : UIColor(hex: "#1c1c1e").su
            } else {
                color = theme.bg.su
            }
        } else if isToday {
            color = theme.accent.su
        } else if w == 0 || store.isHoliday(d) {
            color = theme.sun.su
        } else if w == 6 {
            color = theme.sat.su
        }
        return Button {
            store.goDay(d)
        } label: {
            Text(number)
                .font(.system(size: 13, weight: (on || isToday) ? .bold : .medium))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background {
                    if on {
                        Circle()
                            .fill(isToday ? theme.accent.su : theme.ink.su)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .opacity(other ? 0.4 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func nextDay(_ next: Date, _ theme: Theme) -> some View {
        let list = store.eventsOn(next)
        let name = next == store.today ? "今日" : (next == D.addDays(store.today, 1) ? "明日" : "翌日")
        let label = name + " " + D.md(next) + "(" + D.wd[D.weekday(next)] + ")"
        Button {
            store.goDay(next)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
            }
            .foregroundStyle(theme.sub.su)
            .padding(.top, 16)
            .padding(.bottom, 6)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        if list.isEmpty {
            Text("予定はありません")
                .font(.system(size: 13))
                .foregroundStyle(theme.sub.su)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        } else {
            ForEach(list) { e in
                Rectangle()
                    .fill(theme.line.su)
                    .frame(height: 0.5)
                Button {
                    store.openDay(next, key: e.key)
                } label: {
                    EventRow(event: e, day: next, fontSize: 14, onCalendar: true)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - リスト

/// リストの 1 日ぶん
struct ListDay: Identifiable {
    let day: Date
    let events: [CalEvent]

    var id: Int { D.key(day) }
}

/// リスト: 見ている月とその次の月の予定を、日ごとに並べる。左右にはらうと前後の月へ
struct ListPane: View {
    @Environment(CalendarStore.self) private var store
    @State private var lastToken = -1

    private func days() -> [ListDay] {
        let from = store.shown
        let to = D.addDays(D.addMonths(from, 2), -1)
        let all = store.eventsBetween(from, to)
        var out: [ListDay] = []
        var d = from
        var guardCount = 0
        while d <= to && guardCount < 70 {
            let list = all.filter { $0.ed >= d && $0.sd <= d }.sorted(by: CalEvent.dayOrder)
            // 予定のある日と、今日だけを出す
            if !list.isEmpty || d == store.today {
                out.append(ListDay(day: d, events: list))
            }
            d = D.addDays(d, 1)
            guardCount += 1
        }
        return out
    }

    var body: some View {
        let list = days()
        let theme = store.theme
        let fontSize = CGFloat(store.settings.list)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    if list.isEmpty {
                        Text("この期間に予定はありません")
                            .font(.system(size: 14))
                            .foregroundStyle(theme.sub.su)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                    }
                    ForEach(list) { item in
                        Section {
                            ListDayRows(item: item, fontSize: fontSize)
                        } header: {
                            ListDayHeader(day: item.day)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 120)
            }
            .id(D.monthIndex(store.shown))
            .onScrollPhaseChange { _, phase in
                if phase == .interacting {
                    store.contentTouched()
                }
            }
            .onAppear {
                syncToday(proxy)
            }
            .onChange(of: store.listToken) { _, _ in
                syncToday(proxy)
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 40).onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dx) > 80 && abs(dx) > abs(dy) * 2.5 {
                    store.slideList(dx < 0 ? 1 : -1)
                }
            })
    }

    /// 表示を切り替えたときや「今日」を押したときは、今日の位置に合わせる
    private func syncToday(_ proxy: ScrollViewProxy) {
        if lastToken == store.listToken { return }
        lastToken = store.listToken
        let key = D.key(store.today)
        Task { @MainActor in
            proxy.scrollTo(key, anchor: .top)
        }
    }
}

/// リストの 1 行(日付と予定の組)
struct ListRowItem: Identifiable {
    let id: String
    let event: CalEvent
}

struct ListDayRows: View {
    @Environment(CalendarStore.self) private var store
    let item: ListDay
    let fontSize: CGFloat

    var body: some View {
        let theme = store.theme
        if item.events.isEmpty {
            Text("予定はありません")
                .font(.system(size: fontSize * 0.93))
                .foregroundStyle(theme.sub.su)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        } else {
            // 日をまたぐ予定は、何日ぶんも同じものが並ぶ。予定の番号だけで見分けると iOS が同じ行と取り違えて
            // 消してしまうので、日付と組み合わせた番号にする
            ForEach(item.events.map { ListRowItem(id: "\(D.key(item.day))-" + $0.key, event: $0) }) { row in
                let e = row.event
                Button {
                    store.openDay(item.day, key: e.key)
                } label: {
                    EventRow(event: e, day: item.day, fontSize: fontSize, onCalendar: true)
                }
                .buttonStyle(.plain)
                Rectangle()
                    .fill(theme.line.su)
                    .frame(height: 0.5)
            }
        }
    }
}

/// リストの日付の見出し(スクロールしても、上に張りついて残る)
struct ListDayHeader: View {
    @Environment(CalendarStore.self) private var store
    let day: Date

    var body: some View {
        let theme = store.theme
        let p = D.parts(day)
        let w = D.weekday(day)
        let isToday = day == store.today
        let title = "\(p.m)月\(p.d)日"
        let sub = D.wd[w] + "曜日" + (isToday ? "・今日" : "")
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(titleColor(w, isToday, theme))
            Text(sub)
                .font(.system(size: 12))
                .foregroundStyle(theme.sub.su)
            Spacer(minLength: 0)
        }
        .padding(.top, 14)
        .padding(.bottom, 5)
        .padding(.horizontal, 6)
        .background {
            if theme.photo {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .padding(.top, 8)
                    .padding(.horizontal, -4)
            } else {
                theme.bg.su
            }
        }
    }

    private func titleColor(_ w: Int, _ isToday: Bool, _ theme: Theme) -> Color {
        if theme.photo && isToday { return theme.ink.su }
        if w == 0 || store.isHoliday(day) { return theme.sun.su }
        if w == 6 { return theme.sat.su }
        if isToday { return theme.accent.su }
        return theme.ink.su
    }
}

// MARK: - 予定 1 件の行

/// 予定 1 件の行(時刻・カレンダーの色・予定名・カレンダー名と場所)。リストと、その日の予定の一覧で使う
struct EventRow: View {
    @Environment(CalendarStore.self) private var store
    let event: CalEvent
    let day: Date
    let fontSize: CGFloat
    /// カレンダーの面の上に置くか(写真の上の色で描く)。false なら、下から出る画面の色で描く
    var onCalendar: Bool = false

    var body: some View {
        let theme = onCalendar ? store.theme : store.plainTheme
        // 過ぎた予定は薄くする
        let done = store.settings.dimPast && !event.allDay && event.end <= store.now
        HStack(alignment: .center, spacing: 10) {
            timeColumn(theme)
                .frame(width: max(40, fontSize * 2.6), alignment: .trailing)
            texts(theme)
                .padding(.leading, 14)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(event.color.su)
                        .frame(width: 4)
                }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.sub.su.opacity(0.7))
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 6)
        .opacity(done ? 0.5 : 1)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func timeColumn(_ theme: Theme) -> some View {
        let small = fontSize * 0.8
        if event.allDay {
            Text("終日")
                .font(.system(size: small))
                .foregroundStyle(theme.sub.su)
        } else if event.span {
            if day == event.sd {
                twoLines(D.hm(event.from), "から", small, theme)
            } else if day == event.ed {
                twoLines(D.hm(D.hours(event.end)), "まで", small, theme)
            } else {
                Text("終日")
                    .font(.system(size: small))
                    .foregroundStyle(theme.sub.su)
            }
        } else {
            twoLines(D.hm(event.from), D.hm(D.hours(event.end)), small, theme)
        }
    }

    private func twoLines(_ top: String, _ bottom: String, _ small: CGFloat, _ theme: Theme) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(top)
                .font(.system(size: small * 1.08, weight: .semibold))
                .foregroundStyle(theme.ink.su)
                .monospacedDigit()
            Text(bottom)
                .font(.system(size: small))
                .foregroundStyle(theme.sub.su)
                .monospacedDigit()
        }
    }

    private func texts(_ theme: Theme) -> some View {
        var sub = event.calTitle
        if event.span {
            sub += "・" + D.md(event.sd) + "〜" + D.md(event.ed)
        }
        if !event.place.isEmpty {
            sub += "・" + event.place
        }
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(event.title)
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(theme.ink.su)
                    .multilineTextAlignment(.leading)
                if event.rep {
                    Image(systemName: "repeat")
                        .font(.system(size: fontSize * 0.7, weight: .semibold))
                        .foregroundStyle(theme.sub.su)
                }
            }
            Text(sub)
                .font(.system(size: fontSize * 0.77))
                .foregroundStyle(theme.sub.su)
                .multilineTextAlignment(.leading)
        }
    }
}
