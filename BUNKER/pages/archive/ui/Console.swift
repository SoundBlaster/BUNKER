import DialogSearch
import SiloComponents
import SiloCore
import SiloSwiftUI
import SwiftUI

struct Masthead: View {
    @State private var fullScreen = false
    let inventory: Inventory?
    let choose: () -> Void
    let reload: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Instrument(glow: 0.56) {
                SiloHStack(spacing: 10) {
                    SiloPanel(border: nil) {
                        for i in 0..<5 {
                            let offset = i == 1 || i == 3 ? 7.0 : 0
                            SiloShape(.fill(CGRect(x: offset, y: Double(i) * 5 + 2, width: i == 2 ? 23 : 17, height: 3)))
                        }
                    }.frame(width: 25, height: 26)
                    SiloText("BUNKER", size: 21, ink: .highlight, font: .terminal).frame(width: 82)
                }
            }
            .frame(width: 121, height: 34)
            .accessibilityElement()
            .accessibilityLabel("BUNKER")
            Text("/").terminalLabel(14).foregroundStyle(Panel.mint.opacity(0.55))
            Text("АРХИВ ДИАЛОГОВ").terminalLabel(14, weight: .semibold).tracking(1.5).foregroundStyle(Panel.mint)
            Spacer()
            if let inventory {
                HStack(spacing: 13) {
                    Text("ДИАЛОГИ  ") + Text(Panel.count(inventory.recent.count)).foregroundColor(Panel.light)
                    Text("ПРОЕКТЫ  ") + Text(Panel.count(inventory.projects.count)).foregroundColor(Panel.light)
                }
                .terminalLabel()
                .foregroundStyle(Panel.dim)
                Divider().frame(height: 18)
            }
            SettingsLink { Image(systemName: "gearshape").frame(width: 31, height: 28) }
                .buttonStyle(.plain).foregroundStyle(Panel.mint)
                .accessibilityLabel("Эффекты дисплея").help("Эффекты дисплея (⌘,)")
            Tool(symbol: "folder", label: "Выбрать архив", action: choose)
                .keyboardShortcut("o")
            Tool(symbol: "arrow.clockwise", label: "Обновить архив", action: reload)
                .keyboardShortcut("r")
        }
        .padding(.leading, fullScreen ? 0 : 75)
        .background { WindowPresentation(fullScreen: $fullScreen) }
        .frame(height: 48)
    }
}

/// Follow the hosting window, including restoration directly into full screen.
private struct WindowPresentation: NSViewRepresentable {
    @Binding var fullScreen: Bool

    func makeNSView(context: Context) -> ObserverView { ObserverView() }

    func updateNSView(_ view: ObserverView, context: Context) {
        view.report = { fullScreen = $0 }
    }

    final class ObserverView: NSView {
        var report: ((Bool) -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self, name: NSWindow.didEnterFullScreenNotification, object: nil)
            center.removeObserver(self, name: NSWindow.didExitFullScreenNotification, object: nil)
            guard let window else { return }
            for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
                center.addObserver(self, selector: #selector(refresh), name: name, object: window)
            }
            // Attaching a view can happen during a SwiftUI update.
            Task { @MainActor [weak self] in self?.refresh() }
        }

        @objc private func refresh() {
            guard let window else { return }
            report?(window.styleMask.contains(.fullScreen))
        }
    }
}

struct ModeStrip: View {
    @Binding var mode: Request.Mode
    let cursor: Request.Mode?
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var focus: String?
    @State private var pressed: String?
    @State private var lastActivation: Request.Mode?
    private let modes: [(Request.Mode, String)] = [(.exact, "ТОЧНЫЙ"), (.semantic, "ПО СМЫСЛУ"), (.hybrid, "ГИБРИДНЫЙ")]

    var body: some View {
        GeometryReader { proxy in
            let layout = SiloLayout(size: proxy.size) {
                SiloHStack(spacing: 4) {
                    for (key, label) in modes {
                        TerminalButton(title: label, id: key.rawValue, label: mode == key ? label + ", выбран" : label,
                                       filled: key == mode, size: 13).frame(height: 30)
                    }
                }
            }
            ZStack {
                TerminalSurface(scene: layout.scene(focusedOn: cursor?.rawValue ?? focus, pressed: pressed),
                                glow: 0.25, linesEnabled: contrast != .increased)
                SiloInteractionLayer(targets: layout.targets, focus: $focus, identifierPrefix: "mode.") { event in
                    switch event {
                    case .activate(let id):
                        if let next = Request.Mode(rawValue: id) { mode = next }
                    case .pressChanged(let id): pressed = id
                    default: break
                    }
                }
                .focusEffectDisabled()
                if cursor == nil, focus == nil, let lastActivation,
                   let target = layout.targets.first(where: { $0.id == lastActivation.rawValue }) {
                    Color.clear.frame(width: target.frame.width, height: target.frame.height)
                        .beamHighlight(true, color: Panel.amber, duration: 0.4).id(lastActivation)
                        .position(x: target.frame.midX, y: target.frame.midY)
                        .allowsHitTesting(false)
                }
                if let id = cursor?.rawValue ?? focus, let target = layout.targets.first(where: { $0.id == id }) {
                    Rectangle().strokeBorder(Panel.amber, lineWidth: 2)
                        .frame(width: target.frame.width, height: target.frame.height)
                        .beamHighlight(true, color: Panel.amber, duration: 0.4).id(id)
                        .position(x: target.frame.midX, y: target.frame.midY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: 297, height: 30)
        .onChange(of: mode) { lastActivation = cursor == nil && focus == nil ? mode : nil }
        .onChange(of: cursor) { lastActivation = nil }
        .onChange(of: focus) { lastActivation = nil }
    }
}

struct FilterBar: View {
    typealias Filter = ArchiveNavigation.Filter
    @Bindable var model: ArchiveModel
    let cursor: Filter?
    let opened: FilterMenuKind?
    let open: (FilterMenuKind) -> Void

    var body: some View {
        HStack(spacing: 10) {
            ModeStrip(mode: $model.request.mode, cursor: cursor?.mode)
            dropdown(.project)
            dropdown(.role)
                .frame(width: 162)
                .help("Искать в сообщениях автора или в заголовках. Применяется при вводе запроса.")
            dropdown(.period).frame(width: 150)
            Tool(symbol: "line.3.horizontal.decrease.circle", label: "Сбросить фильтры") {
                model.resetFilters()
            }
            .disabled(!model.request.hasFilters)
            .opacity(model.request.hasFilters ? 1 : 0.38)
            .terminalFocus(cursor == .reset)
        }
    }

    private func dropdown(_ kind: FilterMenuKind) -> some View {
        let state = kind.selection(in: model)
        let selected = state.selected ?? 0
        let title = state.options[selected]
        return Button { open(kind) } label: {
            HStack(spacing: 8) {
                Image(systemName: kind.symbol).font(.system(size: 12))
                Text(title).terminalContent(13).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: opened == kind ? "chevron.up" : "chevron.down").font(.system(size: 10))
            }
            .padding(.horizontal, 11).frame(height: 30)
            .foregroundStyle(selected == 0 ? Panel.body : Panel.amber)
            .background(Panel.well)
            .overlay { Rectangle().strokeBorder(selected == 0 ? Panel.rule : Panel.amber) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityLabel(kind.title).accessibilityValue(title)
        .accessibilityIdentifier("\(kind.rawValue).open")
        .terminalFocus(cursor == kind.filter || opened == kind)
        .anchorPreference(key: FilterAnchor.self, value: .bounds) { [kind: $0] }
    }
}
