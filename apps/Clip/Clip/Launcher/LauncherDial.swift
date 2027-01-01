import SwiftUI
import UIKit
import ClipKit

/// ふだんはボタン1つ。
/// - 触れるとダイヤルが広がり、そのままなぞって離すと開く
/// - ポンと押すとダイヤルが開いたままになり、輪を回して選べる。外側を押すと閉じる
@available(iOS 26.0, *)
struct DialLauncher: View {
    let layout: LauncherLayout
    let items: [LauncherItem]
    let theme: ClipTheme
    let slide: Bool
    let openOnLift: Bool
    @Binding var isOpen: Bool
    let open: (LauncherItem) -> Void

    /// ボタンから指を離していない間
    @State private var holding = false
    @State private var moved = false
    @State private var hot: Int?
    @GestureState private var touching = false

    var body: some View {
        let shape = layout.dial(count: items.count)
        let rect = layout.dialButton(count: items.count)
        ZStack(alignment: .topLeading) {
            if isOpen {
                Color.black.opacity(0.35)
                    .contentShape(Rectangle())
                    .onTapGesture { toggle(false) }
                    .transition(.opacity)
                Group {
                    if holding {
                        DialFace(offset: shape.middle, selected: hot, items: items, shape: shape, leading: 16)
                            .allowsHitTesting(false)
                    } else {
                        DialDesign(shape: shape, items: items, slide: slide, openOnLift: openOnLift, leading: 16,
                                   open: open, close: { toggle(false) })
                    }
                }
                .transition(.scale(scale: 0.5, anchor: UnitPoint(x: 1, y: shape.center.y / max(1, layout.size.height))).combined(with: .opacity))
            }
            CircleSymbol(symbol: "square.grid.2x2", side: rect.width, color: theme.onStrong)
                .glassEffect(.regular.tint(theme.strong), in: .circle)
                .opacity(isOpen ? 0 : 1)
                .contentShape(Circle())
                .gesture(drag(shape))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("アプリのダイヤル")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { toggle(true) }
                .position(x: rect.midX, y: rect.midY)
                .allowsHitTesting(!isOpen || holding)
        }
        .onChange(of: touching) { _, now in
            // iOS に割り込まれて、離したときの処理が呼ばれなかった
            if !now, holding {
                holding = false
                hot = nil
                toggle(false)
            }
        }
        .sensoryFeedback(trigger: hot) { _, new in new == nil ? nil : .selection }
    }

    private func toggle(_ value: Bool) {
        withAnimation(.snappy(duration: 0.22)) { isOpen = value }
    }

    private func drag(_ shape: DialShape) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(LauncherOverlay.space))
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                if !holding {
                    holding = true
                    moved = false
                    toggle(true)
                }
                if hypot(value.translation.width, value.translation.height) > 14 { moved = true }
                let next = moved ? shape.index(under: value.location) : nil
                if hot != next { hot = next }
            }
            .onEnded { _ in
                let chosen = hot
                holding = false
                hot = nil
                if let chosen, items.indices.contains(chosen) {
                    open(items[chosen])
                } else if moved {
                    toggle(false)
                }
                // 動かさずに離したときは、開いたままにする
            }
    }
}

/// 右端の輪を親指で回すか、なぞって選び、離すと開く。
/// 動きは、単体のランチャーの「親指ダイヤル」と同じ決まりで作ってある
@available(iOS 26.0, *)
struct DialDesign: View {
    let shape: DialShape
    let items: [LauncherItem]
    /// true なら輪は止めたまま、指の下のアプリを選ぶ
    let slide: Bool
    /// true なら、指を離したときにすぐ開く
    let openOnLift: Bool
    let leading: CGFloat
    let open: (LauncherItem) -> Void
    let close: () -> Void

    private struct Touch {
        var start: CGPoint
        var angle: Double
        var offset: Double
        var selected: Int
        var moved = false
        var outside = false
    }

    /// 輪の回り具合。真横に来ているアプリの番号(途中は小数)
    @State private var offset: Double
    @State private var selected: Int
    @State private var touch: Touch?
    @GestureState private var touching = false

    init(shape: DialShape, items: [LauncherItem], slide: Bool, openOnLift: Bool, leading: CGFloat,
         open: @escaping (LauncherItem) -> Void, close: @escaping () -> Void) {
        self.shape = shape
        self.items = items
        self.slide = slide
        self.openOnLift = openOnLift
        self.leading = leading
        self.open = open
        self.close = close
        let middle = max(0, (items.count - 1) / 2)
        _selected = State(initialValue: middle)
        _offset = State(initialValue: slide ? shape.middle : Double(middle))
    }

