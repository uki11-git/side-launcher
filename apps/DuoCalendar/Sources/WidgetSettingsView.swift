import PhotosUI
import SwiftUI
import UIKit

// 設定の「ウィジェット」のタブ。ホーム画面のウィジェットの見た目を決める。
// 設定は、ウィジェットごとに持つ。同じ見た目にそろえたいときは、ほかのウィジェットにコピーする。

// MARK: - 背景の写真

/// ウィジェットの背景にする写真を、しまったり切り抜いたりする。
/// もとの写真はこのアプリの中に、切り抜いたものはウィジェットと共有する置き場所に置く
enum WidgetPhotoTools {
    /// 切り抜いた写真の大きさ(ピクセル)。"small" = ほぼ正方形、"wide" = 横長(中)、"tall" = 縦長(特大)
    static func pixelSize(_ shape: String) -> CGSize {
        if shape == "wide" {
            return CGSize(width: 1000, height: 471)
        }
        if shape == "tall" {
            return CGSize(width: 668, height: 1100)
        }
        return CGSize(width: 600, height: 600)
    }

    static func shapeLabel(_ shape: String) -> String {
        if shape == "wide" { return "中(横長)" }
        if shape == "tall" { return "特大(縦長)" }
        return "小・大(正方形)"
    }

    /// 切り抜いた写真を置ける場所があるか(アプリとウィジェットで共有する置き場所)
    static var available: Bool {
        AppSettings.widgetPhotoURL(scope: DuoWidgetKind.weekCalendar.rawValue, shape: "wide") != nil
    }

