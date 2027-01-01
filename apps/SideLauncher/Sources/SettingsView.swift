import SwiftUI

/// 見た目の切り替えと、アプリの追加・並べ替え・削除
struct SettingsView: View {
    @EnvironmentObject private var store: LauncherStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing: LauncherItem?
    @State private var confirmRestore = false
    @State private var editMode: EditMode = .inactive

    /// まだ列に出していないアプリ
    private var candidates: [AppPreset] {
        LauncherStore.presets.filter { preset in !store.items.contains { $0.url == preset.url } }
    }

    var body: some View {
        NavigationStack {
            List {
                designSection
                motionSections
                itemsSection
                candidateSection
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
                ItemEditor(item: item) { updated in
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
        Section("デザイン") {
            ForEach(LauncherDesign.allCases) { design in
                Button {
                    store.design = design
                } label: {
                    row("\(design.title)(\(design.capacity)個)", symbol: design.symbol,
                        trailing: store.design == design ? "checkmark.circle.fill" : "circle")
                }
                .accessibilityAddTraits(store.design == design ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private var motionSections: some View {
        if store.design == .dial {
            Section("親指ダイヤルの動き") {
                Picker("選び方", selection: $store.dialSlide) {
                    Text("輪を回す").tag(false)
                    Text("なぞる").tag(true)
                }
                .pickerStyle(.segmented)
                Toggle("指を離したら、すぐ開く", isOn: $store.dialOpensOnLift)
            }
        }

        if store.design == .arc {
            Section("3重の弧の高さ") {
                Slider(value: $store.arcLift, in: 0.05...0.45) {
                    Text("円の高さ")
                } minimumValueLabel: {
                    Text("低い")
                } maximumValueLabel: {
                    Text("高い")
                }
                Button("最初の高さに戻す") { store.arcLift = LauncherStore.defaultArcLift }
            }
        }
    }

    private var itemsSection: some View {
        Section {
            ForEach(Array(store.items.enumerated()), id: \.element.id) { index, item in
                Button {
                    editing = item
                } label: {
                    row(item.title, symbol: item.symbol, trailing: "chevron.right")
                        .opacity(index < store.design.capacity ? 1 : 0.4)
                }
            }
            .onMove { store.items.move(fromOffsets: $0, toOffset: $1) }
            .onDelete { store.items.remove(atOffsets: $0) }
        } header: {
            Text("アプリの並び(\(store.items.count)/\(LauncherStore.maxItems))")
        } footer: {
            Text("「\(store.design.title)」では、上から\(store.design.capacity)個が出ます。薄い行は、今のデザインでは出ません。押すと名前とアイコンを変えられ、左へはらうと外せます。")
        }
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

/// 1つのアプリの名前・開くもの・アイコンの編集
struct ItemEditor: View {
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
                                    .foregroundStyle(draft.symbol == symbol ? .black : .white)
                                    .frame(width: 46, height: 46)
                                    .background(Circle().fill(draft.symbol == symbol ? Color.accentBlue : Color.gray.opacity(0.25)))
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
