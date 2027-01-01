import SwiftUI
import UIKit

// その日の予定を、下から出る iOS 標準のシートとして、カレンダーの幅に収めて出す。
//
// 標準のシートは、閉じた iPhone Duo では画面の幅いっぱいに出て、右端の列のボタンを隠してしまう。幅を決める設定は無い。
// そこで、カレンダーの列と同じ幅の透明なウインドウを重ね、その中で標準のシートを出す。
// 引く・はじく・広げる動きもガラスの見た目も、iOS のものがそのまま使える。シートの外に触れたら、うしろのカレンダーに伝える。

/// シートの外に触れたとき、うしろの画面に通すウインドウ
final class DaySheetWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let sheet = rootViewController?.presentedViewController, let view = sheet.viewIfLoaded else { return nil }
        // 削除の確認など、シートの上に重ねて出しているものがある間は、すべてこちらで受ける
        if sheet.presentedViewController == nil {
            let area = view.convert(view.bounds, to: self)
            if !area.contains(point) { return nil }
        }
        return super.hitTest(point, with: event)
    }
}

/// シートの中身。見出しと中身の高さを測って知らせる
struct DaySheetContent: View {
    @Environment(CalendarStore.self) private var store
    let onHeader: (CGFloat) -> Void
    let onList: (CGFloat) -> Void
    let onDetail: (CGFloat) -> Void
    /// 閉じる動きの間も中身を残しておくための控え
    @State private var last: PanelState? = nil

    var body: some View {
        VStack(spacing: 0) {
            if let panel = store.panel ?? last {
                PanelHeader(day: panel.day, inSheet: true)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { onHeader($0) })
                PanelBody(panel: panel, onListHeight: onList, onDetailHeight: onDetail)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .tint(store.plainTheme.accent.su)
        .onChange(of: store.panel, initial: true) { _, new in
            if let value = new {
                last = value
            }
        }
    }
}

/// シートを出す・閉じる・高さを決める役
final class DaySheetHost: NSObject, UISheetPresentationControllerDelegate {
    private static let low = UISheetPresentationController.Detent.Identifier("low")
    private static let high = UISheetPresentationController.Detent.Identifier("high")

    private let store: CalendarStore
    private var window: DaySheetWindow?
    private weak var sheetController: UIViewController?
    private var closing = false

    // 画面から受け取る、いまの様子
    private var on = false
    private var showingDetail = false
    private var covered = false
    private var style: UIUserInterfaceStyle = .unspecified
    private var frame: CGRect = .zero
    private weak var scene: UIWindowScene?

    // 中身の高さ
    private var headerHeight: CGFloat = 66
    /// 開いてから出した一覧のうち、いちばん高いもの。日を替えても縮めないために、大きいほうを残す
    private var listHeight: CGFloat?
    private var detailHeight: CGFloat?
    private var refreshQueued = false

    init(store: CalendarStore) {
        self.store = store
    }

    // MARK: 画面から

    func update(on: Bool, detail: Bool, covered: Bool, style: UIUserInterfaceStyle) {
        let detailChanged = detail != showingDetail
        self.on = on
        showingDetail = detail
        self.covered = covered
        self.style = style
        window?.overrideUserInterfaceStyle = style
        fade()
        sync()
        if on && detailChanged {
            refresh(select: true)
        }
    }

    /// カレンダーの列の場所(ウインドウの中での座標)が変わった
    func place(_ rect: CGRect, scene: UIWindowScene?) {
        self.scene = scene
        if rect != frame {
            frame = rect
            if let window = window, rect.width > 0 {
                window.frame = rect
                refresh(select: false)
            }
        }
        sync()
    }

    func tearDown() {
        on = false
        window?.isHidden = true
        window = nil
    }

    /// 予定の入力などを上に出している間は、このウインドウが手前に残らないように消しておく
    private func fade() {
        guard let window = window else { return }
        let alpha: CGFloat = covered ? 0 : 1
        if window.alpha == alpha { return }
        window.isUserInteractionEnabled = !covered
        UIView.animate(withDuration: 0.22) {
            window.alpha = alpha
        }
    }

    // MARK: 出す・閉じる

    private func sync() {
        if closing { return }
        if on {
            if window == nil {
                open()
            }
        } else if window != nil {
            close()
        }
    }

    private func open() {
        guard let scene = scene, frame.width > 0, frame.height > 0 else { return }
        listHeight = nil
        detailHeight = nil
        let window = DaySheetWindow(windowScene: scene)
        window.frame = frame
        window.backgroundColor = .clear
        window.overrideUserInterfaceStyle = style
        let root = UIViewController()
        root.view.backgroundColor = .clear
        window.rootViewController = root
        window.isHidden = false
        self.window = window

        let content = DaySheetContent(
            onHeader: { [weak self] in self?.measured(header: $0) },
            onList: { [weak self] in self?.measured(list: $0) },
            onDetail: { [weak self] in self?.measured(detail: $0) })
        let controller = UIHostingController(rootView: content.environment(store))
        controller.view.backgroundColor = .clear
        controller.modalPresentationStyle = .pageSheet
        if let sheet = controller.sheetPresentationController {
            sheet.delegate = self
            sheet.prefersGrabberVisible = true
            sheet.largestUndimmedDetentIdentifier = DaySheetHost.high
            sheet.detents = makeDetents()
            sheet.selectedDetentIdentifier = showingDetail ? DaySheetHost.high : DaySheetHost.low
        }
        sheetController = controller
        fade()
        root.present(controller, animated: true)
        reportCover()
    }

