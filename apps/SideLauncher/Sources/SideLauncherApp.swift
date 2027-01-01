import SwiftUI

@main
struct SideLauncherApp: App {
    @StateObject private var store = LauncherStore()

    var body: some Scene {
        WindowGroup {
            LauncherView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}

// MARK: - 画面の形

/// アプリの列を置く場所。画面の大きさと、端の空き(時計や電池の列など)から決める
struct ColumnPlace: Equatable {
    /// 列の幅
    var width: CGFloat
    /// 1つのアプリが使う高さ
    var slot: CGFloat
    /// 時計や電池が並ぶ列(iPhone Duo の閉じた状態・開いた横向き)の中に置くか
    var inRail: Bool
    /// 右に置くか(時計や電池の列が左に出ているときは左)
    var trailing: Bool

    init(size: CGSize, insets: EdgeInsets) {
        let fullWidth = size.width + insets.leading + insets.trailing
        let fullHeight = size.height + insets.top + insets.bottom
        let rail = max(insets.leading, insets.trailing)
        let count = CGFloat(LauncherStore.maxItems)
        // 列の上のほうは時計や電池の表示が使っている(カレンダーの右端の列と同じ目安)
        let reserve: CGFloat = fullHeight > 660 && fullWidth < 600 ? 176 : 128
        let room = size.height - max(0, reserve - insets.top)

        if rail >= 60, room / count >= 76 {
            inRail = true
            width = rail
            slot = min(96, room / count)
            trailing = insets.trailing >= insets.leading
        } else {
            // 列がない(開いた縦向き)か、縦が足りないときは、画面の右端に置く
            inRail = false
            width = 84
            slot = min(96, size.height / count)
            trailing = true
        }
    }
}

// MARK: - ランチャーの画面

/// 真っ黒な画面の右端の列に、アプリを縦に並べる。左は時刻と日付だけ。
struct LauncherView: View {
    @EnvironmentObject private var store: LauncherStore
    @State private var showSettings = false
    @State private var failedTitle: String?
    @State private var editing = false
    /// 指の下にあるアプリ
    @State private var hot: UUID?

    private var hotTitle: String? {
        store.items.first { $0.id == hot }?.title
    }

    var body: some View {
        GeometryReader { geo in
            let place = ColumnPlace(size: geo.size, insets: geo.safeAreaInsets)
            let side: Alignment = place.trailing ? .bottomTrailing : .bottomLeading
            let edge: Edge.Set = place.trailing ? .trailing : .leading

            ZStack {
                Color.black
                    .ignoresSafeArea()

                clock(width: geo.size.width - (place.inRail ? 0 : place.width))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)

                // 1つもないときは長押しできないので、設定への入口をいつも出す
                if editing || store.items.isEmpty {
                    editButtons
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }

                AppColumn(slot: place.slot, width: place.width, editing: $editing, hot: $hot, open: open)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side)
                    .ignoresSafeArea(.container, edges: place.inRail ? edge : [])
            }
        }
        .ignoresSafeArea(.keyboard)
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(store)
        }
        .alert("開けませんでした", isPresented: Binding(get: { failedTitle != nil }, set: { if !$0 { failedTitle = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("「\(failedTitle ?? "")」が入っているか、設定の「開くもの」を確かめてください。")
        }
        .onReceive(NotificationCenter.default.publisher(for: .launcherDidActivate)) { _ in
            // サイドボタンで呼ばれたら、設定画面などは閉じて、すぐ押せる状態に戻す
            showSettings = false
            editing = false
            hot = nil
        }
    }

    private func clock(width: CGFloat) -> some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 6) {
                Text(context.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                    .font(.system(size: min(112, width * 0.29), weight: .medium))
                    .monospacedDigit()
                    .tracking(-3)
                // アプリに触れている間は、指で隠れる名前をここに出す
                Text(hotTitle.map { "\($0)を開く" } ?? dateText(context.date))
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(hotTitle == nil ? Color.secondary : Color.hot)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(.white)
        }
        .padding(.leading, 24)
        .padding(.bottom, 24)
        .allowsHitTesting(false)
    }

    private func dateText(_ date: Date) -> String {
        date.formatted(.dateTime.month().day().weekday(.wide).locale(Locale(identifier: "ja_JP")))
    }

    /// 長押しで並べ替えに入っている間だけ出すボタン
    private var editButtons: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("上下に動かして並べ替え")
                .font(.headline)
            HStack(spacing: 10) {
                Button("完了") { editing = false }
                    .buttonStyle(.glassProminent)
                    .tint(Color.hot)
                    .foregroundStyle(.black)
                Button("アプリの設定", systemImage: "gearshape") { showSettings = true }
                    .buttonStyle(.glass)
            }
            .controlSize(.large)
        }
        .foregroundStyle(.white)
        .padding(24)
    }

    private func open(_ item: LauncherItem) {
        Task {
            if await !AppOpener.open(item.url) { failedTitle = item.title }
        }
    }
}

extension Color {
    /// 触れているアプリの色
    static let hot = Color(red: 0.84, green: 1, blue: 0.31)
}

