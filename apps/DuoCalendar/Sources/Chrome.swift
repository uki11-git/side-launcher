import SwiftUI
import UIKit

// 見出しと、ガラス調のボタン類(表示の切り替え・今日・＋・設定)。
// ボタンは iOS 標準の Liquid Glass で描く。うしろの予定が透けて見え、押すと光が動き、形が変わるときはなめらかにつながる。

// MARK: - 見出し

/// 左上の年月(押すと年月を選べる)と、右上の設定ボタン
struct TopBar: View {
    @Environment(CalendarStore.self) private var store
    let showGear: Bool
    /// ボタンを「画面の上」にしたとき: 切り替えと今日を見出しの右に置く
    let showSwitcher: Bool
    /// 幅の狭い画面か(見出しの年を省いて、切り替えの場所を空ける)
    let narrow: Bool

    var body: some View {
        let theme = store.theme
        let p = D.parts(store.titleDate)
        let monthText = "\(p.m)月"
        HStack(spacing: 6) {
            Button {
                store.present(.picker)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // いちばん幅の広い「12月」のぶんの場所をいつも取っておき、右にそろえる。
                    // 月が変わっても「月」の字と年の位置が動かず、数字だけが回る
                    Text("12月")
                        .hidden()
                        .accessibilityHidden(true)
                        .overlay(alignment: .trailing) {
                            Text(monthText)
                                .foregroundStyle(theme.ink.su)
                                .fixedSize()
                                .contentTransition(.numericText(value: Double(p.y * 12 + p.m)))
                        }
                        .font(.system(size: 30, weight: .bold).monospacedDigit())
                        .lineLimit(1)
                        .fixedSize()
                    if !(showSwitcher && narrow) {
                        Text(D.yearLabel(p.y))
                            .font(.system(size: 16, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.sub.su)
                            .lineLimit(1)
                            .contentTransition(.numericText(value: Double(p.y)))
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.sub.su)
                }
                .shadow(color: (theme.shadow ?? UIColor.clear).su, radius: 1, x: 0, y: 1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("年月を選ぶ")

            Spacer(minLength: 4)

            if showSwitcher {
                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        ViewSwitcher(itemHeight: 28, fontSize: narrow ? 11.5 : 13)
                            .frame(width: narrow ? 164 : 250)
                        TodayButton(height: 34, fontSize: 13, minWidth: narrow ? 44 : 0)
                    }
                }
            }
            if showGear {
                GearButton(size: (showSwitcher && narrow) ? 36 : 40)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .frame(height: 52)
        .animation(.snappy(duration: 0.25), value: p.y * 12 + p.m)
    }
}

// MARK: - ガラスの種類

extension EnvironmentValues {
    /// ボタンのガラスの種類。ふだんは標準。右端の列では、より透けるもの(clear)を使う
    @Entry var chromeGlass: Glass = .regular
}

// MARK: - ボタン

struct GearButton: View {
    @Environment(CalendarStore.self) private var store
    @Environment(\.chromeGlass) private var chromeGlass
    var size: CGFloat = 40

    var body: some View {
        Button {
            store.present(.settings)
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: size * 0.42, weight: .semibold))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(chromeGlass.interactive(), in: .circle)
        .accessibilityLabel("設定")
        .accessibilityIdentifier("gear")
    }
}

/// リスト・日・週・月の切り替え。選んでいるものの下の印が、はずむように移る
struct ViewSwitcher: View {
    @Environment(CalendarStore.self) private var store
    @Environment(\.chromeGlass) private var chromeGlass
    @Namespace private var ns
    /// 縦に並べるか(iPhone Duo の右端の列で使う)
    let vertical: Bool
    let itemHeight: CGFloat
    let fontSize: CGFloat

    init(vertical: Bool = false, itemHeight: CGFloat = 32, fontSize: CGFloat = 14) {
        self.vertical = vertical
        self.itemHeight = itemHeight
        self.fontSize = fontSize
    }

