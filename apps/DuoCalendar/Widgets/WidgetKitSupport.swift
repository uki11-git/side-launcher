import SwiftUI
import UIKit
import WidgetKit

// ウィジェットを組み立てる道具。
// もとのウィジェットは Scriptable のスクリプト(箱を縦横に並べて作る)だったので、
// 同じ考え方・同じ名前の道具を用意して、見た目をそのまま移せるようにしてある。

// MARK: - 色

/// ライトとダークの色の組
struct WColor {
    let light: UIColor
    let dark: UIColor

    init(light: UIColor, dark: UIColor) {
        self.light = light
        self.dark = dark
    }

    /// ライト・ダークで別の色("#rrggbb")
    init(_ lightHex: String, _ darkHex: String) {
        self.light = UIColor(hex: lightHex)
        self.dark = UIColor(hex: darkHex)
    }

    /// どちらでも同じ色("#rrggbb")。alpha = 濃さ(0〜1)
    init(_ hex: String, alpha: Double = 1) {
        let c = UIColor(hex: hex, alpha: CGFloat(alpha))
        self.light = c
        self.dark = c
    }

    /// ライト・ダークで別の色に、同じ濃さをつける
    init(_ lightHex: String, _ darkHex: String, alpha: Double) {
        self.light = UIColor(hex: lightHex, alpha: CGFloat(alpha))
        self.dark = UIColor(hex: darkHex, alpha: CGFloat(alpha))
    }

    init(_ color: UIColor) {
        self.light = color
        self.dark = color
    }

    static let white = WColor(UIColor.white)
    static let clear = WColor(UIColor.clear)

    func ui(_ isDark: Bool) -> UIColor {
        isDark ? dark : light
    }
}

// MARK: - 文字の形

struct WFont {
    enum Weight {
        case regular, medium, semibold, bold, heavy
    }

    let size: Double
    let weight: Weight

    static func systemFont(_ size: Double) -> WFont { WFont(size: size, weight: .regular) }
    static func mediumSystemFont(_ size: Double) -> WFont { WFont(size: size, weight: .medium) }
    static func semiboldSystemFont(_ size: Double) -> WFont { WFont(size: size, weight: .semibold) }
    static func boldSystemFont(_ size: Double) -> WFont { WFont(size: size, weight: .bold) }
    static func heavySystemFont(_ size: Double) -> WFont { WFont(size: size, weight: .heavy) }

    var swiftUI: Font {
        switch weight {
        case .regular: return Font.system(size: CGFloat(size), weight: .regular)
        case .medium: return Font.system(size: CGFloat(size), weight: .medium)
        case .semibold: return Font.system(size: CGFloat(size), weight: .semibold)
        case .bold: return Font.system(size: CGFloat(size), weight: .bold)
        case .heavy: return Font.system(size: CGFloat(size), weight: .heavy)
        }
    }

    var uiKit: UIFont {
        switch weight {
        case .regular: return UIFont.systemFont(ofSize: CGFloat(size), weight: .regular)
        case .medium: return UIFont.systemFont(ofSize: CGFloat(size), weight: .medium)
        case .semibold: return UIFont.systemFont(ofSize: CGFloat(size), weight: .semibold)
        case .bold: return UIFont.systemFont(ofSize: CGFloat(size), weight: .bold)
        case .heavy: return UIFont.systemFont(ofSize: CGFloat(size), weight: .heavy)
        }
    }
}

// MARK: - 箱・文字・余白・絵

/// ウィジェットの部品 1 つ。箱(中に部品を縦か横に並べる)・文字・余白・絵のどれか
final class WNode: Identifiable {
    enum Kind {
        case stack, text, spacer, image
    }

    let kind: Kind

    // 箱
    var horizontal: Bool = true
    /// 中身のそろえ方。0 = 上(縦並びでは左)、1 = まんなか、2 = 下(縦並びでは右)
    var align: Int = 0
    /// 大きさ。0 のところは中身に合わせる
    var size: CGSize = .zero
    var spacing: Double = 0
    var padding: EdgeInsets = EdgeInsets()
    var backgroundColor: WColor? = nil
    /// 背景を上から下へ色を変えて塗るときの色(いちばん外側だけで使う)
    var backgroundGradient: [WColor] = []
    /// 箱の後ろに敷く絵(箱の大きさいっぱいに伸ばす)
    var backgroundImage: UIImage? = nil
    /// 背景の写真(いちばん外側だけで使う)と、その上に重ねる色(写真を暗く、または明るくする)
    var backgroundPhoto: UIImage? = nil
    var backgroundShade: UIColor? = nil
    var cornerRadius: Double = 0
    /// 押したときに開く先
    var url: URL? = nil
    /// 全体の拡大・縮小の倍率(いちばん外の入れ物だけで使う)。1 以外のときは、幅と高さを zoom で割った場所に組み立てたものを、zoom 倍して出す
    var zoom: Double = 1
    var children: [WNode] = []

