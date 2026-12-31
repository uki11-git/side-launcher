import SwiftUI
import UIKit

@main
struct DuoCalendarApp: App {
    @State private var store = CalendarStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .onOpenURL { url in
                    // ウィジェットなどから duocal://open?day=<ミリ秒>&view=<week|day|list> で開かれたとき
                    store.open(url: url)
                }
        }
    }
}

// MARK: - 画面の形

/// 画面の大きさと、端の空き(時計や電池の列・ホームバーなど)から決まる、置き方の情報
struct LayoutMetrics: Equatable {
    /// 端まで含めた画面の大きさ
    var fullWidth: CGFloat
    var fullHeight: CGFloat
    /// 時計や電池が並ぶ列の幅(iPhone Duo の閉じた状態・開いた横向き。無ければ 0)
    var railWidth: CGFloat
    /// 列が右にあるか(左にあることもある)
    var railTrailing: Bool
    var bottomInset: CGFloat
    var topInset: CGFloat

    init(size: CGSize, insets: EdgeInsets) {
        fullWidth = size.width + insets.leading + insets.trailing
        fullHeight = size.height + insets.top + insets.bottom
        if insets.trailing >= 60 {
            railWidth = insets.trailing
            railTrailing = true
        } else if insets.leading >= 60 {
            railWidth = insets.leading
            railTrailing = false
        } else {
            railWidth = 0
            railTrailing = true
        }
        bottomInset = insets.bottom
        topInset = insets.top
    }

    /// 列に自分のボタンを並べるか。列があっても、縦が足りないとき(閉じた状態を横向きにしたときなど)は並べず、下の帯を使う
    var hasRail: Bool {
        railWidth > 0 && fullHeight - topInset - railTopReserve - bottomInset >= 410
    }

    /// iPhone Duo を開いた横向きなど、右側に「その日の予定」を並べられる広さか
    /// (ふつうの iPhone の横向きは高さが足りないので対象外)
    var wide: Bool {
        fullWidth >= 640 && fullHeight >= 600 && fullWidth > fullHeight
    }

    /// 帯を短くして右下に寄せる広さか
    var roomy: Bool {
        fullWidth - railWidth >= 640
    }

    /// 列の上のほうは、時計や電池などの表示が使っている。その下から自分のボタンを置く(目安の高さ)
    var railTopReserve: CGFloat {
        let reserve: CGFloat = fullHeight > 660 && fullWidth < 600 ? 176 : 128
        return max(0, reserve - topInset)
    }
}

// MARK: - いちばん外の画面

