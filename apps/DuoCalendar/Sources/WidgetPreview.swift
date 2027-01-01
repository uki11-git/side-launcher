import SwiftUI
import UIKit
import WidgetKit

// 設定画面の上に固定して出す、ウィジェットの実際の見え方。
// ホーム画面のウィジェットと同じ組み立て(DuoRender)で描くので、設定を変えると、そのまま見本も変わる。

struct WidgetPreviewBar: View {
    @Environment(CalendarStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.verticalSizeClass) private var vertical

    /// 設定している種類。nil = 一括設定(見本にする種類を選べる)
    let kind: DuoWidgetKind?
    /// 写真を入れ替えるたびに進む数(見本を描き直すため)
    let version: Int

    /// 一括設定の画面で、見本にしている種類
    @State private var sample: DuoWidgetKind
    /// 縮めずに、実際の大きさで見るか(縦に長いウィジェットだけ)
    @State private var actual: Bool = false
    @State private var events: [WEvent] = []
    @State private var started: Bool = false

    init(kind: DuoWidgetKind?, version: Int) {
        self.kind = kind
        self.version = version
        _sample = State(initialValue: kind ?? DuoWidgetKind.weekCalendar)
    }

    /// 見本で使うウィジェットの大きさ(Duo での目安。ホーム画面では、iOS が決めた実際の大きさで描く)
    static func nominalSize(_ kind: DuoWidgetKind) -> CGSize {
        switch kind {
        case .todaySmall:
            return CGSize(width: 157, height: 157)
        case .todayMonth, .nextWeek, .timetable, .timetableTitles, .weekCalendar:
            return CGSize(width: 333, height: 157)
        case .monthXL, .weekTimetableXL, .twoWeeksTodayXL, .twoWeeksXL:
            return CGSize(width: 334, height: 550)
        }
    }

    var body: some View {
        // 設定や写真が変わったら、描き直す
        let _ = store.settings
        let _ = version
        let shown: DuoWidgetKind = kind ?? sample
        let full: CGSize = WidgetPreviewBar.nominalSize(shown)
        // 見本に使う高さ。横向きで縦が狭いときは低くする
        let limit: CGFloat = vertical == .compact ? 130 : 250
        let fit: CGFloat = min(1, limit / full.height)
        let canZoom: Bool = fit < 1
        VStack(spacing: 8) {
            if canZoom && actual {
                // 実際の大きさ。入りきらない分は、見本の中を上下に動かして見る
                ScrollView(.vertical) {
                    face(shown, full)
                }
                .frame(width: full.width, height: limit)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            } else {
                // 全体が入るように縮める
                face(shown, full)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .scaleEffect(fit)
                    .frame(width: full.width * fit, height: full.height * fit)
            }
            if kind == nil || canZoom {
                HStack(spacing: 12) {
                    if kind == nil {
                        Picker("見本にするウィジェット", selection: $sample) {
                            ForEach(DuoWidgetKind.allCases) { item in
                                Text(item.label).tag(item)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    if canZoom {
                        Picker("見本の大きさ", selection: $actual) {
                            Text("全体").tag(false)
                            Text("実寸").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 160)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .onAppear {
            load()
        }
    }

    /// ウィジェット 1 つを、実際の大きさで描く
    private func face(_ shown: DuoWidgetKind, _ size: CGSize) -> some View {
        let settings: AppSettings = store.settings
        // 一括設定の画面では、どの種類も一括設定の内容で描く。ウィジェットごとの画面では、そのウィジェットが実際に使う設定で描く
        let prefs: WidgetPrefs = kind == nil ? settings.widgets : settings.widgetPrefs(for: shown)
        let own: Bool = kind != nil && settings.widgetOwn.contains(shown.rawValue)
        let scope: String = own ? shown.rawValue : AppSettings.photoScopeAll
        let dark: Bool = scheme == .dark
        let entry = DuoEntry(date: Date(), events: events, settings: settings, canRead: WidgetLoader.canRead(), size: size)
        let root: WNode = DuoRender.root(entry: entry, kind: shown, prefs: prefs, photoScope: scope, dark: dark, scale: Double(displayScale))
        let colors: DuoFaceColors = DuoRender.colors(root, dark: dark)
        return DuoWidgetFace(root: root, colors: colors)
            .frame(width: size.width, height: size.height)
            // 見本の中の日付などは押せないようにする(ホーム画面では、押すとアプリが開く)。上に透明な板を重ねて、押しても何も起きないようにする
            .overlay {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                    }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(shown.label + "の見本"))
    }

    /// ウィジェットと同じやり方で、予定を読む
    private func load() {
        if started { return }
        started = true
        let settings: AppSettings = store.settings
        Task { @MainActor in
            // 読むのは裏で行い、結果だけを画面に渡す
            let reading = Task.detached(priority: .userInitiated) { () -> [WEvent] in
                WidgetLoader.load(around: Date(), settings: settings)
            }
            let found: [WEvent] = await reading.value
            events = found
        }
    }
}
