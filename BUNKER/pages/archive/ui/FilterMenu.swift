import DialogSearch
import SiloComponents
import SiloInteraction
import SwiftUI

enum FilterMenuKind: String {
    case project, role, period

    init?(_ filter: ArchiveNavigation.Filter) {
        switch filter {
        case .project: self = .project
        case .role: self = .role
        case .period: self = .period
        default: return nil
        }
    }

    var filter: ArchiveNavigation.Filter {
        switch self {
        case .project: .project
        case .role: .role
        case .period: .period
        }
    }

    var title: String {
        switch self {
        case .project: "Проект"
        case .role: "Автор"
        case .period: "Период"
        }
    }

    var symbol: String {
        switch self {
        case .project: "folder"
        case .role: "person"
        case .period: "calendar"
        }
    }

    private static let periods = [0, 7, 30, 90, 365]

    @MainActor func selection(in model: ArchiveModel) -> SiloSelectState {
        switch self {
        case .project:
            let names = model.inventory?.projects ?? []
            let selected = model.request.project.flatMap { names.firstIndex(of: $0) }.map { $0 + 1 }
            return SiloSelectState(options: ["ВСЕ ПРОЕКТЫ"] + names, selected: selected ?? 0)
        case .role:
            let roles = Request.Role.allCases
            let names = roles.map { $0 == .any ? "ВСЕ АВТОРЫ" : Panel.role($0.rawValue).uppercased() }
            return SiloSelectState(options: names, selected: roles.firstIndex(of: model.request.role))
        case .period:
            let names = Self.periods.map { $0 == 0 ? "ВСЁ ВРЕМЯ" : "\($0) ДНЕЙ" }
            return SiloSelectState(options: names, selected: Self.periods.firstIndex(of: model.days) ?? 0)
        }
    }

    @MainActor func apply(_ index: Int, from state: SiloSelectState, to model: ArchiveModel) {
        guard state.options.indices.contains(index) else { return }
        switch self {
        case .project: model.request.project = index == 0 ? nil : state.options[index]
        case .role: model.request.role = Request.Role.allCases[index]
        case .period: model.setPeriod(Self.periods[index])
        }
    }
}

struct FilterAnchor: PreferenceKey {
    static var defaultValue: [FilterMenuKind: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [FilterMenuKind: Anchor<CGRect>],
                       nextValue: () -> [FilterMenuKind: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct FilterMenu: View {
    let kind: FilterMenuKind
    @Binding var state: SiloSelectState
    let layout: SiloSelectLayout
    let accept: (Int) -> Void
    let cancel: () -> Void
    @FocusState private var typing: Bool
    @State private var hovered: Int?
    @State private var offset: CGFloat = 0

    private var counter: String {
        let position = state.highlighted == nil ? 0 : state.cursor + 1
        return String(format: "%02d / %02d", position, state.matches.count)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if kind == .project {
                    Image(systemName: "magnifyingglass").foregroundStyle(Panel.mint)
                    TextField("ПОИСК ПРОЕКТА", text: Binding(get: { state.query }, set: { state.search($0) }))
                        .textFieldStyle(.plain).focusEffectDisabled().focused($typing)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(Panel.light)
                        .accessibilityLabel("Поиск проекта")
                        .accessibilityHint("Стрелками выберите проект, Return применит фильтр")
                        .accessibilityIdentifier("project.query")
                    if !state.query.isEmpty {
                        Button { state.search(""); typing = true } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).focusable(false).accessibilityLabel("Очистить поиск проекта")
                    }
                } else {
                    Image(systemName: kind.symbol).foregroundStyle(Panel.mint)
                    Text(kind.title).terminalLabel(13, weight: .semibold).foregroundStyle(Panel.mint)
                    Spacer()
                    Image(systemName: "arrow.up.arrow.down").font(.system(size: 11)).foregroundStyle(Panel.dim)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: SiloSelectLayout.header)
            .background(Panel.mint.opacity(0.07))
            options
            Color.clear.frame(height: SiloSelectLayout.footer)
                .accessibilityElement().accessibilityLabel(counter)
        }
        .background {
            Instrument(glow: 0.36) {
                SiloSelect(counter: counter, hint: kind == .project ? "ENTER  ВЫБРАТЬ   ESC  НАЗАД" : "ENTER")
            }
        }
        .background(Panel.base)
        .contentShape(Rectangle())
        .beamHighlight(true, duration: 0.45)
        .terminalGlow(color: Panel.mint.opacity(0.2), radius: 5)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, cancel)
        .task {
            guard kind == .project else { return }
            await Task.yield()
            if !Task.isCancelled { typing = true }
        }
    }