// MARK: - アプリの列

/// 縦に並んだアプリ。
/// - 押して離すと開く。押したまま上下に滑らせると選び直せる。列の外へ外して離すと、やめる
/// - 長押しすると並べ替えに入り、そのまま上下に動かせる
struct AppColumn: View {
    @EnvironmentObject private var store: LauncherStore
    let slot: CGFloat
    let width: CGFloat
    @Binding var editing: Bool
    @Binding var hot: UUID?
    let open: (LauncherItem) -> Void

    /// 指が触れてから離れるまでの間だけ true(iOS に割り込まれたときも false に戻る)
    @GestureState private var touching = false
    @State private var active = false
    @State private var moved = false
    @State private var hold: Task<Void, Never>?
    @State private var dragged: UUID?
    @State private var dragY: CGFloat = 0
    @State private var grabOffset: CGFloat = 0
    @State private var wobble = false

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(Array(store.items.enumerated()), id: \.element.id) { index, item in
                cell(item)
                    .frame(width: width, height: slot)
                    .offset(y: dragged == item.id ? dragY : CGFloat(index) * slot)
                    .zIndex(dragged == item.id ? 1 : 0)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { open(item) }
            }
        }
        .frame(width: width, height: slot * CGFloat(store.items.count), alignment: .top)
        .contentShape(Rectangle())
        .gesture(touch)
        .onChange(of: touching) { _, now in
            // 離したときの処理(finish)が呼ばれずに終わった=iOS に割り込まれた
            if !now, active { reset() }
        }
        .onChange(of: editing) { _, now in wobble = now }
        .sensoryFeedback(trigger: hot) { _, new in new == nil ? nil : .selection }
        .sensoryFeedback(trigger: editing) { _, new in new ? .impact(weight: .medium) : nil }
    }

    private func cell(_ item: LauncherItem) -> some View {
        let isHot = hot == item.id
        let circle = min(66, slot - 28)
        return VStack(spacing: 4) {
            Image(systemName: item.symbol)
                .font(.system(size: circle * 0.42, weight: .medium))
                .foregroundStyle(isHot ? Color.black : Color.white)
                .frame(width: circle, height: circle)
                .glassEffect(isHot ? Glass.regular.tint(Color.hot) : Glass.regular, in: .circle)
                .scaleEffect(isHot ? 1.14 : 1)
                .animation(.easeOut(duration: 0.12), value: isHot)
            Text(item.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 4)
        }
        .rotationEffect(.degrees(wobble ? 1.4 : 0))
        .animation(wobble ? .easeInOut(duration: 0.14).repeatForever(autoreverses: true) : .default, value: wobble)
    }

    // MARK: 指の動き

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                if !active { begin(at: value.startLocation) }
                move(to: value.location, from: value.startLocation)
            }
            .onEnded { _ in finish() }
    }

    private func index(at y: CGFloat) -> Int {
        min(max(Int(y / slot), 0), max(store.items.count - 1, 0))
    }

    private func begin(at point: CGPoint) {
        guard !store.items.isEmpty else { return }
        active = true
        moved = false
        if editing {
            grab(at: point.y)
            return
        }
        hot = store.items[index(at: point.y)].id
        hold?.cancel()
        hold = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(550))
            guard !Task.isCancelled, active, !moved else { return }
            hot = nil
            editing = true
            grab(at: point.y)
        }
    }

    private func move(to point: CGPoint, from start: CGPoint) {
        guard active else { return }
        if !moved, hypot(point.x - start.x, point.y - start.y) > 9 {
            moved = true
            if dragged == nil { hold?.cancel() }
        }
        if let dragged {
            let last = CGFloat(store.items.count - 1) * slot
            dragY = min(max(point.y - grabOffset, -10), last + 10)
            let target = index(at: dragY + slot / 2)
            if let from = store.items.firstIndex(where: { $0.id == dragged }), from != target {
                withAnimation(.snappy(duration: 0.2)) {
                    store.items.move(fromOffsets: IndexSet(integer: from), toOffset: target > from ? target + 1 : target)
                }
            }
            return
        }
        guard moved, !editing else { return }
        // 列から少しはみ出しても選んだままにし、大きく外れたら「やめる」
        let inside = point.x > -40 && point.x < width + 40
            && point.y > -14 && point.y < slot * CGFloat(store.items.count) + 14
        let next = inside ? store.items[index(at: point.y)].id : nil
        if hot != next { hot = next }
    }

    private func grab(at y: CGFloat) {
        let i = index(at: y)
        grabOffset = y - CGFloat(i) * slot
        dragY = CGFloat(i) * slot
        dragged = store.items[i].id
    }

    private func finish() {
        guard active else { return }
        let chosen = dragged == nil ? store.items.first { $0.id == hot } : nil
        reset()
        if let chosen { open(chosen) }
    }

    private func reset() {
        hold?.cancel()
        hold = nil
        active = false
        moved = false
        hot = nil
        withAnimation(.snappy(duration: 0.2)) { dragged = nil }
    }
}
