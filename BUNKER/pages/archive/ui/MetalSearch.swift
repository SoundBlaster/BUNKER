import AppKit
import Carbon.HIToolbox
import DialogSearch
import SiloZeroKit
import SwiftUI
import ZeroKitCore
import ZeroKitMac

@MainActor
final class DisplayCommand {
    weak var page: SearchPage?
    func open() { page?.openDisplay() }
}

extension FocusedValues {
    @Entry var displayCommand: DisplayCommand?
}

/// The snapshot is read in SwiftUI so asynchronous model updates wake an idle canvas.
struct MetalSearch: View {
    @State private var displayCommand = DisplayCommand()
    let model: ArchiveModel
    let choose: () -> Void
    let reload: () -> Void
    let synchronize: () -> Void
    let lockArchive: () -> Void

    @Environment(\.displayEffects) private var effects

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let state = SearchFrame(model, effects: effects, reduceMotion: reduceMotion, highContrast: contrast == .increased)
        SiloInteractiveSurface(makePage: { SearchPage(model: model) }) { page, canvas in
            displayCommand.page = page
            page.lockArchive = lockArchive
            page.choose = choose
            page.reload = reload
            page.synchronize = synchronize
            page.update(state, canvas: canvas)
        }
        .focusedSceneValue(\.displayCommand, displayCommand)
    }
}

enum SearchNotice {
    case pending(String)
    case choose
    case empty
    case failure(String, archive: Bool, exactFallback: Bool)

    enum Action: String {
        case exact = "notice-exact", retry = "notice-retry", open = "notice-open"
        var title: String {
            switch self {
            case .exact: "ТОЧНЫЙ ПОИСК"
            case .retry: "ПОВТОРИТЬ"
            case .open: "ВЫБРАТЬ АРХИВ"
            }
        }
    }

    var actions: [Action] {
        switch self {
        case .pending, .empty: []
        case .choose: [.open]
        case .failure(_, _, let fallback): fallback ? [.exact, .retry, .open] : [.retry, .open]
        }
    }

    var content: (title: String, detail: String) {
        switch self {
        case .pending(let title): (title, "")
        case .choose: ("ОТКРЫТЬ CHATGPTDIALOGS", "Выберите папку аккаунта с локальной копией переписок или папку dialogs.")
        case .empty: ("ДИАЛОГИ НЕ НАЙДЕНЫ", "Попробуйте другую фразу или измените фильтры.")
        case .failure(let detail, let archive, _): (archive ? "АРХИВ НЕДОСТУПЕН" : "ОШИБКА ПОИСКА", detail)
        }
    }
}

struct SearchFrame {
    var notice: SearchNotice?

    func missingAction(_ id: String) -> Bool {
        guard let action = SearchNotice.Action(rawValue: id) else { return false }
        return notice?.actions.contains(action) != true
    }

    let request: Request
    let dropdowns: [(FilterMenuKind, String, Bool)]
    let hits: [Hit]
    let selected: Hit?
    let query: String
    let term: String
    var syncing: Bool
    var syncStatus: ArchiveSync.Status?
    var needsSyncOrbit: Bool {
        guard syncing, let syncStatus else { return false }
        return !syncStatus.failed && syncStatus.fraction == nil
    }
    let elapsed: Int?
    let projects: Int
    let count: Int?
    let pending: Bool
    let error: String?
    let message: Transcript.Message?
    let transcript: Transcript?
    let plan: ReadingPlan?
    let emptyConversation: Bool
    let number: Int
    let total: Int
    let readingID: UUID

    let effects: DisplayEffects
    var waiting: Bool { error == nil && (pending || selected != nil && transcript == nil) }

    let reduceMotion: Bool
    let highContrast: Bool

    func allows(_ id: String) -> Bool {
        !((id == "lines" || id == "lens") && highContrast || id == "beam" && reduceMotion)
    }

