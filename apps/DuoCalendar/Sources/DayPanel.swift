import SwiftUI
import UIKit

// その日の予定。縦向きでは下から出るガラスの画面、iPhone Duo を開いた横向きでは右側の列に出す。
// 一覧 → 予定の詳細 → 編集 と進める。一覧を左右にはらうと、前後の日に替わる。

/// 右側の列に出す形(iPhone Duo を開いた横向き)
struct DayPanelView: View {
    @Environment(CalendarStore.self) private var store
    /// 閉じる動きの間も中身を残しておくための控え
    @State private var last: PanelState? = nil

    var body: some View {
        VStack(spacing: 0) {
            if let panel = store.panel ?? last {
                PanelHeader(day: panel.day, floating: false)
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

/// 下から出す形。カレンダーの幅に収め、右端の列のボタンは出したまま使えるようにする。
/// 高さは中身に合わせる。開いている間に日を替えたときは、伸びることはあっても縮まない(閉じると元に戻る)。
/// iOS 標準の下から出る画面は幅を変えられないので、自前で作っている
struct FloatingDayPanel: View {
    @Environment(CalendarStore.self) private var store
    /// 使える高さ(カレンダーの列の高さ)
    let available: CGFloat
    /// 画面の下の端から、この画面の下の端までの空き
    let gap: CGFloat

    @State private var last: PanelState? = nil
    @State private var headerHeight: CGFloat = 66
    /// 開いてから出した一覧のうち、いちばん高いもの
    @State private var listHeight: CGFloat? = nil
    @State private var detailHeight: CGFloat? = nil
    /// 見出しを上に引いて、高く広げているか
    @State private var expanded = false
    @State private var drag: CGFloat = 0

    private var footer: CGFloat {
        store.hasRail ? 0 : 64
    }

    /// 大きさを測り終えるまでの、件数からの見積もり
    private func estimate(_ day: Date) -> CGFloat {
        let count = store.eventsOn(day).count
        return count == 0 ? 70 : CGFloat(count) * CGFloat(store.settings.sheet) * 2.8 + 12
    }

    /// 中身を全部出すのに要る高さ
    private func wanted(_ panel: PanelState) -> CGFloat {
        if panel.eventKey != nil {
            return headerHeight + (detailHeight ?? available)
        }
        return headerHeight + (listHeight ?? estimate(panel.day)) + footer
    }

    private func height(_ panel: PanelState) -> CGFloat {
        let limit = available * (panel.eventKey != nil || expanded ? 0.74 : 0.5)
        return max(130, min(wanted(panel), limit))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        if let panel = store.panel ?? last {
            let base = height(panel)
            let fits = wanted(panel) <= base + 1
            VStack(spacing: 0) {
                PanelHeader(day: panel.day, floating: true)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { headerHeight = $0 })
                    .contentShape(Rectangle())
                    .gesture(pull(fits: fits))
                PanelBody(
                    panel: panel,
                    canPull: fits,
                    onListHeight: { listHeight = max(listHeight ?? 0, $0) },
                    onDetailHeight: { detailHeight = $0 })
            }
            .frame(maxWidth: .infinity, alignment: .top)
            // 上に引いている間は少しだけ伸びてついてくる
            .frame(height: base + max(0, -drag) * (fits ? 0.15 : 1), alignment: .top)
            .background(store.plainTheme.bg.su.opacity(0.55), in: shape)
            .clipShape(shape)
            .glassEffect(.regular, in: shape)
            .contentShape(shape)
            // 空いた所に触れても、うしろのカレンダーには伝えない
            .onTapGesture {}
            .offset(y: max(0, drag))
            .animation(.snappy(duration: 0.3), value: base)
            .onChange(of: store.panel, initial: true) { _, new in
                if let value = new {
                    last = value
                }
            }
            .onChange(of: base, initial: true) { _, new in
                store.setPanelCover(new + gap)
            }
            .onChange(of: gap) { _, new in
                store.setPanelCover(base + new)
            }
        }
    }

    /// 見出しを下へ引くと閉じ、上へ引くと広がる
    private func pull(fits: Bool) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                drag = value.translation.height
            }
            .onEnded { value in
                let moved = value.translation.height
                let thrown = value.predictedEndTranslation.height
                withAnimation(.snappy(duration: 0.3)) {
                    drag = 0
                    if moved > 70 || thrown > 180 {
                        if expanded {
                            expanded = false
                        } else {
                            store.closePanel()
                        }
                    } else if moved < -40 && !fits {
                        expanded = true
                    }
                }
            }
    }
}

/// 日付・曜日・「今日」の印と、閉じるボタン。
/// 日を替えても字の位置が動かないよう、月も日も 2 桁ぶんの場所をいつも取っておく。数字が回る動きはつけない
struct PanelHeader: View {
    @Environment(CalendarStore.self) private var store
    let day: Date
    /// 下から出す形か(上につまみを出す)
    let floating: Bool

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
                Text(weekday)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .contentTransition(.identity)
                    .fixedSize()
            }
            if day == store.today {
                Text("今日")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(store.plainTheme.accent.su, in: Capsule())
                    .fixedSize()
            }
            Spacer(minLength: 0)
            Button {
                store.closePanel()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Color.primary.opacity(0.08), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("閉じる")
        }
        .padding(.horizontal, 18)
        .padding(.top, floating ? 20 : 12)
        .padding(.bottom, 8)
        .overlay(alignment: .top) {
            if floating {
                Capsule()
                    .fill(Color.primary.opacity(0.22))
                    .frame(width: 36, height: 5)
                    .padding(.top, 7)
            }
        }
    }
}

