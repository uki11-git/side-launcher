import CoreData
import UIKit
import ClipKit

/// 一覧と「現在のクリップボード」の色
struct ClippingTheme
{
    let background: UIColor
    let ink: UIColor
    let secondary: UIColor
    let surface: UIColor
    let line: UIColor
    let accent: UIColor
    let fill = UIColor.clipTiffany
    let onFill = UIColor(hex: 0x001A19)
    
    static let light = ClippingTheme(background: UIColor(hex: 0xEDF5F4), ink: UIColor(hex: 0x0B1615), secondary: UIColor(hex: 0x50605E),
                                     surface: UIColor(hex: 0xFFFFFF), line: UIColor(hex: 0xD3E1DF), accent: UIColor(hex: 0x00706C))
    static let dark = ClippingTheme(background: UIColor(hex: 0x000000), ink: UIColor(hex: 0xFFFFFF), secondary: UIColor(hex: 0xA5ADAC),
                                    surface: UIColor(hex: 0x1A1D1D), line: UIColor(hex: 0x2B3030), accent: UIColor(hex: 0x2FD0CB))
}

private extension UIColor
{
    convenience init(hex: UInt32)
    {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// 履歴の1件を、画面にどう出すか。種類、見出しの文字、抜き出せる部分
final class ClippingContent
{
    enum Kind
    {
        case number, link, mail, text, address, phone, image, color
        
        var symbol: String {
            switch self
            {
            case .number: return "number"
            case .link: return "link"
            case .mail: return "envelope"
            case .text: return "text.alignleft"
            case .address: return "mappin.and.ellipse"
            case .phone: return "phone"
            case .image: return "photo"
            case .color: return "drop"
            }
        }
    }
    
    /// 文章の中から抜き出した、そこだけコピーできる部分
    struct Part
    {
        let kind: Kind
        /// コピーする文字
        let text: String
        /// ボタンに出す文字
        let title: String
    }
    
    let kind: Kind
    /// 一覧に出す文字。リンクならサイト名
    let title: String
    /// リンクのとき、サイト名の下に出すパス
    let subtitle: String?
    /// 「現在のクリップボード」に1行で出す文字
    let line: String
    let parts: [Part]
    
    /// 小さめの文字で2行まで出す、長い文章か
    var isLong: Bool { return self.kind == .text && self.title.count > 20 }
    
    private init(kind: Kind, title: String, subtitle: String? = nil, line: String? = nil, parts: [Part] = [])
    {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.line = String((line ?? title).prefix(200))
        self.parts = parts
    }
    
    // MARK: 履歴の1件から作る
    
    /// 中身は変わらないので、一度調べた結果を覚えておく
    private static let cache = NSCache<NSManagedObjectID, ClippingContent>()
    
    static func content(for item: PasteboardItem) -> ClippingContent
    {
        if let content = self.cache.object(forKey: item.objectID) { return content }
        
        let content = self.makeContent(for: item)
        if !item.objectID.isTemporaryID
        {
            self.cache.setObject(content, forKey: item.objectID)
        }
        return content
    }
    
    private static func makeContent(for item: PasteboardItem) -> ClippingContent
    {
        guard let representation = item.preferredRepresentation else { return ClippingContent(kind: .text, title: "(中身がありません)") }
        
        switch representation.type
        {
        case .image: return ClippingContent(kind: .image, title: "画像")
        case .url:
            guard let url = representation.urlValue else { return ClippingContent(kind: .link, title: "(リンクを表示できません)") }
            return self.link(url, text: url.absoluteString)
        case .text, .attributedText:
            // 書式付きの文字を表示用に変換できなかったときは、同じ項目の書式なしの文字を出す
            let plain = item.representations.first(where: { $0.type == .text })?.stringValue
            let string = [representation.stringValue, plain].compactMap { $0 }.first(where: { self.isVisible($0) })
            guard let text = string else
            {
                // 中身が空や、目に見えない文字だけのときは、何が入っているかを出す(原因調査用)
                let scalars = (representation.stringValue ?? "").unicodeScalars
                let codes = scalars.prefix(6).map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
                return ClippingContent(kind: .text, title: "(表示できる文字なし: \(representation.uti) \(scalars.count)文字 \(codes))")
            }
            return self.text(text)
        }
    }
    
    private static func isVisible(_ string: String) -> Bool
    {
        return string.unicodeScalars.contains { scalar in
            !CharacterSet.whitespacesAndNewlines.contains(scalar) && scalar.properties.generalCategory != .format && scalar.value != 0xFFFC && scalar.value != 0xFFFD
        }
    }
    
    // MARK: 種類を見分ける
    
    private static let detector: NSDataDetector? = {
        let types: NSTextCheckingResult.CheckingType = [.link, .phoneNumber, .address]
        return try? NSDataDetector(types: types.rawValue)
    }()
    private static let colorPattern = try! NSRegularExpression(pattern: "^#(?:[0-9A-Fa-f]{3}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$")
    /// 4〜8桁の数字か、英大文字と数字が混ざった6〜12文字。年や金額などは除く
    private static let codePattern = try! NSRegularExpression(pattern: "(?<![0-9A-Za-z.,:/¥$#_-])(?:[0-9]{4,8}|(?=[A-Z0-9]*[A-Z])(?=[A-Z0-9]*[0-9])[A-Z0-9]{6,12})(?![0-9A-Za-z_/年月日時分秒円万億兆件個人名回本枚%%]|[.,:-][0-9A-Za-z])")
    private static let numberPattern = try! NSRegularExpression(pattern: "^[0-9][0-9.,\\- ]*$")
    
    static func text(_ string: String) -> ClippingContent
    {
        let text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        // とても長い文章は、表示も抜き出しも、最初のほうだけを使う
        let head = String(text.prefix(4000))
        let source = head as NSString
        let whole = NSRange(location: 0, length: source.length)
        
        if text.count <= 9, self.matchesWhole(self.colorPattern, head, whole) { return ClippingContent(kind: .color, title: text) }
        if text.count <= 12, self.matchesWhole(self.codePattern, head, whole) { return ClippingContent(kind: .number, title: text) }
        
        var found = [(range: NSRange, part: Part)]()
        for match in self.detector?.matches(in: head, options: [], range: whole) ?? []
        {
            let piece = source.substring(with: match.range)
            let isWhole = NSEqualRanges(match.range, whole) && head.count == text.count
            
            switch match.resultType
            {
            case .link:
                guard let url = match.url else { continue }
                if url.scheme?.lowercased() == "mailto"
                {
                    if isWhole { return ClippingContent(kind: .mail, title: text) }
                    found.append((match.range, Part(kind: .mail, text: piece, title: piece)))
                }
                else
                {
                    if isWhole { return self.link(url, text: text) }
                    found.append((match.range, Part(kind: .link, text: piece, title: self.shortTitle(url))))
                }
            case .phoneNumber:
                // 区切りのない短い数字は、電話番号ではなく番号として扱う
                let isCode = piece.count <= 8 && piece.allSatisfy { $0.isNumber }
                guard !isCode else { continue }
                if isWhole { return ClippingContent(kind: .phone, title: text) }
                found.append((match.range, Part(kind: .phone, text: piece, title: piece)))
            case .address:
                if isWhole { return ClippingContent(kind: .address, title: text) }
                found.append((match.range, Part(kind: .address, text: piece, title: piece.split(whereSeparator: { $0.isNewline }).joined(separator: " "))))
            default: break
            }
        }
        
        if text.count <= 40, self.matchesWhole(self.numberPattern, head, whole) { return ClippingContent(kind: .number, title: text) }
        
        for match in self.codePattern.matches(in: head, options: [], range: whole)
        {
            guard !found.contains(where: { NSIntersectionRange($0.range, match.range).length > 0 }) else { continue }
            let piece = source.substring(with: match.range)
            found.append((match.range, Part(kind: .number, text: piece, title: piece)))
        }
        
        // 文章の中の順に並べる。同じものは1つにし、多すぎるときは6つまで
        var seen = Set<String>()
        let parts = found.sorted { $0.range.location < $1.range.location }.map { $0.part }.filter { seen.insert($0.text).inserted }
        return ClippingContent(kind: .text, title: self.markingLineBreaks(in: String(text.prefix(600))), parts: Array(parts.prefix(6)))
    }
    
    // MARK: 改行の印
    
    /// 一覧で、改行のあった所に出す印。貼り付ける中身には入らない
    private static let lineBreakMark = "↩\u{FE0E}"
    
    /// 改行を印に変えて、1つながりの文字にする。空の行が続く所は、印を1つにまとめる
    private static func markingLineBreaks(in string: String) -> String
    {
        let lines = string.split(whereSeparator: { $0.isNewline }).map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.filter { !$0.isEmpty }.joined(separator: " \(self.lineBreakMark) ")
    }
    
    /// 改行の印だけを薄い色にした、表示用の文字
    static func attributedText(_ string: String, font: UIFont, color: UIColor, markColor: UIColor) -> NSAttributedString
    {
        let text = NSMutableAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
        let source = string as NSString
        let separator = " \(self.lineBreakMark) "
        
        var range = source.range(of: separator)
        while range.location != NSNotFound
        {
            text.addAttribute(.foregroundColor, value: markColor, range: range)
            let next = NSMaxRange(range)
            range = source.range(of: separator, options: [], range: NSRange(location: next, length: source.length - next))
        }
        return text
    }
    
    private static func matchesWhole(_ expression: NSRegularExpression, _ string: String, _ range: NSRange) -> Bool
    {
        guard let match = expression.firstMatch(in: string, options: [], range: range) else { return false }
        return NSEqualRanges(match.range, range)
    }
    
    private static func link(_ url: URL, text: String) -> ClippingContent
    {
        guard let host = url.host, !host.isEmpty else { return ClippingContent(kind: .link, title: text) }
        
        // 元の文字から、サイト名より後ろを取り出す(日本語などは読める形に戻す)
        var path = ""
        if let range = text.range(of: host, options: .caseInsensitive)
        {
            path = String(text[range.upperBound...])
        }
        path = path.removingPercentEncoding ?? path
        
        let subtitle = (path.isEmpty || path == "/") ? nil : path
        return ClippingContent(kind: .link, title: host, subtitle: subtitle, line: host + (subtitle ?? ""))
    }
    
    /// 「example.com/…/0107」のように縮めたリンク
    private static func shortTitle(_ url: URL) -> String
    {
        guard let host = url.host else { return url.absoluteString }
        let components = url.pathComponents.filter { $0 != "/" }
        guard let last = components.last else { return host }
        return components.count == 1 ? "\(host)/\(last)" : "\(host)/…/\(last)"
    }
}

/// 一覧に出す、縮めた画像。元のデータはそのまま残し、表示のときだけ縮める
enum ClippingThumbnails
{
    private static let cache: NSCache<NSManagedObjectID, UIImage> = {
        let cache = NSCache<NSManagedObjectID, UIImage>()
        cache.countLimit = 200
        return cache
    }()
    
    static func cached(for item: PasteboardItem) -> UIImage?
    {
        return self.cache.object(forKey: item.objectID)
    }
    
    /// メインスレッドで呼ぶ。終わったら、メインスレッドで知らせる
    static func load(for item: PasteboardItem, completionHandler: @escaping (UIImage?) -> Void)
    {
        let objectID = item.objectID
        guard let data = item.preferredRepresentation?.dataValue else { return completionHandler(nil) }
        
        DispatchQueue.global(qos: .userInitiated).async {
            // 80×46pt を埋める大きさ(3倍の画面)
            let image = ImageData.thumbnail(from: data, filling: CGSize(width: 240, height: 138)).map { UIImage(cgImage: $0) }
            DispatchQueue.main.async {
                if let image = image { self.cache.setObject(image, forKey: objectID) }
                completionHandler(image)
            }
        }
    }
}
