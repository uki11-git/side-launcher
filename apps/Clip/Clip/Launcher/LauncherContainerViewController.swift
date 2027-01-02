import Combine
import SwiftUI
import UIKit

/// Clip の画面(一覧)の上に、右端の列を重ねる入れ物
@available(iOS 26.0, *)
final class LauncherContainerViewController: UIViewController {
    private let content: UINavigationController
    private let history: HistoryViewController
    private let store = LauncherStore.shared
    private let state = LauncherState()
    private var cancellables = Set<AnyCancellable>()
    private weak var overlay: UIViewController?
    private weak var observedScene: UIWindowScene?

    init(content: UINavigationController, history: HistoryViewController) {
        self.content = content
        self.history = history
        super.init(nibName: nil, bundle: nil)

        history.usesLauncher = true
        history.selectionChanged = { [weak self] selecting, count in
            guard let state = self?.state else { return }
            if state.isSelecting != selecting { state.isSelecting = selecting }
            if state.selectedCount != count { state.selectedCount = count }
        }
        store.systemIsDark = traitCollection.userInterfaceStyle == .dark
        apply(store.theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var childForStatusBarStyle: UIViewController? { content }
    override var childForStatusBarHidden: UIViewController? { content }

    override func viewDidLoad() {
        super.viewDidLoad()

        // iOS 標準の見出しは、スクロールや向きで大きさと場所が変わる。使わずに、LauncherOverlay が決まった場所に描く
        content.setNavigationBarHidden(true, animated: false)
        addChild(content)
        fill(content.view, in: view)
        content.didMove(toParent: self)

        let actions = ClipActions(
            startSelecting: { [weak self] in self?.history.beginSelecting() },
            finishSelecting: { [weak self] in self?.history.endSelecting() },
            selectAll: { [weak self] in self?.history.selectAllFromLauncher() },
            deleteSelected: { [weak self] in self?.history.deleteSelectedFromLauncher() }
        )
        let overlay = UIHostingController(rootView: LauncherOverlay(store: store, state: state, actions: actions))
        // 時計や電池の列まで使うので、置き場所は自分で計算する
        overlay.safeAreaRegions = []
        overlay.view.backgroundColor = .clear

        let touchView = TouchThroughView()
        touchView.accepts = { [weak self] point in self?.accepts(point) ?? false }
        fill(touchView, in: view)
        addChild(overlay)
        fill(overlay.view, in: touchView)
        overlay.didMove(toParent: self)
        self.overlay = overlay
        apply(store.theme)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (controller: LauncherContainerViewController, _: UITraitCollection) in
            controller.updateSystemStyle()
        }

        store.$theme
            .dropFirst()
            .sink { [weak self] theme in self?.apply(theme) }
            .store(in: &cancellables)
        store.$showsCopyDate
            .sink { [weak self] shows in self?.history.showsCopyDate = shows }
            .store(in: &cancellables)
        store.$design
            .dropFirst()
            .sink { [weak self] _ in self?.state.isOpen = false }
            .store(in: &cancellables)
        store.$usesDrawer
            .dropFirst()
            .sink { [weak self] _ in self?.state.isOpen = false }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .launcherDidActivate)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // サイドボタンで呼ばれたら、設定画面や選択を終えて、すぐ押せる状態に戻す
                self?.state.isOpen = false
                self?.state.showSettings = false
                self?.history.endSelecting()
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.state.isOpen = false }
            .store(in: &cancellables)
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // 設定画面の色の指定がウインドウに及んでも、iPhone の設定を見失わないように、シーンのほうも見張る
        if let scene = view.window?.windowScene, scene !== observedScene {
            observedScene = scene
            scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIWindowScene, _: UITraitCollection) in
                self?.updateSystemStyle()
            }
        }
        updateSystemStyle()
    }

    /// iPhone のダークモードの設定を読み取る
    private func updateSystemStyle() {
        let traits = view.window?.windowScene?.traitCollection ?? traitCollection
        let isDark = traits.userInterfaceStyle == .dark
        if store.systemIsDark != isDark { store.systemIsDark = isDark }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateLayout()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateLayout()
    }

    private func updateLayout() {
        let layout = LauncherLayout(size: view.bounds.size, insets: view.safeAreaInsets)
        if state.layout != layout { state.layout = layout }
        // 時計や電池の列がない向きでは、列を置く分だけ、一覧の右を空ける
        if content.additionalSafeAreaInsets.right != layout.extraRightInset {
            content.additionalSafeAreaInsets.right = layout.extraRightInset
        }
    }

    private func fill(_ child: UIView, in parent: UIView) {
        child.frame = parent.bounds
        child.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        parent.addSubview(child)
    }

    private func apply(_ theme: ClipTheme) {
        // この入れ物自身の色は決めない(決めると、iPhone の設定が読めなくなる)。中の画面だけに決める
        let style: UIUserInterfaceStyle = theme == .black ? .dark : .light
        content.overrideUserInterfaceStyle = style
        overlay?.overrideUserInterfaceStyle = style
        history.isBlackTheme = theme == .black
        setNeedsStatusBarAppearanceUpdate()
    }

    /// この場所に触れたとき、列が受け取るか。受け取らない所は、下の一覧に渡す
    private func accepts(_ point: CGPoint) -> Bool {
        if state.isOpen { return true }
        return state.layout
            .touchAreas(design: store.design, drawer: store.usesDrawer, count: store.shown.count, selecting: state.isSelecting)
            .contains { $0.contains(point) }
    }
}

/// 決めた所だけを受け取り、ほかは下の画面に渡す
private final class TouchThroughView: UIView {
    var accepts: (CGPoint) -> Bool = { _ in false }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        accepts(point)
    }
}