    private var options: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(state.matches, id: \.self) { index in
                        row(index).id(index)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in offset = y }
            .overlay(alignment: .trailing) {
                if state.matches.count > layout.pageSize {
                    Canvas { context, size in
                        let total = CGFloat(state.matches.count) * SiloSelectLayout.row
                        let height = max(12, size.height * size.height / total)
                        let y = (size.height - height) * max(0, min(1, offset / (total - size.height)))
                        var stripes = Path()
                        for top in stride(from: CGFloat.zero, to: size.height, by: 5) {
                            stripes.move(to: CGPoint(x: 0, y: top + 4))
                            stripes.addLine(to: CGPoint(x: 5, y: top))
                        }
                        context.stroke(stripes, with: .color(Panel.rule))
                        context.fill(Path(CGRect(x: 0, y: y, width: 5, height: height)), with: .color(Panel.mint))
                    }.frame(width: 5).padding(.trailing, 5).allowsHitTesting(false)
                }
            }
            .overlay {
                if state.matches.isEmpty {
                    Text("ПРОЕКТЫ НЕ НАЙДЕНЫ").terminalLabel().foregroundStyle(Panel.dim)
                }
            }
            .onChange(of: state.highlighted, initial: true) {
                if let index = state.highlighted { reader.scrollTo(index) }
            }
            .onChange(of: state.matches) { _, _ in
                if let index = state.highlighted { reader.scrollTo(index, anchor: .center) }
            }
        }
        .frame(height: CGFloat(layout.pageSize) * SiloSelectLayout.row)
        .padding(.horizontal, 2)
    }

    private func row(_ index: Int) -> some View {
        let selected = state.selected == index
        let active = state.highlighted == index
        return Button { accept(index) } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").opacity(selected ? 1 : 0)
                    .foregroundStyle(Panel.mint).frame(width: 14).accessibilityHidden(true)
                Text(state.options[index]).terminalContent(13).lineLimit(1)
                    .foregroundStyle(active ? Panel.light : selected ? Panel.mint : Panel.body)
                Spacer(minLength: 0)
            }
            .padding(.leading, 10).padding(.trailing, 18)
            .frame(height: SiloSelectLayout.row)
            .background(Panel.mint.opacity(selected ? 0.18 : hovered == index ? 0.12 : active ? 0.08 : 0))
            .overlay(alignment: .leading) { SelectionStripe(active: active) }
            .overlay {
                if active {
                    Canvas { context, size in
                        var corners = Path()
                        for x in [CGFloat(5), size.width - 13] {
                            for y in [CGFloat(3), size.height - 3] {
                                corners.move(to: CGPoint(x: x + (x == 5 ? 6 : -6), y: y))
                                corners.addLine(to: CGPoint(x: x, y: y))
                                corners.addLine(to: CGPoint(x: x, y: y + (y == 3 ? 6 : -6)))
                            }
                        }
                        context.stroke(corners, with: .color(Panel.amber), lineWidth: 1.5)
                    }.allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .onHover { inside in
            if inside { hovered = index } else if hovered == index { hovered = nil }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(active ? "В фокусе" : "")
        .accessibilityIdentifier("\(kind.rawValue).option.\(index)")
    }
}
