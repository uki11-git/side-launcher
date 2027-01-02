import SwiftUI
import UIKit
import ClipKit

/// 列の今の状態。画面ごとに1つ
final class LauncherState: ObservableObject {
    @Published var layout = LauncherLayout()
    /// Clip で履歴を選んでいる間は、列を隠し、右上のボタンを選択用のものに替える
    @Published var isSelecting = false
    @Published var selectedCount = 0
    /// 引き出しが開いているか
    @Published var isOpen = false
    @Published var showSettings = false
}

/// 一覧の右上のボタンから、Clip に頼むこと
struct ClipActions {
    let startSelecting: () -> Void
    let finishSelecting: () -> Void
    let selectAll: () -> Void
    let deleteSelected: () -> Void
}

/// Clip の一覧の上に重ねる、右上のボタンと右端の列
@available(iOS 26.0, *)
struct LauncherOverlay: View {
    static let space = "launcher"

    @ObservedObject var store: LauncherStore
    @ObservedObject var state: LauncherState
    let actions: ClipActions

    @State private var failedTitle: String?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if state.layout.size.width > 0 {
                title(state.layout)
                if state.isSelecting {
                    selectionHeader(state.layout)
                } else {
                    header(state.layout)
                    ZStack(alignment: .topLeading) { design }
                        .id(store.design)
                }
            }
        }
        .coordinateSpace(.named(Self.space))
        .ignoresSafeArea()
        .sheet(isPresented: $state.showSettings) {
            LauncherSettingsView(store: store)
                .tint(store.theme.tint)
                .preferredColorScheme(store.theme == .black ? .dark : .light)
        }
        .alert("開けませんでした", isPresented: Binding(get: { failedTitle != nil }, set: { if !$0 { failedTitle = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("「\(failedTitle ?? "")」が入っているか、設定の「開くもの」を確かめてください。")
        }
    }

    /// 設定で選んだ種類の Liquid Glass
    private var glass: Glass { store.glassStyle.glass }

    @ViewBuilder
    private var design: some View {
        let layout = state.layout
        let items = store.shown
        switch store.design {
        case .magnify:
            CircleColumnDesign(layout: layout, items: items, theme: store.theme, glass: glass, open: open)
        case .capsule:
            if store.usesDrawer {
                DrawerDesign(layout: layout, items: items, theme: store.theme, glass: glass, isOpen: $state.isOpen, open: open)
            } else {
                CapsuleDesign(layout: layout, items: items, theme: store.theme, glass: glass, open: open)
            }
        }
    }

    // MARK: 見出し

    /// 一覧を動かしても、向きを変えても、いつも左上の同じ段に出す
    private func title(_ layout: LauncherLayout) -> some View {
        let rect = layout.title(selecting: state.isSelecting)
        let text = !state.isSelecting ? "MyClip" : state.selectedCount > 0 ? "\(state.selectedCount)件を選択" : "選択"
        // 選択中は、右にボタンが3つ並ぶので、文字を小さくして場所を空ける
        return Text(text)
            .font(.system(size: state.isSelecting ? 24 : 34, weight: .bold))
            .foregroundStyle(store.theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: rect.width, height: rect.height, alignment: .leading)
            .position(x: rect.midX, y: rect.midY)
            .allowsHitTesting(false)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: 一覧の右上のボタン

    private func header(_ layout: LauncherLayout) -> some View {
        ZStack(alignment: .topLeading) {
            headerButton("checkmark.circle", label: "選択", rect: layout.header(1), action: actions.startSelecting)
            headerButton("gearshape", label: "設定", rect: layout.header(0)) { state.showSettings = true }
        }
    }

    private func selectionHeader(_ layout: LauncherLayout) -> some View {
        let all = layout.selectAll
        return ZStack(alignment: .topLeading) {
            Button(action: actions.selectAll) {
                Text("すべて選択")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(store.theme.ink)
                    .frame(width: all.width, height: all.height)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(glass.interactive(), in: .capsule)
            .position(x: all.midX, y: all.midY)
            headerButton("trash", label: "選んだものを削除", rect: layout.header(1), color: .red, action: actions.deleteSelected)
                .disabled(state.selectedCount == 0)
                .opacity(state.selectedCount == 0 ? 0.45 : 1)
            headerButton("checkmark", label: "完了", rect: layout.header(0), color: store.theme.onStrong,
                         tint: store.theme.strong, action: actions.finishSelecting)
        }
    }

    private func headerButton(_ symbol: String, label: String, rect: CGRect, color: Color? = nil,
                              tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CircleSymbol(symbol: symbol, side: rect.width, color: color ?? store.theme.ink)
        }
        .buttonStyle(.plain)
        .glassEffect((tint.map { glass.tint($0) } ?? glass).interactive(), in: .circle)
        .accessibilityLabel(label)
        .position(x: rect.midX, y: rect.midY)
    }

    private func open(_ item: LauncherItem) {
        withAnimation(.snappy(duration: 0.2)) { state.isOpen = false }
        Task { @MainActor in
            if await !AppOpener.open(item.url) { failedTitle = item.title }
        }
    }
}

// MARK: - 共通の部品

/// 丸の中の絵柄
struct CircleSymbol: View {
    let symbol: String
    let side: CGFloat
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.46, weight: .medium))
            .foregroundStyle(color)
            .frame(width: side, height: side)
            .contentShape(Circle())
    }
}