    /// もとの写真の置き場所。scope = ウィジェットの種類の名前
    static func sourceURL(_ scope: String) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("widget-photo-source-" + scope + ".jpg")
    }

    static func hasPhoto(_ scope: String) -> Bool {
        FileManager.default.fileExists(atPath: sourceURL(scope).path)
    }

    static func loadSource(_ scope: String) -> UIImage? {
        UIImage(contentsOfFile: sourceURL(scope).path)
    }

    /// 選んだ写真を、扱いやすい大きさに縮めてしまう。しまえたら、縮めた写真を返す
    static func saveSource(_ picked: UIImage, scope: String) -> UIImage? {
        let size = picked.size
        if size.width <= 0 || size.height <= 0 { return nil }
        let scale = min(1, 2000 / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let small = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            picked.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let data = small.jpegData(compressionQuality: 0.88) else { return nil }
        do {
            try data.write(to: sourceURL(scope), options: .atomic)
        } catch {
            return nil
        }
        return small
    }

    /// 写真いっぱいで、まんなかを切り抜く範囲(写真の幅と高さを 1 とした割合)
    static func centerCrop(_ size: CGSize, _ shape: String) -> CGRect {
        let target = pixelSize(shape)
        if size.width <= 0 || size.height <= 0 {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let wanted = target.width / target.height
        let actual = size.width / size.height
        var w: CGFloat = 1
        var h: CGFloat = 1
        if actual > wanted {
            w = wanted / actual
        } else {
            h = actual / wanted
        }
        return CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
    }

    /// 設定にしまってある切り抜きの範囲。無いときや、おかしな値のときは、まんなか
    static func cropRect(_ values: [Double]?, _ size: CGSize, _ shape: String) -> CGRect {
        let full = centerCrop(size, shape)
        guard let v = values, v.count == 4 else { return full }
        let x = CGFloat(v[0])
        let y = CGFloat(v[1])
        let w = CGFloat(v[2])
        if w < 0.02 || w > full.width + 0.001 || x < -0.001 || y < -0.001 {
            return full
        }
        // 高さは、形に合うように幅から決め直す
        let h = w * full.height / full.width
        if x + w > 1.001 || y + h > 1.001 {
            return full
        }
        return CGRect(x: max(0, x), y: max(0, y), width: w, height: h)
    }

    /// 切り抜いた写真を作って、共有の置き場所にしまう。しまえたら true
    static func render(scope: String, shapes: [String], source: UIImage, crops: [String: [Double]]) -> Bool {
        let size = source.size
        if size.width <= 0 || size.height <= 0 { return false }
        for shape in shapes {
            guard let url = AppSettings.widgetPhotoURL(scope: scope, shape: shape) else { return false }
            let target = pixelSize(shape)
            let crop = cropRect(crops[shape], size, shape)
            let scale = target.width / max(1, crop.width * size.width)
            let rect = CGRect(
                x: -crop.minX * size.width * scale,
                y: -crop.minY * size.height * scale,
                width: size.width * scale,
                height: size.height * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let cut = UIGraphicsImageRenderer(size: target, format: format).image { _ in
                source.draw(in: rect)
            }
            guard let data = cut.jpegData(compressionQuality: 0.85) else { return false }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                return false
            }
        }
        return true
    }

    /// もとの写真を、別のウィジェットの写真として写す。写せたら true
    static func copySource(from: String, to: String) -> Bool {
        let target = sourceURL(to)
        try? FileManager.default.removeItem(at: target)
        do {
            try FileManager.default.copyItem(at: sourceURL(from), to: target)
        } catch {
            return false
        }
        return true
    }

    /// 以前の版の「一括設定」の写真を、それを使っていたウィジェットごとの写真に分ける。分け終えたら、一括設定の写真は消す。
    /// 途中でうまくいかなかったときは消さずに残し、次に開いたときにやり直す
    static func splitShared(_ settings: AppSettings) {
        let all = AppSettings.photoScopeAll
        guard available, let image = loadSource(all) else { return }
        for kind in DuoWidgetKind.allCases {
            let prefs = settings.widgetPrefs(for: kind)
            if !prefs.usePhoto || hasPhoto(kind.rawValue) { continue }
            if !render(scope: kind.rawValue, shapes: kind.shapes, source: image, crops: prefs.photoCrops) { return }
            if !copySource(from: all, to: kind.rawValue) { return }
        }
        // 分けた形の設定を先にしまってから消す
        settings.save()
        remove(scope: all, shapes: ["small", "wide", "tall"])
    }

    static func remove(scope: String, shapes: [String]) {
        try? FileManager.default.removeItem(at: sourceURL(scope))
        for shape in shapes {
            if let url = AppSettings.widgetPhotoURL(scope: scope, shape: shape) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}

// MARK: - 一覧(ウィジェットごと)

struct WidgetSettings: View {
    @Environment(CalendarStore.self) private var store

    var body: some View {
        // 設定が変わったら、この欄を描き直す
        let _ = store.settings
        Section {
            Picker("開く画面", selection: store.binding(\.widgetOpen)) {
                Text("ウィジェットに合わせる").tag(WidgetOpen.match)
                Text("いつも月ビュー").tag(WidgetOpen.month)
            }
        } header: {
            SettingHeader("ウィジェットを押したとき", .tap)
        } footer: {
            Text("「ウィジェットに合わせる」：「今日の時間割」は日ビュー、「週カレンダー」は週ビュー、ほかは月ビューを開きます。\n「いつも月ビュー」：すべてのウィジェットで月ビューを開きます。")
        }

        Section {
            ForEach(DuoWidgetKind.allCases) { kind in
                NavigationLink {
                    WidgetPrefsEditor(kind: kind)
                } label: {
                    row(kind)
                }
            }
        } header: {
            SettingHeader("ウィジェットごとの設定", .grid)
        }
    }

    private func row(_ kind: DuoWidgetKind) -> some View {
        let sizeText = kind.sizeLabel + "サイズ"
        return VStack(alignment: .leading, spacing: 2) {
            Text(kind.label)
            Text(sizeText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - ウィジェット 1 種類の画面

/// ウィジェット 1 種類の設定を変える画面。そのウィジェットで使わない項目は出さない
struct WidgetPrefsEditor: View {
    @Environment(CalendarStore.self) private var store
    let kind: DuoWidgetKind
    @State private var pick: PhotosPickerItem? = nil
    /// 写真を入れ替えるたびに進める(見本を描き直すため)
    @State private var photoVersion: Int = 0
    @State private var copying: Bool = false

    init(kind: DuoWidgetKind) {
        self.kind = kind
    }

    /// 写真の名前(ウィジェットの種類の名前)
    private var scope: String {
        kind.rawValue
    }

    private var current: WidgetPrefs {
        store.settings.widgetPrefs(for: kind)
    }

    private func change(_ edit: (inout WidgetPrefs) -> Void) {
        let target = kind
        store.update { settings in
            var prefs = settings.widgetPrefs(for: target)
            edit(&prefs)
            settings.widgetEach[target.rawValue] = prefs
        }
    }

    private func bind<T>(_ key: WritableKeyPath<WidgetPrefs, T>) -> Binding<T> {
        Binding(
            get: { self.current[keyPath: key] },
            set: { value in
                self.change { $0[keyPath: key] = value }
            })
    }

    /// いま、写真を背景に出しているか
    private var photoOn: Bool {
        current.usePhoto && WidgetPhotoTools.hasPhoto(scope)
    }

    var body: some View {
        // 設定が変わったら、この画面を描き直す
        let _ = store.settings
        let _ = photoVersion
        let withPhoto: Bool = photoOn
        let plain: Bool = !withPhoto && current.background == WidgetPrefs.standard
        // どのウィジェットの画面でも、同じ順に並べる
        Form {
            photoSection(withPhoto)
            if !withPhoto {
                colorSection
            }
            fontSection(withPhoto)
            if !plain {
                plateSection
            }
            if kind.uses(.time) {
                timeSection
            }
            periodSection
            layoutSection
            calendarSection
            copySection
        }
        .navigationTitle(kind.label)
        .navigationBarTitleDisplayMode(.inline)
        // 上に、ウィジェットの実際の見え方を固定して出す(設定の一覧だけが、その下で動く)
        .safeAreaInset(edge: .top, spacing: 0) {
            WidgetPreviewBar(kind: kind, version: photoVersion)
        }
        .sheet(isPresented: $copying) {
            WidgetCopyView(from: kind)
        }
    }

    // MARK: 背景画像

    private func photoSection(_ on: Bool) -> some View {
        let light: Bool = current.photoInkIsLight
        return Section {
            if !WidgetPhotoTools.available {
                Text("写真を置く共有の場所を、今のアプリでは使えません。署名を付けて入れたアプリでは使えます。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                PhotosPicker(selection: $pick, matching: .images) {
                    Label(on ? "写真を変える" : "写真を選ぶ", systemImage: "photo")
                }
                .onChange(of: pick) { _, item in
                    load(item)
                }
                if on {
                    NavigationLink {
                        WidgetPhotoCropView(kind: kind) {
                            photoVersion += 1
                        }
                    } label: {
                        Label("写真の表示位置設定", systemImage: "crop")
                    }
                    inkRows
                    SliderRow(
                        title: light ? "写真の暗さ" : "写真の白さ",
                        value: percent(\.photoShade),
                        step: 5,
                        low: "元の写真",
                        high: light ? "真っ黒" : "真っ白")
                    SliderRow(
                        title: "フォントの透明度",
                        value: clearness(\.photoText),
                        step: 5,
                        low: "透けない",
                        high: "見えない")
                    Button("写真をやめる", role: .destructive) {
                        stopPhoto()
                    }
                }
            }
        } header: {
            SettingHeader("ウィジェット背景画像", .photo)
        } footer: {
            if on {
                Text(light ? "写真の暗さは、大きくするほど文字が読みやすくなります。" : "写真の白さは、大きくするほど文字が読みやすくなります。")
            }
        }
    }

    private func percent(_ key: WritableKeyPath<WidgetPrefs, Int>) -> Binding<Double> {
        Binding(
            get: { Double(self.current[keyPath: key]) },
            set: { value in
                self.change { $0[keyPath: key] = Int(value.rounded()) }
            })
    }

    /// 透明度。設定には濃さ(100 から引いた数)でしまう
    private func clearness(_ key: WritableKeyPath<WidgetPrefs, Int>) -> Binding<Double> {
        Binding(
            get: { Double(100 - self.current[keyPath: key]) },
            set: { value in
                self.change { $0[keyPath: key] = 100 - Int(value.rounded()) }
            })
    }

    private func stopPhoto() {
        WidgetPhotoTools.remove(scope: scope, shapes: kind.shapes)
        photoVersion += 1
        change { prefs in
            prefs.photoCrops = [:]
            prefs.usePhoto = false
            // 標準の背景に戻るときは、文字の色を「自動」に戻す
            if prefs.background == WidgetPrefs.standard {
                prefs.themeInk = "auto"
            }
        }
        store.widgetPhotoChanged()
    }

    private func load(_ item: PhotosPickerItem?) {
        guard let item = item else { return }
        let target = scope
        let forms = kind.shapes
        Task { @MainActor in
            var done = false
            if let data = try? await item.loadTransferable(type: Data.self),
               let picked = UIImage(data: data),
               let source = WidgetPhotoTools.saveSource(picked, scope: target) {
                // 新しい写真は、まんなかの切り抜きから始める
                done = WidgetPhotoTools.render(scope: target, shapes: forms, source: source, crops: [:])
            }
            if done {
                change { prefs in
                    prefs.photoCrops = [:]
                    prefs.usePhoto = true
                }
                photoVersion += 1
                store.widgetPhotoChanged()
            } else {
                store.showToast("この写真は使えませんでした。")
            }
            pick = nil
        }
    }

    // MARK: 背景色

    /// 標準の背景に戻したときは、文字の色を「自動」に戻す(そのあと変えられる)
    private var background: Binding<String> {
        Binding(
            get: { self.current.background },
            set: { value in
                self.change { prefs in
                    if value == WidgetPrefs.standard && prefs.background != WidgetPrefs.standard {
                        prefs.themeInk = "auto"
                    }
                    prefs.background = value
                }
            })
    }

    private var colorSection: some View {
        Section {
            Picker("背景色", selection: background) {
                Text("標準（白・黒）").tag(WidgetPrefs.standard)
                ForEach(WidgetPrefs.themes, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            if current.background == WidgetPrefs.standard {
                Picker("ダークモードの色", selection: bind(\.darkBlack)) {
                    Text("グレー").tag(false)
                    Text("真っ黒").tag(true)
                }
            }
        } header: {
            SettingHeader("ウィジェット背景色", .color)
        } footer: {
            Text("色の背景は、iPhone のライト・ダークに合わせて濃さが変わります。")
        }
    }

    // MARK: 文字

    /// 文字の色。写真を出している間は「背景画像」の中に、ほかのときは「フォント設定」の中に出す(どちらも同じ設定)
    @ViewBuilder
    private var inkRows: some View {
        Picker("フォントカラー", selection: bind(\.themeInk)) {
            Text("自動（背景に合わせる）").tag("auto")
            Text("白").tag("white")
            Text("黒").tag("black")
            Text("カスタム").tag("custom")
        }
        if current.themeInk == "custom" {
            ColorPicker("カスタムカラー", selection: customInk, supportsOpacity: false)
        }
    }

    private var customInk: Binding<Color> {
        Binding(
            get: { Color(uiColor: UIColor(hex: self.current.themeInkHex)) },
            set: { value in
                let hex = UIColor(value).hexString
                self.change { $0.themeInkHex = hex }
            })
    }

    private func fontSection(_ withPhoto: Bool) -> some View {
        let pointsText = String(format: "%g", current.points) + "pt"
        var notes: [String] = []
        if kind.uses(.autoSize) {
            notes.append("フォントサイズの「自動」は、予定が全部入るいちばん大きい文字にします。")
        }
        if !withPhoto {
            notes.append("フォントカラーの「自動」は、背景に合わせた読みやすい色にします。「白」「黒」「カスタム」は、ライトでもダークでも同じ色です。日曜・土曜・今日の色は変わりません。背景を「標準」に戻すと、「自動」に戻ります。")
        }
        let note: String = notes.joined(separator: "\n")
        return Section {
            Picker("フォントサイズ", selection: bind(\.size)) {
                ForEach(WidgetPrefs.sizes, id: \.self) { name in
                    Text(name).tag(name)
                }
                if kind.uses(.autoSize) {
                    Text("自動").tag(WidgetPrefs.auto)
                }
                Text("フォントサイズを指定").tag(WidgetPrefs.custom)
            }
            if current.size == WidgetPrefs.custom {
                Stepper(value: bind(\.points), in: kind.minPoints...kind.maxPoints, step: 0.5) {
                    HStack {
                        Text("フォントサイズ指定")
                        Spacer(minLength: 8)
                        Text(pointsText)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if kind.uses(.monthAlign) {
                Picker("フォントサイズのそろえ方", selection: bind(\.monthAlign)) {
                    Text("週ごとにそろえる").tag("week")
                    Text("月全体でそろえる").tag("month")
                    Text("設定の大きさで固定").tag("fixed")
                    Text("日ごとに変える").tag("day")
                }
            }
            if !withPhoto {
                inkRows
            }
        } header: {
            SettingHeader("フォント設定", .font)
        } footer: {
            if !note.isEmpty {
                Text(note)
            }
        }
    }

    // MARK: 予定の背景

    private var plateSection: some View {
        Section {
            SliderRow(
                title: "背景の透明度",
                value: clearness(\.plate),
                step: 10,
                low: "透けない",
                high: "背景なし")
        } header: {
            SettingHeader("予定の背景", .layers)
        } footer: {
            Text("時刻つきの予定の文字の後ろに敷く色です。")
        }
    }

    // MARK: 時刻

    private var timeSection: some View {
        Section {
            Picker("開始時刻の見せ方", selection: bind(\.time)) {
                Text("おまかせ").tag("auto")
                Text("出さない").tag("off")
                Text("予定名の前に時刻").tag("B")
                Text("時刻が上、予定名が下").tag("C")
                Text("「時」だけ").tag("D")
            }
        } header: {
            SettingHeader("時刻表示", .clock)
        } footer: {
            Text("「おまかせ」は、ウィジェットごとの標準の出し方です（今日の予定は時刻あり、カレンダーは出さない）。")
        }
    }

    // MARK: 一部のウィジェットだけで使う項目

    @ViewBuilder
    private var periodSection: some View {
        if kind.uses(.weekRange) || kind.uses(.monthRange) || kind.uses(.ahead) {
            Section {
                if kind.uses(.weekRange) {
                    Picker("表示開始日", selection: bind(\.weekRange)) {
                        Text("日曜日").tag("week")
                        Text("今日").tag("today")
                    }
                }
                if kind.uses(.monthRange) {
                    Picker("表示する期間", selection: bind(\.monthRange)) {
                        Text("今週から4週間").tag("weeks")
                        Text("今月").tag("month")
                    }
                }
                if kind.uses(.ahead) {
                    Picker("下の時間割に出す日", selection: bind(\.ahead)) {
                        Text("今日").tag(0)
                        Text("明日").tag(1)
                        Text("あさって").tag(2)
                        Text("3日後").tag(3)
                        Text("4日後").tag(4)
                        Text("5日後").tag(5)
                        Text("6日後").tag(6)
                    }
                }
            } header: {
                SettingHeader("表示期間", .calendar)
            }
        }
    }

    @ViewBuilder
    private var layoutSection: some View {
        if kind.uses(.titleWrap) {
            Section {
                Toggle("長い予定名を折り返して全部出す", isOn: bind(\.titleWrap))
            } header: {
                SettingHeader("レイアウト", .layout)
            } footer: {
                Text("オンにすると、余白がある間だけ、1行に入りきらない予定名を折り返します。オフのときは1行で出します。")
            }
        }
        if kind.uses(.twoWeekPlace) {
            Section {
                Picker("2週間のカレンダーの位置", selection: bind(\.twoWeekPlace)) {
                    Text("上").tag("top")
                    Text("下").tag("bottom")
                }
            } header: {
                SettingHeader("レイアウト", .layout)
            }
        }
    }

    // MARK: カレンダー

    private func visible(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !self.current.hidden.contains(id) },
            set: { on in
                self.change { prefs in
                    prefs.hidden.removeAll { $0 == id }
                    if !on {
                        prefs.hidden.append(id)
                    }
                }
            })
    }

    private var sameCalendars: Binding<Bool> {
        Binding(
            get: { self.current.sameCalendars },
            set: { on in
                // 別々にするときは、今アプリで隠しているカレンダーから始める
                let appHidden = self.store.settings.hidden
                self.change { prefs in
                    if !on && prefs.sameCalendars {
                        prefs.hidden = appHidden
                    }
                    prefs.sameCalendars = on
                }
            })
    }

    private var calendarSection: some View {
        Section {
            Toggle("アプリと同じカレンダーを出す", isOn: sameCalendars)
            if !current.sameCalendars {
                ForEach(store.calendars) { c in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(c.color.su)
                            .frame(width: 14, height: 14)
                        Text(c.title)
                        Spacer(minLength: 0)
                        Toggle(c.title + "を出す", isOn: visible(c.id))
                            .labelsHidden()
                    }
                }
            }
        } header: {
            SettingHeader("表示対象カレンダー", .list)
        } footer: {
            Text("オフにすると、出すカレンダーを、アプリの画面とは別に選べます。")
        }
    }

    // MARK: コピー

    private var copySection: some View {
        Section {
            Button("ほかのウィジェットにもコピー") {
                copying = true
            }
        } footer: {
            Text("このウィジェットの設定を、選んだウィジェットにもコピーします。写真の位置はコピーしません。")
        }
    }
}

// MARK: - 0〜100% を動かす行

/// 名前と今の値、つまみ、両端の意味を並べた行
struct SliderRow: View {
    let title: String
    let value: Binding<Double>
    let step: Double
    let low: String
    let high: String

    var body: some View {
        let valueText = "\(Int(value.wrappedValue.rounded()))%"
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: 0...100, step: step) {
                Text(title)
            }
            HStack {
                Text(low)
                Spacer()
                Text(high)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - ほかのウィジェットにコピーする画面

/// コピー先を選ぶ画面
struct WidgetCopyView: View {
    @Environment(CalendarStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let from: DuoWidgetKind
    @State private var chosen: Set<String> = []

    private var others: [DuoWidgetKind] {
        DuoWidgetKind.allCases.filter { $0 != from }
    }

    private func picked(_ kind: DuoWidgetKind) -> Binding<Bool> {
        Binding(
            get: { self.chosen.contains(kind.rawValue) },
            set: { on in
                if on {
                    self.chosen.insert(kind.rawValue)
                } else {
                    self.chosen.remove(kind.rawValue)
                }
            })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(others) { kind in
                        Toggle(kind.label, isOn: picked(kind))
                    }
                } footer: {
                    Text("選んだウィジェットの今の設定は、「" + from.label + "」の設定に置きかわります。コピー先にない項目は、コピーしません。")
                }
            }
            .navigationTitle("コピー先を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("コピー") {
                        copy()
                        dismiss()
                    }
                    .disabled(chosen.isEmpty)
                }
            }
        }
    }

    private func copy() {
        let targets = others.filter { chosen.contains($0.rawValue) }
        let source = store.settings.widgetPrefs(for: from)
        var done: [DuoWidgetKind] = []
        if source.usePhoto, let image = WidgetPhotoTools.loadSource(from.rawValue) {
            // 写真は、コピー先の形に合わせて、まんなかを切り抜き直す
            for kind in targets where WidgetPhotoTools.copySource(from: from.rawValue, to: kind.rawValue) {
                if WidgetPhotoTools.render(scope: kind.rawValue, shapes: kind.shapes, source: image, crops: [:]) {
                    done.append(kind)
                }
            }
        } else {
            for kind in targets {
                WidgetPhotoTools.remove(scope: kind.rawValue, shapes: kind.shapes)
            }
            done = targets
        }
        let origin = from
        store.update { settings in
            for kind in done {
                let old = settings.widgetPrefs(for: kind)
                settings.widgetEach[kind.rawValue] = source.copied(onto: old, from: origin, to: kind)
            }
        }
        store.widgetPhotoChanged()
        store.showToast(done.count == targets.count ? "コピーしました。" : "写真をコピーできなかったウィジェットがあります。")
    }
}

// MARK: - 写真の位置と大きさを決める画面

/// 写真を指で動かして位置を、2 本の指で広げたり狭めたりして大きさを決める。
/// 枠の中に見えている範囲が、そのままウィジェットの背景になる
struct WidgetPhotoCropView: View {
    @Environment(CalendarStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let kind: DuoWidgetKind
    /// 「決定」で切り抜き直したあとに呼ぶ
    let onDone: () -> Void
    /// いま決めている形
    @State private var shape: String
    @State private var source: UIImage? = nil
    /// 形ごとの切り抜きの範囲(写真の幅と高さを 1 とした割合)
    @State private var crops: [String: CGRect] = [:]
    /// 指で動かし始めたときの位置と、広げ始めたときの大きさ
    @State private var dragFrom: CGPoint? = nil
    @State private var zoomFrom: CGSize? = nil
    @State private var changed: Bool = false

    init(kind: DuoWidgetKind, onDone: @escaping () -> Void) {
        self.kind = kind
        self.onDone = onDone
        let first = kind.shapes.first ?? "wide"
        _shape = State(initialValue: first)
    }

    private var scope: String {
        kind.rawValue
    }

    private var shapes: [String] {
        kind.shapes
    }

    private var prefs: WidgetPrefs {
        store.settings.widgetPrefs(for: kind)
    }

    /// いまの形の切り抜きの範囲
    private var crop: CGRect {
        if let c = crops[shape] {
            return c
        }
        guard let image = source else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return WidgetPhotoTools.centerCrop(image.size, shape)
    }

    var body: some View {
        let _ = store.settings
        VStack(spacing: 14) {
            if shapes.count > 1 {
                Picker("形", selection: $shape) {
                    ForEach(shapes, id: \.self) { name in
                        Text(WidgetPhotoTools.shapeLabel(name)).tag(name)
                    }
                }
                .pickerStyle(.segmented)
            }
            GeometryReader { geo in
                let target = WidgetPhotoTools.pixelSize(shape)
                let aspect = target.width / target.height
                let frameW = min(geo.size.width, geo.size.height * aspect)
                let frameH = frameW / aspect
                photoFrame(frameW, frameH)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            Text("写真を指で動かすと位置が、2本の指で広げたり狭めたりすると大きさが変わります。枠の中に見えている範囲が、ウィジェットの背景になります。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("真ん中に戻す") {
                if let image = source {
                    crops[shape] = WidgetPhotoTools.centerCrop(image.size, shape)
                    changed = true
                }
            }
            .buttonStyle(.bordered)
            .tint(store.plainTheme.accentText.su)
        }
        .padding(16)
        .navigationTitle("写真の表示位置設定")
        .navigationBarTitleDisplayMode(.inline)
        // 「決定」を押したときだけ、しまう
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("キャンセル") {
                    dismiss()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("決定") {
                    finish()
                    dismiss()
                }
            }
        }
        .onAppear {
            start()
        }
    }

    /// 枠と、その中の写真。暗くする強さと文字も重ねて、出来上がりに近い見え方にする
    private func photoFrame(_ frameW: CGFloat, _ frameH: CGFloat) -> some View {
        let p = prefs
        let white = p.photoInkIsLight
        let shade = Double(p.photoShade) / 100
        let strength = Double(p.photoText) / 100
        let ink: Color = UIColor(hex: p.photoInkHex).su
        let veil: Color = white ? Color.black : Color.white
        let area = crop
        return ZStack(alignment: .topLeading) {
            Color.black
            if let image = source, area.width > 0 {
                let scale = frameW / (area.width * image.size.width)
                Image(uiImage: image)
                    .resizable()
                    .frame(width: image.size.width * scale, height: image.size.height * scale)
                    .offset(x: -area.minX * image.size.width * scale, y: -area.minY * image.size.height * scale)
            }
            veil.opacity(shade)
            Text("12 月  予定の名前")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(ink.opacity(strength))
                .padding(12)
        }
        .frame(width: frameW, height: frameH, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .contentShape(Rectangle())
        .gesture(drag(frameW))
        .simultaneousGesture(zoom())
    }

    private func drag(_ frameW: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                guard let image = source else { return }
                let now = crop
                if now.width <= 0 { return }
                if dragFrom == nil {
                    dragFrom = now.origin
                }
                guard let from = dragFrom else { return }
                // 画面の上での 1pt が、写真の幅の何割にあたるか
                let scale = frameW / (now.width * image.size.width)
                var x = from.x - value.translation.width / (image.size.width * scale)
                var y = from.y - value.translation.height / (image.size.height * scale)
                x = min(max(0, x), 1 - now.width)
                y = min(max(0, y), 1 - now.height)
                crops[shape] = CGRect(x: x, y: y, width: now.width, height: now.height)
                changed = true
            }
            .onEnded { _ in
                dragFrom = nil
            }
    }

    private func zoom() -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard let image = source else { return }
                let now = crop
                if zoomFrom == nil {
                    zoomFrom = now.size
                }
                guard let from = zoomFrom else { return }
                // いちばん引いた形(写真いっぱい)より広くはできない。寄るのは 6 倍くらいまで
                let full = WidgetPhotoTools.centerCrop(image.size, shape)
                var w = from.width / max(0.2, value.magnification)
                w = min(full.width, max(full.width / 6, w))
                let h = w * full.height / full.width
                var x = now.midX - w / 2
                var y = now.midY - h / 2
                x = min(max(0, x), 1 - w)
                y = min(max(0, y), 1 - h)
                crops[shape] = CGRect(x: x, y: y, width: w, height: h)
                changed = true
            }
            .onEnded { _ in
                zoomFrom = nil
            }
    }

    /// もとの写真と、しまってある切り抜きを読む
    private func start() {
        if source != nil { return }
        guard let image = WidgetPhotoTools.loadSource(scope) else { return }
        source = image
        var all: [String: CGRect] = [:]
        let saved = prefs.photoCrops
        for name in shapes {
            all[name] = WidgetPhotoTools.cropRect(saved[name], image.size, name)
        }
        crops = all
    }

    /// 決めた範囲をしまい、切り抜いた写真を作り直す
    private func finish() {
        guard changed, let image = source else { return }
        changed = false
        var values: [String: [Double]] = [:]
        for name in shapes {
            if let c = crops[name] {
                values[name] = [Double(c.minX), Double(c.minY), Double(c.width), Double(c.height)]
            }
        }
        let target = kind
        store.update { settings in
            var p = settings.widgetPrefs(for: target)
            p.photoCrops = values
            settings.widgetEach[target.rawValue] = p
        }
        if WidgetPhotoTools.render(scope: scope, shapes: shapes, source: image, crops: values) {
            onDone()
            store.widgetPhotoChanged()
        }
    }
}