/// 一覧か、予定の詳細
struct PanelBody: View {
    @Environment(CalendarStore.self) private var store
    let panel: PanelState
    /// 中身が全部見えているか(見えていれば、中身を下へはらっても閉じる)
    var canPull: Bool = false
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
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                DayListView(day: panel.day, canPull: canPull, onHeight: onListHeight)
                    .id(panel.day)
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.26), value: panel)
    }
}

// MARK: - その日の予定の一覧

struct DayListView: View {
    @Environment(CalendarStore.self) private var store
    let day: Date
    var canPull: Bool = false
    var onHeight: (CGFloat) -> Void = { _ in }

    var body: some View {
        let list = store.eventsOn(day)
        let fontSize = CGFloat(store.settings.sheet)
        ScrollView {
            VStack(spacing: 0) {
                if list.isEmpty {
                    Text("予定はありません")
                        .font(.system(size: fontSize * 0.93))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 26)
                        .padding(.bottom, 18)
                }
                ForEach(list) { e in
                    Divider()
                    Button {
                        store.showDetail(e.key)
                    } label: {
                        EventRow(event: e, day: day, fontSize: fontSize)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { onHeight($0) })
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            // 右端の列に＋があるときは、ここには出さない
            if !store.hasRail {
                Button {
                    store.openForm(day: day)
                } label: {
                    Label("この日に予定を追加", systemImage: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                }
                .buttonStyle(.glass)
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .padding(.bottom, 10)
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                // 左右にはらうと、前後の日に替わる
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dx) > 60 && abs(dx) > abs(dy) * 1.5 {
                    store.stepDay(dx < 0 ? 1 : -1)
                } else if canPull && dy > 70 && dy > abs(dx) * 1.5 {
                    store.closePanel()
                }
            })
    }
}

// MARK: - 予定の詳細

struct EventDetailView: View {
    @Environment(CalendarStore.self) private var store
    let event: CalEvent
    var onHeight: (CGFloat) -> Void = { _ in }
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
        let fontSize = CGFloat(store.settings.sheet)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    store.showList()
                } label: {
                    Label("一覧に戻る", systemImage: "chevron.left")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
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
        .simultaneousGesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                // 右へはらうと、ひとつ前に戻る
                let dx = value.translation.width
                let dy = value.translation.height
                if dx > 70 && dx > abs(dy) * 1.5 {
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
                    .foregroundStyle(.secondary)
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
                    .foregroundStyle(.secondary)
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
                    store.openForm(event: event)
                } label: {
                    Text("編集")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                }
                .buttonStyle(.glass)

                Button(role: .destructive) {
                    if event.rep {
                        askScope = true
                    } else {
                        confirmDelete = true
                    }
                } label: {
                    Text(event.rep ? "削除(範囲を選ぶ)" : "この予定を削除")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                }
                .buttonStyle(.glass)
            }
        } else {
            Text("このカレンダーの予定は、ここからは変更できません。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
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
