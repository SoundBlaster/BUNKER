import Carbon.HIToolbox
import SiloComponents
import SwiftUI

/// The only state exposed to either renderer. No entered digits or credentials.
struct LockPresentation: Equatable {
    static let size = CGSize(width: 384, height: 321)
    let phase: ArchiveLock.Phase
    let count: Int
    let error: String?
    let enabled: Bool

    @MainActor init(_ lock: ArchiveLock) {
        phase = lock.phase
        count = lock.count
        enabled = phase != .unavailable && phase != .open && lock.retrySeconds == 0
        error = lock.retrySeconds > 0 ? "ПОВТОРИТЕ ЧЕРЕЗ \(lock.retrySeconds) С" : lock.error
    }

    var title: String {
        switch phase {
        case .setup: "ЗАДАЙТЕ PIN"
        case .confirm: "ПОВТОРИТЕ PIN"
        case .locked: "АРХИВ ЗАБЛОКИРОВАН"
        case .unavailable: "БЛОКИРОВКА НЕДОСТУПНА"
        case .open: ""
        }
    }

    var counter: String { "0\(count) / 06" }
    var status: String { "\(count) из 6. " + (error ?? "Введите PIN") }
    var footer: String { enabled ? "ЦИФРЫ 0–9    ⌫ УДАЛИТЬ" : "СЛИШКОМ МНОГО ПОПЫТОК" }
    var canCancel: Bool { phase != .locked && phase != .open }
    var layout: SiloLayout {
        SiloLayout(size: Self.size) {
            SiloPINPanel(filled: count, prompt: error ?? "ВВЕДИТЕ ШЕСТЬ ЦИФР",
                         rejected: error != nil, isEnabled: enabled,
                         clearTitle: "СБРОС", deleteTitle: "‹ УДАЛ.",
                         deleteLabel: "Удалить цифру")
        }
    }

    static func inputID(code: Int, text: String) -> String? {
        if code == kVK_Delete || code == kVK_ForwardDelete { return "erase" }
        guard text.utf8.count == 1, let digit = text.utf8.first, (48...57).contains(digit) else { return nil }
        return "key." + text
    }
}

/// SwiftUI / Canvas fallback. The main Metal path has no overlay controls.
struct LockPanel: View {
    let lock: ArchiveLock

    var body: some View {
        let state = LockPresentation(lock)
        let layout = state.layout
        ZStack {
            Panel.base.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "lock.fill")
                    Text("BUNKER  /  PIN")
                    Spacer()
                    Text(state.counter)
                }
                .terminalLabel(13).foregroundStyle(Panel.base)
                .padding(.horizontal, 15).frame(height: 32).background(Panel.mint)
                Text(state.title).terminalLabel(19, weight: .bold).foregroundStyle(Panel.light)
                    .frame(height: 47)
                    .accessibilityValue(state.status)
                ZStack(alignment: .topLeading) {
                    TerminalSurface(scene: layout.scene, glow: 0.5)
                    ForEach(layout.targets) { target in
                        Button { lock.input(target.id) } label: {
                            Color.clear.frame(width: target.frame.width, height: target.frame.height)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(target.label))
                        .position(x: target.frame.midX, y: target.frame.midY)
                    }
                }
                .frame(width: LockPresentation.size.width, height: LockPresentation.size.height)
                Group {
                    if lock.phase == .locked {
                        Text(state.footer)
                    } else {
                        Button("ESC  ОТМЕНА") { lock.cancel() }.buttonStyle(.plain)
                    }
                }
                .terminalLabel(13).foregroundStyle(Panel.mint).frame(height: 47)
            }
            .frame(width: LockPresentation.size.width).background(Panel.well)
            .overlay { Rectangle().strokeBorder(Panel.rule).allowsHitTesting(false) }
            .terminalGlow(color: Panel.mint.opacity(0.15), radius: 12)
        }
        .background(WindowKeys { event in
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
            guard !event.isARepeat else { return true }
            let code = Int(event.keyCode)
            if code == kVK_Escape { lock.cancel() }
            else if let id = LockPresentation.inputID(code: code, text: event.charactersIgnoringModifiers ?? "") {
                lock.input(id)
            } else { return false }
            return true
        })
    }
}
