import PhotosUI
import SwiftUI
import UIKit

// 設定。5 つのタブ(表示・文字・背景・カレンダー・ウィジェット)に分ける。変えた内容は、うしろの画面にその場で反映する。

enum SettingsTab: String, CaseIterable, Identifiable {
    case view, font, bg, cal, widget

    var id: String { rawValue }

    var label: String {
        switch self {
        case .view: return "表示"
        case .font: return "文字"
        case .bg: return "背景"
        case .cal: return "カレンダー"
        case .widget: return "ウィジェット"
        }
    }
}

struct SettingsView: View {
    @Environment(CalendarStore.self) private var store
    @State private var tab: SettingsTab = .view

    var body: some View {
        // タブは、上か下に置ける(設定「この設定画面のタブ」)
        let edge: VerticalEdge = store.settings.setTabs == .top ? .top : .bottom
        NavigationStack {
            Form {
                switch tab {
                case .view:
                    ViewSettings()
                case .font:
                    FontSettings()
                case .bg:
                    BgSettings()
                case .cal:
                    CalSettings()
                case .widget:
                    WidgetSettings()
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") {
                        store.dismissModal()
                    }
                }
            }
            .safeAreaInset(edge: edge) {
                Picker("設定の種類", selection: $tab) {
                    ForEach(SettingsTab.allCases) { item in
                        Text(item.label).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.bar)
            }
        }
    }
}

// MARK: - 見出し

/// 設定のまとまりの見出しに付ける印
enum SettingIcon {
    case tap, grid, photo, color, layers, font, sun, work, clock, list, calendar, layout

    var symbol: String {
        switch self {
        case .tap: return "hand.tap.fill"
        case .grid: return "square.grid.2x2.fill"
        case .photo: return "photo.fill"
        case .color: return "drop.fill"
        case .layers: return "square.fill.on.square.fill"
        case .font: return "textformat.size"
        case .sun: return "sun.max.fill"
        case .work: return "briefcase.fill"
        case .clock: return "clock.fill"
        case .list: return "checklist"
        case .calendar: return "calendar"
        case .layout: return "rectangle.grid.1x2.fill"
        }
    }

    var tint: String {
        switch self {
        case .tap: return "#1f6fd6"
        case .grid: return "#7a4fc0"
        case .photo: return "#0f7f78"
        case .color: return "#c0477a"
        case .layers, .work: return "#5b6b7d"
        case .font: return "#3d55b8"
        case .sun, .clock: return "#b55a14"
        case .list: return "#c13f3f"
        case .calendar, .layout: return "#2f7d43"
        }
    }
}

/// 設定のまとまりの見出し。色つきの印と、太い字で出す
struct SettingHeader: View {
    let title: String
    let icon: SettingIcon

    init(_ title: String, _ icon: SettingIcon) {
        self.title = title
        self.icon = icon
    }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 30, height: 30)
                .background(UIColor(hex: icon.tint).su, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textCase(nil)
        .padding(.bottom, 4)
    }
}

// MARK: - 表示

struct ViewSettings: View {
    @Environment(CalendarStore.self) private var store

    private var badge: Binding<Bool> {
        Binding(
            get: { store.settings.otherMonth.badge },
            set: { value in
                store.update { $0.otherMonth = OtherMonth.make(badge: value, gray: $0.otherMonth.gray) }
            })
    }

    private var gray: Binding<Bool> {
        Binding(
            get: { store.settings.otherMonth.gray },
            set: { value in
                store.update { $0.otherMonth = OtherMonth.make(badge: $0.otherMonth.badge, gray: value) }
            })
    }

