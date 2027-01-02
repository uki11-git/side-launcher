import SwiftUI
import UIKit
import ClipKit

/// 右端の列に並べる項目。url は開きたいアプリの URL スキームか、「app:アプリのID」。
struct LauncherItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var symbol: String
    var url: String
}

/// 列の見た目。設定で切り替える
enum LauncherDesign: String, CaseIterable, Identifiable {
    case magnify, capsule

    var id: String { rawValue }

    var title: String {
        switch self {
        case .magnify: return "丸の列"
        case .capsule: return "カプセル"
        }
    }

    var symbol: String {
        switch self {
        case .magnify: return "circle.circle"
        case .capsule: return "capsule.portrait"
        }
    }
}

/// 「画面の色」の設定。システムなら、ライトモードでティファニーブルー、ダークモードで黒
enum ClipAppearance: String, CaseIterable, Identifiable {
    case system, tiffany, black

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "システム"
        case .tiffany: return "ティファニー"
        case .black: return "黒"
        }
    }

    func theme(systemIsDark: Bool) -> ClipTheme {
        switch self {
        case .system: return systemIsDark ? .black : .tiffany
        case .tiffany: return .tiffany
        case .black: return .black
        }
    }
}

/// 列と、右上のボタンに使う Liquid Glass の種類
enum LauncherGlass: String, CaseIterable, Identifiable {
    case regular, clear

    var id: String { rawValue }
    var title: String { self == .regular ? "標準" : "クリア" }

    @available(iOS 26.0, *)
    var glass: Glass { self == .regular ? .regular : .clear }
}

/// Clip の画面を含めた、今の色
enum ClipTheme {
    case tiffany, black

    /// 絵柄の色
    var ink: Color { self == .tiffany ? Color(uiColor: .clipInk) : .white }
    /// 指が触れているもの、目立たせるボタンの色
    var strong: Color { self == .tiffany ? Color(uiColor: .clipInk) : Color(uiColor: .clipTiffany) }
    /// strong の上に置く絵柄と文字の色
    var onStrong: Color { self == .tiffany ? .white : .black }
    /// 設定画面のボタンなどの色
    var tint: Color { self == .tiffany ? Color(uiColor: .clipPink) : Color(uiColor: .clipTiffany) }
}

/// 設定とアプリの並び
final class LauncherStore: ObservableObject {
    static let shared = LauncherStore()

    /// 列に出す数
    static let fullColumnCount = 7
    /// 引き出しを使うとき、列に出す5個と、引き出しの12個
    static let columnCount = 5
    static let maxItems = 17

    private static let itemsKey = "launcherApps"
    private static let defaults = UserDefaults.standard

    @Published var items: [LauncherItem] {
        didSet {
            if let data = try? JSONEncoder().encode(items) {
                Self.defaults.set(data, forKey: Self.itemsKey)
            }
        }
    }

    @Published var design: LauncherDesign {
        didSet { Self.defaults.set(design.rawValue, forKey: "launcherDesign") }
    }

    @Published var appearance: ClipAppearance {
        didSet {
            Self.defaults.set(appearance.rawValue, forKey: "clipAppearance")
            refreshTheme()
        }
    }

    /// 今の色。「画面の色」の設定と、iPhone のダークモードから決まる
    @Published private(set) var theme: ClipTheme

    /// iPhone がダークモードか。LauncherContainerViewController が知らせる
    var systemIsDark = false {
        didSet { refreshTheme() }
    }

    /// 履歴の時刻を、コピーした日時(月/日 時:分)で出すか
    @Published var showsCopyDate: Bool {
        didSet { Self.defaults.set(showsCopyDate, forKey: "showsCopyDate") }
    }

    @Published var glassStyle: LauncherGlass {
        didSet { Self.defaults.set(glassStyle.rawValue, forKey: "launcherGlass") }
    }

    /// カプセル: 一番下に引き出しのボタンを置き、残りのアプリを入れるか
    @Published var usesDrawer: Bool {
        didSet { Self.defaults.set(usesDrawer, forKey: "capsuleDrawer") }
    }

