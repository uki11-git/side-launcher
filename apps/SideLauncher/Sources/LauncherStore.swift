import SwiftUI

/// ランチャーに並べる項目。url は開きたいアプリの URL スキームか、「app:アプリのID」。
struct LauncherItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var symbol: String
    var url: String
}

final class LauncherStore: ObservableObject {
    /// 右端の列に置ける数
    static let maxItems = 5
    // 前の版(カード型)の並びは "launcherItems" に残してあり、ここでは使わない
    private static let itemsKey = "columnItems"

    @Published var items: [LauncherItem] {
        didSet { save() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.itemsKey),
           let saved = try? JSONDecoder().decode([LauncherItem].self, from: data) {
            items = Array(saved.prefix(Self.maxItems))
        } else {
            items = Self.defaultItems()
        }
    }

    var isFull: Bool { items.count >= Self.maxItems }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: Self.itemsKey)
        }
    }

    func add(_ item: LauncherItem) {
        guard !isFull else { return }
        items.append(item)
    }

    func restoreDefaults() {
        items = Self.defaultItems()
    }

    static func defaultItems() -> [LauncherItem] {
        ["Clip", "パスワード", "時計", "予定", "カメラ"].compactMap { name in
            presets.first { $0.title == name }?.item
        }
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
    static let presets: [AppPreset] = [
        AppPreset(title: "Clip", symbol: "doc.on.clipboard", bundleID: "com.uki11.clip"),
        AppPreset(title: "予定", symbol: "calendar", bundleID: "com.uki11.duocalendar"),
        AppPreset(title: "パスワード", symbol: "key", bundleID: "com.apple.Passwords"),
        AppPreset(title: "時計", symbol: "clock", bundleID: "com.apple.mobiletimer"),
        AppPreset(title: "カメラ", symbol: "camera", bundleID: "com.apple.camera"),
        AppPreset(title: "写真", symbol: "photo", bundleID: "com.apple.mobileslideshow"),
        AppPreset(title: "マップ", symbol: "map", bundleID: "com.apple.Maps"),
        AppPreset(title: "カレンダー", symbol: "calendar.badge.clock", bundleID: "com.apple.mobilecal"),
        AppPreset(title: "リマインダー", symbol: "checklist", bundleID: "com.apple.reminders"),
        AppPreset(title: "メモ", symbol: "note.text", bundleID: "com.apple.mobilenotes"),
        AppPreset(title: "電卓", symbol: "plus.forwardslash.minus", bundleID: "com.apple.calculator"),
        AppPreset(title: "翻訳", symbol: "character.bubble", bundleID: "com.apple.Translate"),
        AppPreset(title: "天気", symbol: "cloud.sun", bundleID: "com.apple.weather"),
        AppPreset(title: "ミュージック", symbol: "music.note", bundleID: "com.apple.Music"),
        AppPreset(title: "Safari", symbol: "safari", bundleID: "com.apple.mobilesafari"),
        AppPreset(title: "メッセージ", symbol: "message", bundleID: "com.apple.MobileSMS"),
        AppPreset(title: "メール", symbol: "envelope", bundleID: "com.apple.mobilemail"),
        AppPreset(title: "ヘルスケア", symbol: "heart", bundleID: "com.apple.Health"),
        AppPreset(title: "設定", symbol: "gearshape", bundleID: "com.apple.Preferences"),
    ]
}
