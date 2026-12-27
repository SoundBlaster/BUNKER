import DialogSearch
import SiloCanvas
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
                    SiloText("SILOSEARCH", size: 21, ink: .highlight, font: .terminal).frame(width: 132)
                }
            }
            .frame(width: 171, height: 34)
            .accessibilityElement()
            .accessibilityLabel("SiloSearch")
            Text("/").foregroundStyle(Panel.mint.opacity(0.55))
            Text("АРХИВ ДИАЛОГОВ").font(Panel.label).tracking(1.5).foregroundStyle(Panel.mint)
            Spacer()
            if let inventory {
                HStack(spacing: 13) {
                    Text("ДИАЛОГИ  ") + Text(Panel.count(inventory.recent.count)).foregroundColor(Panel.light)
                    Text("ПРОЕКТЫ  ") + Text(Panel.count(inventory.projects.count)).foregroundColor(Panel.light)
                }
                .font(Panel.mono)
                .foregroundStyle(Panel.dim)
                Divider().frame(height: 18)
            }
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
    @FocusState private var focus: String?
    @State private var pressed: String?
    private let modes: [(Request.Mode, String)] = [(.exact, "ТОЧНЫЙ"), (.semantic, "ПО СМЫСЛУ"), (.hybrid, "ГИБРИДНЫЙ")]

    var body: some View {
        GeometryReader { proxy in
            let layout = SiloLayout(size: proxy.size) {
                SiloHStack(spacing: 4) {
                    for (key, label) in modes {
                        SiloButton(label, id: key.rawValue, label: mode == key ? label + ", выбран" : label,
                                   style: key == mode ? .filled : .outline, size: 13).frame(height: 30)
                    }
                }
            }
            ZStack {
                SiloSurface(scene: layout.scene(focusedOn: focus, pressed: pressed),
                            glow: 0.25, lines: .init(strength: 0.47))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                SiloInteractionLayer(targets: layout.targets, focus: $focus, identifierPrefix: "mode.") { event in
                    switch event {
                    case .activate(let id):
                        if let next = Request.Mode(rawValue: id) { mode = next }
                    case .pressChanged(let id): pressed = id
                    default: break
                    }
                }
                .focusEffectDisabled()
            }
        }
        .frame(width: 297, height: 30)
    }
}

struct FilterBar: View {
    @Bindable var model: ArchiveModel
    private let periods: [(Int, String)] = [(0, "Всё время"), (7, "7 дней"), (30, "30 дней"), (90, "90 дней"), (365, "365 дней")]

    var body: some View {
        HStack(spacing: 10) {
            ModeStrip(mode: $model.request.mode)
            dropdown(symbol: "folder", label: model.request.project ?? "Все проекты", active: model.request.project != nil) {
                Button("Все проекты") { model.request.project = nil }
                Divider()
                ForEach(model.inventory?.projects ?? [], id: \.self) { title in
                    Button(title) { model.request.project = title }
                }
            }
            dropdown(symbol: "person", label: model.request.role == .any ? "Все авторы" : Panel.role(model.request.role.rawValue),
                     active: model.request.role != .any) {
                ForEach(Request.Role.allCases, id: \.self) { role in
                    Button(role == .any ? "Все авторы" : Panel.role(role.rawValue)) { model.request.role = role }
                }
            }
            .frame(width: 162)
            .help("Искать в сообщениях автора или в заголовках. Применяется при вводе запроса.")
            dropdown(symbol: "calendar", label: periods.first { $0.0 == model.days }?.1 ?? "Всё время", active: model.days != 0) {
                ForEach(periods, id: \.0) { n, title in
                    Button(title) { model.setPeriod(n) }
                }
            }
            .frame(width: 150)
            Tool(symbol: "line.3.horizontal.decrease.circle", label: "Сбросить фильтры") {
                model.resetFilters()
            }
            .disabled(!model.request.hasFilters)
            .opacity(model.request.hasFilters ? 1 : 0.38)
        }
    }

    private func dropdown<Content: View>(symbol: String, label: String, active: Bool, @ViewBuilder items: () -> Content) -> some View {
        Menu(content: items) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 12))
                Text(label).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 10))
            }
            .padding(.horizontal, 11)
            .frame(height: 30)
            .foregroundStyle(active ? Panel.amber : Panel.body)
            .background(Panel.well)
            .overlay { Rectangle().strokeBorder(active ? Panel.amber : Panel.rule) }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(label)
    }
}
