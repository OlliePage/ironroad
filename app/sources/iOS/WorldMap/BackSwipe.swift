import SwiftUI
import UIKit

extension View {
    /// On a page's Back: a swipe from the screen's left edge presses it too.
    ///
    /// iOS does this by itself only under its own navigation bar, which this app
    /// hides, and never for a page shown in place. The swipe is the window's,
    /// because the panel stands in from the edge where a finger begins.
    func swipesBack(_ action: @escaping () -> Void) -> some View { modifier(SwipesBack(action: action)) }
}

private struct SwipesBack: ViewModifier {
    let action: () -> Void
    @Environment(\.pageIsInFront) private var isInFront
    @Environment(\.pageTakesKeys) private var isUncovered
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.background { Anchor(back: isInFront && isUncovered && isEnabled ? action : nil).allowsHitTesting(false) }
    }

    /// In the window for as long as its Back is, which is how the page in front is told from those under it.
    private struct Anchor: UIViewRepresentable {
        let back: (() -> Void)?
        func makeUIView(context: Context) -> BackSwipeAnchor { BackSwipeAnchor() }
        func updateUIView(_ view: BackSwipeAnchor, context: Context) { view.back = back }
    }
}

final class BackSwipeAnchor: UIView {
    var back: (() -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        BackSwipe.shared.anchorMoved(self)
    }
}

@MainActor
final class BackSwipe: NSObject, UIGestureRecognizerDelegate {
    static let shared = BackSwipe()
    /// How far the finger goes before Back is pressed.
    private static let reach: CGFloat = 50

    private struct Weak { weak var anchor: BackSwipeAnchor? }
    /// The one that came last is the page on top.
    private var anchors: [Weak] = []

    func anchorMoved(_ anchor: BackSwipeAnchor) {
        anchors.removeAll { $0.anchor == nil || $0.anchor === anchor }
        guard let window = anchor.window else { return }
        anchors.append(Weak(anchor: anchor))
        guard window.gestureRecognizers?.contains(where: { $0.delegate === self }) != true else { return }
        let swipe = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(swiped))
        swipe.edges = .left
        swipe.delegate = self
        window.addGestureRecognizer(swipe)
    }

    /// The Back that a swipe in `window` presses now.
    func back(in window: UIWindow?) -> (() -> Void)? {
        // A sheet or a question of iOS's own lies over every page.
        guard let window, window.rootViewController?.presentedViewController == nil else { return nil }
        return anchors.last { $0.anchor?.window === window && $0.anchor?.back != nil }?.anchor?.back
    }

    func gestureRecognizerShouldBegin(_ swipe: UIGestureRecognizer) -> Bool { back(in: swipe.view as? UIWindow) != nil }

    @objc private func swiped(_ swipe: UIScreenEdgePanGestureRecognizer) {
        guard swipe.state == .changed, swipe.translation(in: swipe.view).x > Self.reach else { return }
        // Ends this swipe, so that one is one page.
        swipe.isEnabled = false
        swipe.isEnabled = true
        back(in: swipe.view as? UIWindow)?()
    }
}