    @MainActor init(_ model: ArchiveModel, effects: DisplayEffects = .init(),
                    reduceMotion: Bool = false, highContrast: Bool = false) {
        self.reduceMotion = reduceMotion
        self.highContrast = highContrast
        self.effects = effects.resolved(reduceMotion: reduceMotion, highContrast: highContrast)
        request = model.request
        dropdowns = [FilterMenuKind.project, .role, .period].map { kind in
            let state = kind.selection(in: model)
            let i = state.selected ?? 0
            return (kind, state.options[i], i != 0)
        }
        query = model.request.query
        term = model.displayed.term
        pending = model.loading || model.searching || model.request != model.displayed && model.inventory != nil
        hits = pending ? [] : model.hits
        selected = pending ? nil : model.selected
        syncing = model.syncing
        syncStatus = model.syncStatus
        elapsed = model.elapsed
        projects = model.inventory?.projects.count ?? 0
        count = model.inventory?.recent.count
        error = pending ? nil : model.error ?? model.readError
        if pending {
            notice = .pending(model.loading ? "ОТКРЫВАЮ КАТАЛОГ…" : "ИЩУ…")
        } else if let failure = model.error {
            notice = .failure(failure, archive: count == nil, exactFallback: count != nil && request.mode != .exact)
        } else if count == nil {
            notice = .choose
        } else if hits.isEmpty {
            notice = .empty
        }
        readingID = model.readingID
        transcript = model.transcript
        plan = model.plan
        let messages = model.transcript?.messages ?? []
        let index = model.plan.flatMap { plan in plan.anchor.map { plan.blocks[$0].index } } ?? 0
        emptyConversation = selected != nil && model.transcript?.messages.isEmpty == true
        number = index + 1
        total = messages.count
        message = selected != nil && messages.indices.contains(index) ? messages[index] : nil
    }
}

@MainActor
final class SearchPage: ZeroKitPageController {
    let model: ArchiveModel
    var frame: SearchFrame
    weak var canvas: ZeroKitCanvasView?
    var lockArchive: () -> Void = {}
    var choose: () -> Void = {}
    var reload: () -> Void = {}
    var synchronize: () -> Void = {}
    let field = ZeroKitTextFieldController(regionID: "query", placeholder: "ПОИСК ПО НАЗВАНИЯМ И СООБЩЕНИЯМ",
                                          fontSizePt: 17, fontRole: ControlFont.archive.role, maxLength: 256)
    let filters = MetalFilters()
    let finish = SiloInteractiveEffects()
    let lens = CRTLens()
    var beamStart: CFTimeInterval?
    var tracePanel = false
    var activityStart: CFTimeInterval?
    private(set) var syncOrbitStart: CFTimeInterval?
    private var syncDelay: Task<Void, Never>?
    private var delay: Task<Void, Never>?
    var returnFocus: String?
    var showingHelp = false
    private var resumeReader: UUID?
    var saveEffect: (String, Any) -> Void = { UserDefaults.standard.set($1, forKey: $0) }
    static let controls = ["glow", "lines", "lens", "beam", "preview", "defaults", "done"]
    var textInputDelegate: ZeroKitTextInputDelegate? {
        if filters.input.isEditing { return filters.input }
        return local.isEditing ? local : field.isEditing ? field : nil
    }
    private var lastFilter: String?
    private(set) var focus = "query"
    var results = ScrollAxisState()
    var reader = ScrollAxisState()
    var listRect = CGRect.zero
    var textRect = CGRect.zero
    var book = MetalTranscript()
    var inspector: ConversationInspector?
    var inspection = ScrollAxisState()
    var previews = InspectorPreviews()
    var inspectorRect = CGRect.zero
    var localTask: Task<Void, Never>?
    let local = ZeroKitTextFieldController(regionID: "find", placeholder: "В ЭТОЙ БЕСЕДЕ",
                                          fontSizePt: 14, fontRole: ControlFont.archive.role, maxLength: 256)
    var revealInspector = true
    var revealSelection = true
    private var scrolling = "list"
    private struct Bookmark {
        let term: String
        let position: MetalTranscript.Position
        let visitedID: String?
        let fragment: Int?
    }
    private var bookmarks = [UUID: Bookmark]()
    private var submitted: Request?
    var resultRows = VirtualListLayout()
    static func rowHeight(_ hit: Hit) -> Float {
        hit.role != "title" && hit.snippet?.isEmpty == false ? 102 : 62
    }

    init(model: ArchiveModel) {
        self.model = model
        frame = SearchFrame(model)
        field.syncExternalText(frame.query)
        filters.input.onTextChanged = { [weak self] value in self?.filters.search(value) }
        filters.input.onSubmit = { [weak self] _ in
            guard let self, let index = filters.picker.highlighted else { return }
            closeFilter(accept: index)
        }
        field.onTextChanged = { [weak self] value in
            guard let self, !field.hasMarkedText() else { return }
            model.request.query = value
        }
        field.onSubmit = { [weak self] _ in self?.submit() }
        local.onTextChanged = { [weak self] value in
            guard let self, !local.hasMarkedText() else { return }
            searchInside(value)
        }
        local.onSubmit = { [weak self] _ in
            guard let self, let target = inspector?.visit() else { return }
            visit(target)
        }
        field.beginEditing()
    }