/// 指で隠れる名前を、横に大きく出す札
struct NameChip: View {
    let title: String
    let theme: ClipTheme
    var size: CGFloat = 24

    var body: some View {
        Text(title)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(theme.onStrong)
            .lineLimit(1)
            .padding(.horizontal, 20)
            .frame(height: size * 2.1)
            .background(Capsule().fill(theme.strong))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 触れられるものと、その場所
struct LauncherTarget: Identifiable, Equatable {
    enum Kind: Hashable {
        case app(UUID)
        /// 引き出しのボタン
        case more
    }

    let id: Kind
    let rect: CGRect
}

/// 決めた範囲だけを押せるようにするための形
private struct Areas: Shape {
    let rects: [CGRect]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for area in rects { path.addRect(area) }
        return path
    }
}

/// 押して離すと決まる。押したまま滑らせると選び直せる。何もない所で離すと、やめる
struct TouchField: View {
    let targets: [LauncherTarget]
    /// 触れられる範囲
    let areas: [CGRect]
    @Binding var hot: LauncherTarget.Kind?
    var began: (LauncherTarget.Kind?) -> Void = { _ in }
    let ended: (LauncherTarget.Kind?) -> Void

    @GestureState private var touching = false
    @State private var active = false

    var body: some View {
        Color.clear
            .contentShape(Areas(rects: areas))
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { value in
                        let next = target(at: value.location)
                        if !active {
                            active = true
                            began(next)
                        }
                        if hot != next { hot = next }
                    }
                    .onEnded { value in
                        let chosen = target(at: value.location)
                        active = false
                        hot = nil
                        ended(chosen)
                    }
            )
            .onChange(of: touching) { _, now in
                // iOS に割り込まれて、離したときの処理が呼ばれなかった
                if !now, active {
                    active = false
                    hot = nil
                }
            }
            .sensoryFeedback(trigger: hot) { _, new in new == nil ? nil : .selection }
            .accessibilityHidden(true)
    }

    private func target(at point: CGPoint) -> LauncherTarget.Kind? {
        // 隣り合うものの間と、少し横へはみ出したところは、近いほうを選んだことにする
        targets
            .filter { $0.rect.insetBy(dx: -14, dy: -9).contains(point) }
            .min { distance($0, point) < distance($1, point) }?
            .id
    }

    private func distance(_ target: LauncherTarget, _ point: CGPoint) -> CGFloat {
        hypot(target.rect.midX - point.x, target.rect.midY - point.y)
    }
}

extension View {
    /// 指の動きは TouchField がまとめて受け取るので、読み上げ用のボタンとしての役目だけを付ける
    func launcherButton(_ title: String, action: @escaping () -> Void) -> some View {
        self
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }
}

// MARK: - カプセル

/// アプリを1本のカプセルにまとめる
@available(iOS 26.0, *)
struct CapsuleDesign: View {
    let layout: LauncherLayout
    let items: [LauncherItem]
    let theme: ClipTheme
    let glass: Glass
    let open: (LauncherItem) -> Void

    @State private var hot: LauncherTarget.Kind?

