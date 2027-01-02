import SwiftUI
import UIKit
import ClipKit

/// 列の見た目、画面の色、履歴の件数、アプリの並びの設定
@available(iOS 26.0, *)
struct LauncherSettingsView: View {
    @ObservedObject var store: LauncherStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing: LauncherItem?
    @State private var confirmRestore = false
    @State private var editMode: EditMode = .inactive
    @State private var historyLimit = UserDefaults.shared.historyLimit

    /// まだ並びに入っていないアプリ
    private var candidates: [AppPreset] {
        LauncherStore.presets.filter { preset in !store.items.contains { $0.url == preset.url } }
    }

    var body: some View {
        NavigationStack {
            List {
                designSection
                if store.design == .capsule { drawerSection }
                glassSection
                themeSection
                historySection
                itemsSection
                candidateSection
                monitorSection
                Section {
                    Button("最初の並びに戻す", role: .destructive) {
                        confirmRestore = true
                    }
                }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(editMode.isEditing ? "並べ替えを終える" : "並べ替え") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完了") { dismiss() }
                }
            }
            .sheet(item: $editing) { item in
                LauncherItemEditor(item: item) { updated in
                    if let index = store.items.firstIndex(where: { $0.id == updated.id }) {
                        store.items[index] = updated
                    } else {
                        store.add(updated)
                    }
                }
            }
            .confirmationDialog("アプリの並びを最初の状態に戻しますか?", isPresented: $confirmRestore, titleVisibility: .visible) {
                Button("戻す", role: .destructive) { store.restoreDefaults() }
                Button("キャンセル", role: .cancel) {}
            }
        }
    }

    private var designSection: some View {
        Section("アプリの列のデザイン") {
            ForEach(LauncherDesign.allCases) { design in
                Button {
                    store.design = design
                } label: {
                    row(design.title, symbol: design.symbol,
                        trailing: store.design == design ? "checkmark.circle.fill" : "circle")
                }
                .accessibilityAddTraits(store.design == design ? .isSelected : [])
            }
        }
    }

    private var themeSection: some View {
        Section {
            Picker("画面の色", selection: $store.appearance) {
                ForEach(ClipAppearance.allCases) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } header: {
            Text("画面の色")
        } footer: {
            Text("「システム」は、iPhoneがライトモードのときはティファニーブルー、ダークモードのときは黒になります。")
        }
    }

    private var glassSection: some View {
        Section {
            Picker("ガラスの種類", selection: $store.glassStyle) {
                ForEach(LauncherGlass.allCases) { glass in
                    Text(glass.title).tag(glass)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } header: {
            Text("ボタンのガラス(Liquid Glass)")
        } footer: {
            Text("「クリア」は、後ろがよく透けるガラスです。アプリの列と、右上のボタンに使います。")
        }
    }

    private var drawerSection: some View {
        Section {
            Toggle("引き出しを使う", isOn: $store.usesDrawer)
        } header: {
            Text("カプセルの一番下")
        } footer: {
            Text("オンにすると、列はアプリ\(LauncherStore.columnCount)個と引き出しのボタンになり、残りは引き出しに入ります。オフにすると、列にアプリが\(LauncherStore.fullColumnCount)個並びます。")
        }
    }

    private var historySection: some View {
        Section("コピーの履歴") {
            Picker("残す件数", selection: $historyLimit) {
                ForEach(HistoryLimit.allCases, id: \.self) { limit in
                    Text("\(limit.rawValue)件").tag(limit)
                }
            }
            .onChange(of: historyLimit) { _, limit in
                UserDefaults.shared.historyLimit = limit
            }
            Picker("時刻の表示", selection: $store.showsCopyDate) {
                Text("コピーした日時").tag(true)
                Text("どのくらい前か").tag(false)
            }
        }
    }

    private var monitorSection: some View {
        Section {
            NavigationLink("保存にかかった時間") { SaveTimingView() }
            NavigationLink("裏で止まった記録") {
                List {
                    if MonitorLog.entries.isEmpty {
                        Text("まだ記録はありません")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(MonitorLog.entries.enumerated()), id: \.offset) { _, entry in
                        Text(entry)
                            .font(.footnote)
                            .textSelection(.enabled)
                    }
                }
                .navigationTitle("裏で止まった記録")
                .navigationBarTitleDisplayMode(.inline)
            }
        } footer: {
            Text("止まっている間は、ほかのアプリでのコピーに気づけません。")
        }
    }

    private var itemsSection: some View {
        Section {
            ForEach(Array(store.items.enumerated()), id: \.element.id) { index, item in
                Button {
                    editing = item
                } label: {
                    row(item.title, symbol: item.symbol, trailing: "chevron.right")
                        .opacity(index < store.capacity ? 1 : 0.4)
                }
            }
            .onMove { store.items.move(fromOffsets: $0, toOffset: $1) }
            .onDelete { store.items.remove(atOffsets: $0) }
        } header: {
            Text("アプリの並び(\(store.items.count)/\(LauncherStore.maxItems))")
        } footer: {
            Text(itemsNote)
        }
    }

    private var itemsNote: String {
        let place = store.showsDrawer
            ? "上から\(LauncherStore.columnCount)個が列に、残りが引き出しに出ます。"
            : "上から\(store.capacity)個が列に出ます。薄い行は、今の設定では出ません。"
        return place + "押すと名前とアイコンを変えられ、左へはらうと外せます。"
    }

    private var candidateSection: some View {
        Section {
            ForEach(candidates) { preset in
                Button {
                    withAnimation { store.add(preset.item) }
                } label: {
                    row(preset.title, symbol: preset.symbol, trailing: "plus.circle.fill")
                }
            }
            Button {
                editing = LauncherItem(title: "", symbol: "app", url: "")
            } label: {
                row("一覧にないアプリを入力", symbol: "square.and.pencil", trailing: "chevron.right")
            }
        } header: {
            Text("追加できるアプリ")
        } footer: {
            if store.isFull {
                Text("\(LauncherStore.maxItems)個までです。足すときは、先に1つ外してください。")
            }
        }
        .disabled(store.isFull)
    }

    private func row(_ title: String, symbol: String, trailing: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .frame(width: 40, height: 40)
                .background(Circle().fill(.quaternary))
            Text(title)
            Spacer()
            Image(systemName: trailing)
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .contentShape(Rectangle())
    }
}

/// コピーに気づいてから保存し終わるまでの時間の一覧
struct SaveTimingView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var entries = SaveTimingLog.entries

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "M/d HH:mm:ss"
        return formatter
    }()

    private func seconds(_ value: TimeInterval) -> String {
        String(format: "%.1f秒", value)
    }

    var body: some View {
        List {
            if entries.isEmpty {
                Text("まだ記録はありません")
                    .foregroundStyle(.secondary)
            } else {
                summarySection
                Section("新しい順") {
                    ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                        row(entry)
                    }
                }
                Section {
                    Button("記録を消す", role: .destructive) {
                        SaveTimingLog.removeAll()
                        entries = []
                    }
                }
            }
        }
        .navigationTitle("保存にかかった時間")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { entries = SaveTimingLog.entries }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { entries = SaveTimingLog.entries }
        }
    }

    private var summarySection: some View {
        let totals = entries.map(\.total)
        return Section {
            LabeledContent("平均", value: seconds(totals.reduce(0, +) / Double(totals.count)))
            LabeledContent("最短", value: seconds(totals.min() ?? 0))
            LabeledContent("最長", value: seconds(totals.max() ?? 0))
        } header: {
            Text("直近\(entries.count)回")
        } footer: {
            Text("MyClipがコピーに気づいてから、保存し終わるまでの時間です。最長より長くあけてコピーすれば、抜けにくくなります。")
        }
    }

    private func row(_ entry: SaveTimingLog.Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Self.dateFormatter.string(from: entry.copiedAt))
                Spacer()
                Text(seconds(entry.total))
                    .fontWeight(.semibold)
            }
            .monospacedDigit()
            Text("ショートカットが動くまで\(seconds(entry.waiting))、保存\(seconds(entry.saving))")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if entry.copies > 1 {
                Text("この間にコピーが\(entry.copies)回。途中の分は抜けた可能性があります")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if let name = entry.appName, let id = entry.appID {
                Text("アプリ: \(name.isEmpty ? "名前なし" : name)(\(id.isEmpty ? "IDなし" : id))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !entry.isSaved {
                Text("行は増やしていません(直前と同じ内容なら、時刻だけを更新。先にMyClipを開いて保存済みの分と、10MBを超える画像も、ここに入ります)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// 1つのアプリの名前・開くもの・アイコンの編集
struct LauncherItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: LauncherItem
    private let onSave: (LauncherItem) -> Void

    private static let symbols = [
        "app", "star", "heart", "house", "person", "message", "phone", "envelope",
        "calendar", "clock", "alarm", "timer", "stopwatch", "checklist", "note.text", "doc",
        "doc.on.clipboard", "folder", "key", "lock", "camera", "photo", "video", "music.note",
        "headphones", "map", "car", "tram", "airplane", "cart", "creditcard", "yensign.circle",
        "chart.bar", "book", "newspaper", "character.bubble", "globe", "safari", "gamecontroller", "gearshape",
    ]

    init(item: LauncherItem, onSave: @escaping (LauncherItem) -> Void) {
        _draft = State(initialValue: item)
        self.onSave = onSave
    }

    private func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !clean(draft.title).isEmpty && !clean(draft.url).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("名前") {
                    TextField("例: メモ", text: $draft.title)
                }
                Section("アイコン") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 8)], spacing: 8) {
                        ForEach(Self.symbols, id: \.self) { symbol in
                            Button {
                                draft.symbol = symbol
                            } label: {
                                Image(systemName: symbol)
                                    .font(.system(size: 19, weight: .medium))
                                    .foregroundStyle(draft.symbol == symbol ? Color.black : Color.primary)
                                    .frame(width: 46, height: 46)
                                    .background(Circle().fill(draft.symbol == symbol ? Color(uiColor: .clipTiffany) : Color.gray.opacity(0.25)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(symbol)
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section {
                    TextField("例: app:com.apple.mobilenotes", text: $draft.url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("開くもの")
                } footer: {
                    Text("app: に続けてアプリの ID を書くと、そのアプリを直接開きます。clip:// のような URL も使えます。")
                }
            }
            .navigationTitle(draft.title.isEmpty ? "アプリ" : draft.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        var result = draft
                        result.title = clean(draft.title)
                        result.url = clean(draft.url)
                        onSave(result)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
