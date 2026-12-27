import DialogSearch
import SwiftUI

struct ReadingCommand: Equatable {
    enum Action: Equatable {
        case line(Int), page(Int), edge(Int), match(Int), message(Int)
        case inspect(Transcript.Location)
    }
    let id = UUID()
    let action: Action
}

struct Reader: View {
    private struct Viewport: Equatable {
        var top: CGFloat = 0
        var height: CGFloat = 0
        var bottom: CGFloat = 0

        func offset(for action: ReadingCommand.Action) -> CGFloat? {
            let delta: CGFloat
            switch action {
            case .line(let direction): delta = CGFloat(direction) * 26
            case .page(let direction): delta = CGFloat(direction) * max(26, height - 44)
            default: return nil
            }
            return min(bottom, max(0, top + delta))
        }
    }
    let hit: Hit
    let transcript: Transcript
    let plan: ReadingPlan
    let term: String
    let command: ReadingCommand?
    let inspecting: Bool
    let compact: Bool
    let toggleInspector: () -> Void
    let focusReader: () -> Void
    let onMessage: (Int) -> Void
    @State private var current: Int?
    @State private var selectedMessage: Int?
    @State private var visited: Transcript.Location?
    @State private var refine: UUID?
    @State private var previewOrigin: CGFloat?
    @State private var firstVisible = 0
    @State private var position = ScrollPosition()
    @State private var viewport = Viewport()
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                SectionBar(title: "ПЕРЕПИСКА", value: "\(Panel.count(transcript.messages.count)) СООБЩ.")
                Button(action: toggleInspector) {
                    HStack(spacing: 7) {
                        Image(systemName: "sidebar.trailing").font(.system(size: 14))
                        Text(inspecting ? "⌘I" : "Инспектор ⌘I").terminalLabel()
                    }
                    .foregroundStyle(inspecting ? Panel.mint : Panel.blue)
                    .padding(.horizontal, 9)
                    .frame(height: 32)
                    .background(Panel.mint.opacity(inspecting ? 0.22 : 0.115))
                    .overlay(alignment: .bottom) { Panel.rule.frame(height: 1) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help("Показать или скрыть инспектор (⌘I)")
                .accessibilityIdentifier("inspector.toggle")
                .accessibilityLabel(inspecting ? "Скрыть инспектор" : "Показать инспектор")
            }
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    MarkedText(text: transcript.title, term: term)
                        .terminalContent(20, weight: .semibold)
                        .foregroundStyle(Panel.light)
                        .shadow(color: Panel.blue.opacity(0.32), radius: 4)
                        .lineLimit(2)
                        .textSelection(.enabled)
                    HStack(spacing: 10) {
                        if !compact, let project = hit.project {
                            Text(project).foregroundStyle(Panel.blue).lineLimit(1)
                            Text("/").foregroundStyle(Panel.rule)
                        }
                        Text(Panel.date(hit.updated)).foregroundStyle(Panel.dim)
                        if let role = hit.role, role != "title" {
                            Text("· " + Panel.role(role).uppercased()).foregroundStyle(Panel.amber)
                        }
                    }.terminalContent(12)
                }
                Spacer(minLength: 0)
                Button { openURL(hit.source) } label: {
                    HStack {
                        Image(systemName: "arrow.up.right")
                        if !compact { Text("В ChatGPT").terminalLabel(13, weight: .semibold) }
                    }
                    .foregroundStyle(Panel.mint)
                    .fixedSize()
                    .padding(.horizontal, 11).frame(height: 29)
                    .overlay { Rectangle().strokeBorder(Panel.mint.opacity(0.64)) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("В ChatGPT")
                .help("Открыть оригинал диалога в браузере")
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityIdentifier("source")
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 14)
            .simultaneousGesture(TapGesture().onEnded { focusReader() })
            Panel.rule.frame(height: 1)
            ScrollViewReader { proxy in
                if !term.isEmpty || selectedMessage != nil {
                    HStack(spacing: 4) {
                        Text(positionLabel).terminalLabel()
                        Spacer()
                        Tool(symbol: "arrow.up.to.line", label: "В начало") {
                            clearVisit()
                            current = nil
                            selectedMessage = nil
                            proxy.scrollTo(0, anchor: .top)
                        }
                        Tool(symbol: "chevron.up", label: "Предыдущий фрагмент") { jump(-1, proxy) }
                            .keyboardShortcut("g", modifiers: [.command, .shift])
                            .disabled(plan.matches.isEmpty)
                        Tool(symbol: "chevron.down", label: "Следующий фрагмент") { jump(1, proxy) }
                            .keyboardShortcut("g")
                            .disabled(plan.matches.isEmpty)
                    }
                    .foregroundStyle(Panel.amber)
                    .padding(.leading, 17).padding(.trailing, 8)
                    .frame(height: 32)
                    .background(Panel.amber.opacity(0.052))
                }
                if plan.blocks.isEmpty {
                    Notice(title: "В диалоге нет сообщений", detail: "В архиве сохранён только заголовок.")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(plan.blocks) { block in
                                message(block, proxy: proxy).id(block.id)
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.bottom, 18)
                    }
                    .scrollPosition($position)
                    .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.1) { ids in
                        if let first = ids.min() { firstVisible = first }
                    }
                    .onScrollPhaseChange { _, phase in
                        if phase == .interacting {
                            clearVisit()
                            selectedMessage = nil
                        }
                    }
                    .onScrollGeometryChange(for: Viewport.self) { geometry in
                        Viewport(top: geometry.visibleRect.minY, height: geometry.visibleRect.height,
                                 bottom: max(0, geometry.contentSize.height - geometry.visibleRect.height))
                    } action: { _, value in viewport = value }
                    .onChange(of: command) {
                        guard let command else { return }
                        clearVisit()
                        switch command.action {
                        case .inspect(let location): reveal(location, proxy)
                        case .match(let direction): jump(direction, proxy)
                        case .message(let direction): stepMessage(direction, proxy)
                        case .edge(let direction):
                            current = nil
                            selectedMessage = nil
                            position.scrollTo(edge: direction < 0 ? .top : .bottom)
                        case .line, .page:
                            selectedMessage = nil
                            if let y = viewport.offset(for: command.action) { position.scrollTo(y: y) }
                        }
                    }
                    .onChange(of: inspecting) {
                        if inspecting {
                            previewOrigin = viewport.top
                        } else if let previewOrigin {
                            position.scrollTo(y: previewOrigin)
                            self.previewOrigin = nil
                        } else if let visited {
                            reveal(visited, proxy)
                        }
                    }
                    .onChange(of: visibleMessage) {
                        if let visibleMessage { onMessage(visibleMessage) }
                    }
                    .accessibilityIdentifier("reader")
                    .onAppear {
                        if let anchor = plan.anchor {
                            firstVisible = anchor
                            current = plan.matches.firstIndex(of: anchor)
                            proxy.scrollTo(anchor, anchor: .top)
                        }
                    }
                }
            }
            .simultaneousGesture(TapGesture().onEnded { focusReader() })
        }
        .background(Panel.well.opacity(0.36))
        .overlay { Rectangle().strokeBorder(Panel.rule).allowsHitTesting(false) }
    }

    private var visibleMessage: Int? {
        if let selectedMessage { return selectedMessage }
        return plan.blocks.indices.contains(firstVisible) ? plan.blocks[firstVisible].index : nil
    }

    private var positionLabel: String {
        if let selectedMessage { return "Сообщение \(selectedMessage + 1) / \(transcript.messages.count)" }
        if let current { return "Фрагмент \(current + 1) / \(plan.matches.count)" }
        if hit.messageIndex != nil, plan.anchor == nil { return "Ветка переписки изменилась" }
        return hit.role == "title" ? "Совпадение в заголовке" : "Начало диалога"
    }

    private func clearVisit() {
        visited = nil
        previewOrigin = nil
        refine = nil
    }

    private func reveal(_ location: Transcript.Location, _ proxy: ScrollViewProxy) {
        guard let block = plan.block(for: location) else { return }
        selectedMessage = location.message
        visited = location
        refine = location.range == nil ? nil : UUID()
        proxy.scrollTo(block.id, anchor: location.range == nil ? .top : .center)
        onMessage(location.message)
    }

    private func stepMessage(_ direction: Int, _ proxy: ScrollViewProxy) {
        guard let from = visibleMessage else { return }
        let target = min(transcript.messages.count - 1, max(0, from + direction))
        guard let block = plan.blocks.first(where: { $0.index == target }) else { return }
        selectedMessage = target
        proxy.scrollTo(block.id, anchor: .top)
    }

    private func jump(_ direction: Int, _ proxy: ScrollViewProxy) {
        let count = plan.matches.count
        guard count > 0 else { return }
        clearVisit()
        let index = ((current ?? (direction == 1 ? -1 : 0)) + direction + count) % count
        current = index
        selectedMessage = nil
        proxy.scrollTo(plan.matches[index], anchor: .top)
    }

    private func message(_ block: ReadingPlan.Block, proxy: ScrollViewProxy) -> some View {
        let message = transcript.messages[block.index]
        let color = message.role == "user" ? Panel.mint : Panel.blue
        let match = current.map { plan.matches.indices.contains($0) && plan.matches[$0] == block.id } ?? false
        let active = selectedMessage.map { block.index == $0 } ?? match
        return VStack(alignment: .leading, spacing: 0) {
            if block.first {
                HStack(spacing: 9) {
                    Text(String(format: "%03d", block.index + 1)).terminalLabel().foregroundStyle(Panel.dim)
                    Text(Panel.role(message.role))
                        .terminalLabel(weight: .bold)
                        .foregroundStyle(color).shadow(color: color.opacity(0.4), radius: 4)
                    color.opacity(0.31).frame(height: 1)
                    if let time = message.createTime {
                        let format: Date.FormatStyle = compact
                            ? .dateTime.day().month(.twoDigits).year(.twoDigits).hour().minute()
                            : .dateTime.day().month(.abbreviated).year().hour().minute()
                        Text(Date(timeIntervalSince1970: time).formatted(format.locale(Locale(identifier: "ru_RU"))))
                            .terminalLabel().foregroundStyle(Panel.dim)
                            .fixedSize()
                    }
                }
                .padding(.top, 17).padding(.bottom, 9)
            }
            text(block, content: message.content)
                .terminalContent(16, weight: .regular)
                .foregroundStyle(message.role == "user" ? Panel.light : Panel.body)
                .lineSpacing(4)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 5)
        }
        .padding(.horizontal, 18)
        .padding(.trailing, 6)
        .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
            if let refine, visited?.message == block.index,
               let target = visited?.range, block.sourceRange.contains(target.lowerBound),
               let layout = layouts.first(where: { $0.layout.contains(where: Self.hasTarget) }),
               let line = layout.layout.first(where: Self.hasTarget) {
                GeometryReader { geometry in
                    let y = geometry[layout.origin].y + line.typographicBounds.rect.midY
                    Color.clear.task(id: refine) {
                        guard self.refine == refine else { return }
                        self.refine = nil
                        // A block may be taller than the viewport. Place the actual
                        // matched line in view, even after a width change.
                        let excess = geometry.size.height - viewport.height
                        if excess > 0, viewport.height > 0 {
                            let fraction = min(1, max(0, (y - viewport.height / 2) / excess))
                            proxy.scrollTo(block.id, anchor: UnitPoint(x: 0.5, y: fraction))
                        }
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .background(Panel.amber.opacity(active ? 0.04 : 0))
        .overlay(alignment: .leading) {
            if active { Panel.amber.frame(width: 2) }
        }
    }

    private struct Target: TextAttribute {}

    private static func hasTarget(_ line: Text.Layout.Line) -> Bool {
        line.contains { $0[Target.self] != nil }
    }

    private func text(_ block: ReadingPlan.Block, content: String) -> Text {
        guard let visited, visited.message == block.index, let range = visited.range,
              block.sourceRange.overlaps(range) else {
            return Text(MarkedText.mark(block.text, term: term))
        }
        let part = range.clamped(to: block.sourceRange)
        let before = String(content[block.sourceRange.lowerBound..<part.lowerBound])
        let after = String(content[part.upperBound..<block.sourceRange.upperBound])
        var highlight = AttributedString(content[part])
        highlight.foregroundColor = Panel.base
        highlight.backgroundColor = Panel.mint
        return Text(MarkedText.mark(before, term: term))
            + Text(highlight).customAttribute(Target())
            + Text(MarkedText.mark(after, term: term))
    }
}