    func update(_ next: SearchFrame, canvas: ZeroKitCanvasView) {
        let initial = self.canvas == nil
        if self.canvas !== canvas {
            finish.install(on: canvas)
            lens.install(on: canvas)
        }
        lens.strength = next.effects.lens
        // Full-frame bloom also affects body text and filled areas. Match the softer per-label treatment.
        finish.glow = next.effects.glow * 0.19
        finish.lines = next.effects.lines * 0.65
        if !next.effects.beam { beamStart = nil }
        // Sync can continue while a separate conversation read starts or stops.
        if initial || next.needsSyncOrbit != frame.needsSyncOrbit {
            syncDelay?.cancel()
            syncOrbitStart = nil
            if next.needsSyncOrbit {
                syncDelay = Task { @MainActor [weak self] in
                    await ActivityBeam.afterOneOrbit {
                        self?.syncOrbitStart = CACurrentMediaTime()
                        self?.canvas?.requestRender()
                    }
                }
            }
        }
        if initial || next.waiting != frame.waiting || next.request != frame.request || next.readingID != frame.readingID {
            delay?.cancel()
            activityStart = nil
            if next.waiting {
                delay = Task { @MainActor [weak self] in
                    await ActivityBeam.afterOneOrbit {
                        self?.activityStart = CACurrentMediaTime()
                        self?.canvas?.requestRender()
                    }
                }
            }
        }
        self.canvas = canvas
        field.canvasView = canvas
        if !field.hasMarkedText(), field.text != next.query { field.syncExternalText(next.query) }
        local.canvasView = canvas
        filters.input.canvasView = canvas
        if next.count == nil, filters.kind != nil { closeFilter(); setFocus("query") }
        if initial || next.readingID != frame.readingID || next.message?.messageId != frame.message?.messageId {
            if let id = frame.selected?.id, let position = book.current {
                let visitedID = book.visitedMessage.flatMap { frame.transcript?.messages[$0].messageId }
                bookmarks[id] = Bookmark(term: frame.term, position: position,
                                         visitedID: visitedID, fragment: book.fragment)
            }
            closeInspector()
            book = MetalTranscript()
            reader = ScrollAxisState()
            if let hit = next.selected, let message = next.message {
                if let saved = bookmarks[hit.id], saved.term == next.term,
                   next.transcript?.messages.contains(where: { $0.messageId == saved.position.messageID }) == true {
                    book.pending = saved.position
                    book.visitedMessage = next.transcript?.messages.firstIndex { $0.messageId == saved.visitedID }
                    if let index = saved.fragment, next.plan?.matches.indices.contains(index) == true {
                        book.fragment = index
                    }
                } else {
                    let text = message.content
                    let start = hit.offset.flatMap { text.index(text.startIndex, offsetBy: max(0, $0), limitedBy: text.endIndex) }
                        ?? text.localizedStandardRange(of: next.term)?.lowerBound ?? text.startIndex
                    book.pending = .init(messageID: message.messageId, utf16: start.utf16Offset(in: text), inset: -MetalTranscript.headerHeight)
                }
            }
            if ["find", "clear-find", "following", "previous", "next", "close-inspector", "quote", "source", "origin", "earlier", "later"].contains(focus) || focus.hasPrefix("inspect") {
                setFocus(next.selected.map(Self.rowID) ?? "query")
            }
        }
        if frame.selected?.id != next.selected?.id {
            revealSelection = true
            if focus.hasPrefix("hit-") || focus == "reader" {
                setFocus(next.selected.map(Self.rowID) ?? "query")
            }
        }
        if next.pending { results = ScrollAxisState() }
        if focus == "clear-query" && next.query.isEmpty { setFocus("query") }
        if let submitted {
            if submitted != model.request { self.submitted = nil }
            else if !next.pending {
                self.submitted = nil
                if let hit = next.selected { setFocus(Self.rowID(hit)) }
            }
        }
        if initial || frame.hits.count != next.hits.count || frame.request != next.request ||
            !frame.hits.elementsEqual(next.hits, by: { Self.rowHeight($0) == Self.rowHeight($1) }) {
            resultRows.rebuild(heights: next.hits.map { Self.rowHeight($0) })
        }
        frame = next
        if let id = resumeReader {
            if next.selected?.id != id || focus != "hit-" + id.uuidString || next.error != nil || next.emptyConversation {
                resumeReader = nil
            } else if next.message != nil {
                resumeReader = nil
                setFocus("reader")
            }
        }
        if next.missingAction(focus) { setFocus("query") }
        if returnFocus != nil && !next.allows(focus) { setFocus("glow") }
    }