    private func close() {
        guard let root = window?.rootViewController, root.presentedViewController != nil else {
            finish()
            return
        }
        closing = true
        root.dismiss(animated: true) { [weak self] in
            self?.finish()
        }
    }

    private func finish() {
        closing = false
        window?.isHidden = true
        window = nil
        sheetController = nil
        // 閉じている間に、また日付が押されていたら出し直す
        sync()
    }

    // MARK: 高さ

    private func estimate() -> CGFloat {
        guard let day = store.panel?.day else { return 70 }
        let count = store.eventsOn(day).count
        return count == 0 ? 70 : CGFloat(count) * CGFloat(store.settings.sheet) * 2.8 + 12
    }

    private func lowHeight(_ limit: CGFloat) -> CGFloat {
        let footer: CGFloat = store.hasRail ? 0 : 64
        let wanted = headerHeight + (listHeight ?? estimate()) + footer
        return min(max(wanted, 130), limit * 0.5).rounded()
    }

    private func highHeight(_ limit: CGFloat) -> CGFloat {
        let footer: CGFloat = store.hasRail ? 0 : 64
        let list = headerHeight + (listHeight ?? estimate()) + footer
        let wanted = showingDetail ? headerHeight + (detailHeight ?? limit) : list
        return max(lowHeight(limit), min(wanted, limit * 0.76)).rounded()
    }

    private func makeDetents() -> [UISheetPresentationController.Detent] {
        [
            .custom(identifier: DaySheetHost.low) { [weak self] context in
                self?.lowHeight(context.maximumDetentValue)
            },
            .custom(identifier: DaySheetHost.high) { [weak self] context in
                self?.highHeight(context.maximumDetentValue)
            },
        ]
    }

    private func measured(header: CGFloat) {
        if abs(header - headerHeight) < 0.5 { return }
        headerHeight = header
        queueRefresh()
    }

    private func measured(list: CGFloat) {
        let next = max(listHeight ?? 0, list)
        if let now = listHeight, abs(next - now) < 0.5 { return }
        listHeight = next
        queueRefresh()
    }

    private func measured(detail: CGFloat) {
        if let now = detailHeight, abs(detail - now) < 0.5 { return }
        detailHeight = detail
        queueRefresh()
    }

    /// 測った結果が続けて届いても、高さの決め直しは 1 回にまとめる
    private func queueRefresh() {
        if refreshQueued { return }
        refreshQueued = true
        DispatchQueue.main.async { [weak self] in
            self?.refreshQueued = false
            self?.refresh(select: false)
        }
    }

    private func refresh(select: Bool) {
        guard !closing, let sheet = sheetController?.sheetPresentationController else { return }
        sheet.animateChanges {
            sheet.invalidateDetents()
            if select {
                sheet.selectedDetentIdentifier = showingDetail ? DaySheetHost.high : DaySheetHost.low
            }
        }
        reportCover()
    }

    /// 隠している高さを知らせる(月表示が、選んだ週をずらして見せるのに使う)
    private func reportCover() {
        guard let window = window else { return }
        let limit = window.bounds.height - window.safeAreaInsets.top - window.safeAreaInsets.bottom
        let high = sheetController?.sheetPresentationController?.selectedDetentIdentifier == DaySheetHost.high
        let height = high ? highHeight(limit) : lowHeight(limit)
        store.setPanelCover(height + window.safeAreaInsets.bottom + 8)
    }

    // MARK: UISheetPresentationControllerDelegate

    func sheetPresentationControllerDidChangeSelectedDetentIdentifier(_ sheetPresentationController: UISheetPresentationController) {
        reportCover()
    }

    /// 指で下へはらって閉じたとき
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        on = false
        finish()
        store.closePanel()
    }
}

/// カレンダーの列の場所を測り、シートに伝えるための、見えない部品
struct DaySheetAnchor: UIViewRepresentable {
    let store: CalendarStore
    let on: Bool
    let detail: Bool
    let covered: Bool
    let style: UIUserInterfaceStyle

    final class AnchorView: UIView {
        var host: DaySheetHost?

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        func report() {
            guard let window = window else { return }
            // 幅はカレンダーの列に、高さは画面いっぱいに
            let mine = convert(bounds, to: window)
            if mine.width <= 0 { return }
            let rect = CGRect(x: mine.minX, y: 0, width: mine.width, height: window.bounds.height)
            let scene = window.windowScene
            // 画面を並べている途中なので、ひと呼吸おいてから伝える
            DispatchQueue.main.async { [weak self] in
                self?.host?.place(rect, scene: scene)
            }
        }
    }

    func makeCoordinator() -> DaySheetHost {
        DaySheetHost(store: store)
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.host = context.coordinator
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        let host = context.coordinator
        let (on, detail, covered, style) = (self.on, self.detail, self.covered, self.style)
        DispatchQueue.main.async {
            host.update(on: on, detail: detail, covered: covered, style: style)
        }
    }

    static func dismantleUIView(_ view: AnchorView, coordinator: DaySheetHost) {
        coordinator.tearDown()
    }
}