    // 文字
    var text: String = ""
    var font: WFont = WFont.systemFont(16)
    var textColor: WColor? = nil
    /// 行数の上限。0 = 上限なし
    var lineLimit: Int = 0
    /// 入りきらないときに、どこまで縮めてよいか(1 = 縮めない)
    var minimumScaleFactor: Double = 1
    var centerText: Bool = false

    // 余白。nil = 伸びる余白
    var length: Double? = nil

    // 絵
    var image: UIImage? = nil
    var imageSize: CGSize? = nil

    init(_ kind: Kind) {
        self.kind = kind
    }

    /// ウィジェットのいちばん外側(中身は縦に並ぶ)
    static func listWidget() -> WNode {
        let n = WNode(.stack)
        n.horizontal = false
        return n
    }

    @discardableResult
    func addStack() -> WNode {
        let n = WNode(.stack)
        children.append(n)
        return n
    }

    @discardableResult
    func addText(_ text: String) -> WNode {
        let n = WNode(.text)
        n.text = text
        children.append(n)
        return n
    }

    /// 余白。長さを決めなければ、伸びる余白
    func addSpacer(_ length: Double? = nil) {
        let n = WNode(.spacer)
        n.length = length
        children.append(n)
    }

    @discardableResult
    func addImage(_ image: UIImage) -> WNode {
        let n = WNode(.image)
        n.image = image
        children.append(n)
        return n
    }

    func layoutHorizontally() { horizontal = true }
    func layoutVertically() { horizontal = false }
    func topAlignContent() { align = 0 }
    func centerAlignContent() { align = 1 }
    func bottomAlignContent() { align = 2 }
    func centerAlignText() { centerText = true }

    func setPadding(_ top: Double, _ leading: Double, _ bottom: Double, _ trailing: Double) {
        padding = EdgeInsets(top: CGFloat(top), leading: CGFloat(leading), bottom: CGFloat(bottom), trailing: CGFloat(trailing))
    }
}

/// 大きさを作る(幅・高さ)
func WSize(_ width: Double, _ height: Double) -> CGSize {
    CGSize(width: CGFloat(max(0, width)), height: CGFloat(max(0, height)))
}

// MARK: - 画面に出す

/// 角を丸く切り抜く(丸みが 0 のときは何もしない)
private struct RoundedClip: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        if radius > 0 {
            content.clipShape(RoundedRectangle(cornerRadius: radius))
        } else {
            content
        }
    }
}

/// 箱の後ろに絵を敷く(絵が無いときは何もしない)
private struct ImageBackground: ViewModifier {
    let image: UIImage?

    func body(content: Content) -> some View {
        if let picture = image {
            content.background {
                Image(uiImage: picture)
                    .resizable()
                    .widgetAccentedRenderingMode(.fullColor)
            }
        } else {
            content
        }
    }
}

/// 部品 1 つを画面に出す
struct NodeView: View {
    let node: WNode
    /// 親が横並びか(余白の向きを決める)
    let inRow: Bool

    @Environment(\.colorScheme) private var scheme

    private var isDark: Bool {
        scheme == .dark
    }

    var body: some View {
        switch node.kind {
        case .text:
            textBody
        case .spacer:
            spacerBody
        case .image:
            imageBody
        case .stack:
            stackBody
        }
    }

    private var textBody: some View {
        let color: UIColor = (node.textColor ?? WColor("#1c1c1e", "#ffffff")).ui(isDark)
        let limit: Int? = node.lineLimit > 0 ? node.lineLimit : nil
        return Text(node.text)
            .font(node.font.swiftUI)
            .foregroundStyle(Color(uiColor: color))
            .lineLimit(limit)
            .minimumScaleFactor(CGFloat(node.minimumScaleFactor))
            .multilineTextAlignment(node.centerText ? .center : .leading)
    }