    static func rowID(_ hit: Hit) -> String { "hit-" + hit.id.uuidString }

    func setFocus(_ id: String) {
        if returnFocus != nil && !Self.controls.contains(id) { return }
        if focus != id && frame.effects.beam {
            tracePanel = !["hit-", "inspect-"].contains { focus.hasPrefix($0) && id.hasPrefix($0) }
            beamStart = CACurrentMediaTime()
        }
        if filterIDs.contains(id) { lastFilter = id }
        focus = id
        if id == "project-search" { filters.input.beginEditing() } else { filters.input.endEditing() }
        if id == "query" { field.beginEditing() } else { field.endEditing() }
        if id == "find" { local.beginEditing() } else { local.endEditing() }
        canvas?.setKeyboardFocus(to: id)
    }

    func submit() {
        guard model.inventory != nil else { choose(); return }
        if model.request != model.displayed || model.searching || model.hits.isEmpty {
            submitted = model.request
            model.search()
        } else if let first = model.selected {
            revealSelection = true
            setFocus(Self.rowID(first))
        }
    }

    func handleAction(id: String, pointPt: CGPoint, modifiers: KeyModifiers, clickCount: Int) {
        if returnFocus != nil {
            if id == "dismiss" || id == "done" { toggleDisplay() }
            else if !showingHelp, Self.controls.contains(id), frame.allows(id) {
                setFocus(id)
                if ["glow", "lines", "lens", "beam"].contains(id), let canvas {
                    let position = pointPt.x - (canvas.bounds.midX - 78)
                    if (0...200).contains(position) {
                        saveLevel(id, step: Int((position / 10).rounded()))
                        return
                    }
                }
                changeDisplay(pointPt.x < (canvas?.bounds.midX ?? 0) ? -1 : 1)
            }
            return
        }
        if filterAction(id) { return }
        if let action = SearchNotice.Action(rawValue: id) {
            guard !frame.missingAction(id) else { return }
            setFocus("query")
            switch action {
            case .exact: model.request.mode = .exact
            case .retry: reload()
            case .open: choose()
            }
            return
        }
        switch id {
        case "clear-query": setFocus("query"); field.clearText()
        case "clear-find": setFocus("find"); local.clearText()
        case "following":
            guard let inspector, let location = inspector.following else { return }
            inspector.selectFollowing()
            visit(location)
        case "origin", "earlier", "later":
            moveReader(id)
        case "lock": lockArchive()
        case "display": openDisplay()
        case "help": toggleDisplay(help: true)
        case "open": choose()
        case "reload": reload()
        case "submit": submit()
        case "query", "reader", "find": setFocus(id)
        case "source":
            if let url = frame.selected?.source { NSWorkspace.shared.open(url) }
        case "inspect", "close-inspector": toggleInspector()
        case "previous", "next":
            inspector?.step(id == "next" ? 1 : -1)
            revealInspector = true
            setFocus(id)
        case "quote": copyText(inspector?.quote)
        case let id where id.hasPrefix("inspect-"):
            guard let inspector, let index = Int(id.dropFirst(8)), let location = inspector.location(at: index) else { return }
            inspector.select(index)
            visit(location)
        default:
            guard !frame.pending, let hit = frame.hits.first(where: { Self.rowID($0) == id }) else { return }
            if model.selected?.id != hit.id { model.select(hit) }
            setFocus(id)
        }
    }

