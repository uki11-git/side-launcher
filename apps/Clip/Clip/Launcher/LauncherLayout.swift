import SwiftUI
import UIKit

/// 右端の列の置き場所。座標は画面の左上が原点。
/// 絵を描く SwiftUI 側と、触れる範囲を決める UIKit 側の両方が、同じ計算を使う
struct LauncherLayout: Equatable {
    var size: CGSize = .zero
    var insets: UIEdgeInsets = .zero

    /// ボタンの列の、もともとの高さ
    private static let columnHeight: CGFloat = 440

    /// 時計や電池が並ぶ列があるか(iPhone Duo の閉じた状態と、開いた横向き)
    var hasRail: Bool { max(insets.left, insets.right) >= 60 }
    /// 列が右にあるか
    var trailing: Bool { !hasRail || insets.right >= insets.left }
    /// 時計や電池の列がない向きでは、Clip の一覧の右を空けて、そこに列を置く
    var extraRightInset: CGFloat { hasRail ? 0 : 76 }

    /// 列の中心。時計や電池の表示の中心(画面の端から 48)に合わせる
    var midX: CGFloat {
        guard hasRail else { return size.width - insets.right - 42 }
        return trailing ? size.width - 48 : 48
    }

    /// 閉じた状態の縦持ちか
    private var isClosed: Bool { size.height > 660 && size.width < 600 }

    /// 時計や電池の表示のすぐ下。
    /// 閉じた状態では、画面収録などの印が上に出ると、時計と電池が下へずれる(電池の下端が約 208)。その分も空けておく
    var top: CGFloat {
        guard hasRail else { return max(insets.top, 20) + 8 }
        return isClosed ? 212 : 128
    }

    /// ダイヤルの輪の上端。触れている間だけ出るので、ふだんの電池の位置に合わせる
    var dialTop: CGFloat {
        guard hasRail, trailing else { return top + 24 }
        return isClosed ? 164 : 116
    }

    /// 時計や電池の列の中では、iOS 標準のボタンと同じく、画面の下から 24 まで使う
    var bottom: CGFloat { size.height - (hasRail ? 24 : max(insets.bottom, 24)) }

    /// 縦が足りない向きでは、全体を同じ割合で縮める
    var scale: CGFloat { min(1, max(0.5, (bottom - top) / Self.columnHeight)) }

    /// 列の上端。親指が届くように、下へ寄せる
    private var origin: CGFloat { bottom - Self.columnHeight * scale }

    private func square(centerY: CGFloat, side: CGFloat) -> CGRect {
        CGRect(x: midX - side / 2, y: centerY - side / 2, width: side, height: side)
    }

    // MARK: Clip の選択と設定

    /// 上に並ぶ丸(0: 選択、1: 設定)
    func control(_ index: Int, design: LauncherDesign, count: Int) -> CGRect {
        var y = origin + (22 + 52 * CGFloat(index)) * scale
        if design == .dial {
            // ダイヤルのボタンに重ならないように、その上に置く
            let limit = dial(count: count).center.y - (86 + 52 * CGFloat(1 - index)) * scale
            y = min(y, limit)
        }
        return square(centerY: y, side: 44 * scale)
    }

    // MARK: なぞると大きくなる列

    /// 0 は「…」、1 からがアプリ
    func circle(_ index: Int) -> CGRect {
        square(centerY: origin + (22 + 56 * CGFloat(index)) * scale, side: 44 * scale)
    }

    // MARK: カプセル

    func capsule(rows: Int) -> CGRect {
        let height = (46 * CGFloat(rows) + 8) * scale
        return CGRect(x: midX - 24 * scale, y: bottom - height, width: 48 * scale, height: height)
    }

    func capsuleCell(_ index: Int, rows: Int) -> CGRect {
        let frame = capsule(rows: rows)
        return CGRect(x: frame.minX, y: frame.minY + (4 + 46 * CGFloat(index)) * scale, width: frame.width, height: 46 * scale)
    }

