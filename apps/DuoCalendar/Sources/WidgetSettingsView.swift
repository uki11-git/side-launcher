import PhotosUI
import SwiftUI
import UIKit

// 設定の「ウィジェット」のタブ。ホーム画面のウィジェットの見た目を決める。
// ここで決めた内容は、すべてのウィジェットにまとめて反映する。

/// ウィジェットの背景にする写真を、形ごとに切り抜いてしまう
enum WidgetPhotoTools {
    /// 形の名前と大きさ(ピクセル)。小・中・特大
    static let shapes: [(name: String, width: CGFloat, height: CGFloat)] = [
        (name: "small", width: 500, height: 500),
        (name: "wide", width: 1000, height: 471),
        (name: "tall", width: 668, height: 1100),
    ]

    /// 写真を置ける場所があるか(アプリとウィジェットで共有する置き場所)
    static var available: Bool {
        AppSettings.widgetPhotoURL("wide") != nil
    }

    static var hasPhoto: Bool {
        guard let url = AppSettings.widgetPhotoURL("wide") else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// 写真のまんなかを、それぞれの形いっぱいに切り抜いてしまう。しまえたら true
    static func save(_ source: UIImage) -> Bool {
        let size = source.size
        if size.width <= 0 || size.height <= 0 { return false }
        for shape in shapes {
            guard let url = AppSettings.widgetPhotoURL(shape.name) else { return false }
            let target = CGSize(width: shape.width, height: shape.height)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let scale = max(target.width / size.width, target.height / size.height)
            let w = size.width * scale
            let h = size.height * scale
            let rect = CGRect(x: (target.width - w) / 2, y: (target.height - h) / 2, width: w, height: h)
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

    /// 設定画面に出す見本(中サイズの形)
    static func preview() -> UIImage? {
        guard let url = AppSettings.widgetPhotoURL("wide") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    static func remove() {
        for shape in shapes {
            if let url = AppSettings.widgetPhotoURL(shape.name) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}

struct WidgetSettings: View {
    @Environment(CalendarStore.self) private var store
    @State private var pick: PhotosPickerItem? = nil
    /// 写真を入れ替えるたびに進める(見本を描き直すため)
    @State private var photoVersion: Int = 0

    var body: some View {
        // 設定が変わったら、この欄を描き直す
        let _ = store.settings
        let _ = photoVersion
        backgroundSection
        textSection
        calendarSection
        monthSection
        otherSections
    }

    // MARK: 背景

    @ViewBuilder
    private var backgroundSection: some View {
        let background = store.settings.widgets.background
        Section {
            Picker("背景", selection: store.binding(\.widgets.background)) {
                Text("標準(白・黒)").tag(WidgetPrefs.standard)
                ForEach(WidgetPrefs.themes, id: \.self) { name in
                    Text(name).tag(name)
                }
                Text("写真").tag(WidgetPrefs.photo)
            }
            if background == WidgetPrefs.photo {
                photoRows
            }
            if background != WidgetPrefs.standard {
                Picker("時刻つきの予定に敷く板", selection: store.binding(\.widgets.plate)) {
                    ForEach(WidgetPrefs.plates, id: \.self) { value in
                        Text(verbatim: value == 0 ? "敷かない" : "半透明の板 \(value)%").tag(value)
                    }
                }
            }
        } header: {
            Text("背景")
        } footer: {
            Text("背景は、すべてのウィジェットに反映します。色の背景は、iPhone のライト・ダークに合わせて濃さが変わります。板は「週カレンダー」で、色や写真の背景のときに使います。")
        }
    }

    private var shade: Binding<Double> {
        Binding(
            get: { Double(store.settings.widgets.photoShade) },
            set: { value in
                store.update { $0.widgets.photoShade = Int(value.rounded()) }
            })
    }

    @ViewBuilder
    private var photoRows: some View {
        if !WidgetPhotoTools.available {
            Text("写真を置く共有の場所を、今のアプリでは使えません。署名を付けて入れたアプリでは使えます。それまでは、標準の背景で出ます。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            if let picture = WidgetPhotoTools.preview() {
                Color.clear
                    .frame(height: 96)
                    .overlay {
                        Image(uiImage: picture)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            PhotosPicker(selection: $pick, matching: .images) {
                Label(WidgetPhotoTools.hasPhoto ? "写真を変える" : "写真を選ぶ", systemImage: "photo")
            }
            .onChange(of: pick) { _, item in
                load(item)
            }
            if WidgetPhotoTools.hasPhoto {
                Picker("文字の色", selection: store.binding(\.widgets.photoInk)) {
                    Text("白").tag("white")
                    Text("黒").tag("black")
                }
                .pickerStyle(.segmented)
                shadeRow
                Button("写真をやめる", role: .destructive) {
                    WidgetPhotoTools.remove()
                    photoVersion += 1
                    store.update { $0.widgets.background = WidgetPrefs.standard }
                    store.widgetPhotoChanged()
                }
            }
        }
    }

    private var shadeRow: some View {
        let value = store.settings.widgets.photoShade
        let white = store.settings.widgets.photoInk != "black"
        let title = white ? "写真を暗くする強さ" : "写真を明るくする強さ"
        let valueText = "\(value)%"
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: shade, in: 0...80, step: 5)
        }
    }

    private func load(_ item: PhotosPickerItem?) {
        guard let item = item else { return }
        Task { @MainActor in
            var done = false
            if let data = try? await item.loadTransferable(type: Data.self),
               let source = UIImage(data: data) {
                done = WidgetPhotoTools.save(source)
            }
            if done {
                photoVersion += 1
                store.widgetPhotoChanged()
            } else {
                store.showToast("この写真は使えませんでした。")
            }
            pick = nil
        }
    }

    // MARK: 文字と時刻

    @ViewBuilder
    private var textSection: some View {
        Section {
            Picker("文字の大きさ", selection: store.binding(\.widgets.size)) {
                ForEach(WidgetPrefs.sizes, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            Picker("開始時刻の見せ方", selection: store.binding(\.widgets.time)) {
                Text("出さない").tag("off")
                Text("予定名の前に時刻").tag("B")
                Text("時刻が上、予定名が下").tag("C")
                Text("「時」だけ").tag("D")
            }
            Picker("時間割に出す時間帯", selection: store.binding(\.widgets.hours)) {
                Text("自動(予定に合わせる)").tag("auto")
                Text("7時〜22時").tag("7-22")
                Text("8時〜20時").tag("8-20")
                Text("9時〜19時").tag("9-19")
                Text("0時〜24時").tag("0-24")
            }
        } header: {
            Text("文字と時刻")
        } footer: {
            Text("文字の大きさは「週カレンダー」と特大の 4 つに、開始時刻の見せ方は「週カレンダー」と「月カレンダー」に、時間帯は「週の時間割」と「2週間と今日」に反映します。「今日の予定」などの小さなウィジェットは、文字の大きさが決まっています。")
        }
    }

    // MARK: カレンダー

    private func visible(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !store.settings.widgets.hidden.contains(id) },
            set: { on in
                store.update { settings in
                    settings.widgets.hidden.removeAll { $0 == id }
                    if !on {
                        settings.widgets.hidden.append(id)
                    }
                }
            })
    }

    private var sameCalendars: Binding<Bool> {
        Binding(
            get: { store.settings.widgets.sameCalendars },
            set: { on in
                store.update { settings in
                    // 別々にするときは、今アプリで隠しているカレンダーから始める
                    if !on && settings.widgets.sameCalendars {
                        settings.widgets.hidden = settings.hidden
                    }
                    settings.widgets.sameCalendars = on
                }
            })
    }

    @ViewBuilder
    private var calendarSection: some View {
        Section {
            Toggle("アプリと同じカレンダーを出す", isOn: sameCalendars)
            if !store.settings.widgets.sameCalendars {
                ForEach(store.calendars) { c in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(c.color.su)
                            .frame(width: 14, height: 14)
                        Text(c.title)
                        Spacer(minLength: 0)
                        Toggle(c.title + "をウィジェットに出す", isOn: visible(c.id))
                            .labelsHidden()
                    }
                }
            }
        } header: {
            Text("ウィジェットに出すカレンダー")
        } footer: {
            Text("オフにすると、ウィジェットに出すカレンダーを、アプリの画面とは別に選べます。選んだ内容は、すべてのウィジェットで同じです。")
        }
    }

    // MARK: ウィジェットごとの項目

    @ViewBuilder
    private var monthSection: some View {
        Section("月カレンダー") {
            Picker("表示する期間", selection: store.binding(\.widgets.monthRange)) {
                Text("今週から4週間").tag("weeks")
                Text("今月").tag("month")
            }
            Picker("文字の大きさのそろえ方", selection: store.binding(\.widgets.monthAlign)) {
                Text("週ごとにそろえる").tag("week")
                Text("月全体でそろえる").tag("month")
                Text("設定の大きさで固定").tag("fixed")
                Text("日ごとに変える").tag("day")
            }
        }
    }

    @ViewBuilder
    private var otherSections: some View {
        Section("週の時間割") {
            Picker("表示する7日間", selection: store.binding(\.widgets.weekRange)) {
                Text("今週").tag("week")
                Text("今日から7日間").tag("today")
            }
        }

        Section("2週間と今日") {
            Picker("下の時間割に出す日", selection: store.binding(\.widgets.ahead)) {
                Text("今日").tag(0)
                Text("明日").tag(1)
                Text("あさって").tag(2)
                Text("3日後").tag(3)
                Text("4日後").tag(4)
                Text("5日後").tag(5)
                Text("6日後").tag(6)
            }
        }

        Section {
            Picker("並べ方", selection: store.binding(\.widgets.twoWeekLayout)) {
                Text("3日間を縦に並べる").tag("list")
                Text("今日を大きく").tag("focus")
            }
            Picker("2週間のカレンダーの位置", selection: store.binding(\.widgets.twoWeekPlace)) {
                Text("上").tag("top")
                Text("下").tag("bottom")
            }
        } header: {
            Text("2週間カレンダー")
        } footer: {
            Text("変えた内容は、少しあとにホーム画面のウィジェットに反映されます。すぐに変わらないときは、いちどアプリを閉じてください。")
        }
    }
}
