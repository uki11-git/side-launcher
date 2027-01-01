import SwiftUI

@main
struct SideLauncherApp: App {
    @StateObject private var store = LauncherStore()

    var body: some Scene {
        WindowGroup {
            LauncherView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(Color.accentBlue)
        }
    }
}

/// ランチャーの画面。真っ黒な背景の上に、設定で選んだ見た目を出す
struct LauncherView: View {
    @EnvironmentObject private var store: LauncherStore
    @State private var showSettings = false
    @State private var failedTitle: String?
    /// 「右端の列だけ」で、長押しで並べ替えに入っているか
    @State private var editing = false
    /// 指の下にあるアプリ
    @State private var hot: UUID?
    /// 呼び出されるたびに変えて、画面を最初の状態に戻す
    @State private var visit = 0

    private var shown: [LauncherItem] {
        Array(store.items.prefix(store.design.capacity))
    }

    private var hotTitle: String? {
        store.items.first { $0.id == hot }?.title
    }

    var body: some View {
        GeometryReader { safe in
            let insets = safe.safeAreaInsets
            // 端まで使い、時計や電池の列の場所は insets から自分で計算する
            GeometryReader { full in
                let screen = Screen(size: full.size, insets: insets)
                ZStack(alignment: .topLeading) {
                    Color.black
                    ZStack(alignment: .topLeading) {
                        design(screen)
                    }
                    .frame(width: full.size.width, height: full.size.height, alignment: .topLeading)
                    .id("\(store.design.rawValue)-\(visit)-\(store.dialSlide)-\(shown.count)")
                }
                .frame(width: full.size.width, height: full.size.height)
            }
            .ignoresSafeArea()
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
            visit += 1
        }
        .onChange(of: store.design) { _, _ in
            editing = false
            hot = nil
        }
    }

    @ViewBuilder
    private func design(_ screen: Screen) -> some View {
        switch store.design {
        case .column:
            column(screen)
        case .dial:
            if shown.count >= 2 {
                DialDesign(screen: screen, items: shown, slide: store.dialSlide, openOnLift: store.dialOpensOnLift, open: open)
            }
            TimelineView(.everyMinute) { context in
                Text(context.date.launcherText)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, screen.minX + 24)
            .padding(.top, screen.top + 8)
            .allowsHitTesting(false)
            gear(x: screen.minX + 46, y: screen.bottom - 30)
        case .rail:
            RailDesign(screen: screen, items: shown, hot: $hot, open: open)
            header(screen)
        case .grid:
            GridDesign(screen: screen, items: shown, hot: $hot, open: open)
            header(screen)
        case .arc:
            ArcDesign(screen: screen, items: shown, lift: store.arcLift, hot: $hot, open: open)
            header(screen)
        }
    }

    /// 上の帯。左に日付と見出し、右に設定
    @ViewBuilder
    private func header(_ screen: Screen) -> some View {
        HeaderText(hotTitle: hotTitle)
            .frame(width: max(100, screen.maxX - screen.minX - 24 - 84), alignment: .leading)
            .padding(.leading, screen.minX + 24)
            .padding(.top, screen.top + 4)
        gear(x: screen.maxX - 42, y: screen.top + 32)
    }

    private func gear(x: CGFloat, y: CGFloat) -> some View {
        GearButton { showSettings = true }
            .position(x: x, y: y)
    }

    // MARK: 右端の列だけ

    @ViewBuilder
    private func column(_ screen: Screen) -> some View {
        let place = screen.columnPlace
        let inRail = screen.rail > 0 && place.rect.width == screen.rail
        let room = screen.maxX - screen.minX - (inRail ? 0 : 84)

        clock(width: room)
            .frame(width: max(100, room - 36), alignment: .leading)
            .padding(.leading, screen.minX + 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.bottom, screen.height - screen.bottom + 8)
            .allowsHitTesting(false)

        AppColumn(items: shown, slot: place.slot, width: place.rect.width, editing: $editing, hot: $hot, open: open)
            .position(x: place.rect.midX, y: place.rect.maxY - place.slot * CGFloat(shown.count) / 2)

        if editing {
            editButtons
                .padding(.leading, screen.minX + 24)
                .padding(.top, screen.top + 8)
        } else {
            gear(x: screen.minX + 50, y: screen.top + 34)
        }
    }

    private func clock(width: CGFloat) -> some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 6) {
                Text(context.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                    .font(.system(size: min(112, width * 0.29), weight: .medium))
                    .monospacedDigit()
                    .tracking(-3)
                    .foregroundStyle(.white)
                // アプリに触れている間は、指で隠れる名前をここに出す
                Text(hotTitle.map { "\($0)を開く" } ?? context.date.launcherText)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(hotTitle == nil ? Color.secondary : Color.accentBlue)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
        }
    }

    /// 長押しで並べ替えに入っている間だけ出すボタン
    private var editButtons: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("上下に動かして並べ替え")
                .font(.headline)
                .foregroundStyle(.white)
            Button {
                editing = false
            } label: {
                Text("完了")
                    .foregroundStyle(.black)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.accentBlue)
            .controlSize(.large)
        }
    }

    private func open(_ item: LauncherItem) {
        Task {
            if await !AppOpener.open(item.url) { failedTitle = item.title }
        }
    }
}