    // MARK: 引き出し

    func drawer(count: Int, rows columnRows: Int) -> CGRect {
        let column = capsule(rows: columnRows)
        let rows = CGFloat((count + 2) / 3)
        let width = min(262, (trailing ? column.minX : size.width - column.maxX) - 30)
        let height = rows * 86 * scale + 22
        let x = trailing ? column.minX - 14 - width : column.maxX + 14
        return CGRect(x: x, y: bottom - height, width: width, height: height)
    }

    func drawerCell(_ index: Int, count: Int, rows: Int) -> CGRect {
        let frame = drawer(count: count, rows: rows).insetBy(dx: 8, dy: 11)
        let width = frame.width / 3
        return CGRect(x: frame.minX + width * CGFloat(index % 3), y: frame.minY + 86 * scale * CGFloat(index / 3), width: width, height: 86 * scale)
    }

    // MARK: ダイヤル

    func dial(count: Int) -> DialShape { DialShape(layout: self, count: count) }

    func dialButton(count: Int) -> CGRect {
        square(centerY: dial(count: count).center.y, side: 68 * scale)
    }

    // MARK: 触れる範囲

    /// 何も開いていないときに、列のボタンとして受け取る範囲。ここ以外は Clip の一覧に渡す
    func touchAreas(design: LauncherDesign, count: Int) -> [CGRect] {
        var areas: [CGRect] = []
        switch design {
        case .magnify:
            areas = (0...count).map { circle($0) }
        case .capsule:
            areas = [control(0, design: design, count: count), control(1, design: design, count: count)]
            if count > 0 { areas.append(capsule(rows: count)) }
        case .drawer:
            areas = [control(0, design: design, count: count), control(1, design: design, count: count)]
            if count > 0 { areas.append(capsule(rows: Self.drawerRows(count: count))) }
        case .dial:
            areas = [control(0, design: design, count: count), control(1, design: design, count: count)]
            if count > 0 { areas.append(dialButton(count: count)) }
        }
        return areas.map { $0.insetBy(dx: -8, dy: -7) }
    }

    /// 引き出しのデザインで、列に出す行の数(アプリと、引き出しのボタン)
    static func drawerRows(count: Int) -> Int {
        count > LauncherStore.columnCount ? LauncherStore.columnCount + 1 : count
    }
}

/// ダイヤルの輪の大きさと位置
struct DialShape: Equatable {
    let center: CGPoint
    let radius: CGFloat
    let iconRadius: CGFloat
    /// 隣のアプリとの角度
    let step: Double
    let hitRadius: CGFloat
    let iconScale: CGFloat
    let count: Int

    init(layout: LauncherLayout, count: Int) {
        self.count = count
        let size = layout.size
        let top = layout.dialTop
        radius = max(60, min(250, size.width * 0.5, (size.height - top - 16) / 2))
        center = CGPoint(x: size.width, y: min(size.height - 16 - radius, max(top + radius, size.height * 0.55)))
        let few = count < 6
        step = (few ? 31.0 : count == 6 ? 28.0 : 25.0) * .pi / 180
        iconRadius = radius * (few ? 0.72 : count == 6 ? 0.75 : 0.78)
        hitRadius = few ? 42 : count == 6 ? 38 : 34
        iconScale = min(1.1, max(0.6, radius / 225)) * (few ? 1 : count == 6 ? 0.92 : 0.84)
    }

    var middle: Double { Double(count - 1) / 2 }
    /// 真ん中の穴の大きさ
    var hole: CGFloat { radius * 0.4 }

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

    /// 輪を止めたままなぞったときに、指の下にあるアプリ。穴の中と、輪の外では nil
    func index(under p: CGPoint) -> Int? {
        let distance = hypot(p.x - center.x, p.y - center.y)
        guard count > 0, distance > hole, distance < radius + 40 else { return nil }
        let index = Int((angle(of: p) / step + middle).rounded())
        return min(max(index, 0), count - 1)
    }
}