    var body: some View {
        ZStack {
            DialFace(offset: offset, selected: selected, items: items, shape: shape, leading: leading)
                .allowsHitTesting(false)
            Color.clear
                .contentShape(Path(ellipseIn: shape.circle(shape.radius + 24)))
                .gesture(drag)
        }
        .onChange(of: touching) { _, now in
            if !now, let touch { cancel(touch) }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(items.indices.contains(selected) ? items[selected].title : "")
        .accessibilityHint("上下にスワイプで選び、ダブルタップで開く")
        .accessibilityAddTraits(.isButton)
        .accessibilityAdjustableAction { direction in
            select(selected + (direction == .increment ? 1 : -1))
            settle()
        }
        .accessibilityAction { launch() }
        .accessibilityAction(.escape) { close() }
    }

    private func select(_ index: Int) {
        let next = min(max(index, 0), items.count - 1)
        if next != selected { selected = next }
    }

    /// 輪を、選んだアプリが真横に来る位置で止める(なぞる方式では動かさない)
    private func settle() {
        withAnimation(.snappy(duration: 0.25)) { offset = slide ? shape.middle : Double(selected) }
    }

    private func launch() {
        guard items.indices.contains(selected) else { return }
        open(items[selected])
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                if touch == nil { begin(at: value.startLocation) }
                move(to: value.location)
            }
            .onEnded { _ in finish() }
    }

    private func begin(at point: CGPoint) {
        touch = Touch(start: point, angle: shape.angle(of: point), offset: offset, selected: selected)
        if slide, let index = shape.index(under: point) { select(index) }
    }

    private func move(to point: CGPoint) {
        guard var now = touch else { return }
        if hypot(point.x - now.start.x, point.y - now.start.y) > 9 { now.moved = true }
        now.outside = now.moved && point.x < shape.center.x - shape.radius - 36
        touch = now
        guard now.moved, !now.outside else { return }
        if slide {
            if let index = shape.index(under: point) { select(index) }
        } else {
            let last = Double(items.count - 1)
            var next = now.offset - (shape.angle(of: point) - now.angle) / shape.step
            // 端まで来たら、重くする
            if next < 0 { next *= 0.3 }
            if next > last { next = last + (next - last) * 0.3 }
            offset = next
            select(Int(next.rounded()))
        }
    }

    private func finish() {
        guard let now = touch else { return }
        if now.outside {
            cancel(now)
            return
        }
        touch = nil
        if now.moved {
            settle()
            if openOnLift { launch() }
        } else if let hit = items.indices.first(where: { shape.distance(from: now.start, to: $0, offset: offset) < shape.hitRadius }) {
            // 回さずにアイコンを押した
            select(hit)
            settle()
            launch()
        } else if hypot(now.start.x - shape.center.x, now.start.y - shape.center.y) < shape.hole {
            // 真ん中の穴を押したら、閉じる
            select(now.selected)
            close()
        } else {
            select(now.selected)
        }
    }

    private func cancel(_ now: Touch) {
        touch = nil
        select(now.selected)
        settle()
    }
}

/// 輪の絵。offset を少しずつ変えながら描き直すので、アイコンは弧に沿って動く
@available(iOS 26.0, *)
struct DialFace: View, Animatable {
    var offset: Double
    let selected: Int?
    let items: [LauncherItem]
    let shape: DialShape
    /// 名前を出してよい左端
    let leading: CGFloat

    var animatableData: Double {
        get { offset }
        set { offset = newValue }
    }

    var body: some View {
        ZStack {
            Color.clear
                .frame(width: shape.radius * 2, height: shape.radius * 2)
                .glassEffect(.regular.tint(Color(white: 0.1).opacity(0.82)), in: .circle)
                .position(shape.center)
            Circle()
                .fill(.black.opacity(0.5))
                .stroke(.white.opacity(0.3), lineWidth: 1)
                .frame(width: shape.hole * 2, height: shape.hole * 2)
                .position(shape.center)

            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                icon(item, index: index)
            }

            if let selected, items.indices.contains(selected) {
                chip(items[selected].title, y: shape.point(at: (Double(selected) - offset) * shape.step).y)
            }
        }
    }

    private func icon(_ item: LauncherItem, index: Int) -> some View {
        let angle = (Double(index) - offset) * shape.step
        let on = index == selected
        return Image(systemName: item.symbol)
            .font(.system(size: 30, weight: .medium))
            .foregroundStyle(on ? Color.black : Color.white)
            .frame(width: 66, height: 66)
            .background(Circle().fill(Color(uiColor: .clipTiffany)).opacity(on ? 1 : 0))
            .scaleEffect((on ? 1.3 : 1) * shape.iconScale)
            .animation(.easeOut(duration: 0.12), value: on)
            .position(shape.point(at: angle))
            .opacity(abs(angle) < 1.6 ? 1 : 0)
    }

    /// 選んでいるアプリの名前。輪の左に、かからない幅で出す
    private func chip(_ title: String, y: CGFloat) -> some View {
        let dy = y - shape.center.y
        let edge = shape.center.x - sqrt(max(0, shape.radius * shape.radius - dy * dy))
        let room = max(70, edge - 12 - leading)
        return NameChip(title: title, theme: .black, size: 28)
            .minimumScaleFactor(0.5)
            .frame(width: room, alignment: .trailing)
            .position(x: leading + room / 2, y: y)
    }
}
