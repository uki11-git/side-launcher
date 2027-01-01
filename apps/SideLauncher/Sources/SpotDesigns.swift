import SwiftUI

// MARK: - 親指レール

/// 右端の帯に5個、その左に9個
struct RailDesign: View {
    let screen: Screen
    let items: [LauncherItem]
    @Binding var hot: UUID?
    let open: (LauncherItem) -> Void

    var body: some View {
        let place = screen.columnPlace
        let bar = place.rect.insetBy(dx: (place.rect.width - 74) / 2, dy: 0)
        ZStack {
            RoundedRectangle(cornerRadius: 37, style: .continuous)
                .fill(Color.accentBlue)
                .frame(width: bar.width, height: bar.height)
                .position(x: bar.midX, y: bar.midY)
                .allowsHitTesting(false)
            SpotField(items: items, spots: spots(place: place, bar: bar), hot: $hot, open: open) { item, index, isHot in
                if index < 5 {
                    label(item, icon: 30, text: 12, weight: .bold)
                        .foregroundStyle(.black)
                        .background(Capsule().fill(.white.opacity(isHot ? 0.55 : 0)))
                } else {
                    label(item, icon: 32, text: 14, weight: .medium)
                        .foregroundStyle(isHot ? Color.black : Color.white)
                        .glassEffect(isHot ? Glass.regular.tint(Color.accentBlue) : Glass.regular, in: .rect(cornerRadius: 26))
                }
            }
        }
    }

    private func label(_ item: LauncherItem, icon: CGFloat, text: CGFloat, weight: Font.Weight) -> some View {
        VStack(spacing: 6) {
            Image(systemName: item.symbol)
                .font(.system(size: icon, weight: .medium))
                .frame(height: icon + 8)
            Text(item.title)
                .font(.system(size: text, weight: weight))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func spots(place: (rect: CGRect, slot: CGFloat), bar: CGRect) -> [Spot] {
        // 帯の中は、上から順に
        var result = (0..<min(5, items.count)).map { i in
            Spot(index: i, rect: CGRect(x: bar.minX + 4, y: bar.minY + CGFloat(i) * place.slot + 4, width: bar.width - 8, height: place.slot - 8))
        }
        // 左の9個は、親指に近い右下へ寄せる
        let columnOnRight = place.rect.midX > screen.width / 2
        let right = columnOnRight ? min(screen.maxX - (screen.rail > 0 ? 12 : 20), place.rect.minX - 12) : screen.maxX - 20
        let width = min(420, right - screen.minX - 20)
        let gap: CGFloat = 12
        let side = (width - gap * 2) / 3
        let height = min(136, (screen.bottom - screen.top - 100 - gap * 2) / 3)
        let top = screen.bottom - height * 3 - gap * 2
        for i in 5..<max(5, min(14, items.count)) {
            let n = i - 5
            result.append(Spot(index: i, rect: CGRect(
                x: right - width + CGFloat(n % 3) * (side + gap),
                y: top + CGFloat(n / 3) * (height + gap),
                width: side, height: height)))
        }
        return result
    }
}

// MARK: - ガラスのグリッド

/// 4列×4段。親指に近い右下へ寄せる
struct GridDesign: View {
    let screen: Screen
    let items: [LauncherItem]
    @Binding var hot: UUID?
    let open: (LauncherItem) -> Void

    var body: some View {
        SpotField(items: items, spots: spots, hot: $hot, open: open) { item, _, isHot in
            VStack(spacing: 6) {
                Image(systemName: item.symbol)
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(isHot ? Color.black : Color.accentBlue)
                    .frame(width: 60, height: 60)
                    .glassEffect(isHot ? Glass.regular.tint(Color.accentBlue) : Glass.regular, in: .circle)
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }

    private var spots: [Spot] {
        let right = screen.maxX - 14
        let width = min(420, right - screen.minX - 14)
        let side = width / 4
        let rows = CGFloat((items.count + 3) / 4)
        let height = min(100, (screen.bottom - screen.top - 90) / 4)
        let top = screen.bottom - height * rows
        return items.indices.map { i in
            Spot(index: i, rect: CGRect(
                x: right - width + CGFloat(i % 4) * side,
                y: top + CGFloat(i / 4) * height,
                width: side, height: height))
        }
    }
}

// MARK: - 3重の弧

/// 右下を中心にした3重の弧。内側ほどよく使うもの
struct ArcDesign: View {
    let screen: Screen
    let items: [LauncherItem]
    /// 円の中心の高さ(画面の下からの割合)
    let lift: Double
    @Binding var hot: UUID?
    let open: (LauncherItem) -> Void

    private struct Ring {
        let first: Int
        let count: Int
        let radius: CGFloat
        let size: CGFloat
    }

    private static let rings = [
        Ring(first: 0, count: 3, radius: 105, size: 62),
        Ring(first: 3, count: 5, radius: 195, size: 58),
        Ring(first: 8, count: 8, radius: 285, size: 52),
    ]

    private var scale: CGFloat {
        let wide = (screen.maxX - screen.minX) / 382
        let tall = (screen.bottom - screen.top - 90) / 400
        return min(1, max(0.6, min(wide, tall)))
    }

    private var center: CGPoint {
        // 外側の弧が見出しに重ならず、内側の弧が画面の下へ出ない範囲に収める
        let highest = screen.top + 100 + 285 * scale
        let lowest = screen.height - 20
        let y = screen.height * (1 - lift)
        return CGPoint(x: screen.maxX - 42, y: min(lowest, max(highest, y)))
    }

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .stroke(.white.opacity(0.12), lineWidth: 1)
                    .frame(width: Self.rings[i].radius * 2 * scale, height: Self.rings[i].radius * 2 * scale)
                    .position(center)
            }
            .allowsHitTesting(false)
            SpotField(items: items, spots: spots, hot: $hot, open: open) { item, index, isHot in
                let ring = index < 3 ? 0 : index < 8 ? 1 : 2
                Image(systemName: item.symbol)
                    .font(.system(size: Self.rings[ring].size * scale * 0.42, weight: .medium))
                    .foregroundStyle(isHot || ring == 0 ? Color.black : Color.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .glassEffect(glass(ring: ring, isHot: isHot), in: .circle)
            }
        }
    }

    private func glass(ring: Int, isHot: Bool) -> Glass {
        if isHot { return Glass.regular.tint(ring == 0 ? Color.white : Color.accentBlue) }
        switch ring {
        case 0: return Glass.regular.tint(Color.accentBlue)
        case 1: return Glass.regular.tint(Color.accentBlue.opacity(0.4))
        default: return Glass.regular
        }
    }

    private var spots: [Spot] {
        var result: [Spot] = []
        for ring in Self.rings {
            for n in 0..<ring.count where ring.first + n < items.count {
                // 左やや下(172度)から、ほぼ真上(264度)まで
                let degrees = 172 + 92 * Double(n) / Double(ring.count - 1)
                let angle = degrees * .pi / 180
                let size = ring.size * scale
                let x = center.x + ring.radius * scale * CGFloat(cos(angle))
                let y = center.y + ring.radius * scale * CGFloat(sin(angle))
                result.append(Spot(index: ring.first + n, rect: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)))
            }
        }
        return result
    }
}