    var body: some View {
        if !items.isEmpty {
            let frame = layout.capsule(rows: items.count)
            ZStack(alignment: .topLeading) {
                Color.clear
                    .frame(width: frame.width, height: frame.height)
                    .glassEffect(glass, in: .capsule)
                    .position(x: frame.midX, y: frame.midY)
                    .allowsHitTesting(false)
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let rect = layout.capsuleCell(index, rows: items.count)
                    CapsuleCell(symbol: item.symbol, side: rect.width, theme: theme, isHot: hot == .app(item.id))
                        .launcherButton(item.title) { open(item) }
                        .position(x: rect.midX, y: rect.midY)
                }
                TouchField(targets: targets, areas: [frame.insetBy(dx: -8, dy: -4)], hot: $hot, ended: { chosen in
                    if let item = items.first(where: { chosen == .app($0.id) }) { open(item) }
                })
            }
        }
    }

    private var targets: [LauncherTarget] {
        items.enumerated().map { LauncherTarget(id: .app($0.element.id), rect: layout.capsuleCell($0.offset, rows: items.count)) }
    }
}

/// カプセルの中の1つ
struct CapsuleCell: View {
    let symbol: String
    let side: CGFloat
    let theme: ClipTheme
    let isHot: Bool

    var body: some View {
        CircleSymbol(symbol: symbol, side: side * 0.875, color: isHot ? theme.onStrong : theme.ink)
            .background(Circle().fill(theme.strong).opacity(isHot ? 1 : 0))
            .scaleEffect(isHot ? 1.12 : 1)
            .animation(.easeOut(duration: 0.12), value: isHot)
    }
}

// MARK: - 丸の列

/// 小さな丸の列。触れている間は、指の下の丸に色が付き、名前が横に出る(丸の大きさは変えない)
@available(iOS 26.0, *)
struct CircleColumnDesign: View {
    let layout: LauncherLayout
    let items: [LauncherItem]
    let theme: ClipTheme
    let glass: Glass
    let open: (LauncherItem) -> Void

    @State private var hot: LauncherTarget.Kind?

    private var hotIndex: Int? {
        items.firstIndex { hot == .app($0.id) }
    }

    /// 名前が出る、画面の内側への向き
    private var inward: CGFloat { layout.trailing ? -1 : 1 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let rect = layout.circle(index, count: items.count)
                let isHot = index == hotIndex
                CircleSymbol(symbol: item.symbol, side: rect.width, color: isHot ? theme.onStrong : theme.ink)
                    .glassEffect(isHot ? glass.tint(theme.strong) : glass, in: .circle)
                    .animation(.easeOut(duration: 0.12), value: isHot)
                    .launcherButton(item.title) { open(item) }
                    .position(x: rect.midX, y: rect.midY)
            }
            if let hotIndex {
                chip(items[hotIndex].title, rect: layout.circle(hotIndex, count: items.count))
            }
            TouchField(targets: targets, areas: touchAreas, hot: $hot, ended: { chosen in
                if let item = items.first(where: { chosen == .app($0.id) }) { open(item) }
            })
        }
    }

    private func chip(_ title: String, rect: CGRect) -> some View {
        // 親指で隠れないように、丸(半径 22)から十分に離して置く
        let gap = 22 * layout.scale + 40
        let edge = rect.midX + inward * gap
        let room = max(60, layout.trailing ? edge - 16 : layout.size.width - edge - 16)
        return NameChip(title: title, theme: theme)
            .frame(width: room, alignment: layout.trailing ? .trailing : .leading)
            .position(x: edge + inward * room / 2, y: rect.midY)
    }

    private var targets: [LauncherTarget] {
        items.enumerated().map { LauncherTarget(id: .app($0.element.id), rect: layout.circle($0.offset, count: items.count)) }
    }

    private var touchAreas: [CGRect] {
        items.indices.map { layout.circle($0, count: items.count).insetBy(dx: -8, dy: -8 * layout.scale) }
    }
}

// MARK: - カプセル(引き出しあり)

/// よく使う5個は列に。一番下のボタンで、残りを横に出す
@available(iOS 26.0, *)
struct DrawerDesign: View {
    let layout: LauncherLayout
    let items: [LauncherItem]
    let theme: ClipTheme
    let glass: Glass
    @Binding var isOpen: Bool
    let open: (LauncherItem) -> Void

    @State private var hot: LauncherTarget.Kind?
    /// 今触れている指が、引き出しを開けたか
    @State private var openedNow = false

    private var column: [LauncherItem] { Array(items.prefix(LauncherStore.columnCount)) }
    private var rest: [LauncherItem] { Array(items.dropFirst(LauncherStore.columnCount)) }
    private var rows: Int { LauncherLayout.drawerRows(count: items.count) }

    private static let panelGlass = Glass.regular.tint(Color(white: 0.1).opacity(0.82))

