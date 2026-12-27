import AppKit
import SwiftUI

/// A native popup behind the terminal label supports arrows, Return, Escape
/// and macOS type selection for long lists of projects.
struct OptionMenu: NSViewRepresentable {
    let label: String
    let options: [String]
    let selection: Int
    let activation: UUID?
    let select: (Int) -> Void

    @MainActor final class Coordinator: NSObject {
        var select: (Int) -> Void
        var activation: UUID?

        init(_ menu: OptionMenu) {
            select = menu.select
            activation = menu.activation
        }

        @objc func pick(_ sender: NSPopUpButton) {
            guard sender.indexOfSelectedItem >= 0 else { return }
            select(sender.indexOfSelectedItem)
        }
    }

    // The SwiftUI label supplies the foreground and chevron.
    private final class Popup: NSPopUpButton {
        override func draw(_ dirtyRect: NSRect) {}
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = Popup(frame: .zero, pullsDown: false)
        button.isTransparent = true
        button.isBordered = false
        button.font = .monospacedSystemFont(ofSize: 13, weight: .medium)
        button.focusRingType = .none
        button.target = context.coordinator
        button.action = #selector(Coordinator.pick(_:))
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.select = select
        if button.itemTitles != options {
            button.removeAllItems()
            for title in options {
                button.menu?.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
            }
        }
        button.selectItem(at: selection)
        button.setAccessibilityLabel(label)
        if activation != coordinator.activation {
            coordinator.activation = activation
            guard activation != nil else { return }
            Task { @MainActor [weak button] in
                guard let button, button.window?.isKeyWindow == true else { return }
                button.performClick(nil)
            }
        }
    }
}
