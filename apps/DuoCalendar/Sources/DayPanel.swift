import SwiftUI
import UIKit

// その日の予定。縦向きでは下から出るシート(DaySheet.swift)、iPhone Duo を開いた横向きでは右側の列に出す。
// 一覧 → 予定の詳細 → 編集 と進める。一覧を左右にはらうと、前後の日に替わる。

/// 右側の列に出す形(iPhone Duo を開いた横向き)
struct DayPanelView: View {
    @Environment(CalendarStore.self) private var store
    /// 閉じる動きの間も中身を残しておくための控え
    @State private var last: PanelState? = nil

    var body: some View {
        VStack(spacing: 0) {
            if let panel = store.panel ?? last {
                PanelHeader(day: panel.day, inSheet: false)
                PanelBody(panel: panel)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: store.panel, initial: true) { _, new in
            if let value = new {
                last = value
            }
        }
    }
}

/// 日付・曜日・「今日」の印と、閉じるボタン。
/// 日を替えても字の位置が動かないよう、月も日も 2 桁ぶんの場所をいつも取っておく。数字が回る動きはつけない
struct PanelHeader: View {
    @Environment(CalendarStore.self) private var store
    let day: Date
    /// 下から出るシートの中か(上のつまみのぶん、間をあける)
    let inSheet: Bool

    private func digits(_ n: Int) -> some View {
        Text(verbatim: "00")
            .hidden()
            .overlay(alignment: .trailing) {
                Text(verbatim: String(n))
                    .fixedSize()
                    .contentTransition(.identity)
            }
    }

    var body: some View {
        let p = D.parts(day)
        let weekday = D.wd[D.weekday(day)] + "曜日"
        HStack(alignment: .center, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    digits(p.m)
                    Text(verbatim: "月")
                    digits(p.d)
                    Text(verbatim: "日")
                }
                .font(.system(size: 26, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(p.m)月\(p.d)日")
                .accessibilityIdentifier("dayPanelTitle")
                Text(weekday)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.sheetSub)
                    .contentTransition(.identity)
                    .fixedSize()
            }
            if day == store.today {
                Text("今日")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(store.plainTheme.accentFill.su, in: Capsule())
                    .fixedSize()
            }
            Spacer(minLength: 0)
            Button {
                store.closePanel()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.sheetSub)
                    .frame(width: 30, height: 30)
                    .background(Color.primary.opacity(0.08), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("閉じる")
            .accessibilityIdentifier("dayPanelClose")
        }
        .padding(.horizontal, 18)
        .padding(.top, inSheet ? 24 : 12)
        .padding(.bottom, 8)
    }
}

/// 一覧か、予定の詳細
struct PanelBody: View {
    @Environment(CalendarStore.self) private var store
    let panel: PanelState
    var onListHeight: (CGFloat) -> Void = { _ in }
    var onDetailHeight: (CGFloat) -> Void = { _ in }

    var body: some View {
        ZStack {
            if let key = panel.eventKey {
                if let event = store.event(key) {
                    EventDetailView(event: event, onHeight: onDetailHeight)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    Text("この予定は見つかりません")
                        .font(.callout)
                        .foregroundStyle(Color.sheetSub)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                DayListView(day: panel.day, onHeight: onListHeight)
                    .id(panel.day)
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.26), value: panel)
    }
}

// MARK: - その日の予定の一覧

/// 一覧の中身(スクロールする箱に入れる前のもの。シートを出す前に高さを測るのにも使う)
struct DayListContent: View {
    @Environment(CalendarStore.self) private var store
    let day: Date

