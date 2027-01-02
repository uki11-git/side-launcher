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
    // 止まる高さ。一覧は、予定の件数にかかわらず画面の半分(low)で止める。1 回はらえば閉じるよう、ふだんは 1 か所だけにする。
    // 一覧が画面の半分に入りきらない日だけ、上に引いて広げた高さ(high)を足す。
    // 広げたあとは半分の高さを外し、下へ引けば途中で止まらずに閉じるようにする。
    //
    // shut は、閉じる合図のための場所。標準のままだと、半分近くまで引き下げないと閉じずに戻ってしまう。
    // いまの高さの少し下に置いておき、指を離してここに止まることになったら、そのまま閉じる
    private static let shut = UISheetPresentationController.Detent.Identifier("shut")
    private static let low = UISheetPresentationController.Detent.Identifier("low")
    private static let high = UISheetPresentationController.Detent.Identifier("high")
    private static let detail = UISheetPresentationController.Detent.Identifier("detail")

    private let store: CalendarStore
    private var window: DaySheetWindow?
    private weak var sheetController: UIViewController?
    private var closing = false

    // 画面から受け取る、いまの様子
    private var on = false
    private var panel: PanelState?
    private var showingDetail: Bool { panel?.eventKey != nil }
    private var covered = false
    private var style: UIUserInterfaceStyle = .unspecified
    private var frame: CGRect = .zero
    private weak var scene: UIWindowScene?

    // 中身の高さ
    private var headerHeight: CGFloat = 66
    /// 一覧の高さ。広げている間は、日を替えても縮めないよう、大きいほうを残す
    private var listHeight: CGFloat?
    private var detailHeight: CGFloat?
    private var refreshQueued = false
    private var currentDetents: [UISheetPresentationController.Detent.Identifier] = []

    init(store: CalendarStore) {
        self.store = store
    }

    // MARK: 画面から

    func update(panel: PanelState?, wide: Bool, covered: Bool, style: UIUserInterfaceStyle) {
        let wasDetail = showingDetail
        let changed = panel != self.panel
        on = panel != nil && !wide
        if let value = panel {
            self.panel = value
        }
        self.covered = covered
        self.style = style
        window?.overrideUserInterfaceStyle = style
        fade()
        if on && changed && window != nil && !closing {
            // 新しい中身の高さを先に測り、1 回の動きで合わせる
            premeasure()
            refresh(select: wasDetail != showingDetail)
        }
        sync()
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
        premeasure()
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
            apply(to: sheet, select: true)
        }
        sheetController = controller
        fade()
        root.present(controller, animated: true)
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
        currentDetents = []
        // 閉じている間に、また日付が押されていたら出し直す
        sync()
    }

    // MARK: 高さ

    /// 使える高さ(時計や電池・ホームバーのぶんを除く)
    private var limit: CGFloat {
        let insets = window?.safeAreaInsets ?? .zero
        return max(200, frame.height - insets.top - insets.bottom)
    }

    /// 出す前に中身の高さを測っておく。出してから測ると、いったん出たあとに高さが変わり、2 段階に見えるため
    private func premeasure() {
        guard let panel = panel, frame.width > 0 else { return }
        let width = frame.width
        headerHeight = size(PanelHeader(day: panel.day, inSheet: true), width: width)
        if let key = panel.eventKey {
            if let event = store.event(key) {
                detailHeight = size(EventDetailView(event: event, measuring: true), width: width)
            }
        } else {
            keep(list: size(DayListContent(day: panel.day), width: width))
        }
    }

    private func size<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        let probe = UIHostingController(rootView: view.environment(store).frame(width: width))
        probe.safeAreaRegions = []
        return probe.sizeThatFits(in: CGSize(width: width, height: 10000)).height
    }

    /// いま、上に引いて広げているか
    private var expanded: Bool {
        sheetController?.sheetPresentationController?.selectedDetentIdentifier == DaySheetHost.high
    }

    private func keep(list: CGFloat) {
        listHeight = expanded ? max(listHeight ?? 0, list) : list
    }

    /// 一覧がふだん止まる高さ。画面の高さの、ちょうど半分。
    /// 止まる高さの数字には下の空き(ホームバーのぶん)を含めない決まりなので、そのぶんを引く
    private func half(limit: CGFloat) -> CGFloat {
        let bottom = window?.safeAreaInsets.bottom ?? 0
        return min(max(180, frame.height * 0.5 - bottom), limit * 0.76)
    }

    /// 一覧を全部出すのに要る高さ
    private var listWanted: CGFloat {
        let footer: CGFloat = store.hasRail ? 0 : 64
        return max(130, headerHeight + (listHeight ?? 70) + footer)
    }

    private func height(_ id: UISheetPresentationController.Detent.Identifier, limit: CGFloat) -> CGFloat {
        switch id {
        case DaySheetHost.shut:
            // 中ほどより下で離すとここに来るので、高さの 15% ほど引き下げれば閉じる
            return (height(stops.first ?? DaySheetHost.low, limit: limit) * 0.7).rounded()
        case DaySheetHost.detail:
            return min(headerHeight + (detailHeight ?? limit), limit * 0.76).rounded()
        case DaySheetHost.high:
            return max(half(limit: limit), min(listWanted, limit * 0.76)).rounded()
        default:
            return half(limit: limit).rounded()
        }
    }

    /// いまの中身に合う、止まる高さの並び
    private var stops: [UISheetPresentationController.Detent.Identifier] {
        if showingDetail { return [DaySheetHost.detail] }
        if expanded { return [DaySheetHost.high] }
        return listWanted > half(limit: limit) + 8 ? [DaySheetHost.low, DaySheetHost.high] : [DaySheetHost.low]
    }

    private func apply(to sheet: UISheetPresentationController, select: Bool) {
        let stops = self.stops
        let ids = [DaySheetHost.shut] + stops
        if ids != currentDetents {
            currentDetents = ids
            sheet.detents = ids.map { id in
                .custom(identifier: id) { [weak self] context in
                    self?.height(id, limit: context.maximumDetentValue)
                }
            }
            sheet.largestUndimmedDetentIdentifier = ids.last
        } else {
            sheet.invalidateDetents()
        }
        if let now = sheet.selectedDetentIdentifier, stops.contains(now), !select { return }
        sheet.selectedDetentIdentifier = stops.first
    }

    private func measured(header: CGFloat) {
        if abs(header - headerHeight) < 0.5 { return }
        headerHeight = header
        queueRefresh()
    }

    private func measured(list: CGFloat) {
        let before = listHeight
        keep(list: list)
        if let old = before, let now = listHeight, abs(now - old) < 0.5 { return }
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
            apply(to: sheet, select: select)
        }
    }

    // MARK: UISheetPresentationControllerDelegate

    /// 指で止まる場所を変えたとき
    func sheetPresentationControllerDidChangeSelectedDetentIdentifier(_ sheet: UISheetPresentationController) {
        if closing { return }
        if sheet.selectedDetentIdentifier == DaySheetHost.shut {
            pulledShut()
        } else {
            queueRefresh()
        }
    }

    /// 下へ引いて離したので、そのまま閉じる
    private func pulledShut() {
        guard !closing, let sheet = sheetController else { return }
        if sheet.isBeingDismissed, let transition = sheet.transitionCoordinator {
            // iOS が閉じ始めているなら任せる。途中でやめて戻ってきたときだけ、こちらで閉じる
            transition.animate(alongsideTransition: nil) { [weak self] context in
                if !context.isCancelled { return }
                DispatchQueue.main.async { self?.pulledShut() }
            }
            return
        }
        on = false
        close()
        store.closePanel()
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
    let panel: PanelState?
    let wide: Bool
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
        let (panel, wide, covered, style) = (self.panel, self.wide, self.covered, self.style)
        DispatchQueue.main.async {
            host.update(panel: panel, wide: wide, covered: covered, style: style)
        }
    }

    static func dismantleUIView(_ view: AnchorView, coordinator: DaySheetHost) {
        coordinator.tearDown()
    }
}
