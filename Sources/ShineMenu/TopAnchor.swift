import AppKit
import ShineKit
import SwiftUI

/// Keeps the panel hanging from the menu bar. A `MenuBarExtra` window that changes
/// height keeps its bottom edge, so after a taller page it can open too low.
struct TopAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { AnchorView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class AnchorView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let centre = NotificationCenter.default
            centre.removeObserver(self)
            guard let window else { return }
            for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification,
                         NSWindow.didBecomeKeyNotification] {
                centre.addObserver(
                    self, selector: #selector(windowChanged), name: name, object: window)
            }
            windowChanged()
        }

        /// Deferred, so that it runs after SwiftUI has finished placing the window.
        @objc private func windowChanged() {
            DispatchQueue.main.async { [weak self] in self?.pin() }
        }

        private func pin() {
            guard let window, window.isVisible, let screen = window.screen else { return }
            let top = screen.visibleFrame.maxY
            let gap = top - window.frame.maxY
            guard abs(gap) > 8 else { return }
            log(String(format: "Panel was %.0f points below the menu bar (height %.0f); moved up",
                       gap, window.frame.height))
            window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
        }
    }
}
