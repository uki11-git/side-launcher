import SwiftUI
import UIKit

// 予定の追加・編集。iOS 標準の入力部品(日付の選択・スイッチ・メニュー)で組む。

/// 繰り返しの選択肢。「隔週」は、毎週で間隔が 2 のこと
enum RepChoice: String, CaseIterable, Identifiable {
    case keep, never, daily, weekly, biweekly, monthly, yearly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .keep: return "変更しない"
        case .never: return "なし"
        case .daily: return "毎日"
        case .weekly: return "毎週"
        case .biweekly: return "隔週"
        case .monthly: return "毎月"
        case .yearly: return "毎年"
        }
    }
}

/// 入りきらない分を次の行へ送って並べる(カレンダーの選択に使う)
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? CGFloat.greatestFiniteMagnitude
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width
            widest = max(widest, x)
            x += spacing
            rowHeight = max(rowHeight, size.height)
        }
        let width = proposal.width ?? widest
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > bounds.width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(
                at: CGPoint(x: bounds.minX + x, y: bounds.minY + y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: size.width, height: size.height))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct EventFormView: View {
    let store: CalendarStore
    let request: FormRequest
    /// 開いたときの繰り返し(保存のときに、変えたかどうかを見分ける)
    let initialRule: RepeatRule?
    /// 元の予定の繰り返しを、この画面で表せるか(表せないときは「変更しない」を選んでおく)
    let ruleKnown: Bool

    @State private var title: String
    @State private var allDay: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var calID: String
    @State private var place: String
    @State private var memo: String
    @State private var rule: RepeatRule
    @State private var errorText: String = ""
    @State private var saving: Bool = false
    @State private var askScope: Bool = false
    @State private var scopeAllowsOne: Bool = true

    init(store: CalendarStore, request: FormRequest) {
        self.store = store
        self.request = request

        // 新しい予定は、今の次の正時から 1 時間(朝 8 時より前なら 8 時から)
        let hour = min(22, max(D.cal.component(.hour, from: Date()) + 1, 8))
        var s = D.at(request.day, hours: Double(hour))
        var e = s.addingTimeInterval(3600)
        var all = false
        var r = RepeatRule()
        var known = true

        if let ev = request.event {
            all = ev.allDay
            if ev.allDay {
                s = D.at(ev.sd, hours: Double(hour))
                e = D.at(ev.ed, hours: Double(hour + 1))
            } else {
                s = ev.start
                e = ev.end
            }
            if ev.rep {
                if let found = store.rule(of: ev) {
                    r = found
                } else {
                    r.freq = .keep
                    known = false
                }
            }
        } else if let from = request.from, let to = request.to {
            // 時間割を長押しして、なぞった範囲
            s = D.at(request.day, hours: from)
            e = D.at(request.day, hours: to)
        }

        // 繰り返しで、まだ選んでいない項目の最初の値は、開始日に合わせる
        let base = D.day(s)
        let p = D.parts(base)
        if !(r.freq == .monthly && r.by == .nth) {
            r.nth = min(5, (p.d + 6) / 7)
            r.wd = D.weekday(base)
        }

        // 新しい予定は、前回選んだカレンダーを選んでおく。まだ一度も選んでいなければ、未選択にする
        var cal = ""
        if let ev = request.event {
            cal = ev.calID
        } else if store.calendars.contains(where: { $0.writable && $0.id == store.settings.lastCal }) {
            cal = store.settings.lastCal
        }

        initialRule = request.event == nil ? nil : r.normalized(start: base)
        ruleKnown = known
        _title = State(initialValue: request.event?.title ?? "")
        _allDay = State(initialValue: all)
        _start = State(initialValue: s)
        _end = State(initialValue: e)
        _calID = State(initialValue: cal)
        _place = State(initialValue: request.event?.place ?? "")
        _memo = State(initialValue: request.event?.memo ?? "")
        _rule = State(initialValue: r)
    }

    private var accent: Color {
        store.plainTheme.accent.su
    }

    private var repeating: Bool {
        rule.freq != .none && rule.freq != .keep
    }

    var body: some View {
        NavigationStack {
            Form {
                basicSection
                Section("繰り返し") {
                    repeatRows
                }
                Section("カレンダー") {
                    calendarChips
                }
                Section {
                    TextField("場所", text: $place, prompt: Text("例: 池袋駅"))
                    TextField("メモ", text: $memo, prompt: Text("持ち物など"), axis: .vertical)
                        .lineLimit(3...8)
                }
                if !errorText.isEmpty {
                    Section {
                        Text(errorText)
                            .font(.callout)
                            .foregroundStyle(Color.red)
                    }
                }
            }
            .navigationTitle(request.event == nil ? "予定を追加" : "予定を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") {
                        store.dismissModal()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        trySave(scope: nil)
                    }
                    .disabled(saving)
                }
            }
            // 繰り返しの予定を書き換えるときは、どの範囲かを選んでもらう
            .confirmationDialog("繰り返しの予定です", isPresented: $askScope, titleVisibility: .visible) {
                if scopeAllowsOne {
                    Button("この予定のみ") {
                        trySave(scope: .one)
                    }
                }
                Button("これ以降のすべての予定") {
                    trySave(scope: .future)
                }
                Button("すべての予定(過去も含む)") {
                    trySave(scope: .all)
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("どの範囲を変更しますか?")
            }
        }
        .environment(\.calendar, D.cal)
        .interactiveDismissDisabled(saving)
        .onChange(of: start) { old, new in
            startChanged(old, new)
        }
        .onChange(of: rule.end) { _, new in
            if new == .date && rule.until == nil {
                rule.until = D.addMonths(D.day(start), 1)
            }
        }
    }

    // MARK: 名前と日時

    private var basicSection: some View {
        let parts: DatePickerComponents = allDay ? [.date] : [.date, .hourAndMinute]
        return Section {
            TextField("予定名", text: $title, prompt: Text("例: 歯医者"))
            Toggle("終日", isOn: $allDay)
            DatePicker("開始", selection: $start, displayedComponents: parts)
            DatePicker("終了", selection: $end, displayedComponents: parts)
        }
    }

    /// 開始の時刻を変えたら、終了をその 1 時間後に合わせる(日をまたぐときは、終了の日付も翌日になる)。
    /// 開始の日付だけを変えて終了より後になったときは、終了を同じ日にする
    private func startChanged(_ old: Date, _ new: Date) {
        let timeChanged = D.hours(old) != D.hours(new)
        if timeChanged && !allDay {
            end = new.addingTimeInterval(3600)
        } else if D.day(end) < D.day(new) {
            end = D.at(new, hours: D.hours(end))
        }
    }

    // MARK: 繰り返し

    private var repChoice: Binding<RepChoice> {
        Binding(
            get: {
                switch rule.freq {
                case .keep: return RepChoice.keep
                case .none: return RepChoice.never
                case .daily: return RepChoice.daily
                case .weekly: return rule.every == 2 ? RepChoice.biweekly : RepChoice.weekly
                case .monthly: return RepChoice.monthly
                case .yearly: return RepChoice.yearly
                }
            },
            set: { choice in
                var next = rule
                switch choice {
                case .keep:
                    next.freq = .keep
                case .never:
                    next.freq = .none
                case .daily:
                    next.freq = .daily
                case .weekly:
                    if next.every == 2 {
                        next.every = 1
                    }
                    next.freq = .weekly
                case .biweekly:
                    next.freq = .weekly
                    next.every = 2
                case .monthly:
                    next.freq = .monthly
                case .yearly:
                    next.freq = .yearly
                }
                // まだ選んでいない項目は、開始日に合わせておく
                let p = D.parts(start)
                if next.freq == .weekly && next.days.isEmpty {
                    next.days = [D.weekday(start)]
                }
                if next.freq == .monthly && next.dates.isEmpty {
                    next.dates = [p.d]
                }
                if next.freq == .yearly && next.months.isEmpty {
                    next.months = [p.m - 1]
                }
                rule = next
            })
    }

    private var choices: [RepChoice] {
        var list: [RepChoice] = [.never, .daily, .weekly, .biweekly, .monthly, .yearly]
        if !ruleKnown {
            list.insert(.keep, at: 0)
        }
        return list
    }

    @ViewBuilder
    private var repeatRows: some View {
        Picker("繰り返し", selection: repChoice) {
            ForEach(choices) { choice in
                Text(choice.label).tag(choice)
            }
        }
        if rule.freq == .weekly {
            weekdayRow
        }
        if rule.freq == .monthly {
            Picker("くり返す日", selection: $rule.by) {
                Text("日付で選ぶ").tag(RepeatRule.By.dates)
                Text("曜日で選ぶ").tag(RepeatRule.By.nth)
            }
            .pickerStyle(.segmented)
            if rule.by == .dates {
                datesGrid
            } else {
                nthRow
            }
        }
        if rule.freq == .yearly {
            monthsGrid
        }
        if repeating {
            Stepper(value: $rule.every, in: 1...99) {
                Text(everyLabel)
            }
            Picker("終わり", selection: $rule.end) {
                Text("ずっと").tag(RepeatRule.End.never)
                Text("日付まで").tag(RepeatRule.End.date)
                Text("回数").tag(RepeatRule.End.count)
            }
            .pickerStyle(.segmented)
            if rule.end == .date {
                DatePicker("終了日", selection: untilBinding, displayedComponents: [.date])
            }
            if rule.end == .count {
                Stepper(value: $rule.count, in: 1...999) {
                    Text(countLabel)
                }
            }
        }
    }

    private var everyLabel: String {
        "間隔: \(rule.every)" + RepeatRule.unit(rule.freq)
    }

    private var countLabel: String {
        "\(rule.count)回で終わる"
    }

    private var untilBinding: Binding<Date> {
        Binding(
            get: { rule.until ?? D.addMonths(D.day(start), 1) },
            set: { rule.until = D.day($0) })
    }

    private var wdBinding: Binding<Int> {
        Binding(
            get: { rule.wd ?? 7 },
            set: { rule.wd = $0 == 7 ? nil : $0 })
    }

    private func chip(_ text: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(on ? Color.white : store.plainTheme.accentText.su)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(on ? store.plainTheme.accentFill.su : accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.borderless)
    }

    private func toggled(_ list: [Int], _ value: Int) -> [Int] {
        if list.contains(value) {
            return list.filter { $0 != value }
        }
        return list + [value]
    }

    /// 毎週: 曜日を選ぶ
    private var weekdayRow: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                chip(D.wd[i], on: rule.days.contains(i)) {
                    rule.days = toggled(rule.days, i)
                }
            }
        }
    }

    /// 毎月: 日付(複数)で選ぶ
    private var datesGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(1...31, id: \.self) { d in
                chip("\(d)", on: rule.dates.contains(d)) {
                    rule.dates = toggled(rule.dates, d)
                }
            }
        }
    }

    /// 毎月: 第 n ◯曜日・最終◯曜日・最終日で選ぶ
    @ViewBuilder
    private var nthRow: some View {
        Picker("順番", selection: $rule.nth) {
            Text("第1").tag(1)
            Text("第2").tag(2)
            Text("第3").tag(3)
            Text("第4").tag(4)
            Text("第5").tag(5)
            Text("最終").tag(-1)
        }
        Picker("曜日", selection: wdBinding) {
            ForEach(0..<7, id: \.self) { i in
                Text(D.wd[i] + "曜日").tag(i)
            }
            Text("日(最終なら月末)").tag(7)
        }
    }

    /// 毎年: 月(複数)を選ぶ
    private var monthsGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 4) {
            ForEach(0..<12, id: \.self) { m in
                chip("\(m + 1)月", on: rule.months.contains(m)) {
                    rule.months = toggled(rule.months, m)
                }
            }
        }
    }

    // MARK: カレンダー

    private var calendarChips: some View {
        let writable = store.calendars.filter { $0.writable }
        return FlowLayout(spacing: 6) {
            ForEach(writable) { c in
                calendarChip(c)
            }
        }
        .padding(.vertical, 2)
    }

    private func calendarChip(_ c: CalInfo) -> some View {
        let on = c.id == calID
        let color = c.color.su
        return Button {
            calID = c.id
            errorText = ""
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(on ? Color.white : color)
                    .frame(width: 8, height: 8)
                Text(c.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(on ? color : Color.clear, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(color, lineWidth: 1.5)
            }
        }
        .buttonStyle(.borderless)
    }

    // MARK: 保存

    private func trySave(scope: Scope?) {
        errorText = ""
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            errorText = "予定名を入力してください。"
            return
        }
        if calID.isEmpty {
            errorText = "カレンダーを選んでください。"
            return
        }
        let d1 = D.day(start)
        let d2 = D.day(end)
        if d2 < d1 {
            errorText = "終了の日付は、開始の日付以降にしてください。"
            return
        }
        let s: Date = allDay ? d1 : start
        let e: Date = allDay ? D.at(d2, hours: 23 + 59.0 / 60) : end
        if !allDay && e <= s {
            errorText = "終了の時刻は、開始の時刻より後にしてください。"
            return
        }

        var saved = rule.normalized(start: d1)
        if saved.freq != .none && saved.freq != .keep && saved.end == .date {
            guard let until = saved.until else {
                errorText = "繰り返しの終了日を選んでください。"
                return
            }
            if until < d1 {
                errorText = "繰り返しの終了日は、開始の日付以降にしてください。"
                return
            }
        }
        // 繰り返しを触っていなければ、iPhone 側の決まりには手をつけない
        // (日付だけ変えたときも「触っていない」と見るため、開いたときの日付でまとめ直して比べる)
        if let ev = request.event, let first = initialRule, rule.normalized(start: ev.sd) == first {
            saved = RepeatRule()
            saved.freq = .keep
        }

        if let ev = request.event, ev.rep, scope == nil {
            // 繰り返しの決まりそのものを変えたときは、「この予定のみ」は出さない
            scopeAllowsOne = saved.freq == .keep
            askScope = true
            return
        }

        saving = true
        let draft = EventDraft(
            key: request.event?.key,
            title: name,
            start: s,
            end: e,
            allDay: allDay,
            calID: calID,
            place: place.trimmingCharacters(in: .whitespacesAndNewlines),
            memo: memo.trimmingCharacters(in: .whitespacesAndNewlines),
            rule: saved,
            scope: scope)
        store.save(draft) { failure in
            saving = false
            if let reason = failure {
                errorText = "保存できませんでした: " + reason
            }
        }
    }
}