    func handlePointerDown(pointPt: CGPoint, clickCount: Int, modifiers: KeyModifiers) -> Bool {
        if returnFocus != nil { return false }
        if let kind = filters.kind {
            guard kind == .project, filters.input.textFieldRectPt?.contains(pointPt) == true else { return false }
            filters.input.handleMouseDown(at: pointPt, clickCount: clickCount, extendSelection: modifiers.contains(.shift))
            return true
        }
        if let id = canvas?.lastScene?.hitTest(pointPt: pointPt)?.id, id == "clear-query" || id == "clear-find" {
            return false
        }
        if inspector != nil, local.textFieldRectPt?.contains(pointPt) == true {
            setFocus("find")
            local.handleMouseDown(at: pointPt, clickCount: clickCount, extendSelection: modifiers.contains(.shift))
            return true
        }
        if frame.notice == nil, frame.message != nil, book.body.contains(pointPt), let atlas = book.atlas {
            setFocus("reader")
            if clickCount >= 2 { _ = book.selection.selectWord(at: pointPt, atlas: atlas) }
            else { _ = book.selection.beginDrag(at: pointPt, atlas: atlas) }
            return true
        }
        guard field.textFieldRectPt?.contains(pointPt) == true else { return false }
        setFocus("query")
        field.handleMouseDown(at: pointPt, clickCount: clickCount, extendSelection: modifiers.contains(.shift))
        return true
    }

    func handlePointerDrag(pointPt: CGPoint) {
        if filters.input.isEditing { filters.input.handleMouseDragged(to: pointPt); return }
        if book.selection.isDragging, let atlas = book.atlas {
            book.selection.updateDrag(at: pointPt, atlas: atlas)
        } else if local.isEditing { local.handleMouseDragged(to: pointPt) }
        else { field.handleMouseDragged(to: pointPt) }
    }
    func handlePointerUp(pointPt: CGPoint) {
        filters.input.handleMouseUp()
        book.selection.endDrag()
        local.handleMouseUp()
        field.handleMouseUp()
    }
    func isWindowDragRegion(pointPt: CGPoint) -> Bool { pointPt.y < 46 }

    func tab(backward: Bool) -> Bool {
        // The first key after opening the inspector can precede its first rendered frame.
        if backward, focus == "find", inspector != nil {
            setFocus("reader")
            return true
        }
        guard let scene = canvas?.lastScene else { return false }
        // Offscreen rows have no hit region. Keep the group's slot stable when
        // scrolling hides the previously focused row, including reverse traversal.
        let stops = FocusCoordinator.tabStops(in: scene, currentID: focus)
        let group = focus.hasPrefix("hit-") ? "results" : focus.hasPrefix("inspect-") ? "matches" : nil
        let current = group.flatMap { name in stops.first { $0.focusGroupID == name }?.id } ?? focus
        guard let id = FocusCoordinator.nextTabFocus(in: scene, currentID: current, backward: backward) else { return false }
        if filterIDs.contains(id), let lastFilter, filterIDs.contains(lastFilter) {
            setFocus(lastFilter)
        } else if id.hasPrefix("hit-"), let selected = frame.selected {
            revealSelection = true
            setFocus(Self.rowID(selected))
        } else if id.hasPrefix("inspect-"), let inspector {
            revealInspector = true
            setFocus("inspect-\(inspector.cursor)")
        } else { setFocus(id) }
        return true
    }

