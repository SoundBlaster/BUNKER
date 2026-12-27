import DialogSearch
import SwiftUI

struct ReadingCommand: Equatable {
    enum Action: Equatable { case line(Int), page(Int), edge(Int), match(Int), message(Int) }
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
    @State private var current: Int?
    @State private var selectedMessage: Int?
    @State private var firstVisible = 0
    @State private var position = ScrollPosition()
    @State private var viewport = Viewport()
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            SectionBar(title: "ПЕРЕПИСКА", value: "\(Panel.count(transcript.messages.count)) СООБЩ.")
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    MarkedText(text: transcript.title, term: term)
                        .font(.system(size: 23, weight: .semibold).width(.condensed))
                        .foregroundStyle(Panel.light)
                        .shadow(color: Panel.blue.opacity(0.32), radius: 4)
                        .lineLimit(2)
                        .textSelection(.enabled)
                    HStack(spacing: 10) {
                        if let project = hit.project {
                            Text(project).foregroundStyle(Panel.blue).lineLimit(1)
                            Text("/").foregroundStyle(Panel.rule)
                        }
                        Text(Panel.date(hit.updated)).foregroundStyle(Panel.dim)
                        if let role = hit.role, role != "title" {
                            Text("· " + Panel.role(role)).foregroundStyle(Panel.amber)
                        }
                    }.font(Panel.mono)
                }
                Spacer(minLength: 0)
                Button { openURL(hit.source) } label: {
                    Label("В ChatGPT", systemImage: "arrow.up.right")
                        .font(Panel.label).foregroundStyle(Panel.mint)
                        .padding(.horizontal, 11).frame(height: 29)
                        .overlay { Rectangle().strokeBorder(Panel.mint.opacity(0.64)) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Открыть оригинал диалога в браузере")
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityIdentifier("source")
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 14)
            Panel.rule.frame(height: 1)
            ScrollViewReader { proxy in
                if !term.isEmpty || selectedMessage != nil {
                    HStack(spacing: 4) {
                        if let selectedMessage {
                            Text("Сообщение \(selectedMessage + 1) / \(transcript.messages.count)")
                        } else if hit.messageIndex != nil, plan.anchor == nil, current == nil {
                            Text("Ветка переписки изменилась").foregroundStyle(Panel.amber)
                        } else if hit.role == "title" && current == nil {
                            Text("Совпадение в заголовке")
                        } else if let current {
                            Text("Фрагмент \(current + 1) / \(plan.matches.count)")
                        } else {
                            Text("Начало диалога")
                        }
                        Spacer()
                        Tool(symbol: "arrow.up.to.line", label: "В начало") {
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
                    .font(Panel.mono).foregroundStyle(Panel.amber)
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
                                message(block).id(block.id)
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
                        if phase == .interacting { selectedMessage = nil }
                    }
                    .onScrollGeometryChange(for: Viewport.self) { geometry in
                        Viewport(top: geometry.visibleRect.minY, height: geometry.visibleRect.height,
                                 bottom: max(0, geometry.contentSize.height - geometry.visibleRect.height))
                    } action: { _, value in viewport = value }
                    .onChange(of: command) {
                        guard let command else { return }
                        switch command.action {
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
                    .accessibilityIdentifier("reader")
                    .onAppear {
                        if let anchor = plan.anchor {
                            current = plan.matches.firstIndex(of: anchor)
                            proxy.scrollTo(anchor, anchor: .top)
                        }
                    }
                }
            }
        }
        .background(Panel.well.opacity(0.36))
        .overlay { Rectangle().strokeBorder(Panel.rule).allowsHitTesting(false) }
    }

    private func stepMessage(_ direction: Int, _ proxy: ScrollViewProxy) {
        guard plan.blocks.indices.contains(firstVisible) else { return }
        let from = selectedMessage ?? plan.blocks[firstVisible].index
        let target = min(transcript.messages.count - 1, max(0, from + direction))
        guard let block = plan.blocks.first(where: { $0.index == target }) else { return }
        selectedMessage = target
        proxy.scrollTo(block.id, anchor: .top)
    }

    private func jump(_ direction: Int, _ proxy: ScrollViewProxy) {
        let count = plan.matches.count
        guard count > 0 else { return }
        let index = ((current ?? (direction == 1 ? -1 : 0)) + direction + count) % count
        current = index
        selectedMessage = nil
        proxy.scrollTo(plan.matches[index], anchor: .top)
    }

    private func message(_ block: ReadingPlan.Block) -> some View {
        let message = transcript.messages[block.index]
        let color = message.role == "user" ? Panel.mint : Panel.blue
        let match = current.map { plan.matches.indices.contains($0) && plan.matches[$0] == block.id } ?? false
        let active = selectedMessage.map { block.index == $0 } ?? match
        return VStack(alignment: .leading, spacing: 0) {
            if block.first {
                HStack(spacing: 9) {
                    Text(String(format: "%03d", block.index + 1)).font(Panel.mono).foregroundStyle(Panel.dim)
                    Text(Panel.role(message.role).uppercased())
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(color).shadow(color: color.opacity(0.4), radius: 4)
                    color.opacity(0.31).frame(height: 1)
                    if let time = message.createTime {
                        Text(Date(timeIntervalSince1970: time).formatted(.dateTime.day().month(.abbreviated)
                            .year().hour().minute().locale(Locale(identifier: "ru_RU"))))
                            .font(Panel.mono).foregroundStyle(Panel.dim)
                    }
                }
                .padding(.top, 17).padding(.bottom, 9)
            }
            MarkedText(text: block.text, term: term)
                .font(.system(size: 16))
                .foregroundStyle(message.role == "user" ? Panel.light : Panel.body)
                .lineSpacing(4)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 5)
        }
        .padding(.horizontal, 18)
        .padding(.trailing, 6)
        .background(Panel.amber.opacity(active ? 0.04 : 0))
        .overlay(alignment: .leading) {
            if active { Panel.amber.frame(width: 2) }
        }
    }
}