    var body: some View {
        // 設定が変わったら、この欄を描き直す
        let _ = store.settings
        Section {
            Picker("最初の表示", selection: store.binding(\.monthStart)) {
                Text("今月の1日から").tag(MonthStart.month)
                Text("今日の週から5週間").tag(MonthStart.weeks)
                Text("先週から5週間").tag(MonthStart.last)
            }
            Picker("今日の印", selection: store.binding(\.todayMark)) {
                Text("青い丸").tag(TodayMark.circle)
                Text("角丸の四角").tag(TodayMark.square)
            }
            Toggle("月が替わる日を「1/1」の札にする", isOn: badge)
            Toggle("ほかの月を薄いグレーにする", isOn: gray)
            Toggle("予定に開始時刻を出す", isOn: store.binding(\.showTime))
        } header: {
            SettingHeader("月表示", .calendar)
        } footer: {
            Text("「最初の表示」は、起動したときと「今日」を押したときの形です。左右にはらうと、どの設定でも毎月1日から1か月ずつ出します。「今月の1日から」のとき、今日が月の最後の週にあれば、来月の1日からの表示にします。")
        }

        Section {
            Toggle("過ぎた予定を薄くする", isOn: store.binding(\.dimPast))
        } header: {
            SettingHeader("予定の見せ方", .layers)
        }

        Section {
            Picker("画面の明るさ", selection: store.binding(\.theme)) {
                Text("iPhoneに合わせる").tag(ThemeChoice.auto)
                Text("ライト").tag(ThemeChoice.light)
                Text("ダーク").tag(ThemeChoice.dark)
            }
            .pickerStyle(.segmented)
        } header: {
            SettingHeader("画面の明るさ", .sun)
        }

        Section {
            Picker("ボタンの場所", selection: store.binding(\.dock)) {
                Text("画面の下").tag(DockPlace.bottom)
                Text("画面の上").tag(DockPlace.top)
                Text("メニューボタン").tag(DockPlace.menu)
            }
            Toggle("下のボタンを小さく畳む", isOn: store.binding(\.dockHide))
            Picker("この設定画面のタブ", selection: store.binding(\.setTabs)) {
                Text("画面の上").tag(TabsPlace.top)
                Text("画面の下").tag(TabsPlace.bottom)
            }
        } header: {
            SettingHeader("ボタンとタブの場所", .tap)
        } footer: {
            Text("リスト・日・週・月・今日のボタンの場所です。「メニューボタン」は、右下の小さなボタン1つにまとめ、押すと上に開きます。「小さく畳む」は、4秒たつかカレンダーに触れると、今の表示名と＋だけに畳みます。iPhone Duo の右端に時計や電池の列があるときは、ボタンはその列に並びます。")
        }
    }
}

// MARK: - 文字

struct FontSettings: View {
    @Environment(CalendarStore.self) private var store

    var body: some View {
        Section {
            sizeRow(\.month)
            HStack(spacing: 6) {
                Text("クリスマス")
                    .font(.system(size: CGFloat(store.settings.month), weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 3)
                    .background(UIColor(hex: "#b94a72").su, in: RoundedRectangle(cornerRadius: 3))
                Circle()
                    .fill(UIColor(hex: "#2f6d6f").su)
                    .frame(width: CGFloat(store.settings.month) * 0.5, height: CGFloat(store.settings.month) * 0.5)
                Text("定例ミーティング")
                    .font(.system(size: CGFloat(store.settings.month), weight: .semibold))
            }
        } header: {
            SettingHeader("月ビュー", .font)
        }
        Section {
            sizeRow(\.week)
            sample("定例ミーティング", CGFloat(store.settings.week))
        } header: {
            SettingHeader("週ビュー", .font)
        }
        Section {
            sizeRow(\.day)
            sample("定例ミーティング  10:00〜11:00", CGFloat(store.settings.day))
        } header: {
            SettingHeader("日ビュー", .font)
        }
        Section {
            sizeRow(\.list)
            sample("朝会", CGFloat(store.settings.list))
        } header: {
            SettingHeader("リストビュー", .font)
        }
        Section {
            sizeRow(\.sheet)
            sample("歯医者", CGFloat(store.settings.sheet))
        } header: {
            SettingHeader("その日の予定（下から出る画面）", .font)
        }
    }

    private func sizeRow(_ key: WritableKeyPath<AppSettings, Int>) -> some View {
        let value = store.settings[keyPath: key]
        let label = "文字の大きさ  \(value)"
        return Stepper(value: store.binding(key), in: AppSettings.sizeMin...AppSettings.sizeMax) {
            Text(label)
                .monospacedDigit()
        }
    }

    private func sample(_ text: String, _ size: CGFloat) -> some View {
        Text(text)
            .font(.system(size: size, weight: .semibold))
            .padding(.leading, 9)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(UIColor(hex: "#2f6d6f").su)
                    .frame(width: 3)
            }
    }
}