    var body: some View {
        let list = store.eventsOn(day)
        let fontSize = CGFloat(store.settings.sheet)
        VStack(spacing: 0) {
            if list.isEmpty {
                Text("予定はありません")
                    .font(.system(size: fontSize * 0.93))
                    .foregroundStyle(Color.sheetSub)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 26)
                    .padding(.bottom, 18)
            }
            ForEach(list) { e in
                Divider()
                Button {
                    SwipeGuard.tap { store.showDetail(e.key) }
                } label: {
                    EventRow(event: e, day: day, fontSize: fontSize)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}

struct DayListView: View {
    @Environment(CalendarStore.self) private var store
    let day: Date
    var onHeight: (CGFloat) -> Void = { _ in }

    var body: some View {
        ScrollView {
            DayListContent(day: day)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { onHeight($0) })
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            // 右端の列に＋があるときは、ここには出さない
            if !store.hasRail {
                Button {
                    SwipeGuard.tap { store.openForm(day: day) }
                } label: {
                    Label("この日に予定を追加", systemImage: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                }
                // 後ろのカレンダーの色が透けても読めるよう、青い面に白い文字にする
                .buttonStyle(.glassProminent)
                .tint(store.plainTheme.accentFill.su)
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .padding(.bottom, 10)
            }
        }
        // 左右にはらうと、前後の日に替わる
        .gesture(HorizontalSwipe { store.stepDay($0) })
    }
}

extension Color {
    /// 下から出る画面(ガラス)の上の、控えめな文字。標準の .secondary は、ガラスの上では薄くて読みにくい
    static let sheetSub = Color.primary.opacity(0.78)
}

// MARK: - 予定の詳細

struct EventDetailView: View {
    @Environment(CalendarStore.self) private var store
    let event: CalEvent
    var onHeight: (CGFloat) -> Void = { _ in }
    /// 高さを測るためだけに作るか(スクロールする箱に入れない)
    var measuring: Bool = false
    @State private var confirmDelete = false
    @State private var askScope = false
    @State private var busy = false

    private var whenText: String {
        event.span ? D.longDay(event.sd) + " 〜 " + D.longDay(event.ed) : D.longDay(event.sd)
    }

    private var timeText: String {
        if event.allDay { return "終日" }
        let from = D.hm(event.from)
        let to = D.hm(D.hours(event.end))
        return event.span ? from + " から " + to + " まで" : from + " 〜 " + to
    }

    var body: some View {
        if measuring {
            content
        } else {
            scrolling
        }
    }

    private var content: some View {
        let fontSize = CGFloat(store.settings.sheet)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                SwipeGuard.tap { store.showList() }
            } label: {
                Label("一覧に戻る", systemImage: "chevron.left")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.sheetSub)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 12)

            Text(event.title)
                .font(.system(size: fontSize * 1.45, weight: .bold))
                .multilineTextAlignment(.leading)
                .padding(.leading, 17)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(event.color.su)
                        .frame(width: 5)
                }
                .padding(.bottom, 12)

            row("日付", whenText, fontSize)
            row("時刻", timeText, fontSize)
            row("繰り返し", store.repeatLabel(event), fontSize)
            calendarRow(fontSize)
            if !event.place.isEmpty {
                row("場所", event.place, fontSize)
            }
            if !event.memo.isEmpty {
                row("メモ", event.memo, fontSize)
            }

            buttons
                .padding(.top, 16)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 24)
    }

    private var scrolling: some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { onHeight($0) })
        }
        .scrollBounceBehavior(.basedOnSize)
        .disabled(busy)
        .confirmationDialog("この予定を削除しますか?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("削除", role: .destructive) {
                remove(nil)
            }
            Button("キャンセル", role: .cancel) {}
        }
        // 繰り返しの予定は、どの範囲を消すかを選んでもらう(選ぶこと自体が確認になる)
        .confirmationDialog("繰り返しの予定です", isPresented: $askScope, titleVisibility: .visible) {
            Button("この予定のみ", role: .destructive) {
                remove(.one)
            }
            Button("これ以降のすべての予定", role: .destructive) {
                remove(.future)
            }
            Button("すべての予定(過去も含む)", role: .destructive) {
                remove(.all)
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("どの範囲を削除しますか?")
        }
        // 右へはらうと、ひとつ前に戻る
        .gesture(HorizontalSwipe { side in
            if side < 0 {
                store.backFromDetail()
            }
        })
    }

    private func row(_ label: String, _ value: String, _ fontSize: CGFloat) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(label)
                    .font(.system(size: fontSize * 0.83))
                    .foregroundStyle(Color.sheetSub)
                    .frame(width: max(64, fontSize * 4.4), alignment: .leading)
                Text(value)
                    .font(.system(size: fontSize))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 11)
        }
    }

    private func calendarRow(_ fontSize: CGFloat) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .center, spacing: 10) {
                Text("カレンダー")
                    .font(.system(size: fontSize * 0.83))
                    .foregroundStyle(Color.sheetSub)
                    .frame(width: max(64, fontSize * 4.4), alignment: .leading)
                Circle()
                    .fill(event.color.su)
                    .frame(width: 10, height: 10)
                Text(event.calTitle)
                    .font(.system(size: fontSize))
                Spacer(minLength: 0)
            }
            .padding(.vertical, 11)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if event.writable {
            VStack(spacing: 8) {
                Button {
                    SwipeGuard.tap { store.openForm(event: event) }
                } label: {
                    Text("編集")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                }
                .buttonStyle(.glass)

                Button(role: .destructive) {
                    SwipeGuard.tap {
                        if event.rep {
                            askScope = true
                        } else {
                            confirmDelete = true
                        }
                    }
                } label: {
                    Text(event.rep ? "削除(範囲を選ぶ)" : "この予定を削除")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(store.plainTheme.warnText.su)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                }
                .buttonStyle(.glass)
            }
        } else {
            Text("このカレンダーの予定は、ここからは変更できません。")
                .font(.system(size: 12))
                .foregroundStyle(Color.sheetSub)
        }
    }

    private func remove(_ scope: Scope?) {
        busy = true
        store.remove(event.key, scope: scope) { failure in
            busy = false
            if let reason = failure {
                store.showToast("削除できませんでした: " + reason)
            }
        }
    }
}
