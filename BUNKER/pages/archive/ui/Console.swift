import DialogSearch
import SiloComponents
import SiloCore
import SiloSwiftUI
import SwiftUI

struct Masthead: View {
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
        .padding(.leading, 75)
        .frame(height: 48)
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
    let activation: [Filter: UUID]
    let projectOpen: Bool
    let openProjects: () -> Void
    private let periods: [(Int, String)] = [(0, "Всё время"), (7, "7 дней"), (30, "30 дней"), (90, "90 дней"), (365, "365 дней")]

    var body: some View {
        let roles = Request.Role.allCases
        HStack(spacing: 10) {
            ModeStrip(mode: $model.request.mode, cursor: cursor?.mode)
            Button(action: openProjects) {
                HStack(spacing: 8) {
                    Image(systemName: "folder")
                    Text(model.request.project ?? "ВСЕ ПРОЕКТЫ").terminalContent(13).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: projectOpen ? "chevron.up" : "chevron.down").font(.system(size: 10))
                }
                .padding(.horizontal, 11).frame(height: 30)
                .foregroundStyle(model.request.project == nil ? Panel.body : Panel.amber)
                .background(Panel.well)
                .overlay { Rectangle().strokeBorder(model.request.project == nil ? Panel.rule : Panel.amber) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false)
            .accessibilityLabel("Проект").accessibilityValue(model.request.project ?? "Все проекты")
            .accessibilityIdentifier("project.open")
            .terminalFocus(cursor == .project || projectOpen)
            .anchorPreference(key: ProjectAnchor.self, value: .bounds) { $0 }
            dropdown(.role, label: "Автор", symbol: "person",
                     options: roles.map { $0 == .any ? "ВСЕ АВТОРЫ" : Panel.role($0.rawValue).uppercased() },
                     selection: roles.firstIndex(of: model.request.role) ?? 0) { model.request.role = roles[$0] }
                .frame(width: 162)
                .help("Искать в сообщениях автора или в заголовках. Применяется при вводе запроса.")
            dropdown(.period, label: "Период", symbol: "calendar", options: periods.map { $0.1.uppercased() },
                     selection: periods.firstIndex { $0.0 == model.days } ?? 0) { model.setPeriod(periods[$0].0) }
                .frame(width: 150)
            Tool(symbol: "line.3.horizontal.decrease.circle", label: "Сбросить фильтры") {
                model.resetFilters()
            }
            .disabled(!model.request.hasFilters)
            .opacity(model.request.hasFilters ? 1 : 0.38)
            .terminalFocus(cursor == .reset)
        }
    }

    private func dropdown(_ key: Filter, label: String, symbol: String, options: [String], selection: Int,
                          select: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12))
            Text(options[selection]).terminalContent(13).lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.system(size: 10))
        }
        .padding(.horizontal, 11)
        .frame(height: 30)
        .foregroundStyle(selection != 0 ? Panel.amber : Panel.body)
        .background(Panel.well)
        .accessibilityHidden(true)
        .overlay {
            Rectangle().strokeBorder(selection != 0 ? Panel.amber : Panel.rule)
            OptionMenu(label: label, options: options, selection: selection,
                       activation: activation[key], select: select)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .terminalFocus(cursor == key)
    }
}
