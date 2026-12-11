import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Build 55 (idle power): notices every touch in the app window without taking it from any control, so the camera
/// can rest after a while with nothing touched and wake on the next touch.
final class TouchWatch: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private static var installed = false
    private var onTouch: (() -> Void)?

    static func install(_ onTouch: @escaping () -> Void) {
        guard !installed else { return }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let w = windows.first(where: \.isKeyWindow) ?? windows.first else { return }
        let g = TouchWatch(target: nil, action: nil)
        g.onTouch = onTouch
        g.cancelsTouchesInView = false
        g.delaysTouchesBegan = false
        g.delaysTouchesEnded = false
        g.delegate = g
        w.addGestureRecognizer(g)
        installed = true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch?()
        state = .failed // never recognises, never blocks anything
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
