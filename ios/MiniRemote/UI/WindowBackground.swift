import SwiftUI
import UIKit

/**
 * Paints the app's window in the theme's screen colour. When a full-height sheet opens, iOS
 * shrinks the page behind it and pushes it down, and the gap above it (behind the status bar)
 * shows the window itself. Left at the system default, that gap is a plain strip that doesn't
 * match the theme; this keeps it the same colour as the page, in every theme and at every point
 * of a drag. It draws nothing itself and takes no touches.
 */
struct WindowBackground: UIViewRepresentable {
    let color: UIColor

    final class Probe: UIView {
        var color: UIColor = .black { didSet { apply() } }
        override func didMoveToWindow() { super.didMoveToWindow(); apply() }
        private func apply() {
            guard let w = window else { return }
            w.backgroundColor = color
            // The root view controller's view sits between the window and SwiftUI on some iOS versions.
            w.rootViewController?.view.backgroundColor = color
        }
    }

    func makeUIView(context: Context) -> Probe {
        let v = Probe()
        v.isUserInteractionEnabled = false
        v.isHidden = true
        v.color = color
        return v
    }

    func updateUIView(_ v: Probe, context: Context) { v.color = color }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
