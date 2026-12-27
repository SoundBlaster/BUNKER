import DialogSearch
import Foundation

struct ArchiveNavigation {
    enum Pane: CaseIterable {
        case query, results, reader, filters

        var label: String {
            switch self {
            case .query: "ПОИСК"
            case .results: "СПИСОК"
            case .reader: "ТЕКСТ"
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

    mutating func focus(_ next: Pane) {
        if next == .filters && pane != .filters { beforeFilters = pane }
        pane = next
    }

    mutating func cycle(_ direction: Int, content: Content) {
        let panes = Pane.allCases.filter {
            ($0 != .results || content.hasResults) && ($0 != .reader || content.hasReader)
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
        case .filters: pane = beforeFilters
        }
        reconcile(content: content)
    }

    mutating func reconcile(content: Content) {
        if pane == .reader && !content.hasReader { pane = .results }
        if pane == .results && !content.hasResults { pane = .query }
    }

    private static func next<T: Equatable>(in values: [T], from current: T, by direction: Int) -> T {
        guard let index = values.firstIndex(of: current) else { return values[0] }
        return values[(index + direction + values.count) % values.count]
    }
}
