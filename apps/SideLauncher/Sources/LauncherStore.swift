import SwiftUI

/// ランチャーに並べる項目。url は開きたいアプリの URL スキームか、「app:アプリのID」。
struct LauncherItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var symbol: String
    var url: String
}

final class LauncherStore: ObservableObject {
    /// 登録できる数。見た目ごとに、この並びの先頭から必要な数だけ使う
    static let maxItems = 16
    private static let itemsKey = "launcherApps"
    /// 0.4(右端の列だけ)で保存した5個。最初の1回だけ引き継ぐ
    private static let oldItemsKey = "columnItems"

    private static let defaults = UserDefaults.standard

    @Published var items: [LauncherItem] {
        didSet { save() }
    }

    @Published var design: LauncherDesign {
        didSet { Self.defaults.set(design.rawValue, forKey: "launcherDesign") }
    }

    /// 親指ダイヤル: 輪を止めたまま、なぞって選ぶか
    @Published var dialSlide: Bool {
        didSet { Self.defaults.set(dialSlide, forKey: "dialSlide") }
    }

    /// 親指ダイヤル: 指を離したらすぐ開くか
    @Published var dialOpensOnLift: Bool {
        didSet { Self.defaults.set(dialOpensOnLift, forKey: "dialOpensOnLift") }
    }

    /// 3重の弧: 円の中心の高さ(画面の下からの割合)
    @Published var arcLift: Double {
        didSet { Self.defaults.set(arcLift, forKey: "arcLift") }
    }

    static let defaultArcLift = 0.23

    init() {
        if let saved = Self.load(Self.itemsKey) {
            items = Array(saved.prefix(Self.maxItems))
        } else {
            items = Self.filled(Self.load(Self.oldItemsKey) ?? [])
        }
        design = Self.defaults.string(forKey: "launcherDesign").flatMap(LauncherDesign.init(rawValue:)) ?? .column
        dialSlide = Self.defaults.bool(forKey: "dialSlide")
        dialOpensOnLift = Self.defaults.object(forKey: "dialOpensOnLift") as? Bool ?? true
        arcLift = Self.defaults.object(forKey: "arcLift") as? Double ?? Self.defaultArcLift
    }

    var isFull: Bool { items.count >= Self.maxItems }

    private static func load(_ key: String) -> [LauncherItem]? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([LauncherItem].self, from: $0) }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            Self.defaults.set(data, forKey: Self.itemsKey)
        }
    }

    func add(_ item: LauncherItem) {
        guard !isFull else { return }
        items.append(item)
    }

    func restoreDefaults() {
        items = Self.filled([])
    }

    /// 足りない分を、一覧の上から順に足して16個にする
    private static func filled(_ first: [LauncherItem]) -> [LauncherItem] {
        var result = first
        for preset in presets where result.count < maxItems && !result.contains(where: { $0.url == preset.url }) {
            result.append(preset.item)
        }
        return result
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
    /// 先頭の5個は、右端の列に最初から出すもの。その後ろは標準アプリを、よく使われるとされる順に並べた。
    /// (電話・天気・写真・メッセージ・電卓・App Store の順は 2020 年の米国の調査による。その後ろは目安)
    static let presets: [AppPreset] = [
        AppPreset(title: "Clip", symbol: "doc.on.clipboard", bundleID: "com.uki11.clip"),
        AppPreset(title: "パスワード", symbol: "key", bundleID: "com.apple.Passwords"),
        AppPreset(title: "時計", symbol: "clock", bundleID: "com.apple.mobiletimer"),
        AppPreset(title: "予定", symbol: "calendar", bundleID: "com.uki11.duocalendar"),
        AppPreset(title: "カメラ", symbol: "camera", bundleID: "com.apple.camera"),
        AppPreset(title: "電話", symbol: "phone", bundleID: "com.apple.mobilephone"),
        AppPreset(title: "天気", symbol: "cloud.sun", bundleID: "com.apple.weather"),
        AppPreset(title: "写真", symbol: "photo", bundleID: "com.apple.mobileslideshow"),
        AppPreset(title: "メッセージ", symbol: "message", bundleID: "com.apple.MobileSMS"),
        AppPreset(title: "電卓", symbol: "plus.forwardslash.minus", bundleID: "com.apple.calculator"),
        AppPreset(title: "App Store", symbol: "bag", bundleID: "com.apple.AppStore"),
        AppPreset(title: "Safari", symbol: "safari", bundleID: "com.apple.mobilesafari"),
        AppPreset(title: "マップ", symbol: "map", bundleID: "com.apple.Maps"),
        AppPreset(title: "メール", symbol: "envelope", bundleID: "com.apple.mobilemail"),
        AppPreset(title: "設定", symbol: "gearshape", bundleID: "com.apple.Preferences"),
        AppPreset(title: "メモ", symbol: "note.text", bundleID: "com.apple.mobilenotes"),
        AppPreset(title: "ミュージック", symbol: "music.note", bundleID: "com.apple.Music"),
        AppPreset(title: "カレンダー", symbol: "calendar.badge.clock", bundleID: "com.apple.mobilecal"),
        AppPreset(title: "リマインダー", symbol: "checklist", bundleID: "com.apple.reminders"),
        AppPreset(title: "ヘルスケア", symbol: "heart", bundleID: "com.apple.Health"),
        AppPreset(title: "ファイル", symbol: "folder", bundleID: "com.apple.DocumentsApp"),
        AppPreset(title: "翻訳", symbol: "character.bubble", bundleID: "com.apple.Translate"),
    ]
}
