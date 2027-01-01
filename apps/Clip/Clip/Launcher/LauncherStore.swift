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
    case capsule, magnify, dial, drawer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .capsule: return "カプセル"
        case .magnify: return "なぞると大きくなる列"
        case .dial: return "ダイヤル"
        case .drawer: return "列と引き出し"
        }
    }

    var symbol: String {
        switch self {
        case .capsule: return "capsule.portrait"
        case .magnify: return "plus.magnifyingglass"
        case .dial: return "dial.medium"
        case .drawer: return "square.grid.2x2"
        }
    }

    /// 並びの先頭から、いくつ出すか
    var capacity: Int {
        self == .drawer ? LauncherStore.maxItems : 7
    }
}

/// Clip の画面を含めた色
enum ClipTheme: String, CaseIterable, Identifiable {
    case tiffany, black

    var id: String { rawValue }
    var title: String { self == .tiffany ? "ティファニーブルー" : "黒" }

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

    /// 列に出す5個と、引き出しの12個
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

    @Published var theme: ClipTheme {
        didSet { Self.defaults.set(theme.rawValue, forKey: "clipTheme") }
    }

    /// ダイヤル: 輪を止めたまま、なぞって選ぶか
    @Published var dialSlide: Bool {
        didSet { Self.defaults.set(dialSlide, forKey: "dialSlide") }
    }

    /// ダイヤル: 指を離したらすぐ開くか
    @Published var dialOpensOnLift: Bool {
        didSet { Self.defaults.set(dialOpensOnLift, forKey: "dialOpensOnLift") }
    }

    private init() {
        let saved = Self.defaults.data(forKey: Self.itemsKey).flatMap { try? JSONDecoder().decode([LauncherItem].self, from: $0) }
        items = saved.map { Array($0.prefix(Self.maxItems)) } ?? Self.firstItems
        design = Self.defaults.string(forKey: "launcherDesign").flatMap(LauncherDesign.init(rawValue:)) ?? .magnify
        theme = Self.defaults.string(forKey: "clipTheme").flatMap(ClipTheme.init(rawValue:)) ?? .black
        dialSlide = Self.defaults.bool(forKey: "dialSlide")
        dialOpensOnLift = Self.defaults.object(forKey: "dialOpensOnLift") as? Bool ?? true
    }

    var isFull: Bool { items.count >= Self.maxItems }

    /// 今のデザインで出すアプリ
    var shown: [LauncherItem] { Array(items.prefix(design.capacity)) }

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
