import SwiftUI
import UIKit

// 左右にはらう動きと、行やボタンのタップを、はっきり分けるための部品。
// SwiftUI の DragGesture を重ねて付けると、はらった指を離したときにボタンのタップも効いてしまうので、UIKit のものを使う。

/// はらっている間と、離した直後は、タップを受け付けない
enum SwipeGuard {
    private static var active = false
    private static var endedAt: TimeInterval = 0

    static func begin() {
        active = true
    }

    static func end() {
        if !active { return }
        active = false
        endedAt = ProcessInfo.processInfo.systemUptime
    }

    /// タップとして扱ってよいときだけ、action を行う
    static func tap(_ action: () -> Void) {
        if active || ProcessInfo.processInfo.systemUptime - endedAt < 0.25 { return }
        action()
    }
}

/// 横向きにはらったときだけ働く。action には、左へはらったら 1、右へはらったら -1 が入る
struct HorizontalSwipe: UIGestureRecognizerRepresentable {
    let action: (Int) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: pan.view)
            let t = pan.translation(in: pan.view)
            let dx = max(abs(v.x) / 20, abs(t.x))
            let dy = max(abs(v.y) / 20, abs(t.y))
            return dx > dy * 1.3
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // 縦のスクロールやシートを引く動きとは争わない。タップとは同時に効かせない
            other is UIPanGestureRecognizer
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began:
            SwipeGuard.begin()
        case .ended:
            SwipeGuard.end()
            let t = recognizer.translation(in: recognizer.view)
            let v = recognizer.velocity(in: recognizer.view)
            let far = abs(t.x) > 50 || (abs(t.x) > 20 && abs(v.x) > 400 && (v.x > 0) == (t.x > 0))
            if far && abs(t.x) > abs(t.y) * 1.3 {
                action(t.x < 0 ? 1 : -1)
            }
        case .cancelled, .failed:
            SwipeGuard.end()
        default:
            break
        }
    }
}
