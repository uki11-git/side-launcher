import PhotosUI
import SwiftUI
import UIKit

// 設定の「ウィジェット」のタブ。ホーム画面のウィジェットの見た目を決める。
// 設定は、ウィジェットごとに持てる。「一括設定」は、「一括設定を使う」にしているウィジェットすべてに反映する。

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
        AppSettings.widgetPhotoURL(scope: AppSettings.photoScopeAll, shape: "wide") != nil
    }

    /// もとの写真の置き場所。scope = "all"(一括設定)か、ウィジェットの種類の名前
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

    /// 切り抜いた写真(設定画面の見本に使う)
    static func preview(scope: String, shape: String) -> UIImage? {
        guard let url = AppSettings.widgetPhotoURL(scope: scope, shape: shape) else { return nil }
        return UIImage(contentsOfFile: url.path)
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

// MARK: - 一覧(一括設定と、ウィジェットごと)

struct WidgetSettings: View {
    @Environment(CalendarStore.self) private var store

    var body: some View {
        // 設定が変わったら、この欄を描き直す
        let _ = store.settings
        Section {
            NavigationLink {
                WidgetPrefsEditor(kind: nil)
            } label: {
                Text("一括設定")
            }
        } footer: {
            Text("一括設定の内容は、「一括設定を使う」にしているウィジェットすべてに反映します。初めは、どのウィジェットも一括設定を使います。")
        }

        Section {
            Picker("開く画面", selection: store.binding(\.widgetOpen)) {
                Text("ウィジェットに合わせる").tag(WidgetOpen.match)
                Text("いつも月ビュー").tag(WidgetOpen.month)
            }
        } header: {
            Text("ウィジェットを押したとき")
        } footer: {
            Text("「ウィジェットに合わせる」では、「今日の時間割」は日ビュー、「週カレンダー」は週ビュー、ほかは月ビューを開きます。どちらの設定でも、日付を押せるウィジェットでは、月ビューにその日の予定も出します。")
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
            Text("ウィジェットごとの設定")
        } footer: {
            Text("ウィジェットを選ぶと、そのウィジェットだけの設定に切り替えられます。変えた内容は、少しあとにホーム画面のウィジェットに反映されます。すぐに変わらないときは、いちどアプリを閉じてください。")
        }
    }

    private func row(_ kind: DuoWidgetKind) -> some View {
        let own = store.settings.widgetOwn.contains(kind.rawValue)
        let sizeText = kind.sizeLabel + "サイズ"
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.label)
                Text(sizeText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(own ? "個別の設定" : "一括設定")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - 設定 1 組の画面

/// 一括設定(kind が nil)か、ウィジェット 1 種類の設定を変える画面
struct WidgetPrefsEditor: View {
    @Environment(CalendarStore.self) private var store
    let kind: DuoWidgetKind?
    @State private var pick: PhotosPickerItem? = nil
    /// 写真を入れ替えるたびに進める(見本を描き直すため)
    @State private var photoVersion: Int = 0

    init(kind: DuoWidgetKind?) {
        self.kind = kind
    }

    // MARK: どの設定を変えるか

    /// 写真の名前。一括設定は "all"、ウィジェットごとは種類の名前
    private var scope: String {
        kind?.rawValue ?? AppSettings.photoScopeAll
    }

    private var shapes: [String] {
        kind?.shapes ?? ["small", "wide", "tall"]
    }

    /// このウィジェットが、個別の設定になっているか(一括設定の画面では、いつも true)
    private var editing: Bool {
        guard let k = kind else { return true }
        return store.settings.widgetOwn.contains(k.rawValue)
    }

    private var current: WidgetPrefs {
        guard let k = kind else { return store.settings.widgets }
        return store.settings.widgetEach[k.rawValue] ?? store.settings.widgets
    }

    private func change(_ edit: (inout WidgetPrefs) -> Void) {
        let key: String? = kind?.rawValue
        store.update { settings in
            if let k = key {
                var prefs = settings.widgetEach[k] ?? settings.widgets
                edit(&prefs)
                settings.widgetEach[k] = prefs
            } else {
                edit(&settings.widgets)
            }
        }
    }

    private func bind<T>(_ key: WritableKeyPath<WidgetPrefs, T>) -> Binding<T> {
        Binding(
            get: { self.current[keyPath: key] },
            set: { value in
                self.change { $0[keyPath: key] = value }
            })
    }

    private var follow: Binding<Bool> {
        let key: String = kind?.rawValue ?? ""
        let target: DuoWidgetKind? = kind
        return Binding(
            get: { !self.store.settings.widgetOwn.contains(key) },
            set: { on in
                self.store.update { settings in
                    settings.widgetOwn.removeAll { $0 == key }
                    if !on {
                        settings.widgetOwn.append(key)
                        // 初めて個別にするときは、今の一括設定の内容から始める(写真の切り抜きは引き継がない)
                        if settings.widgetEach[key] == nil {
                            var start = settings.widgets
                            start.photoCrops = [:]
                            if let k = target {
                                // このウィジェットで「自動」が決まらないときは「標準」にして、数字は使える範囲に収める
                                if start.size == WidgetPrefs.auto && !k.uses(.autoSize) {
                                    start.size = "標準"
                                }
                                start.points = max(k.minPoints, min(k.maxPoints, start.points))
                            }
                            settings.widgetEach[key] = start
                        }
                    }
                }
            })
    }

    /// その項目が、この画面のウィジェットの見え方を変えるか(一括設定の画面では、いつも true)。
    /// 項目はどの画面にも同じ並びで出し、変わらない項目は「対象外」の行にする
    private func applies(_ item: WidgetItem) -> Bool {
        kind?.uses(item) ?? true
    }

    private let unusedNote: String = "「対象外」の項目は、このウィジェットでは使いません。"

    /// 変わらない項目があるときに、欄の下に出す説明
    @ViewBuilder
    private func unusedFooter(_ used: Bool) -> some View {
        if !used {
            Text(unusedNote)
        }
    }

    var body: some View {
        // 設定が変わったら、この画面を描き直す
        let _ = store.settings
        let _ = photoVersion
        let title: String = kind?.label ?? "一括設定"
        Form {
            if kind != nil {
                followSection
            }
            if editing {
                // どのウィジェットの画面にも、同じ項目を同じ並びで出す
                backgroundSection
                sizeSection
                timeSection
                calendarSection
                monthSection
                tableSection
                twoWeekSection
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        // 上に、ウィジェットの実際の見え方を固定して出す(設定の一覧だけが、その下で動く)
        .safeAreaInset(edge: .top, spacing: 0) {
            WidgetPreviewBar(kind: kind, version: photoVersion)
        }
    }

    // MARK: 一括設定を使うか

    private var followSection: some View {
        Section {
            Toggle("一括設定を使う", isOn: follow)
        } footer: {
            Text("オンの間は、一括設定の内容で出ます。オフにすると、このウィジェットだけの設定にできます(初めは、今の一括設定と同じ内容から始まります)。")
        }
    }

    // MARK: 背景

    @ViewBuilder
    private var backgroundSection: some View {
        let background = current.background
        Section {
            Picker("背景", selection: bind(\.background)) {
                Text("標準(白・黒)").tag(WidgetPrefs.standard)
                ForEach(WidgetPrefs.themes, id: \.self) { name in
                    Text(name).tag(name)
                }
                Text("写真").tag(WidgetPrefs.photo)
            }
            if WidgetPrefs.themes.contains(background) {
                Picker("文字の色", selection: bind(\.themeInk)) {
                    Text("自動(背景に合わせる)").tag("auto")
                    Text("白").tag("white")
                    Text("黒").tag("black")
                    Text("カスタム").tag("custom")
                }
                if current.themeInk == "custom" {
                    ColorPicker("文字の色を選ぶ", selection: themeInkPick, supportsOpacity: false)
                }
            }
            if background == WidgetPrefs.standard {
                Picker("ダークモードの色", selection: bind(\.darkBlack)) {
                    Text("グレー").tag(false)
                    Text("真っ黒").tag(true)
                }
            }
            if background == WidgetPrefs.photo {
                photoRows
            }
            if background != WidgetPrefs.standard {
                if applies(.plate) {
                    Picker("時刻つきの予定に敷く板", selection: bind(\.plate)) {
                        ForEach(WidgetPrefs.plates, id: \.self) { value in
                            Text(verbatim: value == 0 ? "敷かない" : "半透明の板 \(value)%").tag(value)
                        }
                    }
                } else {
                    WidgetUnusedRow(title: "時刻つきの予定に敷く板")
                }
            }
        } header: {
            Text("背景")
        } footer: {
            Text(backgroundNote)
        }
    }

    private var themeInkPick: Binding<Color> {
        Binding(
            get: { Color(uiColor: UIColor(hex: self.current.themeInkHex)) },
            set: { value in
                let hex = UIColor(value).hexString
                self.change { $0.themeInkHex = hex }
            })
    }

    private var backgroundNote: String {
        if WidgetPrefs.themes.contains(current.background) {
            return "色の背景は、iPhone のライト・ダークに合わせて濃さが変わります。「白」「黒」「カスタム」の文字は、ライトでもダークでも同じ色で出ます。日曜・土曜・今日の色と、予定の色の帯の文字は変わりません。板は、時刻つきの予定の下に敷きます。"
        }
        let text = "「ダークモードの色」は、標準の背景のときに選べます。色の背景は、iPhone のライト・ダークに合わせて濃さが変わります。板は、色や写真の背景のときに、時刻つきの予定の下に敷きます。"
        return text
    }

    private func percent(_ key: WritableKeyPath<WidgetPrefs, Int>) -> Binding<Double> {
        Binding(
            get: { Double(self.current[keyPath: key]) },
            set: { value in
                self.change { $0[keyPath: key] = Int(value.rounded()) }
            })
    }

    private func percentRow(_ title: String, _ key: WritableKeyPath<WidgetPrefs, Int>, _ low: Double, _ high: Double) -> some View {
        let value = current[keyPath: key]
        let valueText = "\(value)%"
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: percent(key), in: low...high, step: 5)
        }
    }

    @ViewBuilder
    private var photoRows: some View {
        if !WidgetPhotoTools.available {
            Text("写真を置く共有の場所を、今のアプリでは使えません。署名を付けて入れたアプリでは使えます。それまでは、標準の背景で出ます。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            let has = WidgetPhotoTools.hasPhoto(scope)
            let white = current.photoInk != "black"
            if has, let picture = WidgetPhotoTools.preview(scope: scope, shape: shapes.first ?? "wide") {
                photoSample(picture)
            }
            if !has && kind != nil {
                Text("このウィジェットの写真を選ぶまでは、一括設定の写真を使います。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            PhotosPicker(selection: $pick, matching: .images) {
                Label(has ? "写真を変える" : "写真を選ぶ", systemImage: "photo")
            }
            .onChange(of: pick) { _, item in
                load(item)
            }
            if has {
                NavigationLink {
                    WidgetPhotoCropView(kind: kind)
                } label: {
                    Label("位置と大きさを決める", systemImage: "crop")
                }
            }
            Picker("文字の色", selection: bind(\.photoInk)) {
                Text("白").tag("white")
                Text("黒").tag("black")
            }
            .pickerStyle(.segmented)
            percentRow(white ? "写真を暗くする強さ" : "写真を明るくする強さ", \.photoShade, 0, 80)
            percentRow("文字の濃さ", \.photoText, 40, 100)
            if has {
                Button("写真をやめる", role: .destructive) {
                    WidgetPhotoTools.remove(scope: scope, shapes: shapes)
                    photoVersion += 1
                    change { prefs in
                        prefs.photoCrops = [:]
                        prefs.background = WidgetPrefs.standard
                    }
                    store.widgetPhotoChanged()
                }
            }
        }
    }

    /// 切り抜いた写真の見本。暗くする強さと文字の色・濃さも、同じように重ねて見せる
    private func photoSample(_ picture: UIImage) -> some View {
        let prefs = current
        let white = prefs.photoInk != "black"
        let shade = Double(prefs.photoShade) / 100
        let strength = Double(prefs.photoText) / 100
        let ink: Color = white ? Color.white : Color(red: 0.11, green: 0.11, blue: 0.12)
        let veil: Color = white ? Color.black : Color.white
        let ratio = picture.size.height > 0 ? picture.size.width / picture.size.height : 1
        return HStack {
            Spacer(minLength: 0)
            Color.clear
                .aspectRatio(ratio, contentMode: .fit)
                .overlay {
                    Image(uiImage: picture)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
                .overlay {
                    veil.opacity(shade)
                }
                .overlay {
                    Text("12 月  予定の名前")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(ink.opacity(strength))
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .frame(maxHeight: 150)
            Spacer(minLength: 0)
        }
    }

    private func load(_ item: PhotosPickerItem?) {
        guard let item = item else { return }
        let target = scope
        let forms = shapes
        Task { @MainActor in
            var done = false
            if let data = try? await item.loadTransferable(type: Data.self),
               let picked = UIImage(data: data),
               let source = WidgetPhotoTools.saveSource(picked, scope: target) {
                // 新しい写真は、まんなかの切り抜きから始める
                done = WidgetPhotoTools.render(scope: target, shapes: forms, source: source, crops: [:])
            }
            if done {
                change { $0.photoCrops = [:] }
                photoVersion += 1
                store.widgetPhotoChanged()
            } else {
                store.showToast("この写真は使えませんでした。")
            }
            pick = nil
        }
    }

    // MARK: 文字の大きさ

    @ViewBuilder
    private var sizeSection: some View {
        let size = current.size
        let low: Double = kind?.minPoints ?? 6
        let top: Double = kind?.maxPoints ?? 20
        let pointsText = "大きさ " + String(format: "%g", current.points) + "pt"
        Section {
            Picker("文字の大きさ", selection: bind(\.size)) {
                ForEach(WidgetPrefs.sizes, id: \.self) { name in
                    Text(name).tag(name)
                }
                Text("自動").tag(WidgetPrefs.auto)
                Text("数字で指定").tag(WidgetPrefs.custom)
            }
            if size == WidgetPrefs.custom {
                Stepper(value: bind(\.points), in: low...top, step: 0.5) {
                    Text(pointsText)
                }
            }
        } header: {
            Text("文字の大きさ")
        } footer: {
            if kind == nil {
                Text("どのウィジェットにも効きます。「自動」は、予定が全部入るいちばん大きい文字にします(「2週間と今日」は、予定の箱の高さが時刻で決まるので「標準」で出ます)。「数字で指定」は予定名の大きさで、ウィジェットごとに使える範囲に収めます。")
            } else if !applies(.autoSize) {
                Text("このウィジェットは、予定の箱の高さが時刻で決まるので、「自動」は「標準」で出ます。")
            } else {
                Text("「自動」は、予定が全部入るいちばん大きい文字にします。")
            }
        }
    }

    // MARK: 時刻

    private var timeSection: some View {
        Section {
            if applies(.time) {
                Picker("開始時刻の見せ方", selection: bind(\.time)) {
                    Text("おまかせ").tag("auto")
                    Text("出さない").tag("off")
                    Text("予定名の前に時刻").tag("B")
                    Text("時刻が上、予定名が下").tag("C")
                    Text("「時」だけ").tag("D")
                }
            } else {
                WidgetUnusedRow(title: "開始時刻の見せ方")
            }
            if applies(.hours) {
                Picker("時間割や帯に出す時間帯", selection: bind(\.hours)) {
                    Text("自動(予定に合わせる)").tag("auto")
                    Text("7時〜22時").tag("7-22")
                    Text("8時〜20時").tag("8-20")
                    Text("9時〜19時").tag("9-19")
                    Text("0時〜24時").tag("0-24")
                }
            } else {
                WidgetUnusedRow(title: "時間割や帯に出す時間帯")
            }
        } header: {
            Text("時刻")
        } footer: {
            Text(timeNote)
        }
    }

    private var timeNote: String {
        var text = "「おまかせ」は、ウィジェットごとの標準の出し方です(今日の予定は時刻あり、カレンダーは出さない)。"
        if kind == nil {
            text += "「今日の時間割」は、いつも時刻の欄に出すので変わりません。時間帯は、時刻の軸があるウィジェット(今日の予定・今日と今月の帯、2週間と今日)に効きます。"
        } else if !applies(.time) || !applies(.hours) {
            text += unusedNote
        }
        return text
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

    @ViewBuilder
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
            Text("出すカレンダー")
        } footer: {
            Text("オフにすると、出すカレンダーを、アプリの画面とは別に選べます。")
        }
    }

    // MARK: 一部のウィジェットだけに当てはまる項目(ほかのウィジェットの画面では「対象外」になる)

    private var monthSection: some View {
        Section {
            if applies(.monthRange) {
                Picker("表示する期間", selection: bind(\.monthRange)) {
                    Text("今週から4週間").tag("weeks")
                    Text("今月").tag("month")
                }
            } else {
                WidgetUnusedRow(title: "表示する期間")
            }
            if applies(.monthAlign) {
                Picker("文字の大きさのそろえ方", selection: bind(\.monthAlign)) {
                    Text("週ごとにそろえる").tag("week")
                    Text("月全体でそろえる").tag("month")
                    Text("設定の大きさで固定").tag("fixed")
                    Text("日ごとに変える").tag("day")
                }
            } else {
                WidgetUnusedRow(title: "文字の大きさのそろえ方")
            }
        } header: {
            Text("月カレンダー")
        } footer: {
            unusedFooter(applies(.monthRange))
        }
    }

    @ViewBuilder
    private var tableSection: some View {
        Section {
            if applies(.titleWrap) {
                Toggle("長い予定名を折り返して全部出す", isOn: bind(\.titleWrap))
            } else {
                WidgetUnusedRow(title: "長い予定名を折り返して全部出す")
            }
        } header: {
            Text("今日の時間割")
        } footer: {
            if applies(.titleWrap) {
                Text("オンにすると、余白がある間だけ、1行に入りきらない予定名を折り返します。オフのときは1行で出します。")
            } else {
                Text(unusedNote)
            }
        }
        Section {
            if applies(.weekRange) {
                Picker("表示する7日間", selection: bind(\.weekRange)) {
                    Text("今日から7日間").tag("today")
                    Text("今週").tag("week")
                }
            } else {
                WidgetUnusedRow(title: "表示する7日間")
            }
        } header: {
            Text("週カレンダー")
        } footer: {
            unusedFooter(applies(.weekRange))
        }
        Section {
            if applies(.ahead) {
                Picker("下の時間割に出す日", selection: bind(\.ahead)) {
                    Text("今日").tag(0)
                    Text("明日").tag(1)
                    Text("あさって").tag(2)
                    Text("3日後").tag(3)
                    Text("4日後").tag(4)
                    Text("5日後").tag(5)
                    Text("6日後").tag(6)
                }
            } else {
                WidgetUnusedRow(title: "下の時間割に出す日")
            }
        } header: {
            Text("2週間と今日")
        } footer: {
            unusedFooter(applies(.ahead))
        }
    }

    private var twoWeekSection: some View {
        Section {
            if applies(.twoWeekLayout) {
                Picker("並べ方", selection: bind(\.twoWeekLayout)) {
                    Text("3日間を縦に並べる").tag("list")
                    Text("今日を大きく").tag("focus")
                }
            } else {
                WidgetUnusedRow(title: "並べ方")
            }
            if applies(.twoWeekPlace) {
                Picker("2週間のカレンダーの位置", selection: bind(\.twoWeekPlace)) {
                    Text("上").tag("top")
                    Text("下").tag("bottom")
                }
            } else {
                WidgetUnusedRow(title: "2週間のカレンダーの位置")
            }
        } header: {
            Text("2週間カレンダー・2週間と今日")
        } footer: {
            if kind == nil {
                Text("並べ方は「2週間カレンダー」に、位置は「2週間と今日」にも効きます。")
            } else {
                unusedFooter(applies(.twoWeekLayout) && applies(.twoWeekPlace))
            }
        }
    }
}

// MARK: - 使えない項目の行

/// このウィジェットでは使えない項目。押せないことがひと目で分かるよう、行を灰色にして、値の代わりに「対象外」の札を出す
struct WidgetUnusedRow: View {
    let title: String

    private static func shade(_ light: String, _ dark: String) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .foregroundStyle(WidgetUnusedRow.shade("#5f5f65", "#a4a4aa"))
            Spacer(minLength: 0)
            Text("対象外")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 4)
                .background(WidgetUnusedRow.shade("#6b6b72", "#68686f"), in: Capsule())
                .fixedSize()
        }
        .listRowBackground(WidgetUnusedRow.shade("#e3e3e8", "#1f1f22"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + "、このウィジェットでは対象外")
    }
}

// MARK: - 写真の位置と大きさを決める画面

/// 写真を指で動かして位置を、2 本の指で広げたり狭めたりして大きさを決める。
/// 枠の中に見えている範囲が、そのままウィジェットの背景になる
struct WidgetPhotoCropView: View {
    @Environment(CalendarStore.self) private var store
    let kind: DuoWidgetKind?
    /// いま決めている形
    @State private var shape: String
    @State private var source: UIImage? = nil
    /// 形ごとの切り抜きの範囲(写真の幅と高さを 1 とした割合)
    @State private var crops: [String: CGRect] = [:]
    /// 指で動かし始めたときの位置と、広げ始めたときの大きさ
    @State private var dragFrom: CGPoint? = nil
    @State private var zoomFrom: CGSize? = nil
    @State private var changed: Bool = false

    init(kind: DuoWidgetKind?) {
        self.kind = kind
        let first = (kind?.shapes ?? ["small", "wide", "tall"]).first ?? "wide"
        _shape = State(initialValue: first)
    }

    private var scope: String {
        kind?.rawValue ?? AppSettings.photoScopeAll
    }

    private var shapes: [String] {
        kind?.shapes ?? ["small", "wide", "tall"]
    }

    private var prefs: WidgetPrefs {
        guard let k = kind else { return store.settings.widgets }
        return store.settings.widgetEach[k.rawValue] ?? store.settings.widgets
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
            Button("まんなかに戻す") {
                if let image = source {
                    crops[shape] = WidgetPhotoTools.centerCrop(image.size, shape)
                    changed = true
                }
            }
            .buttonStyle(.bordered)
            .tint(store.plainTheme.accentText.su)
        }
        .padding(16)
        .navigationTitle("写真の位置と大きさ")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            start()
        }
        .onDisappear {
            finish()
        }
    }

    /// 枠と、その中の写真。暗くする強さと文字も重ねて、出来上がりに近い見え方にする
    private func photoFrame(_ frameW: CGFloat, _ frameH: CGFloat) -> some View {
        let p = prefs
        let white = p.photoInk != "black"
        let shade = Double(p.photoShade) / 100
        let strength = Double(p.photoText) / 100
        let ink: Color = white ? Color.white : Color(red: 0.11, green: 0.11, blue: 0.12)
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
        let key: String? = kind?.rawValue
        store.update { settings in
            if let k = key {
                var p = settings.widgetEach[k] ?? settings.widgets
                p.photoCrops = values
                settings.widgetEach[k] = p
            } else {
                settings.widgets.photoCrops = values
            }
        }
        if WidgetPhotoTools.render(scope: scope, shapes: shapes, source: image, crops: values) {
            store.widgetPhotoChanged()
        }
    }
}
