import SwiftUI

@main
struct SideLauncherApp: App {
    @StateObject private var store = LauncherStore()

    var body: some Scene {
        WindowGroup {
            LauncherView()
                .environmentObject(store)
        }
    }
}

/// ランチャーの画面。暗い背景の上に、小さなカードを出し、その中にタイル型で項目を並べる。
struct LauncherView: View {
    @EnvironmentObject private var store: LauncherStore
    @Environment(\.openURL) private var openURL
    @State private var showSettings = false
    @State private var failedTitle: String?

    var body: some View {
        ZStack(alignment: store.placement.alignment) {
            // 背景は画面の端まで広げる(Duo の右端の列の後ろも含む)
            // ガラスは後ろの色を透かして見せるので、無地ではなく、ゆるいグラデーションを敷く
            LinearGradient(colors: [Color(hex: "#5B6B82"), Color(hex: "#2A2F3A")], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()

            // メニューは安全領域の内側に置く(右端の時計や電池の列には重ねない)
            GlassEffectContainer {
                menuCard
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(store)
        }
        .alert("開けませんでした", isPresented: Binding(get: { failedTitle != nil }, set: { if !$0 { failedTitle = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("「\(failedTitle ?? "")」の URL を確認してください。")
        }
        .onReceive(NotificationCenter.default.publisher(for: .launcherOpenPending)) { _ in
            // ポップアップの項目から頼まれた URL を、画面が出てから開く
            if let url = PendingOpen.url {
                PendingOpen.url = nil
                openURL(url)
            }
        }
        .onAppear {
            if let url = PendingOpen.url {
                PendingOpen.url = nil
                openURL(url)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .launcherDidActivate)) { _ in
            // サイドボタンで呼ばれたら、設定画面などは閉じてメニューに戻す
            showSettings = false
        }
    }

    private var menuCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text("ランチャー")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(.primary)
                        // 指で押しやすいよう、押せる範囲を 52pt 角にする(Apple の目安は 44pt 以上)
                        .frame(width: 52, height: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("設定")
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .padding(.top, 4)

            // タイル型: 3列で並べ、丸いアイコンの下に名前を出す
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 10) {
                ForEach(store.items) { item in
                    Button {
                        open(item)
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 54, height: 54)
                                // iOS 標準の Liquid Glass。項目の色で色づけし、押したときに光が動く
                                .glassEffect(.regular.tint(Color(hex: item.colorHex)).interactive(), in: .circle)
                            Text(item.title)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 2)
        }
        .padding(.bottom, 8)
        .frame(width: 280)
        // カード自体も Liquid Glass にする
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
    }

    private func open(_ item: LauncherItem) {
        guard let url = URL(string: item.url.trimmingCharacters(in: .whitespaces)) else {
            failedTitle = item.title
            return
        }
        openURL(url) { accepted in
            if !accepted { failedTitle = item.title }
        }
    }
}