    // Resolve key positions with the same table as SwiftUI. Keep editing,
    // activation and focus traversal in the owning ZeroKit controls.
    private func terminalKey(_ code: Int, _ event: KeyEvent) -> Bool {
        let pane: ArchiveNavigation.Pane
        if focus == "reader" { pane = .reader }
        else if focus.hasPrefix("hit-") { pane = .results }
        else if focus == "find" || focus.hasPrefix("inspect-") || focus == "following" { pane = .inspector }
        else if filterIDs.contains(focus) { pane = .filters }
        else { return false }
        var flags: NSEvent.ModifierFlags = []
        if event.modifiers.contains(.command) { flags.insert(.command) }
        if event.modifiers.contains(.shift) { flags.insert(.shift) }
        if event.modifiers.contains(.option) { flags.insert(.option) }
        if event.modifiers.contains(.control) { flags.insert(.control) }
        guard let key = ArchiveKey.resolve(code, modifiers: flags, in: pane) else { return false }
        func select(_ delta: Int) {
            guard !frame.pending, let previous = model.selected else { return }
            model.step(delta)
            revealSelection = true
            if pane != .reader || model.selected?.id != previous.id {
                setFocus(model.selected.map(Self.rowID) ?? "query")
                resumeReader = pane == .reader ? model.selected?.id : nil
            }
        }
        switch key {
        case .search:
            setFocus("query")
            field.beginEditing(selectAll: true)
        case .select(let delta): select(delta)
        case .page(let direction):
            guard !frame.hits.isEmpty else { return false }
            let index = resultRows.index(atY: max(0, results.offset))
            let current = frame.hits.firstIndex(where: { $0.id == model.selected?.id }) ?? index
            let goal = resultRows.topY(for: current) + Float(direction) * results.viewportExtent
            let target = resultRows.index(atY: min(max(0, goal), max(0, resultRows.totalHeight - 1)))
            select(target == current ? direction : target - current)
        case .edge(let direction): select(direction * frame.hits.count)
        case .read(.line(let direction)): reader.applyDirectDelta(Float(direction * 46), allowOverscroll: false)
        case .read(.page(let direction)): reader.applyDirectDelta(Float(direction) * reader.viewportExtent, allowOverscroll: false)
        case .read(.edge(let direction)):
            reader.applyDirectDelta(Float(direction) * reader.contentExtent, allowOverscroll: false)
        case .read(.message(let direction)):
            guard let transcript = frame.transcript else { return true }
            let next = book.message + direction
            guard transcript.messages.indices.contains(next) else { return true }
            let message = transcript.messages[next]
            book.pending = .init(messageID: message.messageId, utf16: 0, inset: -MetalTranscript.headerHeight)
            book.visitedMessage = next
            book.selection.clear()
            inspector?.follow(message: next)
        case .read(.match(let direction)):
            if frame.plan?.matches.isEmpty == false {
                book.visitedMessage = nil
                moveReader(direction > 0 ? "later" : "earlier")
            }
        case .preview(let direction):
            guard let inspector else { return false }
            if focus.hasPrefix("inspect-"), let index = Int(focus.dropFirst(8)) { inspector.select(index) }
            inspector.step(direction)
            if focus != "find" { setFocus("inspect-\(inspector.cursor)") }
            revealInspector = true
        case .previewEdge(let direction):
            guard let inspector, inspector.count > 0 else { return false }
            inspector.select(direction < 0 ? 0 : inspector.count - 1)
            if focus != "find" { setFocus("inspect-\(inspector.cursor)") }
            revealInspector = true
        case .visitFollowing:
            handleAction(id: "following", pointPt: .zero, modifiers: [], clickCount: 1)
        case .filter(let direction): moveFilter(direction)
        case .back where code != kVK_Escape:
            if pane == .reader, let hit = frame.selected {
                setFocus(Self.rowID(hit))
                revealSelection = true
            } else { setFocus("query") }
        case .enterReader:
            if frame.message != nil { setFocus("reader") }
        default: return false
        }
        return true
    }