// MARK: - 背景

/// 写真を、背景に使える形に整える
@MainActor
enum ImageTools {
    /// 画面に合う大きさに縮め、しまっておく形(JPEG)と、平均の明るさ(0〜1)を返す
    static func prepare(_ source: UIImage) -> (image: UIImage, jpeg: Data, lum: Double)? {
        let size = source.size
        if size.width <= 0 || size.height <= 0 { return nil }
        let scale = min(1, 1500 / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let small = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            source.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let jpeg = small.jpegData(compressionQuality: 0.85) else { return nil }
        return (small, jpeg, luminance(small))
    }

    /// 写真の平均の明るさを、小さく縮めた絵から求める
    static func luminance(_ image: UIImage) -> Double {
        let side = 24
        guard let cg = image.cgImage,
              let ctx = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0.5 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = ctx.data else { return 0.5 }
        let rowBytes = ctx.bytesPerRow
        let pixels = data.bindMemory(to: UInt8.self, capacity: rowBytes * side)
        var sum = 0.0
        for y in 0..<side {
            for x in 0..<side {
                let i = y * rowBytes + x * 4
                sum += 0.299 * Double(pixels[i]) + 0.587 * Double(pixels[i + 1]) + 0.114 * Double(pixels[i + 2])
            }
        }
        return sum / Double(side * side) / 255
    }
}

struct BgSettings: View {
    @Environment(CalendarStore.self) private var store
    @State private var pick: PhotosPickerItem? = nil
    /// 「自分で決める」で調整している側(nil なら、いまの iPhone のモードの側)
    @State private var editDark: Bool? = nil

    private var dark: Bool {
        editDark ?? store.darkNow
    }

    private func percent(_ key: WritableKeyPath<AppSettings, Int>) -> Binding<Double> {
        Binding(
            get: { Double(store.settings[keyPath: key]) },
            set: { value in
                store.update { $0[keyPath: key] = Int(value.rounded()) }
            })
    }

    var body: some View {
        // 設定が変わったら、この欄を描き直す
        let _ = store.settings
        Section {
            if store.bgImage != nil {
                if store.settings.bgMode == .auto {
                    HStack(spacing: 8) {
                        BgPreview(dark: false, caption: "ライトのとき")
                        BgPreview(dark: true, caption: "ダークのとき")
                    }
                } else {
                    BgPreview(dark: dark, caption: nil)
                }
            }
            PhotosPicker(selection: $pick, matching: .images) {
                Label(store.bgImage == nil ? "写真を選ぶ" : "写真を変える", systemImage: "photo")
            }
            .onChange(of: pick) { _, item in
                load(item)
            }
            if store.bgImage != nil {
                Button("写真をやめる", role: .destructive) {
                    store.clearBackground()
                }
            }
        } header: {
            SettingHeader("アプリの背景写真", .photo)
        } footer: {
            Text("選んだ写真は、アプリの月・週・日・リストの背景になります。ホーム画面のウィジェットには反映しません。")
        }

        if store.bgImage != nil {
            brightness
            plate
        }
    }

    private func load(_ item: PhotosPickerItem?) {
        guard let item = item else { return }
        Task { @MainActor in
            var done = false
            if let data = try? await item.loadTransferable(type: Data.self),
               let source = UIImage(data: data),
               let made = ImageTools.prepare(source) {
                store.setBackground(image: made.image, jpeg: made.jpeg, lum: made.lum)
                done = true
            }
            if !done {
                store.showToast("この写真は読み込めませんでした。")
            }
            pick = nil
        }
    }

