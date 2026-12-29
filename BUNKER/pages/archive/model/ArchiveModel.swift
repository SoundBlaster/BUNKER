import DialogSearch
import Foundation
import Observation

@MainActor
@Observable
final class ArchiveModel {
    var request = Request()
    private(set) var inventory: Inventory?
    private(set) var hits: [Hit] = []
    private(set) var selected: Hit?
    private(set) var transcript: Transcript?
    private(set) var plan: ReadingPlan?
    private(set) var searching = false
    private(set) var error: String?
    private(set) var readError: String?
    private(set) var displayed = Request()
    private(set) var elapsed: Int?
    private(set) var loading = false
    private(set) var days = 0
    private(set) var activityID = UUID()
    private(set) var readingID = UUID()

    @ObservationIgnored private var archive: LocalArchive?
    @ObservationIgnored private var engine: SearchEngine?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var readTask: Task<Void, Never>?
    @ObservationIgnored private var openTask: Task<Void, Never>?

    private(set) var syncing = false
    private(set) var syncStatus: ArchiveSync.Status?
    @ObservationIgnored private var clearStatus: Task<Void, Never>?

    func reportSync(_ status: ArchiveSync.Status) {
        clearStatus?.cancel()
        syncStatus = status
        if !syncing {
            clearStatus = Task {
                try? await Task.sleep(for: .seconds(status.failed ? 12 : 6))
                if !Task.isCancelled { syncStatus = nil }
            }
        }
    }

    func synchronize(checkout: URL) {
        guard !syncing, let folder, inventory != nil else { return }
        syncing = true
        reportSync(.init(title: "СИНХРОНИЗАЦИЯ С CHATGPT…"))
        Task {
            let result = await ArchiveSync.run(checkout: checkout, folder: folder) { status in
                self.reportSync(status)
            }
            syncing = false
            reportSync(result)
            if !result.failed && self.folder == folder {
                open(folder, preserving: selected?.id)
            }
        }
    }

    var folder: URL? { archive?.folder }

    func open(_ url: URL, preserving selection: UUID? = nil) {
        openTask?.cancel()
        searchTask?.cancel()
        let last = engine
        let source = LocalArchive(folder: url)
        archive = source
        engine = nil
        loading = true
        activityID = UUID()
        searching = false
        inventory = nil
        hits = []
        error = nil
        elapsed = nil
        select(nil)
        openTask = Task {
            await last?.close()
            do {
                let contents = try await source.inventory()
                try Task.checkCancellation()
                inventory = contents
                engine = SearchEngine(folder: source.folder)
                if let project = request.project, !contents.projects.contains(project) { request.project = nil }
                loading = false
                search(preserving: selection)
            } catch {
                guard !Task.isCancelled else { return }
                loading = false
                self.error = Self.explain(error)
            }
        }
    }

    func search(debounce: Bool = false, preserving selection: UUID? = nil) {
        guard let inventory, let engine else { return }
        searchTask?.cancel()
        let criteria = request
        error = nil
        elapsed = nil
        if criteria.term.isEmpty {
            let recent = inventory.recent.filter { hit in
                if let project = criteria.project, hit.project?.range(of: project, options: .caseInsensitive) == nil {
                    return false
                }
                if criteria.since != nil || criteria.until != nil {
                    guard let date = hit.updated else { return false }
                    let day = Self.utcDay(date)
                    if let since = criteria.since, day < since { return false }
                    if let until = criteria.until, day > until { return false }
                }
                return true
            }
            finish(recent, for: criteria, preserving: selection)
            return
        }

        searching = true
        activityID = UUID()
        searchTask = Task {
            do {
                if debounce { try await Task.sleep(for: .milliseconds(criteria.mode == .exact ? 230 : 500)) }
                let start = ContinuousClock.now
                let result = try await engine.search(criteria)
                try Task.checkCancellation()
                let duration = start.duration(to: .now).components
                elapsed = Int(duration.seconds * 1000 + duration.attoseconds / 1_000_000_000_000_000)
                finish(result, for: criteria, preserving: selection)
            } catch {
                guard !Task.isCancelled else { return }
                finish([], for: criteria)
                self.error = Self.explain(error)
            }
        }
    }

    func select(_ hit: Hit?) {
        readTask?.cancel()
        selected = hit
        readError = nil
        transcript = nil
        plan = nil
        guard let hit, let archive else { return }
        readingID = UUID()
        let term = displayed.term
        readTask = Task {
            do {
                let (text, layout) = try await archive.reading(hit, term: term)
                try Task.checkCancellation()
                transcript = text
                plan = layout
            } catch {
                if !Task.isCancelled { self.readError = Self.explain(error) }
            }
        }
    }

    func step(_ by: Int) {
        guard !hits.isEmpty else { return }
        let current = hits.firstIndex { $0.id == selected?.id } ?? 0
        let index = min(hits.count - 1, max(0, current + by))
        if index != current { select(hits[index]) }
    }

    func setPeriod(_ count: Int, now: Date = .now) {
        days = count
        request.since = count == 0 ? nil : Self.utcDay(now.addingTimeInterval(-Double(count - 1) * 86_400))
    }

    func resetFilters() {
        request.project = nil
        request.role = .any
        setPeriod(0)
        request.until = nil
    }

    static func utcDay(_ date: Date) -> String {
        date.ISO8601Format(.iso8601.year().month().day().dateSeparator(.dash))
    }

    private func finish(_ results: [Hit], for criteria: Request, preserving selection: UUID? = nil) {
        searching = false
        displayed = criteria
        hits = results
        select(selection.flatMap { id in results.first { $0.id == id } } ?? results.first)
    }

    private static func explain(_ error: Error) -> String {
        (error as? SearchError ?? .invalid).localizedDescription
    }
}
