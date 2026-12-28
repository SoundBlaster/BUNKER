import AppKit
import DialogSearch
import SwiftUI

struct Inspector<Focus: Hashable>: View {
    @Bindable var state: ConversationInspector
    let focus: FocusState<Focus?>.Binding
    let pane: Focus
    let paneFocused: Bool
    let close: () -> Void
    let visit: (Transcript.Location) -> Void

    @State private var receipt: Receipt?
    private struct Receipt: Equatable {
        let id = UUID()
        let success: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                SectionBar(title: "ИНСПЕКТОР", value: "#\(state.hit.id.uuidString.suffix(8))")
                    .help("ID беседы  \(state.hit.id.uuidString.lowercased())")
                Tool(symbol: "xmark", label: "Закрыть инспектор (Esc)", action: close)
                    .accessibilityIdentifier("inspector.close")
                    .frame(width: 34, height: 32)
                    .background(Panel.mint.opacity(0.115))
                    .overlay(alignment: .bottom) { Panel.rule.frame(height: 1) }
            }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Проект").terminalLabel().foregroundStyle(Panel.dim)
                    Text(state.hit.project ?? "БЕЗ ПРОЕКТА").terminalContent(13)
                        .foregroundStyle(Panel.blue).lineLimit(1)
                        .help(state.hit.project ?? "Без проекта")
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Обновлён").terminalLabel().foregroundStyle(Panel.dim)
                    Text(Panel.date(state.hit.updated)).terminalLabel(13).foregroundStyle(Panel.light)
                }
                .fixedSize()
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            searchBar
            navigation
            Panel.rule.frame(height: 1)
            list
            Panel.rule.frame(height: 1)
            copyButton
        }
        .background(Panel.well.opacity(0.50))
        .task(id: state.term) {
            if let target = await state.search() { visit(target) }
        }
        .onChange(of: state.selection) { receipt = nil }
        .task(id: receipt?.id) {
            guard receipt != nil else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { receipt = nil }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 14))
                .foregroundStyle(focus.wrappedValue == pane ? Panel.mint : Panel.blue)
            TextField("В ЭТОЙ БЕСЕДЕ", text: $state.query)
                .terminalContent(15)
                .foregroundStyle(Panel.light)
                .textFieldStyle(.plain)
                .focusEffectDisabled()
                .focused(focus, equals: pane)
                .onSubmit { if let target = state.visit() { visit(target) } }
                .accessibilityLabel("Искать в этой беседе")
                .accessibilityIdentifier("inspector.query")
            if state.query.isEmpty {
                Text("⇧⌘F").terminalLabel().foregroundStyle(Panel.dim)
            } else {
                Tool(symbol: "xmark", label: "Очистить поиск в беседе") {
                    state.query = ""
                    focus.wrappedValue = pane
                }
                .accessibilityIdentifier("inspector.clear")
            }
        }
        .padding(.leading, 10).padding(.trailing, 5)
        .frame(height: 36)
        .background(Panel.base)
        .beamHighlight(focus.wrappedValue == pane)
        .overlay { Rectangle().strokeBorder(focus.wrappedValue == pane ? Panel.mint : Panel.blue.opacity(0.64)) }
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = pane }
        .padding(.horizontal, 12)
    }

    private var navigation: some View {
        HStack(spacing: 4) {
            ViewThatFits(in: .horizontal) {
                Text(state.term.isEmpty ? "Сообщения" : "Совпадения").fixedSize()
                Text(state.term.isEmpty ? "Сообщ." : "Совп.").fixedSize()
            }
            .terminalLabel().foregroundStyle(Panel.dim)
            Spacer(minLength: 0)
            Text(verbatim: state.searching ? "…" : state.count == 0 ? "0" : "\(state.cursor + 1) / \(state.count)")
                .terminalLabel(13).foregroundStyle(Panel.amber).lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
                .accessibilityIdentifier("inspector.position")
            Group {
                Tool(symbol: "chevron.up", label: "Предыдущее в инспекторе") { move(-1) }
                Tool(symbol: "chevron.down", label: "Следующее в инспекторе") { move(1) }
            }
            .disabled(state.count < 2 && !state.showingNext)
            .opacity(state.count < 2 && !state.showingNext ? 0.35 : 1)
        }
        .frame(height: 35)
        .padding(.leading, 13).padding(.trailing, 6)
    }

    @ViewBuilder private var list: some View {
        if state.count == 0 {
            Text(state.searching ? "Ищу…" : state.term.isEmpty ? "Нет сообщений" : "Совпадений нет")
                .terminalLabel(13).foregroundStyle(Panel.dim)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // A single, predictable row per index lets SwiftUI reach the last
            // result without building the excerpts for all preceding matches.
            let timeline = state.term.isEmpty
            let matches = state.matches
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(0..<state.count, id: \.self) { index in
                            let item = timeline ? Transcript.Location(message: index) : matches[index]
                            row(item, index: index)
                        }
                        if let next = state.following {
                            row(next, index: nil).id(state.count)
                        }
                    }
                }
                .onChange(of: state.selection, initial: true) {
                    if state.selection != nil { scroll.scrollTo(state.showingNext ? state.count : state.cursor) }
                }
                .accessibilityIdentifier("inspector.results")
            }
        }
    }

    private func row(_ item: Transcript.Location, index: Int?) -> some View {
        let active = state.selection == item
        let message = state.transcript.messages[item.message]
        let number = String(format: "%03d", item.message + 1)
        let role = Panel.role(message.role)
        let excerpt = state.transcript.excerpt(at: item)
        return Button {
            if let index { state.select(index) } else { state.selectFollowing() }
            focus.wrappedValue = pane
            visit(item)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(number).terminalLabel(weight: .semibold).foregroundStyle(active ? Panel.mint : Panel.dim)
                    Text(role).terminalLabel(weight: .semibold).foregroundStyle(message.role == "user" ? Panel.mint : Panel.blue)
                    Spacer(minLength: 2)
                    if index == nil {
                        Text("Следом ⌥↓").terminalLabel().foregroundStyle(Panel.dim)
                    } else if let time = message.createTime {
                        Text(Date(timeIntervalSince1970: time).formatted(.dateTime.day().month(.twoDigits)
                            .hour().minute().locale(Locale(identifier: "ru_RU"))))
                            .terminalLabel().foregroundStyle(Panel.dim)
                    }
                }
                .lineLimit(1)
                preview(excerpt)
                    .terminalContent(13, weight: .regular)
                    .foregroundStyle(active ? Panel.light : Panel.body)
                    .lineLimit(index == nil ? 6 : 3).lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 13).padding(.trailing, 5)
            .background(Panel.mint.opacity(active ? 0.145 : 0))
            .overlay(alignment: .leading) { SelectionStripe(active: active, focused: paneFocused).padding(.leading, 2) }
            .overlay(alignment: .bottom) { Panel.rule.opacity(0.6).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Показать сообщение № \(number) в переписке")
        .accessibilityLabel("Сообщение \(number), \(role), \(excerpt?.text ?? "")")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(index.map { "inspector.hit.\($0)" } ?? "inspector.nextMessage")
    }

    private func preview(_ excerpt: Transcript.Excerpt?) -> Text {
        guard let excerpt, !excerpt.text.isEmpty else { return Text("—") }
        var marked = AttributedString(excerpt.match)
        marked.foregroundColor = Panel.amber
        marked.backgroundColor = Panel.amber.opacity(0.14)
        return Text(verbatim: excerpt.before) + Text(marked) + Text(verbatim: excerpt.after)
    }

    private func move(_ direction: Int) {
        focus.wrappedValue = pane
        state.step(direction)
    }

    private var copyButton: some View {
        let number = state.selection.map { String(format: "%03d", $0.message + 1) } ?? "—"
        let enabled = state.canCopy
        return Button {
            receipt = Receipt(success: state.copyQuote(to: .general))
        } label: {
            HStack(spacing: 8) {
                Image(systemName: receipt?.success == true ? "checkmark" : "quote.opening")
                if let receipt {
                    Text(receipt.success ? "СКОПИРОВАНО" : "ОШИБКА КОПИРОВАНИЯ")
                } else {
                    Text("КОПИРОВАТЬ № \(number)")
                }
                Spacer(minLength: 2)
                Text("⇧⌘C")
            }
            .font(.system(size: 13, weight: .semibold, design: .monospaced))
            .foregroundStyle(Panel.base)
            .padding(.horizontal, 11)
            .frame(height: 33)
            .background(Panel.mint)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("c", modifiers: [.command, .shift])
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.36)
        .help("Скопировать сообщение с датой, источником и идентификатором")
        .accessibilityLabel("Скопировать цитату из сообщения \(number)")
        .accessibilityIdentifier("inspector.copy")
        .padding(11)
    }
}

extension ConversationInspector {
    @discardableResult
    func copyQuote(to pasteboard: NSPasteboard) -> Bool {
        guard let quote else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(quote, forType: .string)
    }
}
