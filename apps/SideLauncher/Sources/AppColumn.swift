import SwiftUI

// MARK: - アプリの列

/// 縦に並んだアプリ。
/// - 押して離すと開く。押したまま上下に滑らせると選び直せる。列の外へ外して離すと、やめる
/// - 長押しすると並べ替えに入り、そのまま上下に動かせる
struct AppColumn: View {
    @EnvironmentObject private var store: LauncherStore
    /// この列に出すアプリ(並びの先頭から)
    let items: [LauncherItem]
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
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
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
        .frame(width: width, height: slot * CGFloat(items.count), alignment: .top)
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
                .glassEffect(isHot ? Glass.regular.tint(Color.accentBlue) : Glass.regular, in: .circle)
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
        min(max(Int(y / slot), 0), max(items.count - 1, 0))
    }

    private func begin(at point: CGPoint) {
        guard !items.isEmpty else { return }
        active = true
        moved = false
        if editing {
            grab(at: point.y)
            return
        }
        hot = items[index(at: point.y)].id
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
            let last = CGFloat(items.count - 1) * slot
            dragY = min(max(point.y - grabOffset, -10), last + 10)
            let target = index(at: dragY + slot / 2)
            if let from = items.firstIndex(where: { $0.id == dragged }), from != target {
                withAnimation(.snappy(duration: 0.2)) {
                    store.items.move(fromOffsets: IndexSet(integer: from), toOffset: target > from ? target + 1 : target)
                }
            }
            return
        }
        guard moved, !editing else { return }
        // 列から少しはみ出しても選んだままにし、大きく外れたら「やめる」
        let inside = point.x > -40 && point.x < width + 40
            && point.y > -14 && point.y < slot * CGFloat(items.count) + 14
        let next = inside ? items[index(at: point.y)].id : nil
        if hot != next { hot = next }
    }

    private func grab(at y: CGFloat) {
        let i = index(at: y)
        grabOffset = y - CGFloat(i) * slot
        dragY = CGFloat(i) * slot
        dragged = items[i].id
    }

    private func finish() {
        guard active else { return }
        let chosen = dragged == nil ? items.first { $0.id == hot } : nil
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