struct RootView: View {
    @Environment(CalendarStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var detent: PresentationDetent = RootView.lowDetent

    static let lowDetent = PresentationDetent.fraction(0.46)
    static let highDetent = PresentationDetent.fraction(0.72)

    private var scheme: ColorScheme? {
        switch store.settings.theme {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var body: some View {
        // 重ねて出す画面の出し入れに使う値は、ここで読んでおく(変わったら、この画面が描き直されるように)
        let sheetOn = store.panel != nil && !store.isWide
        let modal = store.modal
        let panelModal = store.panelModal
        let panelSheet = Binding<Bool>(
            get: { sheetOn },
            set: { shown in
                if !shown {
                    store.closePanel()
                }
            })
        let modalBinding = Binding<Modal?>(get: { modal }, set: { store.modal = $0 })
        let panelModalBinding = Binding<Modal?>(get: { panelModal }, set: { store.panelModal = $0 })
        GeometryReader { geo in
            let metrics = LayoutMetrics(size: geo.size, insets: geo.safeAreaInsets)
            ZStack {
                BackgroundLayer()
                MainLayout(metrics: metrics)
                if metrics.hasRail {
                    RailView(metrics: metrics)
                        .frame(width: metrics.railWidth)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: metrics.railTrailing ? .trailing : .leading)
                        .ignoresSafeArea(.container, edges: metrics.railTrailing ? .trailing : .leading)
                }
                ToastLayer()
            }
            .onChange(of: metrics, initial: true) { _, new in
                store.setLayout(wide: new.wide, rail: new.hasRail)
            }
        }
        // 文字を入力するキーボードが出ても、うしろのカレンダーは動かさない
        .ignoresSafeArea(.keyboard)
        .tint(store.plainTheme.accent.su)
        .preferredColorScheme(scheme)
        .onChange(of: colorScheme, initial: true) { _, new in
            store.setSystemDark(new == .dark)
        }
        .onChange(of: scenePhase) { _, new in
            if new == .active {
                store.becameActive()
            } else if new == .background {
                store.wentBackground()
            }
        }
        .onChange(of: store.panel?.eventKey) { _, key in
            // 予定の詳細は中身が多いので、下から出す画面を高くする
            if key != nil {
                detent = RootView.highDetent
            }
        }
        .onAppear {
            store.start()
        }
        .sheet(
            isPresented: panelSheet,
            onDismiss: {
                // 閉じたら、次に開くときは低い位置から出す
                detent = RootView.lowDetent
            },
            content: {
                DayPanelView(inSheet: true)
                    .presentationDetents([RootView.lowDetent, RootView.highDetent], selection: $detent)
                    .presentationBackgroundInteraction(.enabled)
                    .presentationDragIndicator(.visible)
                    .sheet(item: panelModalBinding) { modal in
                        ModalView(modal: modal)
                    }
            })
        .sheet(item: modalBinding) { modal in
            ModalView(modal: modal)
        }
    }
}

/// 予定の入力・設定・年月の選択
struct ModalView: View {
    @Environment(CalendarStore.self) private var store
    let modal: Modal

    var body: some View {
        switch modal {
        case .form(let request):
            EventFormView(store: store, request: request)
        case .settings:
            SettingsView()
        case .picker:
            MonthPickerSheet(year: D.parts(store.seen).y)
        }
    }
}

// MARK: - 背景

/// 地の色と、背景の写真。写真の上に「シャドウ(黒い幕)」と「白のレイヤー」を重ね、その濃さで明るさを決める
struct BackgroundLayer: View {
    @Environment(CalendarStore.self) private var store

    var body: some View {
        let look = store.look(dark: store.darkNow)
        ZStack {
            store.plainTheme.bg.su
            if let image = store.bgImage {
                Color.clear
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                Color.black.opacity(Double(look.shade) / 100)
                Color.white.opacity(Double(look.white) / 100)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - カレンダーの面と、その日の予定

struct MainLayout: View {
    @Environment(CalendarStore.self) private var store
    let metrics: LayoutMetrics

    private var dockBottomPadding: CGFloat {
        max(0, 14 - metrics.bottomInset)
    }

    var body: some View {
        HStack(spacing: 0) {
            calendarColumn
            if store.isWide && store.panel != nil {
                // 幅が広く横向きのときは、その日の予定を右側に並べる
                Rectangle()
                    .fill(store.theme.line.su)
                    .frame(width: 0.5)
                    .ignoresSafeArea(.container, edges: .bottom)
                DayPanelView(inSheet: false)
                    .frame(width: 340)
                    .background {
                        store.plainTheme.bg.su
                            .ignoresSafeArea(.container, edges: .bottom)
                    }
            }
        }
    }

    private var calendarColumn: some View {
        VStack(spacing: 0) {
            TopBar(
                showGear: !metrics.hasRail,
                showSwitcher: store.settings.dock == .top && !metrics.hasRail,
                narrow: metrics.fullWidth - metrics.railWidth < 480)
            if store.permission == .denied {
                AccessDeniedView()
            } else {
                ContentArea()
                    .ignoresSafeArea(.container, edges: .bottom)
            }
        }
        .overlay {
            if store.menuOpen {
                // メニューを開いている間は、ほかの場所に触れると閉じるだけにする
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture {
                        store.menuOpen = false
                    }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !metrics.hasRail && store.permission != .denied {
                dock
                    .padding(.horizontal, 14)
                    .padding(.bottom, dockBottomPadding)
            }
        }
    }

    @ViewBuilder
    private var dock: some View {
        switch store.settings.dock {
        case .bottom:
            DockBar()
                .frame(maxWidth: metrics.roomy ? 400 : .infinity)
        case .top:
            // 切り替えと今日は見出しの右へ、＋だけ右下に残す
            HStack(spacing: 8) {
                if store.modeOn {
                    ModeButton(height: 38)
                }
                AddButton(size: 54)
            }
        case .menu:
            MenuDock()
        }
    }
}

/// 月・週・日・リストの中身
struct ContentArea: View {
    @Environment(CalendarStore.self) private var store

    var body: some View {
        ZStack {
            switch store.view {
            case .month:
                MonthPane()
                    .transition(.opacity)
            case .week:
                TimelinePane(
                    store: store, mode: .week,
                    contentVersion: store.contentVersion, navVersion: store.navVersion,
                    target: store.anchor)
                    .transition(.opacity)
            case .day:
                DayPane()
                    .transition(.opacity)
            case .list:
                ListPane()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: store.view)
    }
}

/// カレンダーを読む許可がないとき
struct AccessDeniedView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "calendar.badge.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("カレンダーを読めません。\n設定アプリでこのアプリのカレンダーへのアクセスを「フルアクセス」にしてください。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("設定アプリを開く") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            .buttonStyle(.glassProminent)
            Spacer()
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 短いお知らせ

struct ToastLayer: View {
    @Environment(CalendarStore.self) private var store

    var body: some View {
        VStack {
            Spacer()
            if let toast = store.toast {
                Text(toast.text)
                    .font(.system(size: 13))
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .rect(cornerRadius: 16))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 86)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.snappy(duration: 0.3), value: store.toast)
        .allowsHitTesting(false)
    }
}