    @ViewBuilder
    private var brightness: some View {
        Section {
            Picker("明るさの決め方", selection: store.binding(\.bgMode)) {
                Text("iPhoneに合わせる(おまかせ)").tag(BgMode.auto)
                Text("自分で決める").tag(BgMode.manual)
            }
            if store.settings.bgMode == .auto {
                slider("写真のなじませ方", \.bgAuto)
            } else {
                manualRows
            }
        } header: {
            SettingHeader("明るさ", .sun)
        } footer: {
            if store.settings.bgMode == .auto {
                Text("iPhone がライトのときは写真を白っぽく、ダークのときは暗くします。文字の色も自動で切り替わります。")
            } else {
                Text("シャドウは写真を暗くする濃さ、白のレイヤーは写真を白っぽくする濃さです。ライト用・ダーク用を別々に決められます。")
            }
        }
    }

    @ViewBuilder
    private var manualRows: some View {
        let isDark = dark
        let shadeKey: WritableKeyPath<AppSettings, Int> = isDark ? \.looks.dark.shade : \.looks.light.shade
        let whiteKey: WritableKeyPath<AppSettings, Int> = isDark ? \.looks.dark.white : \.looks.light.white
        let inkKey: WritableKeyPath<AppSettings, InkChoice> = isDark ? \.looks.dark.ink : \.looks.light.ink
        let autoLabel = "自動(今は" + (store.inkIsLight(dark: isDark) ? "白" : "黒") + ")"
        Picker("調整する側", selection: Binding(get: { dark }, set: { editDark = $0 })) {
            Text("ライト用").tag(false)
            Text("ダーク用").tag(true)
        }
        .pickerStyle(.segmented)
        slider("シャドウ", shadeKey)
        slider("白のレイヤー", whiteKey)
        Picker("文字の色", selection: store.binding(inkKey)) {
            Text(autoLabel).tag(InkChoice.auto)
            Text("白").tag(InkChoice.light)
            Text("黒").tag(InkChoice.dark)
        }
        .pickerStyle(.segmented)
    }

    private func slider(_ title: String, _ key: WritableKeyPath<AppSettings, Int>) -> some View {
        let value = store.settings[keyPath: key]
        let valueText = "\(value)%"
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: percent(key), in: 0...90, step: 5)
        }
    }

    @ViewBuilder
    private var plate: some View {
        Section {
            Toggle("半透明の板を敷く", isOn: store.binding(\.plate))
            if store.settings.plate {
                Picker("板の濃さ", selection: store.binding(\.plateAlpha)) {
                    ForEach(AppSettings.plates, id: \.self) { value in
                        Text(verbatim: "\(value)%").tag(value)
                    }
                }
            }
        } header: {
            SettingHeader("時刻つきの予定（月表示）", .layers)
        } footer: {
            Text("板の濃さは、数字が大きいほど写真が透けにくく、文字が読みやすくなります。")
        }
    }
}

/// 背景の写真の見本。月表示の小さな見本(日付・色の帯・時刻つきの予定)を、その明るさで描く
struct BgPreview: View {
    @Environment(CalendarStore.self) private var store
    let dark: Bool
    let caption: String?

    private static let days: [[(String, String, Bool)]] = [
        [("旅行", "#a87a12", true), ("朝会", "#2f6d6f", false), ("Lunch", "#4a69c4", false)],
        [("会議", "#2f6d6f", true), ("定例", "#b94a72", false), ("体操教室", "#3d8a55", false)],
        [("朝会", "#2f6d6f", false), ("打ち合わせ", "#4a69c4", false)],
    ]

