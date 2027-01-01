import SwiftUI

/// 右端の輪を親指で回すか、なぞって選び、離すと開く。
/// 動きは操作見本(HTML)と同じ決まりで作ってある
struct DialDesign: View {
    let screen: Screen
    let items: [LauncherItem]
    /// true なら輪は止めたまま、指の下のアプリを選ぶ
    let slide: Bool
    /// true なら、指を離したときにすぐ開く
    let openOnLift: Bool
    let open: (LauncherItem) -> Void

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

    init(screen: Screen, items: [LauncherItem], slide: Bool, openOnLift: Bool, open: @escaping (LauncherItem) -> Void) {
        self.screen = screen
        self.items = items
        self.slide = slide
        self.openOnLift = openOnLift
        self.open = open
        let middle = max(0, (items.count - 1) / 2)
        _selected = State(initialValue: middle)
        _offset = State(initialValue: slide ? Double(items.count - 1) / 2 : Double(middle))
    }

    private var shape: DialShape { DialShape(screen: screen, count: items.count) }

    var body: some View {
        let shape = self.shape
        ZStack {
            DialFace(offset: offset, selected: selected, items: items, shape: shape, leading: screen.minX + 24)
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
    }

    private var middle: Double { Double(items.count - 1) / 2 }

    private func select(_ index: Int) {
        let next = min(max(index, 0), items.count - 1)
        if next != selected { selected = next }
    }

    /// 輪を、選んだアプリが真横に来る位置で止める(なぞる方式では動かさない)
    private func settle() {
        withAnimation(.snappy(duration: 0.25)) { offset = slide ? middle : Double(selected) }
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
        if slide { select(under(point)) }
    }

    private func under(_ point: CGPoint) -> Int {
        Int((shape.angle(of: point) / shape.step + middle).rounded())
    }

    private func move(to point: CGPoint) {
        guard var now = touch else { return }
        if hypot(point.x - now.start.x, point.y - now.start.y) > 9 { now.moved = true }
        now.outside = now.moved && point.x < shape.center.x - shape.radius - 36
        touch = now
        guard now.moved, !now.outside else { return }
        if slide {
            select(under(point))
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

/// 輪の大きさと位置
struct DialShape {
    let center: CGPoint
    let radius: CGFloat
    let iconRadius: CGFloat
    /// 隣のアプリとの角度
    let step: Double
    let hitRadius: CGFloat
    let iconScale: CGFloat

    init(screen: Screen, count: Int) {
        // 時計と電池の列が右にあるときは、その下に輪を収める
        let top = screen.rail > 0 && screen.railTrailing ? screen.railTop - 12 : screen.top + 30
        radius = min(250, screen.width * 0.5, (screen.height - top - 16) / 2)
        center = CGPoint(x: screen.width, y: min(screen.height - 16 - radius, max(top + radius, screen.height * 0.47)))
        let few = count < 6
        step = (few ? 31.0 : count == 6 ? 28.0 : 25.0) * .pi / 180
        iconRadius = radius * (few ? 0.72 : count == 6 ? 0.75 : 0.78)
        hitRadius = few ? 42 : count == 6 ? 38 : 34
        iconScale = min(1.1, max(0.78, radius / 225)) * (few ? 1 : count == 6 ? 0.92 : 0.84)
    }

    func circle(_ r: CGFloat) -> CGRect {
        CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
    }

    /// 真左を 0、下まわりを正とした角度
    func angle(of point: CGPoint) -> Double {
        atan2(Double(point.y - center.y), Double(max(12, center.x - point.x)))
    }

    func point(at angle: Double) -> CGPoint {
        CGPoint(x: center.x - iconRadius * CGFloat(cos(angle)), y: center.y + iconRadius * CGFloat(sin(angle)))
    }

    func distance(from p: CGPoint, to index: Int, offset: Double) -> CGFloat {
        let q = point(at: (Double(index) - offset) * step)
        return hypot(p.x - q.x, p.y - q.y)
    }
}

/// 輪の絵。offset を少しずつ変えながら描き直すので、アイコンは弧に沿って動く
private struct DialFace: View, Animatable {
    var offset: Double
    let selected: Int
    let items: [LauncherItem]
    let shape: DialShape
    let leading: CGFloat

    var animatableData: Double {
        get { offset }
        set { offset = newValue }
    }

    var body: some View {
        ZStack {
            Color.clear
                .frame(width: shape.radius * 2, height: shape.radius * 2)
                .glassEffect(.regular, in: .circle)
                .position(shape.center)
            Circle()
                .fill(.black)
                .stroke(.white.opacity(0.25), lineWidth: 1)
                .frame(width: shape.radius * 0.8, height: shape.radius * 0.8)
                .position(shape.center)

            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let angle = (Double(index) - offset) * shape.step
                let point = shape.point(at: angle)
                let on = index == selected
                let visible = abs(angle) < 1.6

                Image(systemName: item.symbol)
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(on ? Color.black : Color.white)
                    .frame(width: 66, height: 66)
                    .background(Circle().fill(Color.accentBlue).opacity(on ? 1 : 0))
                    .scaleEffect((on ? 1.3 : 1) * shape.iconScale)
                    .animation(.easeOut(duration: 0.12), value: on)
                    .position(point)
                    .opacity(visible ? 1 : 0)

                name(item, index: index, y: point.y, on: on)
                    .opacity(visible ? 1 : 0)
            }
        }
    }

    private func name(_ item: LauncherItem, index: Int, y: CGFloat, on: Bool) -> some View {
        // 名前は、輪にかからない幅まで縮める
        let dy = y - shape.center.y
        let edge = shape.center.x - sqrt(max(0, shape.radius * shape.radius - dy * dy))
        let room = max(60, edge - 16 - leading)
        let far = CGFloat(abs(index - selected))
        return Text(item.title)
            .font(.system(size: on ? 34 : min(20, max(15, 23 - 2.5 * far)), weight: on ? .semibold : .regular))
            .foregroundStyle(on ? Color.white : Color.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .frame(width: room, height: 44, alignment: .leading)
            .position(x: leading + room / 2, y: y + CGFloat(index - selected) * 3)
    }
}