    @ViewBuilder
    private var spacerBody: some View {
        if let n = node.length {
            if inRow {
                Spacer(minLength: 0).frame(width: CGFloat(max(0, n)))
            } else {
                Spacer(minLength: 0).frame(height: CGFloat(max(0, n)))
            }
        } else {
            Spacer()
        }
    }

    @ViewBuilder
    private var imageBody: some View {
        if let picture = node.image {
            let s: CGSize = node.imageSize ?? picture.size
            Image(uiImage: picture)
                .resizable()
                .widgetAccentedRenderingMode(.fullColor)
                .frame(width: s.width, height: s.height)
        }
    }

    @ViewBuilder
    private var stackBody: some View {
        if let link = node.url {
            Link(destination: link) {
                boxed
            }
        } else {
            boxed
        }
    }

    private var boxed: some View {
        let width: CGFloat? = node.size.width > 0 ? node.size.width : nil
        let height: CGFloat? = node.size.height > 0 ? node.size.height : nil
        let fill: UIColor = node.backgroundColor?.ui(isDark) ?? UIColor.clear
        return inner
            .padding(node.padding)
            .frame(width: width, height: height, alignment: frameAlignment)
            .background(Color(uiColor: fill))
            .modifier(ImageBackground(image: node.backgroundImage))
            .modifier(RoundedClip(radius: CGFloat(node.cornerRadius)))
    }

    @ViewBuilder
    private var inner: some View {
        if node.horizontal {
            HStack(alignment: rowAlignment, spacing: CGFloat(node.spacing)) {
                ForEach(node.children) { child in
                    NodeView(node: child, inRow: true)
                }
            }
        } else {
            VStack(alignment: columnAlignment, spacing: CGFloat(node.spacing)) {
                ForEach(node.children) { child in
                    NodeView(node: child, inRow: false)
                }
            }
        }
    }

    private var rowAlignment: VerticalAlignment {
        switch node.align {
        case 1: return .center
        case 2: return .bottom
        default: return .top
        }
    }

    private var columnAlignment: HorizontalAlignment {
        switch node.align {
        case 1: return .center
        case 2: return .trailing
        default: return .leading
        }
    }

    /// 大きさを決めた箱の中で、中身をどこに置くか。
    /// 横並びの箱は左右のまんなか・上下は上(そろえ方を変えていれば、それに従う)。縦並びの箱は左・上下のまんなか
    private var frameAlignment: Alignment {
        if node.horizontal {
            switch node.align {
            case 1: return .center
            case 2: return .bottom
            default: return .top
            }
        }
        switch node.align {
        case 1: return .center
        case 2: return .trailing
        default: return .leading
        }
    }
}

/// ウィジェットのいちばん外側を画面に出す。中身は左寄せで、上下はまんなか(下に伸びる余白を入れれば上に詰まる)
struct ListWidgetView: View {
    let root: WNode

