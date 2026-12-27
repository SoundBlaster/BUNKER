import AppKit
import SwiftUI

/// Handle keys only in this window. Tab must also work when macOS skips buttons
/// in the key view loop. Leave menus, sheets and input method composition alone.
struct WindowKeys: NSViewRepresentable {
    var handle: (NSEvent) -> Bool

    func makeNSView(context: Context) -> Host { Host() }

    func updateNSView(_ view: Host, context: Context) {
        view.handle = handle
    }

    static func dismantleNSView(_ view: Host, coordinator: ()) {
        view.stop()
    }

    final class Host: NSView {
        var handle: ((NSEvent) -> Bool)?
        private var token: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, window.isKeyWindow, event.window === window,
                      NSApp.modalWindow == nil, window.attachedSheet == nil,
                      RunLoop.current.currentMode != .eventTracking,
                      (window.firstResponder as? NSTextView)?.hasMarkedText() != true else { return event }
                return self.handle?(event) == true ? nil : event
            }
        }

        func stop() {
            if let token { NSEvent.removeMonitor(token) }
            token = nil
        }
    }
}

extension View {
    func terminalFocus(_ active: Bool, inset: CGFloat = 0) -> some View {
        overlay {
            if active {
                Rectangle().strokeBorder(Panel.mint, lineWidth: 1.5)
                    .terminalGlow(color: Panel.mint.opacity(0.53), radius: 3)
                    .beamHighlight(true, duration: 0.42)
                    .padding(inset)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}
