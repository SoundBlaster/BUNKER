import AppKit
import Carbon.HIToolbox
import DialogSearch
import SiloZeroKit
import SwiftUI
import ZeroKitCore
import ZeroKitMac

/// The snapshot is read in SwiftUI so asynchronous model updates wake an idle canvas.
struct MetalSearch: View {
    let model: ArchiveModel
    let choose: () -> Void
    let reload: () -> Void

    var body: some View {
        let state = SearchFrame(model)
        SiloInteractiveSurface(makePage: { SearchPage(model: model) }) { page, canvas in
            page.choose = choose
            page.reload = reload
            page.update(state, canvas: canvas)
        }
    }
}

struct SearchFrame {
    let hits: [Hit]
    let selected: Hit?
    let query: String
    let term: String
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

    @MainActor init(_ model: ArchiveModel) {
        query = model.request.query
        term = model.displayed.term
        pending = model.loading || model.searching || model.request != model.displayed && model.inventory != nil
        hits = pending ? [] : model.hits
        selected = pending ? nil : model.selected
        count = model.inventory?.recent.count
        error = model.error ?? model.readError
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
    var choose: () -> Void = {}
    var reload: () -> Void = {}
    let field = ZeroKitTextFieldController(regionID: "query", placeholder: "ПОИСК ПО АРХИВУ",
                                          fontSizePt: 17, fontRole: .monoMedium, maxLength: 256)
    var textInputDelegate: ZeroKitTextInputDelegate? { local.isEditing ? local : field.isEditing ? field : nil }
    private(set) var focus = "query"
    var results = ScrollAxisState()
    var reader = ScrollAxisState()
    var listRect = CGRect.zero
    var textRect = CGRect.zero
    var book = MetalTranscript()
    var inspector: ConversationInspector?
    var inspection = ScrollAxisState()
    var inspectorRect = CGRect.zero
    var localTask: Task<Void, Never>?
    let local = ZeroKitTextFieldController(regionID: "find", placeholder: "В ЭТОЙ БЕСЕДЕ",
                                          fontSizePt: 14, fontRole: .monoMedium, maxLength: 256)
    var revealInspector = true
    var revealSelection = true
    private var scrolling = "list"
    private var bookmarks = [UUID: (String, MetalTranscript.Position)]()
    private var submitted: Request?
    static let rowHeight: CGFloat = 62

    init(model: ArchiveModel) {
        self.model = model
        frame = SearchFrame(model)
        field.syncExternalText(frame.query)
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
        self.canvas = canvas
        field.canvasView = canvas
        if !field.hasMarkedText(), field.text != next.query { field.syncExternalText(next.query) }
        local.canvasView = canvas
        if initial || next.readingID != frame.readingID || next.message?.messageId != frame.message?.messageId {
            if let id = frame.selected?.id, let position = book.current {
                bookmarks[id] = (frame.term, position)
            }
            closeInspector()
            book = MetalTranscript()
            reader = ScrollAxisState()
            if let hit = next.selected, let message = next.message {
                if let saved = bookmarks[hit.id], saved.0 == next.term,
                   next.transcript?.messages.contains(where: { $0.messageId == saved.1.messageID }) == true {
                    book.pending = saved.1
                } else {
                    let text = message.content
                    let start = hit.offset.flatMap { text.index(text.startIndex, offsetBy: max(0, $0), limitedBy: text.endIndex) }
                        ?? text.localizedStandardRange(of: next.term)?.lowerBound ?? text.startIndex
                    book.pending = .init(messageID: message.messageId, utf16: start.utf16Offset(in: text), inset: -38)
                }
            }
            if focus == "find" || focus.hasPrefix("inspect") || focus == "quote" {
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
        if let submitted {
            if submitted != model.request { self.submitted = nil }
            else if !next.pending {
                self.submitted = nil
                if let hit = next.selected { setFocus(Self.rowID(hit)) }
            }
        }
        frame = next
    }

    static func rowID(_ hit: Hit) -> String { "hit-" + hit.id.uuidString }

    func setFocus(_ id: String) {
        focus = id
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
        switch id {
        case "open": choose()
        case "reload": reload()
        case "submit": submit()
        case "query", "reader", "find": setFocus(id)
        case "inspect": toggleInspector()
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
        if inspector != nil, local.textFieldRectPt?.contains(pointPt) == true {
            setFocus("find")
            local.handleMouseDown(at: pointPt, clickCount: clickCount, extendSelection: modifiers.contains(.shift))
            return true
        }
        if book.body.contains(pointPt), let atlas = book.atlas {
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
        if book.selection.isDragging, let atlas = book.atlas {
            book.selection.updateDrag(at: pointPt, atlas: atlas)
        } else if local.isEditing { local.handleMouseDragged(to: pointPt) }
        else { field.handleMouseDragged(to: pointPt) }
    }
    func handlePointerUp(pointPt: CGPoint) {
        book.selection.endDrag()
        local.handleMouseUp()
        field.handleMouseUp()
    }
    func isWindowDragRegion(pointPt: CGPoint) -> Bool { pointPt.y < 46 }

    func handleKeyDown(_ event: KeyEvent) -> Bool {
        let code = Int(event.keyCode)
        if field.hasMarkedText() || local.hasMarkedText() { return false }
        if event.modifiers.contains(.command) {
            switch code {
            case kVK_ANSI_I: toggleInspector()
            case kVK_ANSI_F where event.modifiers.contains(.shift): toggleInspector(find: true)
            case kVK_ANSI_C where event.modifiers.contains(.shift): return copyText(inspector?.quote)
            case kVK_ANSI_C: return copyReadOnlySelection()
            case kVK_ANSI_F: submitted = nil; setFocus("query"); field.beginEditing(selectAll: true)
            case kVK_ANSI_O: choose()
            case kVK_ANSI_R: reload()
            default: return false
            }
            return true
        }
        if let inspector, focus == "find" || focus.hasPrefix("inspect-") {
            switch code {
            case kVK_DownArrow, kVK_UpArrow:
                if focus.hasPrefix("inspect-"), let index = Int(focus.dropFirst(8)) { inspector.select(index) }
                inspector.step(code == kVK_DownArrow ? 1 : -1)
                if focus.hasPrefix("inspect-") { setFocus("inspect-\(inspector.cursor)") }
                revealInspector = true
                return true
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
            guard let scene = canvas?.lastScene,
                  let id = FocusCoordinator.nextTabFocus(in: scene, currentID: focus,
                                                         backward: event.modifiers.contains(.shift)) else { return false }
            setFocus(id)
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
        if phase == .began || phase == .mayBegin || !isPrecise {
            if let point = canvas?.pointerPt {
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
        let inspectorMoving = inspection.step(dt: dt)
        let listMoving = results.step(dt: dt)
        return reader.step(dt: dt) || listMoving || inspectorMoving
    }
}