    private init() {
        let saved = Self.defaults.data(forKey: Self.itemsKey).flatMap { try? JSONDecoder().decode([LauncherItem].self, from: $0) }
        items = saved.map { Array($0.prefix(Self.maxItems)) } ?? Self.firstItems
        // 版 1.5.5 までのデザイン: 「列と引き出し」(drawer)は、引き出しのあるカプセルに、
        // 「カプセル」は、引き出しのないカプセルに、「ダイヤル」は、丸の列に引き継ぐ
        let savedDesign = Self.defaults.string(forKey: "launcherDesign")
        design = savedDesign == "drawer" ? .capsule : savedDesign.flatMap(LauncherDesign.init(rawValue:)) ?? .magnify
        usesDrawer = Self.defaults.object(forKey: "capsuleDrawer") as? Bool ?? (savedDesign != "capsule")
        // 版 1.6 までの「画面の色」(clipTheme)は引き継がず、全員「システム」から始める
        let savedAppearance = Self.defaults.string(forKey: "clipAppearance").flatMap(ClipAppearance.init(rawValue:)) ?? .system
        appearance = savedAppearance
        theme = savedAppearance.theme(systemIsDark: false)
        showsCopyDate = Self.defaults.object(forKey: "showsCopyDate") as? Bool ?? true
        glassStyle = Self.defaults.string(forKey: "launcherGlass").flatMap(LauncherGlass.init(rawValue:)) ?? .regular
        // didSet は init の中では呼ばれないので、引き継いだ結果をここで残す
        Self.defaults.set(design.rawValue, forKey: "launcherDesign")
        Self.defaults.set(usesDrawer, forKey: "capsuleDrawer")
    }

    private func refreshTheme() {
        let next = appearance.theme(systemIsDark: systemIsDark)
        if theme != next { theme = next }
    }

    var isFull: Bool { items.count >= Self.maxItems }

    /// カプセルの引き出しを、今使っているか
    var showsDrawer: Bool { design == .capsule && usesDrawer }
    /// 並びの先頭から、いくつ出すか
    var capacity: Int { showsDrawer ? Self.maxItems : Self.fullColumnCount }
    /// 今のデザインで出すアプリ
    var shown: [LauncherItem] { Array(items.prefix(capacity)) }

    func add(_ item: LauncherItem) {
        guard !isFull else { return }
        items.append(item)
    }

    func restoreDefaults() {
        items = Self.firstItems
    }

    private static var firstItems: [LauncherItem] {
        presets.prefix(maxItems).map { $0.item }
    }
}

/// 一覧から選ぶだけで足せるアプリ
struct AppPreset: Identifiable {
    let title: String
    let symbol: String
    let bundleID: String

    var id: String { bundleID }
    var url: String { AppOpener.appPrefix + bundleID }
    var item: LauncherItem { LauncherItem(title: title, symbol: symbol, url: url) }
}

extension LauncherStore {
    /// 先頭から17個を、最初の並びに使う
    static let presets: [AppPreset] = [
        AppPreset(title: "パスワード", symbol: "key", bundleID: "com.apple.Passwords"),
        AppPreset(title: "時計", symbol: "clock", bundleID: "com.apple.mobiletimer"),
        AppPreset(title: "予定", symbol: "calendar", bundleID: "com.uki11.duocalendar"),
        AppPreset(title: "カメラ", symbol: "camera", bundleID: "com.apple.camera"),
        AppPreset(title: "写真", symbol: "photo", bundleID: "com.apple.mobileslideshow"),
        AppPreset(title: "電話", symbol: "phone", bundleID: "com.apple.mobilephone"),
        AppPreset(title: "天気", symbol: "cloud.sun", bundleID: "com.apple.weather"),
        AppPreset(title: "メッセージ", symbol: "message", bundleID: "com.apple.MobileSMS"),
        AppPreset(title: "メール", symbol: "envelope", bundleID: "com.apple.mobilemail"),
        AppPreset(title: "Safari", symbol: "safari", bundleID: "com.apple.mobilesafari"),
        AppPreset(title: "マップ", symbol: "map", bundleID: "com.apple.Maps"),
        AppPreset(title: "電卓", symbol: "plus.forwardslash.minus", bundleID: "com.apple.calculator"),
        AppPreset(title: "メモ", symbol: "note.text", bundleID: "com.apple.mobilenotes"),
        AppPreset(title: "リマインダー", symbol: "checklist", bundleID: "com.apple.reminders"),
        AppPreset(title: "ミュージック", symbol: "music.note", bundleID: "com.apple.Music"),
        AppPreset(title: "翻訳", symbol: "character.bubble", bundleID: "com.apple.Translate"),
        AppPreset(title: "App Store", symbol: "bag", bundleID: "com.apple.AppStore"),
        AppPreset(title: "設定", symbol: "gearshape", bundleID: "com.apple.Preferences"),
        AppPreset(title: "カレンダー", symbol: "calendar.badge.clock", bundleID: "com.apple.mobilecal"),
        AppPreset(title: "ヘルスケア", symbol: "heart", bundleID: "com.apple.Health"),
        AppPreset(title: "ファイル", symbol: "folder", bundleID: "com.apple.DocumentsApp"),
    ]
}
