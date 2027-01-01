import SwiftUI

/// 項目の追加・並べ替え・削除と、メニューを出す位置の設定
struct SettingsView: View {
    @EnvironmentObject private var store: LauncherStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing: LauncherItem?
    @State private var confirmRestore = false
    @State private var displayMode = LauncherDisplayMode.current

    var body: some View {
        NavigationStack {
            List {
                Section("メニューの位置") {
                    Picker("位置", selection: $store.placement) {
                        ForEach(LauncherPlacement.allCases) { placement in
                            Text(placement.label).tag(placement)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Picker("出し方", selection: $displayMode) {
                        ForEach(LauncherDisplayMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: displayMode) { _, newValue in
                        LauncherDisplayMode.current = newValue
                    }
                } header: {
                    Text("サイドボタンを押したとき")
                } footer: {
                    Text("ポップアップは実験です。今開いているアプリの上に小さなメニューだけを出そうとします。何も出ないときは「全画面」に戻してください。")
                }

                Section("項目") {
                    ForEach(store.items) { item in
                        Button {
                            editing = item
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.symbol)
                                    .foregroundStyle(.white)
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(Color(hex: item.colorHex)))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).foregroundStyle(.primary)
                                    Text(item.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                    .onMove { store.items.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { store.items.remove(atOffsets: $0) }

                    Button {
                        editing = LauncherItem(title: "", symbol: "app", colorHex: "#007AFF", url: "")
                    } label: {
                        Label("項目を追加", systemImage: "plus")
                    }
                }

                Section {
                    Button("最初の項目に戻す", role: .destructive) {
                        confirmRestore = true
                    }
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完了") { dismiss() }
                }
            }
            .sheet(item: $editing) { item in
                ItemEditor(item: item) { updated in
                    if let index = store.items.firstIndex(where: { $0.id == updated.id }) {
                        store.items[index] = updated
                    } else {
                        store.items.append(updated)
                    }
                }
            }
            .confirmationDialog("項目を最初の状態に戻しますか?", isPresented: $confirmRestore, titleVisibility: .visible) {
                Button("戻す", role: .destructive) { store.restoreDefaults() }
                Button("キャンセル", role: .cancel) {}
            }
        }
    }
}

/// 1つの項目の編集
struct ItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: LauncherItem
    @State private var color: Color
    private let onSave: (LauncherItem) -> Void

    init(item: LauncherItem, onSave: @escaping (LauncherItem) -> Void) {
        _draft = State(initialValue: item)
        _color = State(initialValue: Color(hex: item.colorHex))
        self.onSave = onSave
    }

    private var canSave: Bool {
        !draft.title.trimmingCharacters(in: .whitespaces).isEmpty && !draft.url.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("名前") {
                    TextField("例: Clip", text: $draft.title)
                }
                Section {
                    TextField("例: clip://", text: $draft.url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("開く URL")
                } footer: {
                    Text("アプリの URL スキームを入れます。app: に続けてアプリの ID を書くと、そのアプリを直接開きます(実験)。時計は app:com.apple.mobiletimer です。")
                }
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: draft.symbol.isEmpty ? "questionmark" : draft.symbol)
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(color))
                        TextField("例: key.fill", text: $draft.symbol)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    ColorPicker("色", selection: $color, supportsOpacity: false)
                } header: {
                    Text("アイコン")
                } footer: {
                    Text("絵柄は SF Symbols の名前で指定します。")
                }
            }
            .navigationTitle("項目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        var result = draft
                        result.title = draft.title.trimmingCharacters(in: .whitespaces)
                        result.url = draft.url.trimmingCharacters(in: .whitespaces)
                        result.symbol = draft.symbol.trimmingCharacters(in: .whitespaces)
                        result.colorHex = color.hexString
                        onSave(result)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
