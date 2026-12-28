import DialogSearch
import Foundation

struct ArchiveNavigation {
    enum Pane: CaseIterable {
        case query, filters, results, reader, inspector

        var label: String {
            switch self {
            case .query: "ПОИСК"
            case .results: "СПИСОК"
            case .reader: "ТЕКСТ"
            case .inspector: "ИНСПЕКТОР"
            case .filters: "ФИЛЬТРЫ"
            }
        }
    }

    /// While the server is replacing the list, keep the intended destination.
    /// Only the completed search can establish that a pane is no longer available.
    enum Content {
        case pending, empty, resultsOnly, ready

        var hasResults: Bool { self != .empty }
        var hasReader: Bool { self == .pending || self == .ready }
    }

    enum Filter: CaseIterable {
        case exact, semantic, hybrid, project, role, period, reset

        var mode: Request.Mode? {
            switch self {
            case .exact: .exact
            case .semantic: .semantic
            case .hybrid: .hybrid
            default: nil
            }
        }
    }

    var pane: Pane = .query
    var filter: Filter = .project
    var help = false
    private var beforeFilters: Pane = .query
    private var beforeInspector: Pane?
    var inspectorOpen: Bool { beforeInspector != nil }

    mutating func openInspector() {
        if !inspectorOpen { beforeInspector = pane }
        focus(.inspector)
    }

    mutating func didVisitMessage() {
        guard inspectorOpen else { return }
        beforeInspector = .reader
    }

    mutating func closeInspector(content: Content, returnToReader: Bool = true) {
        guard inspectorOpen else { return }
        dismissInspector()
        if returnToReader && content == .ready { pane = .reader }
        reconcile(content: content)
    }

    private mutating func dismissInspector() {
        guard let previous = beforeInspector else { return }
        beforeInspector = nil
        if pane == .inspector { pane = previous }
        if beforeFilters == .inspector { beforeFilters = .reader }
    }

    mutating func focus(_ next: Pane) {
        if next == .filters && pane != .filters { beforeFilters = pane }
        pane = next
    }

    mutating func cycle(_ direction: Int, content: Content) {
        let panes = Pane.allCases.filter {
            ($0 != .results || content.hasResults) && ($0 != .reader || content.hasReader)
                && ($0 != .inspector || inspectorOpen && content.hasReader)
        }
        focus(Self.next(in: panes, from: pane, by: direction))
    }

    mutating func moveFilter(_ direction: Int, canReset: Bool) {
        let items = Filter.allCases.filter { $0 != .reset || canReset }
        filter = Self.next(in: items, from: filter, by: direction)
    }

    mutating func back(content: Content) {
        switch pane {
        case .query: break
        case .results: pane = .query
        case .reader: pane = .results
        case .inspector: closeInspector(content: content)
        case .filters: pane = beforeFilters
        }
        reconcile(content: content)
    }

    mutating func reconcile(content: Content) {
        if !content.hasReader { dismissInspector() }
        if pane == .inspector && !inspectorOpen { pane = .reader }
        if pane == .reader && !content.hasReader { pane = .results }
        if pane == .results && !content.hasResults { pane = .query }
    }

    private static func next<T: Equatable>(in values: [T], from current: T, by direction: Int) -> T {
        guard let index = values.firstIndex(of: current) else { return values[0] }
        return values[(index + direction + values.count) % values.count]
    }
}
