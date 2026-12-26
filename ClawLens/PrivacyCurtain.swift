import SwiftUI
import UIKit

/// Place a cover above sheets as well as the root view before iOS snapshots a scene.
struct PrivacyCurtain: UIViewRepresentable {
    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ uiView: Anchor, context: Context) {}

    final class Anchor: UIView {
        private let cover = UILabel()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            cover.removeFromSuperview()
            guard let scene = window?.windowScene else { return }
            center.addObserver(self, selector: #selector(hideContent), name: UIScene.willDeactivateNotification, object: scene)
            center.addObserver(self, selector: #selector(hideContent), name: UIScene.didEnterBackgroundNotification, object: scene)
            center.addObserver(self, selector: #selector(revealContent), name: UIScene.didActivateNotification, object: scene)
            if scene.activationState != .foregroundActive { hideContent() }
        }

        @objc func hideContent() {
            guard let window else { return }
            cover.frame = window.bounds
            cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cover.backgroundColor = UIColor(Color.pine)
            cover.text = "ClawLens"
            cover.textColor = UIColor(Color.dew)
            cover.textAlignment = .center
            cover.font = .preferredFont(forTextStyle: .largeTitle).withSize(32)
            cover.accessibilityElementsHidden = true
            cover.isUserInteractionEnabled = false
            window.addSubview(cover)
        }

        @objc func revealContent() { cover.removeFromSuperview() }
    }
}
