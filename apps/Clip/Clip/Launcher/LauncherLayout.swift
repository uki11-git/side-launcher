import SwiftUI
import UIKit

/// 右端の列の置き場所。座標は画面の左上が原点。
/// 絵を描く SwiftUI 側と、触れる範囲を決める UIKit 側の両方が、同じ計算を使う
struct LauncherLayout: Equatable {
    var size: CGSize = .zero
    var insets: UIEdgeInsets = .zero

    /// 一番長い列(丸7個)の高さ
    private static let columnHeight: CGFloat = 404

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

    /// 時計と電池が列の上にあり、その下にも十分な高さがあるか(閉じた状態と、開いた横向き)
    private var isTall: Bool { size.height > 600 }

    /// 時計や電池の表示のすぐ下。
    /// 画面収録などの印が上に出ると、時計と電池が下へずれる(電池の下端が約 208)。その分も空けておく
    var top: CGFloat {
        guard hasRail else { return max(insets.top, 20) + 8 }
        return isTall ? 212 : 128
    }

    /// ダイヤルの輪の上端。触れている間だけ出るので、ふだんの電池の位置に合わせる
    var dialTop: CGFloat {
        guard hasRail, trailing else { return top + 24 }
        return isTall ? 164 : 116
    }

    /// 時計や電池の列の中では、iOS 標準のボタンと同じく、画面の下から 24 まで使う
    var bottom: CGFloat { size.height - (hasRail ? 24 : max(insets.bottom, 24)) }

    /// 縦が足りない向きでは、全体を同じ割合で縮める
    var scale: CGFloat { min(1, max(0.5, (bottom - top) / Self.columnHeight)) }

    /// 列の上下の中心。時計と電池が列の上にあるときは、その下の空きの中央。ないときは、画面の中央
    var centerY: CGFloat { hasRail ? (top + bottom) / 2 : size.height / 2 }

    private func square(centerY: CGFloat, side: CGFloat) -> CGRect {
        CGRect(x: midX - side / 2, y: centerY - side / 2, width: side, height: side)
    }

    // MARK: 一覧の右上のボタン

    /// 一覧の右端
    private var listRight: CGFloat {
        guard hasRail else { return size.width - insets.right - extraRightInset - 20 }
        return trailing ? size.width - insets.right : size.width - 20
    }

    /// 見出し「MyClip」の上下の中心。実機のスクリーンショットから測った(閉じた状態は 48、開いた縦向きは 82 + 25)
    private var headerY: CGFloat { hasRail ? 48 : max(48, insets.top + 25) }

    /// 右から数えた丸(0: 設定か完了、1: 選択かごみ箱)
    func header(_ index: Int) -> CGRect {
        CGRect(x: listRight - 44 - 52 * CGFloat(index), y: headerY - 22, width: 44, height: 44)
    }

    /// 選択中だけ出す「すべて選択」
    var selectAll: CGRect {
        CGRect(x: header(1).minX - 8 - 108, y: headerY - 22, width: 108, height: 44)
    }

    // MARK: なぞると大きくなる列

    func circle(_ index: Int, count: Int) -> CGRect {
        square(centerY: centerY + 60 * (CGFloat(index) - CGFloat(count - 1) / 2) * scale, side: 44 * scale)
    }

    // MARK: カプセル

    func capsule(rows: Int) -> CGRect {
        let height = (50 * CGFloat(rows) + 8) * scale
        return CGRect(x: midX - 24 * scale, y: centerY - height / 2, width: 48 * scale, height: height)
    }

    func capsuleCell(_ index: Int, rows: Int) -> CGRect {
        let frame = capsule(rows: rows)
        return CGRect(x: frame.minX, y: frame.minY + (4 + 50 * CGFloat(index)) * scale, width: frame.width, height: 50 * scale)
    }

    // MARK: 引き出し

    func drawer(count: Int, rows columnRows: Int) -> CGRect {
        let column = capsule(rows: columnRows)
        let rows = CGFloat((count + 2) / 3)
        let width = min(262, (trailing ? column.minX : size.width - column.maxX) - 30)
        let height = rows * 86 * scale + 22
        let x = trailing ? column.minX - 14 - width : column.maxX + 14
        // 列と同じ高さを中心に。画面からはみ出すときだけ、ずらす
        let y = max(insets.top + 8, min(size.height - 16 - height, centerY - height / 2))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    func drawerCell(_ index: Int, count: Int, rows: Int) -> CGRect {
        let frame = drawer(count: count, rows: rows).insetBy(dx: 8, dy: 11)
        let width = frame.width / 3
        return CGRect(x: frame.minX + width * CGFloat(index % 3), y: frame.minY + 86 * scale * CGFloat(index / 3), width: width, height: 86 * scale)
    }

    // MARK: ダイヤル

    func dial(count: Int) -> DialShape { DialShape(layout: self, count: count) }

    func dialButton(count: Int) -> CGRect {
        square(centerY: centerY, side: 68 * scale)
    }

    // MARK: 触れる範囲

    /// 何も開いていないときに、ボタンとして受け取る範囲。ここ以外は Clip の一覧に渡す
    func touchAreas(design: LauncherDesign, count: Int, selecting: Bool) -> [CGRect] {
        // 右上のボタンは、下の一覧を押したいときの邪魔にならないように、広げすぎない
        var areas = [header(0), header(1)].map { $0.insetBy(dx: -4, dy: -4) }
        if selecting {
            areas.append(selectAll.insetBy(dx: -4, dy: -4))
            return areas
        }
        guard count > 0 else { return areas }
        switch design {
        case .magnify:
            areas += (0..<count).map { circle($0, count: count).insetBy(dx: -8, dy: -8) }
        case .capsule:
            areas.append(capsule(rows: count).insetBy(dx: -8, dy: -7))
        case .drawer:
            areas.append(capsule(rows: Self.drawerRows(count: count)).insetBy(dx: -8, dy: -7))
        case .dial:
            areas.append(dialButton(count: count).insetBy(dx: -8, dy: -7))
        }
        return areas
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
        center = CGPoint(x: size.width, y: min(size.height - 16 - radius, max(top + radius, layout.centerY)))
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