    var body: some View {
        let look = store.look(dark: dark)
        let inkLight = store.inkIsLight(dark: dark)
        let ink: Color = inkLight ? Color.white : UIColor(hex: "#1c1c1e").su
        let plateColor: Color? = store.settings.plate
            ? (inkLight ? Color.black : Color.white).opacity(Double(store.settings.plateAlpha) / 100)
            : nil
        VStack(spacing: 3) {
            if let caption = caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ZStack(alignment: .topLeading) {
                if let image = store.bgImage {
                    Color.clear
                        .overlay {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        }
                        .clipped()
                }
                Color.black.opacity(Double(look.shade) / 100)
                Color.white.opacity(Double(look.white) / 100)
                HStack(alignment: .top, spacing: 2) {
                    ForEach(0..<BgPreview.days.count, id: \.self) { i in
                        column(i, ink, plateColor)
                    }
                }
                .padding(6)
            }
            .frame(height: 130)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func column(_ i: Int, _ ink: Color, _ plateColor: Color?) -> some View {
        let number = "\(14 + i)"
        return VStack(alignment: .leading, spacing: 2) {
            Text(number)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity)
            ForEach(0..<BgPreview.days[i].count, id: \.self) { k in
                bar(BgPreview.days[i][k], ink, plateColor)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func bar(_ item: (String, String, Bool), _ ink: Color, _ plateColor: Color?) -> some View {
        let color = UIColor(hex: item.1).su
        if item.2 {
            Text(item.0)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(color, in: RoundedRectangle(cornerRadius: 3))
        } else {
            HStack(spacing: 3) {
                Circle()
                    .fill(color)
                    .frame(width: 5, height: 5)
                Text(item.0)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(plateColor ?? Color.clear, in: RoundedRectangle(cornerRadius: 3))
        }
    }
}

// MARK: - カレンダー

struct CalSettings: View {
    @Environment(CalendarStore.self) private var store
    /// 色の一覧を開いているカレンダー
    @State private var expanded: String? = nil

    var body: some View {
        // 設定が変わったら、この欄を描き直す
        let _ = store.settings
        Section {
            if store.calendars.isEmpty {
                Text("カレンダーがありません。")
                    .foregroundStyle(.secondary)
            }
            ForEach(store.calendars) { c in
                calendarRow(c)
                if expanded == c.id {
                    CalColorEditor(cal: c)
                }
            }
        } header: {
            SettingHeader("カレンダーの表示と色", .list)
        } footer: {
            Text("スイッチで表示・非表示を切り替えます。左の丸を押すと色を変えられます。色は iPhone のカレンダーそのものに設定するので、純正のカレンダーアプリやウィジェットにも反映されます。")
        }

        Section {
            HStack {
                Spacer()
                Text("常に表示")
                    .frame(width: 64)
                Text("仕事")
                    .frame(width: 48)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            ForEach(store.calendars) { c in
                workRow(c)
            }
        } header: {
            SettingHeader("仕事と、それ以外", .work)
        } footer: {
            Text("「仕事」に印をつけたカレンダーが仕事、つけないものが「それ以外」です。「常に表示」に印をつけると、両方・仕事・ほか のどれを選んでも出ます。仕事のカレンダーを1つでも決めると、ボタンの並びに切り替えが出ます。")
        }

        Section {
            HStack(spacing: 8) {
                Button("すべて自動") {
                    store.update { $0.inks = [:] }
                }
                Button("すべて白") {
                    setAllInks(.light)
                }
                Button("すべて黒") {
                    setAllInks(.dark)
                }
            }
            .buttonStyle(.bordered)
            .tint(store.plainTheme.accentText.su)
        } header: {
            SettingHeader("色の帯の文字の色（まとめて変える）", .color)
        } footer: {
            Text("終日の予定など、色の帯の上の文字の色を、すべてのカレンダーでまとめて変えます。カレンダーごとに変えるときは、上の一覧で左の丸を押してください。")
        }
    }

    private func setAllInks(_ ink: InkChoice) {
        let ids = store.calendars.map { $0.id }
        store.update { settings in
            var next: [String: InkChoice] = [:]
            for id in ids {
                next[id] = ink
            }
            settings.inks = next
        }
    }

    private func visible(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !store.settings.hidden.contains(id) },
            set: { on in
                store.update { settings in
                    settings.hidden.removeAll { $0 == id }
                    if !on {
                        settings.hidden.append(id)
                    }
                }
            })
    }

    private func calendarRow(_ c: CalInfo) -> some View {
        HStack(spacing: 10) {
            Button {
                expanded = expanded == c.id ? nil : c.id
            } label: {
                Circle()
                    .fill(c.color.su)
                    .frame(width: 26, height: 26)
                    .overlay {
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                    }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(c.title + "の色を変える")
            Text(c.title)
            Spacer(minLength: 0)
            Toggle(c.title + "を表示", isOn: visible(c.id))
                .labelsHidden()
        }
    }

    private func workRow(_ c: CalInfo) -> some View {
        let always = store.settings.always.contains(c.id)
        let work = store.settings.work.contains(c.id)
        return HStack(spacing: 10) {
            Circle()
                .fill(c.color.su)
                .frame(width: 14, height: 14)
            Text(c.title)
            Spacer(minLength: 0)
            check(always) {
                store.update { settings in
                    settings.always.removeAll { $0 == c.id }
                    if !always {
                        settings.always.append(c.id)
                    }
                }
            }
            .frame(width: 64)
            check(work && !always) {
                store.update { settings in
                    settings.work.removeAll { $0 == c.id }
                    if !work {
                        settings.work.append(c.id)
                    }
                }
            }
            .frame(width: 48)
            .disabled(always)
        }
    }

    private func check(_ on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: on ? "checkmark.square.fill" : "square")
                .font(.system(size: 22))
        }
        .buttonStyle(.borderless)
    }
}

/// カレンダー 1 つ分の色と、色の帯の文字色を選ぶ欄
struct CalColorEditor: View {
    @Environment(CalendarStore.self) private var store
    let cal: CalInfo
    @State private var custom: Color = Color.blue

    private static let palette: [String] = [
        "#e0392b", "#f2762e", "#f5a623", "#d9b400", "#7cb82f", "#2e9e5b", "#14918a", "#2aa7dc",
        "#3f6fe0", "#7a62c9", "#b94a72", "#d04a9c", "#8e6e53", "#6e6e73", "#1f4f50", "#243b74",
    ]

    private var ink: Binding<InkChoice> {
        Binding(
            get: { store.settings.inks[cal.id] ?? .auto },
            set: { value in
                store.update { settings in
                    if value == .auto {
                        settings.inks[cal.id] = nil
                    } else {
                        settings.inks[cal.id] = value
                    }
                }
            })
    }

    var body: some View {
        let current = cal.color.hexString.lowercased()
        let choice = store.settings.inks[cal.id] ?? .auto
        let darkText = choice == .auto ? cal.color.isLightColor : choice == .dark
        let autoLabel = "自動(今は" + (cal.color.isLightColor ? "黒" : "白") + ")"
        VStack(alignment: .leading, spacing: 10) {
            Text("色の帯(終日の予定)の文字の色")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("予定の見本")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(darkText ? UIColor(hex: "#1c1c1e").su : Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(cal.color.su, in: RoundedRectangle(cornerRadius: 4))
            Picker("文字の色", selection: ink) {
                Text(autoLabel).tag(InkChoice.auto)
                Text("白").tag(InkChoice.light)
                Text("黒").tag(InkChoice.dark)
            }
            .pickerStyle(.segmented)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 8), spacing: 8) {
                ForEach(CalColorEditor.palette, id: \.self) { hex in
                    swatch(hex, selected: hex == current)
                }
            }

            HStack(spacing: 10) {
                ColorPicker("自由に色を選ぶ", selection: $custom, supportsOpacity: false)
                Button("この色にする") {
                    store.setCalendarColor(cal.id, hex: UIColor(custom).hexString)
                }
                .buttonStyle(.bordered)
                .tint(store.plainTheme.accentText.su)
            }

            if store.settings.colors[cal.id] != nil {
                Button("このアプリだけの色をやめる") {
                    store.clearCalendarColor(cal.id)
                }
                .buttonStyle(.borderless)
                .font(.footnote)
            }
        }
        .padding(.vertical, 4)
        .onAppear {
            custom = cal.color.su
        }
    }

    private func swatch(_ hex: String, selected: Bool) -> some View {
        Button {
            store.setCalendarColor(cal.id, hex: hex)
        } label: {
            Circle()
                .fill(UIColor(hex: hex).su)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if selected {
                        Circle()
                            .strokeBorder(Color.primary, lineWidth: 2)
                            .padding(-4)
                    }
                }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("色 " + hex)
    }
}
