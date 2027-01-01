import SwiftUI

/// ランチャーに並べる項目。url は開きたいアプリの URL スキーム。
struct LauncherItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var symbol: String
    var colorHex: String
    var url: String
}

/// メニューを画面のどこに出すか
enum LauncherPlacement: String, CaseIterable, Identifiable {
    case bottomTrailing, topTrailing, center, bottomLeading

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bottomTrailing: return "右下"
        case .topTrailing: return "右上"
        case .center: return "中央"
        case .bottomLeading: return "左下"
        }
    }

    var alignment: Alignment {
        switch self {
        case .bottomTrailing: return .bottomTrailing
        case .topTrailing: return .topTrailing
        case .center: return .center
        case .bottomLeading: return .bottomLeading
        }
    }
}

final class LauncherStore: ObservableObject {
    private static let itemsKey = "launcherItems"
    private static let placementKey = "launcherPlacement"

    @Published var items: [LauncherItem] {
        didSet { save() }
    }

    @Published var placement: LauncherPlacement {
        didSet { UserDefaults.standard.set(placement.rawValue, forKey: Self.placementKey) }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.itemsKey),
           let saved = try? JSONDecoder().decode([LauncherItem].self, from: data) {
            items = Self.migrateClockItems(saved)
        } else {
            items = Self.defaultItems
        }
        // init の中の代入では didSet が動かないので、置き換えた結果をここで保存する
        UserDefaults.standard.set(true, forKey: Self.clockMigratedKey)
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: Self.itemsKey)
        }
        placement = UserDefaults.standard.string(forKey: Self.placementKey).flatMap(LauncherPlacement.init(rawValue:)) ?? .bottomTrailing
    }

    private static let clockMigratedKey = "launcherClockMigrated"

    /// 前の版で保存した時計の3項目を、ショートカットを通らない開き方に一度だけ置き換える。
    /// そのあと自分で書き換えた内容は変えない。
    private static func migrateClockItems(_ saved: [LauncherItem]) -> [LauncherItem] {
        guard !UserDefaults.standard.bool(forKey: clockMigratedKey) else { return saved }
        let old: Set<String> = [
            "shortcuts://run-shortcut?name=OpenStopwatch", "shortcuts://run-shortcut?name=OpenTimer", "shortcuts://run-shortcut?name=OpenAlarm",
            "clock-stopwatch://", "clock-timer://", "clock-alarm://",
        ]
        return saved.map { item in
            guard old.contains(item.url.trimmingCharacters(in: .whitespaces)) else { return item }
            var updated = item
            updated.url = clockApp
            return updated
        }
    }

    /// 時計アプリを ID で直接開く書き方
    private static let clockApp = "app:com.apple.mobiletimer"

    /// 画面を出さずに、保存してある項目だけを読む(ポップアップ用)
    static func savedItems() -> [LauncherItem] {
        if let data = UserDefaults.standard.data(forKey: itemsKey),
           let saved = try? JSONDecoder().decode([LauncherItem].self, from: data) {
            return saved
        }
        return defaultItems
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: Self.itemsKey)
        }
    }

    func restoreDefaults() {
        items = Self.defaultItems
    }

    /// 最初から入っている項目。
    /// 時計のタブは他のアプリから直接は開けない。ショートカットを挟まないよう、3つとも時計アプリ自体を開く。
    static let defaultItems: [LauncherItem] = [
        LauncherItem(title: "ストップウォッチ", symbol: "stopwatch", colorHex: "#30B0C7", url: clockApp),
        LauncherItem(title: "タイマー", symbol: "timer", colorHex: "#34C759", url: clockApp),
        LauncherItem(title: "アラーム", symbol: "alarm", colorHex: "#FF9500", url: clockApp),
        LauncherItem(title: "Clip", symbol: "doc.on.clipboard", colorHex: "#E23A8C", url: "clip://"),
        LauncherItem(title: "パスワード", symbol: "key.fill", colorHex: "#2C2C30", url: "otpauth-migration://"),
    ]
}

extension Color {
    /// "#RRGGBB" から色を作る。読めないときはグレー
    init(hex: String) {
        let text = hex.trimmingCharacters(in: .whitespaces)
        guard text.count == 7, text.hasPrefix("#"), let value = UInt32(text.dropFirst(), radix: 16) else {
            self = .gray
            return
        }
        self = Color(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255)
    }

    /// "#RRGGBB" にする
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return "#8E8E93" }
        let part: (CGFloat) -> Int = { Int((max(0, min(1, $0)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(r), part(g), part(b))
    }
}