    func handleKeyDown(_ event: KeyEvent) -> Bool {
        let code = Int(event.keyCode)
        if field.hasMarkedText() || local.hasMarkedText() || filters.input.hasMarkedText() { return false }
        if code == kVK_ANSI_L, event.modifiers == .command {
            lockArchive()
            return true
        }
        if code == kVK_ANSI_Comma, event.modifiers == .command {
            openDisplay()
            return true
        }
        let slash = code == kVK_ANSI_Slash
        if code == kVK_F1 || slash && (event.modifiers.contains(.command) ||
            (event.modifiers == .shift && textInputDelegate == nil)) {
            if filters.kind != nil { closeFilter() }
            if !event.isRepeat {
                if returnFocus != nil && !showingHelp { toggleDisplay() }
                toggleDisplay(help: true)
            }
            return true
        }
        if returnFocus != nil { return displayKey(event) }
        if filters.kind == nil, terminalKey(code, event) { return true }
        if event.modifiers.contains(.command) {
            if filters.kind != nil {
                guard [kVK_ANSI_0, kVK_ANSI_K, kVK_ANSI_F, kVK_ANSI_I, kVK_ANSI_R, kVK_ANSI_O].contains(code) else { return false }
                closeFilter()
                if code == kVK_ANSI_K { return true }
            }
            switch code {
            case kVK_Return, kVK_ANSI_KeypadEnter:
                guard frame.selected?.source != nil else { return false }
                if !event.isRepeat { handleAction(id: "source", pointPt: .zero, modifiers: [], clickCount: 1) }
            case kVK_ANSI_0:
                guard model.inventory != nil else { return false }
                model.resetFilters()
                setFocus("project")
            case kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3:
                guard model.inventory != nil else { return false }
                let mode: Request.Mode = code == kVK_ANSI_1 ? .exact : code == kVK_ANSI_2 ? .semantic : .hybrid
                model.request.mode = mode
            case kVK_ANSI_K:
                guard model.inventory != nil else { return false }
                setFocus(filterIDs.contains(focus) ? "query" : "project")
            case kVK_ANSI_I: toggleInspector()
            case kVK_ANSI_F where event.modifiers.contains(.shift): toggleInspector(find: true)
            case kVK_ANSI_C where event.modifiers.contains(.shift): return copyText(inspector?.quote)
            case kVK_ANSI_C: return copyReadOnlySelection()
            case kVK_ANSI_F: submitted = nil; setFocus("query"); field.beginEditing(selectAll: true)
            case kVK_ANSI_O: choose()
            case kVK_ANSI_R where event.modifiers == [.command, .shift]:
                if !event.isRepeat { synchronize() }
            case kVK_ANSI_R where event.modifiers == .command: reload()
            default: return false
            }
            return true
        }
        if filters.kind != nil {
            let old = filters.picker.cursor
            let handled = menuKey(event)
            if frame.effects.beam, filters.picker.cursor != old { beamStart = CACurrentMediaTime() }
            return handled
        }
        if filterIDs.contains(focus) {
            switch code {
            case kVK_RightArrow, kVK_LeftArrow: moveFilter(code == kVK_RightArrow ? 1 : -1); return true
            case kVK_UpArrow, kVK_DownArrow: return filterAction(focus)
            default: break
            }
        }
        if let inspector, focus == "find" || focus.hasPrefix("inspect-") {
            switch code {
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if focus.hasPrefix("inspect-"), let index = Int(focus.dropFirst(8)) { inspector.select(index) }
                if let target = inspector.visit() { visit(target) }
                return true
            case kVK_Space where local.isEditing: return false
            default: break
            }
        }
        switch code {
        case kVK_Tab:
            return tab(backward: event.modifiers.contains(.shift))
        case kVK_Escape:
            submitted = nil
            if inspector != nil { toggleInspector() }
            else if focus == "query" { field.clearText() }
            else { setFocus("query") }
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
            if code == kVK_Space && field.isEditing { return false }
            if focus.hasPrefix("hit-") {
                if let hit = frame.hits.first(where: { Self.rowID($0) == focus }), hit.id != model.selected?.id {
                    model.select(hit)
                } else if frame.message != nil { setFocus("reader") }
            } else if focus == "query" { submit() }
            else { handleAction(id: focus, pointPt: .zero, modifiers: [], clickCount: 1) }
        case kVK_UpArrow, kVK_DownArrow:
            let direction = code == kVK_DownArrow ? 1 : -1
            if focus == "reader" {
                reader.applyDirectDelta(Float(direction * 46), allowOverscroll: false)
            } else if !frame.pending, let hit = model.selected {
                if focus.hasPrefix("hit-") { model.step(direction) }
                setFocus(Self.rowID(model.selected ?? hit))
                revealSelection = true
            }
        case kVK_PageDown, kVK_PageUp:
            let amount: Float = code == kVK_PageDown ? 1 : -1
            if focus == "reader" {
                reader.applyDirectDelta(amount * reader.viewportExtent, allowOverscroll: false)
            } else if local.isEditing || focus.hasPrefix("inspect-") {
                inspection.applyDirectDelta(amount * inspection.viewportExtent, allowOverscroll: false)
            } else {
                results.applyDirectDelta(amount * results.viewportExtent, allowOverscroll: false)
            }
        default: return false
        }
        return true
    }

    func handleVerticalScroll(deltaY: Float, phase: NSEvent.Phase, momentumPhase: NSEvent.Phase,
                              isPrecise: Bool, viewportPt: CGSize) {
        if returnFocus != nil { return }
        if filters.kind != nil {
            filters.scroll.applyScrollInput(delta: deltaY, phase: phase, momentumPhase: momentumPhase, allowBounce: false)
            return
        }
        if phase == .began || phase == .mayBegin || !isPrecise {
            if let raw = canvas?.pointerPt {
                // ZeroKit sets pointerPt from the unmodified scroll event.
                let point = lens.scenePoint(raw, size: viewportPt)
                scrolling = inspectorRect.contains(point) ? "find" : textRect.contains(point) ? "reader" : "list"
            } else { scrolling = focus }
        }
        if scrolling == "find" || scrolling.hasPrefix("inspect-") {
            inspection.applyScrollInput(delta: deltaY, phase: phase, momentumPhase: momentumPhase, allowBounce: false)
        } else if scrolling == "reader" {
            reader.applyScrollInput(delta: deltaY, phase: phase, momentumPhase: momentumPhase, allowBounce: false)
        } else {
            results.applyScrollInput(delta: deltaY, phase: phase, momentumPhase: momentumPhase, allowBounce: false)
        }
    }

