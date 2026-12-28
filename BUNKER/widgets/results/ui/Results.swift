import DialogSearch
import SwiftUI

struct Results: View {
    let hits: [Hit]
    let selected: UUID?
    let paneFocused: Bool
    let term: String
    let select: (Hit) -> Void
    @Binding var visibleRows: Int
    @State private var hovered: UUID?

    var body: some View {
        VStack(spacing: 0) {
            SectionBar(title: term.isEmpty ? "НЕДАВНИЕ" : "РЕЗУЛЬТАТЫ",
                       value: hits.count == Request.resultLimit && !term.isEmpty
                            ? "ТОП \(Request.resultLimit)" : Panel.count(hits.count))
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                            row(hit, index: index)
                                .id(hit.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.5) { ids in
                    if !ids.isEmpty { visibleRows = ids.count }
                }
                .onChange(of: selected) {
                    if let selected { reader.scrollTo(selected) }
                }
                .onChange(of: term) {
                    if let first = hits.first { reader.scrollTo(first.id, anchor: .top) }
                }
                .accessibilityIdentifier("results")
            }
        }
        .background(Panel.well.opacity(0.44))
        .overlay { Rectangle().strokeBorder(Panel.rule).allowsHitTesting(false) }
    }

    private func row(_ hit: Hit, index: Int) -> some View {
        let active = hit.id == selected
        let metadata = hit.project ?? (hit.role == nil ? "БЕЗ ПРОЕКТА" : Panel.role(hit.role).uppercased())
        return Button { select(hit) } label: {
            HStack(alignment: .top, spacing: 9) {
                Text(String(format: "%02d", index + 1))
                    .terminalLabel().foregroundStyle(active ? Panel.mint : Panel.dim)
                    .frame(minWidth: 22, alignment: .leading)
                    .padding(.top, 3)
                VStack(alignment: .leading, spacing: 6) {
                    MarkedText(text: hit.title, term: term)
                        .terminalContent(16, weight: .semibold)
                        .foregroundStyle(active ? Panel.light : Panel.body)
                        .lineLimit(1)
                    if let snippet = hit.snippet, hit.role != "title" {
                        MarkedText(text: snippet.split(whereSeparator: \.isWhitespace).joined(separator: " "), term: term)
                            .lineLimit(2).terminalContent(13, weight: .regular).foregroundStyle(Panel.body)
                            .lineSpacing(2)
                    }
                    HStack {
                        Text(metadata).lineLimit(1).terminalContent(12)
                            .foregroundStyle(active ? Panel.mint : Panel.blue)
                        Spacer(minLength: 6)
                        Text(Panel.date(hit.updated)).terminalLabel().foregroundStyle(Panel.dim).fixedSize()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 11)
            .padding(.leading, 11)
            .padding(.trailing, 17)
            .background(Panel.mint.opacity(active ? 0.145 : hovered == hit.id ? 0.072 : 0))
            .overlay(alignment: .bottom) { Panel.rule.opacity(0.6).frame(height: 1) }
            .overlay(alignment: .leading) {
                SelectionStripe(active: active, focused: paneFocused).padding(.leading, 2)
                    .terminalGlow(color: Panel.mint.opacity(0.6), radius: 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering { hovered = hit.id }
            else if hovered == hit.id { hovered = nil }
        }
        .accessibilityLabel(hit.title + ", " + Panel.date(hit.updated))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("hit.\(index)")
    }
}