    var body: some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 0))
        let shape = vertical ? AnyShape(RoundedRectangle(cornerRadius: 26, style: .continuous)) : AnyShape(Capsule())
        layout {
            ForEach(ViewMode.allCases) { mode in
                item(mode)
            }
        }
        .padding(3)
        .glassEffect(chromeGlass.interactive(), in: shape)
        .animation(.bouncy(duration: 0.36), value: store.view)
        .sensoryFeedback(.selection, trigger: store.view)
    }

    private func item(_ mode: ViewMode) -> some View {
        let on = store.view == mode
        let size: CGFloat = (vertical && mode == .list) ? fontSize - 1.5 : fontSize
        return Button {
            store.setView(mode)
        } label: {
            Text(mode.label)
                .font(.system(size: size, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(on ? store.plainTheme.accentText.su : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: itemHeight)
                .background {
                    if on {
                        Capsule()
                            .fill(Color.primary.opacity(0.12))
                            .matchedGeometryEffect(id: "thumb", in: ns)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct TodayButton: View {
    @Environment(CalendarStore.self) private var store
    @Environment(\.chromeGlass) private var chromeGlass
    var height: CGFloat = 38
    var fontSize: CGFloat = 14
    /// 幅をそろえたいときの最小の幅(0 なら、文字に合わせる)
    var minWidth: CGFloat = 0

    var body: some View {
        Button {
            store.goToday()
        } label: {
            Text("今日")
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(store.plainTheme.accentText.su)
                .padding(.horizontal, minWidth > 0 ? 6 : 16)
                .frame(minWidth: minWidth)
                .frame(height: height)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(chromeGlass.interactive(), in: .capsule)
    }
}

/// 仕事と、それ以外の切り替え。押すたびに 両方 → 仕事 → ほか と替わる。絞り込んでいる間は色をつける
struct ModeButton: View {
    @Environment(CalendarStore.self) private var store
    @Environment(\.chromeGlass) private var chromeGlass
    var height: CGFloat = 38
    var minWidth: CGFloat = 50

    var body: some View {
        let mode = store.calMode
        let filtered = mode != .all
        let accent = store.plainTheme.accent.su
        let glass: Glass = filtered ? chromeGlass.tint(accent).interactive() : chromeGlass.interactive()
        Button {
            store.showDock()
            store.setMode(mode.next)
        } label: {
            Text(mode.label)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(filtered ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .frame(minWidth: minWidth)
                .frame(height: height)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(glass, in: .capsule)
        .accessibilityLabel("表示するカレンダーを切り替える")
    }
}

/// 予定の追加。いちばんよく使うボタンなので、これだけ基調色をつける
struct AddButton: View {
    @Environment(CalendarStore.self) private var store
    @Environment(\.chromeGlass) private var chromeGlass
    var size: CGFloat = 38

    var body: some View {
        Button {
            store.openForm()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(chromeGlass.tint(store.plainTheme.accent.su).interactive(), in: .circle)
        .accessibilityLabel("予定を追加")
    }
}

// MARK: - 下の帯

/// 下の帯: 表示の切り替え、今日、＋。予定の上に重ねて置く(うしろの予定はガラスごしに透ける)。
/// 「小さく畳む」設定のときは、4 秒たつかカレンダーに触れると、今の表示名と＋だけに畳む
struct DockBar: View {
    @Environment(CalendarStore.self) private var store
    @Namespace private var ns

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 8) {
                if store.dockIn {
                    Spacer(minLength: 0)
                    collapsed
                        .glassEffectID("switcher", in: ns)
                } else {
                    ViewSwitcher(itemHeight: 32, fontSize: 14)
                        .glassEffectID("switcher", in: ns)
                }
                if !store.dockIn || store.away {
                    TodayButton(height: 38, fontSize: 14)
                        .glassEffectID("today", in: ns)
                }
                if store.modeOn && (!store.dockIn || store.calMode != .all) {
                    ModeButton(height: 38)
                        .glassEffectID("mode", in: ns)
                }
                AddButton(size: 38)
                    .glassEffectID("add", in: ns)
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.8), value: store.dockIn)
        .animation(.spring(response: 0.38, dampingFraction: 0.8), value: store.away)
    }

    /// 畳んでいる間は、今の表示名だけを出す。押すと広がる
    private var collapsed: some View {
        Button {
            store.showDock()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(0.6)
                Text(store.view.label)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(store.plainTheme.accentText.su)
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

// MARK: - メニューボタン

/// ボタンを「メニューボタン」にしたとき: 右下に低いカプセル(三本線)を 1 つだけ置く。
/// 押すとその場から上に伸びて、＋・リスト・日・週・月・今日・✕ が縦に並ぶ。選ぶか、ほかの場所に触れると閉じる
struct MenuDock: View {
    @Environment(CalendarStore.self) private var store
    @Namespace private var ns

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if store.menuOpen && store.modeOn {
                CalModeSwitcher()
                    .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
            }
            VStack(spacing: 2) {
                if store.menuOpen {
                    opened
                } else {
                    closed
                }
            }
            .padding(store.menuOpen ? 6 : 0)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: store.menuOpen ? 28 : 17))
        }
        .animation(.bouncy(duration: 0.34), value: store.menuOpen)
    }

    private var closed: some View {
        Button {
            store.menuOpen = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 16, weight: .bold))
                if store.calMode != .all {
                    Text(store.calMode.label)
                        .font(.system(size: 13, weight: .bold))
                }
            }
            .padding(.horizontal, 14)
            .frame(minWidth: 64)
            .frame(height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("メニュー")
    }

    @ViewBuilder
    private var opened: some View {
        Button {
            store.menuOpen = false
            store.openForm()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 52, height: 40)
                .background(store.plainTheme.accentFill.su, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("予定を追加")

        ForEach(ViewMode.allCases) { mode in
            menuItem(mode)
        }

        Button {
            store.menuOpen = false
            store.goToday()
        } label: {
            Text("今日")
                .font(.system(size: 13, weight: .bold))
                .frame(width: 52, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        Button {
            store.menuOpen = false
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .bold))
                .frame(width: 52, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("メニューを閉じる")
    }

    private func menuItem(_ mode: ViewMode) -> some View {
        let on = store.view == mode
        return Button {
            store.menuOpen = false
            store.setView(mode)
        } label: {
            Text(mode.label)
                .font(.system(size: mode == .list ? 12 : 15, weight: .bold))
                .foregroundStyle(on ? store.plainTheme.accentText.su : Color.primary)
                .frame(width: 52, height: 40)
                .background {
                    if on {
                        Capsule()
                            .fill(Color.primary.opacity(0.12))
                            .matchedGeometryEffect(id: "menuThumb", in: ns)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// メニューを開いている間、その左に出す 両方・仕事・ほか の 3 択
struct CalModeSwitcher: View {
    @Environment(CalendarStore.self) private var store
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(CalMode.allCases, id: \.self) { mode in
                item(mode)
            }
        }
        .padding(3)
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(.bouncy(duration: 0.34), value: store.calMode)
    }

    private func item(_ mode: CalMode) -> some View {
        let on = store.calMode == mode
        return Button {
            store.setMode(mode)
        } label: {
            Text(mode.label)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(on ? store.plainTheme.accentText.su : Color.primary)
                .frame(width: 54, height: 34)
                .background {
                    if on {
                        Capsule()
                            .fill(Color.primary.opacity(0.12))
                            .matchedGeometryEffect(id: "modeThumb", in: ns)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - iPhone Duo の右端の列

/// 右端に時計や電池が並ぶ列があるとき(閉じた状態・開いた横向き)は、その下の空いた所に
/// 設定・表示の切り替え・今日・＋ を、列の下側にまとめて縦に並べる
struct RailView: View {
    @Environment(CalendarStore.self) private var store
    let metrics: LayoutMetrics

    var body: some View {
        // 予定の入力や設定を開いている間は、列のボタンを押せないようにする
        let busy = store.modal != nil
        GlassEffectContainer(spacing: 6) {
            VStack(spacing: 10) {
                Spacer(minLength: metrics.railTopReserve)
                GearButton(size: 48)
                ViewSwitcher(vertical: true, itemHeight: 42, fontSize: 13)
                    .frame(width: 54)
                TodayButton(height: 40, fontSize: 13, minWidth: 54)
                if store.modeOn {
                    ModeButton(height: 40, minWidth: 54)
                }
                AddButton(size: 52)
            }
            .padding(.bottom, max(0, 18 - metrics.bottomInset))
            .frame(maxWidth: .infinity)
        }
        .opacity(busy ? 0.3 : 1)
        .allowsHitTesting(!busy)
        // 列の後ろには予定が来ないので、文字が読みにくくなる心配が少ない。より透けるガラスにする
        .environment(\.chromeGlass, .clear)
        .animation(.easeOut(duration: 0.2), value: busy)
    }
}

// MARK: - 年月を選ぶ

struct MonthPickerSheet: View {
    @Environment(CalendarStore.self) private var store
    @State private var year: Int

    init(year: Int) {
        _year = State(initialValue: year)
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("年月を選ぶ")
                    .font(.headline)
                Spacer()
                Button("閉じる") {
                    store.dismissModal()
                }
                .fontWeight(.bold)
                .foregroundStyle(store.plainTheme.accentText.su)
            }
            HStack(spacing: 18) {
                Button {
                    year -= 1
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.primary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("前の年")

                Text(D.yearLabel(year))
                    .font(.system(size: 20, weight: .bold))
                    .monospacedDigit()
                    .frame(minWidth: 180)
                    .contentTransition(.numericText())

                Button {
                    year += 1
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.primary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("次の年")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(1...12, id: \.self) { month in
                    monthButton(month)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .animation(.snappy(duration: 0.25), value: year)
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
    }

    private func monthButton(_ month: Int) -> some View {
        let seen = D.parts(store.seen)
        let today = D.parts(store.today)
        let on = year == seen.y && month == seen.m
        let isNow = year == today.y && month == today.m
        let accent = store.plainTheme.accent.su
        let label = "\(month)月"
        return Button {
            store.pickMonth(year: year, month: month)
            store.dismissModal()
        } label: {
            Text(label)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(on ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(on ? store.plainTheme.accentFill.su : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    if isNow && !on {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(accent, lineWidth: 1.5)
                    }
                }
        }
        .buttonStyle(.plain)
    }
}
