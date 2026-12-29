import Carbon.HIToolbox
import SiloComponents
import SwiftUI

struct LockPanel: View {
    let lock: ArchiveLock

    private var title: String {
        switch lock.phase {
        case .setup: "ЗАДАЙТЕ PIN"
        case .confirm: "ПОВТОРИТЕ PIN"
        case .locked: "АРХИВ ЗАБЛОКИРОВАН"
        case .unavailable: "БЛОКИРОВКА НЕДОСТУПНА"
        case .open: ""
        }
    }

    var body: some View {
        let layout = SiloLayout(size: CGSize(width: 384, height: 321)) {
            SiloPINPanel(filled: lock.count, prompt: lock.error ?? "ВВЕДИТЕ ШЕСТЬ ЦИФР",
                         rejected: lock.error != nil, clearTitle: "СБРОС", deleteTitle: "‹ УДАЛ.",
                         deleteLabel: "Удалить цифру")
        }
        ZStack {
            Panel.base.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "lock.fill")
                    Text("BUNKER  /  PIN")
                    Spacer()
                    Text("0\(lock.count) / 06")
                }
                .terminalLabel(13).foregroundStyle(Panel.base)
                .padding(.horizontal, 15).frame(height: 32).background(Panel.mint)
                Text(title).terminalLabel(19, weight: .bold).foregroundStyle(Panel.light)
                    .frame(height: 47)
                    .accessibilityValue("\(lock.count) из 6. " + (lock.error ?? "Введите PIN"))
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
                .frame(width: 384, height: 321)
                .disabled(lock.phase == .unavailable)
                Group {
                    if lock.phase == .locked {
                        Text("ЦИФРЫ 0–9    ⌫ УДАЛИТЬ")
                    } else {
                        Button("ESC  ОТМЕНА") { lock.cancel() }.buttonStyle(.plain)
                    }
                }
                .terminalLabel(13).foregroundStyle(Panel.mint).frame(height: 47)
            }
            .frame(width: 384).background(Panel.well)
            .overlay { Rectangle().strokeBorder(Panel.rule).allowsHitTesting(false) }
            .terminalGlow(color: Panel.mint.opacity(0.15), radius: 12)
        }
        .background(WindowKeys { event in
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
            guard !event.isARepeat else { return true }
            switch Int(event.keyCode) {
            case kVK_Escape: lock.cancel()
            case kVK_Delete, kVK_ForwardDelete: lock.input("erase")
            default:
                guard let text = event.charactersIgnoringModifiers, text.utf8.count == 1,
                      let digit = text.utf8.first, (48...57).contains(digit) else { return false }
                lock.input("key." + text)
            }
            return true
        })
    }
}