    func step(dt: Float, viewportPt: CGSize, now: CFTimeInterval) -> Bool {
        // Committing unchanged IME preedit text may not fire onTextChanged.
        if !field.hasMarkedText(), field.text != frame.query, model.request.query == frame.query {
            model.request.query = field.text
        }
        if local.isEditing, !local.hasMarkedText(), local.text != inspector?.query { searchInside(local.text) }
        if filters.input.isEditing { filters.search(filters.input.text) }
        let filterMoving = filters.scroll.step(dt: dt)
        let inspectorMoving = inspection.step(dt: dt)
        let listMoving = results.step(dt: dt)
        let animating = frame.effects.beam && (activityStart != nil || syncOrbitStart != nil || beamStart != nil)
        return reader.step(dt: dt) || listMoving || inspectorMoving || filterMoving || animating
    }
}

extension SearchPage {
    func openDisplay() {
        if returnFocus != nil && !showingHelp { return }
        if filters.kind != nil { closeFilter() }
        if showingHelp { toggleDisplay() }
        toggleDisplay()
        canvas?.requestRender()
    }

    func toggleDisplay(help: Bool = false) {
        if let saved = returnFocus {
            returnFocus = nil
            showingHelp = false
            let missing = frame.missingAction(saved) || saved == "clear-query" && frame.query.isEmpty
                || saved == "clear-find" && local.text.isEmpty
                || saved == "following" && inspector?.following == nil
                || ["origin", "earlier", "later"].contains(saved) && book.visitedMessage == nil && frame.plan?.matches.isEmpty != false
                || saved.hasPrefix("hit-") && !frame.hits.contains { Self.rowID($0) == saved }
                || ["reader", "source", "inspect"].contains(saved) && frame.message == nil
                || inspector == nil && (["find", "previous", "next", "close-inspector", "quote"].contains(saved) || saved.hasPrefix("inspect-"))
            setFocus(missing ? "query" : saved)
        } else {
            submitted = nil
            returnFocus = focus
            showingHelp = help
            setFocus(help ? "done" : "glow")
        }
    }

    private func saveLevel(_ id: String, step: Int) {
        let level = Double(min(20, max(0, step))) / 20
        if id == "beam" {
            beamStart = level > 0 ? CACurrentMediaTime() : nil
            saveEffect("display.beamBrightness", level)
            canvas?.requestRender()
        } else {
            saveEffect("display." + id, level)
        }
    }

    func changeDisplay(_ delta: Int) {
        guard frame.allows(focus) else { return }
        let values = frame.effects
        switch focus {
        case "glow", "lines", "lens", "beam":
            let current = values.level(focus)
            let step = Int((current * 20).rounded()) + delta
            saveLevel(focus, step: step)
        case "defaults":
            let defaults = DisplayEffects()
            saveEffect("display.glow", defaults.glow)
            if frame.allows("lens") { saveEffect("display.lens", defaults.lens) }
            if frame.allows("lines") { saveEffect("display.lines", defaults.lines) }
            if frame.allows("beam") { saveEffect("display.beamBrightness", defaults.beamBrightness) }
        case "preview":
            if values.beam { beamStart = CACurrentMediaTime(); canvas?.requestRender() }
        case "done": toggleDisplay()
        default: break
        }
    }

    func displayKey(_ event: KeyEvent) -> Bool {
        if event.modifiers.contains(.command) { return false }
        let code = Int(event.keyCode)
        if showingHelp {
            if [kVK_Escape, kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space].contains(code) { toggleDisplay() }
            return true
        }
        switch code {
        case kVK_Escape: toggleDisplay()
        case kVK_Tab, kVK_DownArrow, kVK_UpArrow:
            let back = code == kVK_UpArrow || code == kVK_Tab && event.modifiers.contains(.shift)
            let ids = Self.controls.filter(frame.allows)
            let i = ids.firstIndex(of: focus) ?? 0
            setFocus(ids[(i + (back ? -1 : 1) + ids.count) % ids.count])
        case kVK_LeftArrow, kVK_RightArrow:
            if ["glow", "lines", "lens", "beam"].contains(focus) { changeDisplay(code == kVK_LeftArrow ? -1 : 1) }
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space: changeDisplay(1)
        default: break
        }
        return true
    }
}