    var body: some View {
        let zoom = CGFloat(max(0.5, min(2, root.zoom)))
        if abs(zoom - 1) < 0.001 {
            content
        } else {
            // 文字の大きさを変えるウィジェット: 小さめ(大きめ)の場所に組み立てたものを、全体に拡大(縮小)して出す
            GeometryReader { geo in
                content
                    .frame(width: geo.size.width / zoom, height: geo.size.height / zoom)
                    .scaleEffect(zoom, anchor: .topLeading)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: CGFloat(root.spacing)) {
            ForEach(root.children) { child in
                NodeView(node: child, inRow: false)
            }
        }
        .padding(root.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - 絵を描く

/// 図形や文字を描いて、1 枚の絵にする
final class DrawContext {
    var size: CGSize = CGSize(width: 1, height: 1)
    var opaque: Bool = false
    /// 絵の細かさ(画面の倍率)
    var scale: CGFloat = 3
    /// これから描くものを、下へずらす量(上下の入れ替えに使う)
    var shiftY: CGFloat = 0

    private var steps: [(CGContext) -> Void] = []
    private var fillColor: UIColor = .black
    private var strokeColor: UIColor = .black
    private var lineWidth: CGFloat = 1
    private var font: UIFont = UIFont.systemFont(ofSize: 12)
    private var textColor: UIColor = .black
    private var textAlignment: NSTextAlignment = .left
    private var path: CGPath? = nil

    init(_ width: Double, _ height: Double, scale: Double) {
        self.size = CGSize(width: CGFloat(max(1, width)), height: CGFloat(max(1, height)))
        self.scale = CGFloat(max(1, scale))
    }

    func setFillColor(_ color: UIColor) { fillColor = color }
    func setStrokeColor(_ color: UIColor) { strokeColor = color }
    func setLineWidth(_ width: Double) { lineWidth = CGFloat(width) }
    func setFont(_ f: WFont) { font = f.uiKit }
    func setTextColor(_ color: UIColor) { textColor = color }
    func setTextAlignedLeft() { textAlignment = .left }
    func setTextAlignedCenter() { textAlignment = .center }
    func setTextAlignedRight() { textAlignment = .right }

    func fillRect(_ rect: CGRect) {
        let color = fillColor
        let moved = rect.offsetBy(dx: 0, dy: shiftY)
        steps.append { cg in
            cg.setFillColor(color.cgColor)
            cg.fill(moved)
        }
    }

    func fillEllipse(_ rect: CGRect) {
        let color = fillColor
        let moved = rect.offsetBy(dx: 0, dy: shiftY)
        steps.append { cg in
            cg.setFillColor(color.cgColor)
            cg.fillEllipse(in: moved)
        }
    }

    func strokeRect(_ rect: CGRect) {
        let color = strokeColor
        let width = lineWidth
        let moved = rect.offsetBy(dx: 0, dy: shiftY)
        steps.append { cg in
            cg.setStrokeColor(color.cgColor)
            cg.setLineWidth(width)
            cg.stroke(moved)
        }
    }

    /// これから塗る形を決める
    func addPath(_ p: CGPath) {
        var move = CGAffineTransform(translationX: 0, y: shiftY)
        path = p.copy(using: &move) ?? p
    }

    func addRoundedRect(_ rect: CGRect, _ radius: Double) {
        let r = CGFloat(max(0, min(radius, Double(min(rect.width, rect.height)) / 2)))
        path = UIBezierPath(roundedRect: rect.offsetBy(dx: 0, dy: shiftY), cornerRadius: r).cgPath
    }

    func fillPath() {
        guard let p = path else { return }
        let color = fillColor
        steps.append { cg in
            cg.addPath(p)
            cg.setFillColor(color.cgColor)
            cg.fillPath()
        }
        path = nil
    }

    func strokePath() {
        guard let p = path else { return }
        let color = strokeColor
        let width = lineWidth
        steps.append { cg in
            cg.addPath(p)
            cg.setStrokeColor(color.cgColor)
            cg.setLineWidth(width)
            cg.strokePath()
        }
        path = nil
    }

    func drawTextInRect(_ text: String, _ rect: CGRect) {
        let style = NSMutableParagraphStyle()
        style.alignment = textAlignment
        // 入りきらない分は「…」を付けずに切る(文字は、あらかじめ幅に合わせて切ってから渡す)
        style.lineBreakMode = .byClipping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: style,
        ]
        let line = text as NSString
        let moved = rect.offsetBy(dx: 0, dy: shiftY)
        steps.append { _ in
            line.draw(with: moved, options: [.usesLineFragmentOrigin], attributes: attributes, context: nil)
        }
    }

    func drawImageInRect(_ picture: UIImage, _ rect: CGRect) {
        let moved = rect.offsetBy(dx: 0, dy: shiftY)
        steps.append { _ in
            picture.draw(in: moved)
        }
    }

    /// ここから先は、rect の中だけに描く(endClip まで)
    func beginClip(_ rect: CGRect) {
        let moved = rect.offsetBy(dx: 0, dy: shiftY)
        steps.append { cg in
            cg.saveGState()
            cg.clip(to: moved)
        }
    }

    func endClip() {
        steps.append { cg in
            cg.restoreGState()
        }
    }

    /// ほかの絵に描いた内容を、この絵の上に重ねる
    func append(_ other: DrawContext) {
        steps.append(contentsOf: other.steps)
    }

    func getImage() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = opaque
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let list = steps
        return renderer.image { context in
            for step in list {
                step(context.cgContext)
            }
        }
    }
}

/// 四角を作る(左・上・幅・高さ)
func WRect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
    CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(max(0, width)), height: CGFloat(max(0, height)))
}
