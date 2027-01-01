import SwiftUI

/// ランチャーの見た目。設定で切り替える
enum LauncherDesign: String, CaseIterable, Identifiable {
    case column, dial, rail, grid, arc

    var id: String { rawValue }

    var title: String {
        switch self {
        case .column: return "右端の列だけ"
        case .dial: return "親指ダイヤル"
        case .rail: return "親指レール"
        case .grid: return "ガラスのグリッド"
        case .arc: return "3重の弧"
        }
    }

    var symbol: String {
        switch self {
        case .column: return "sidebar.right"
        case .dial: return "dial.medium"
        case .rail: return "rectangle.grid.2x2"
        case .grid: return "circle.grid.3x3"
        case .arc: return "dot.radiowaves.left.and.right"
        }
    }

    /// 並びの先頭から、いくつ出すか
    var capacity: Int {
        switch self {
        case .column: return 5
        case .dial: return 7
        case .rail: return 14
        case .grid, .arc: return 16
        }
    }
}

extension Color {
    /// アクセントカラー(ティファニーブルー。MyClip と同じ色)
    static let accentBlue = Color(red: 10 / 255, green: 186 / 255, blue: 181 / 255)
}

// MARK: - 画面の形

/// 端まで含めた画面の大きさと、時計や電池の列の場所。座標は画面の左上が原点
struct Screen: Equatable {
    let width: CGFloat
    let height: CGFloat
    let insets: EdgeInsets
    /// 時計や電池が並ぶ列の幅(iPhone Duo の閉じた状態・開いた横向き。無ければ 0)
    let rail: CGFloat
    /// 列が右にあるか
    let railTrailing: Bool

    init(size: CGSize, insets: EdgeInsets) {
        width = size.width
        height = size.height
        self.insets = insets
        let side = max(insets.leading, insets.trailing)
        rail = side >= 60 ? side : 0
        railTrailing = insets.trailing >= insets.leading
    }

    /// 列を除いた、自由に使える範囲の左右
    var minX: CGFloat { insets.leading }
    var maxX: CGFloat { width - insets.trailing }
    var top: CGFloat { max(insets.top, 20) }
    var bottom: CGFloat { height - max(insets.bottom, 18) }
    /// 時計や電池の表示のすぐ下(カレンダーの右端の列と同じ目安)
    var railTop: CGFloat { height > 660 && width < 600 ? 176 : 128 }

    /// 右端に縦に並べる5個の場所
    var columnPlace: (rect: CGRect, slot: CGFloat) {
        let count: CGFloat = 5
        let room = (bottom - railTop) / count
        if rail > 0, room >= 76 {
            let slot = min(96, room)
            return (CGRect(x: railTrailing ? width - rail : 0, y: bottom - slot * count, width: rail, height: slot * count), slot)
        }
        // 列がない(開いた縦向き)か、縦が足りないときは、画面の右端に置く
        let slot = min(96, (bottom - top) / count)
        return (CGRect(x: maxX - 84, y: bottom - slot * count, width: 84, height: slot * count), slot)
    }
}

// MARK: - 共通の部品

/// 左上の日付と見出し。触れている間は、そのアプリの名前に変わる
struct HeaderText: View {
    let hotTitle: String?

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 2) {
                Text(context.date.launcherText)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(hotTitle.map { "\($0)を開く" } ?? "何を開く？")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(hotTitle == nil ? Color.white : Color.accentBlue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .allowsHitTesting(false)
    }
}

extension Date {
    var launcherText: String {
        formatted(.dateTime.month().day().weekday(.wide).locale(Locale(identifier: "ja_JP")))
    }
}

/// 設定を開くボタン
struct GearButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("設定")
    }
}

// MARK: - 押す・滑らせて選ぶ、の共通の動き

/// 1つのアプリを置く場所
struct Spot: Identifiable {
    let index: Int
    let rect: CGRect

    var id: Int { index }
}

/// 決めた場所にアプリを置き、押して離すと開く。押したまま滑らせると選び直せる。
/// 何もない所で離すと、やめる
struct SpotField<Cell: View>: View {
    let items: [LauncherItem]
    let spots: [Spot]
    @Binding var hot: UUID?
    let open: (LauncherItem) -> Void
    @ViewBuilder let cell: (LauncherItem, Int, Bool) -> Cell

    @GestureState private var touching = false
    @State private var active = false

    var body: some View {
        ZStack {
            Color.clear
            ForEach(spots) { spot in
                let item = items[spot.index]
                cell(item, spot.index, hot == item.id)
                    .frame(width: spot.rect.width, height: spot.rect.height)
                    .scaleEffect(hot == item.id ? 1.08 : 1)
                    .animation(.easeOut(duration: 0.12), value: hot == item.id)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { open(item) }
                    .position(x: spot.rect.midX, y: spot.rect.midY)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .updating($touching) { _, state, _ in state = true }
                .onChanged { value in
                    active = true
                    let next = item(at: value.location)?.id
                    if hot != next { hot = next }
                }
                .onEnded { value in
                    let chosen = item(at: value.location)
                    active = false
                    hot = nil
                    if let chosen { open(chosen) }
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
    }

    private func item(at point: CGPoint) -> LauncherItem? {
        let near = spots
            .filter { $0.rect.insetBy(dx: -8, dy: -8).contains(point) }
            .min { distance($0, point) < distance($1, point) }
        return near.map { items[$0.index] }
    }

    private func distance(_ spot: Spot, _ point: CGPoint) -> CGFloat {
        hypot(spot.rect.midX - point.x, spot.rect.midY - point.y)
    }
}