    var body: some View {
        if !items.isEmpty {
            let frame = layout.capsule(rows: rows)
            ZStack(alignment: .topLeading) {
                if isOpen {
                    Color.black.opacity(0.35)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    panel
                        .transition(.scale(scale: 0.85, anchor: .trailing).combined(with: .opacity))
                }
                Color.clear
                    .frame(width: frame.width, height: frame.height)
                    .glassEffect(isOpen ? Self.panelGlass : glass, in: .capsule)
                    .position(x: frame.midX, y: frame.midY)
                    .allowsHitTesting(false)
                ForEach(Array(column.enumerated()), id: \.element.id) { index, item in
                    let rect = layout.capsuleCell(index, rows: rows)
                    cell(item.symbol, side: rect.width, isHot: hot == .app(item.id))
                        .launcherButton(item.title) { open(item) }
                        .position(x: rect.midX, y: rect.midY)
                }
                if !rest.isEmpty {
                    moreButton
                }
                TouchField(targets: targets, areas: isOpen ? [CGRect(origin: .zero, size: layout.size)] : [frame.insetBy(dx: -8, dy: -4)],
                           hot: $hot, began: began, ended: ended)
            }
        }
    }

    private func cell(_ symbol: String, side: CGFloat, isHot: Bool) -> some View {
        CircleSymbol(symbol: symbol, side: side * 0.875, color: isHot ? .black : isOpen ? .white : theme.ink)
            .background(Circle().fill(Color(uiColor: .clipTiffany)).opacity(isHot ? 1 : 0))
            .scaleEffect(isHot ? 1.12 : 1)
            .animation(.easeOut(duration: 0.12), value: isHot)
    }

    private var moreButton: some View {
        let rect = layout.capsuleCell(rows - 1, rows: rows)
        return CircleSymbol(symbol: isOpen ? "xmark" : "square.grid.2x2", side: rect.width * 0.84, color: isOpen ? .black : theme.onStrong)
            .background(Circle().fill(isOpen ? Color(uiColor: .clipTiffany) : theme.strong))
            .launcherButton(isOpen ? "引き出しを閉じる" : "ほかのアプリ") { toggle(!isOpen) }
            .position(x: rect.midX, y: rect.midY)
    }

    private var panel: some View {
        let frame = layout.drawer(count: rest.count, rows: rows)
        return ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: frame.width, height: frame.height)
                .glassEffect(Self.panelGlass, in: .rect(cornerRadius: 32))
                .position(x: frame.midX, y: frame.midY)
                .allowsHitTesting(false)
            ForEach(Array(rest.enumerated()), id: \.element.id) { index, item in
                let rect = layout.drawerCell(index, count: rest.count, rows: rows)
                let isHot = hot == .app(item.id)
                VStack(spacing: 5 * layout.scale) {
                    CircleSymbol(symbol: item.symbol, side: 52 * layout.scale, color: isHot ? .black : .white)
                        .background(Circle().fill(isHot ? Color(uiColor: .clipTiffany) : Color.white.opacity(0.16)))
                        .scaleEffect(isHot ? 1.1 : 1)
                        .animation(.easeOut(duration: 0.12), value: isHot)
                    Text(item.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(width: rect.width, height: rect.height)
                .launcherButton(item.title) { open(item) }
                .position(x: rect.midX, y: rect.midY)
            }
        }
    }

    private var targets: [LauncherTarget] {
        var result = column.enumerated().map { LauncherTarget(id: .app($0.element.id), rect: layout.capsuleCell($0.offset, rows: rows)) }
        if !rest.isEmpty {
            result.append(LauncherTarget(id: .more, rect: layout.capsuleCell(rows - 1, rows: rows)))
        }
        if isOpen {
            result += rest.enumerated().map { LauncherTarget(id: .app($0.element.id), rect: layout.drawerCell($0.offset, count: rest.count, rows: rows)) }
        }
        return result
    }

    private func toggle(_ value: Bool) {
        withAnimation(.snappy(duration: 0.22)) { isOpen = value }
    }

    /// ボタンに触れたらすぐ開く。そのまま滑らせて、引き出しの中を選ぶこともできる
    private func began(_ kind: LauncherTarget.Kind?) {
        openedNow = kind == .more && !isOpen
        if openedNow { toggle(true) }
    }

    private func ended(_ kind: LauncherTarget.Kind?) {
        switch kind {
        case .some(.app(let id)):
            if let item = items.first(where: { $0.id == id }) { open(item) }
        case .some(.more):
            if !openedNow { toggle(false) }
        case .none:
            if isOpen { toggle(false) }
        }
        openedNow = false
    }
}
