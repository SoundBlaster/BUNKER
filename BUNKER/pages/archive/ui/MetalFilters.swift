import AppKit
import Carbon.HIToolbox
import DialogSearch
import SiloInteraction
import ZeroKitCore
import ZeroKitMac

extension Request.Mode {
    var terminalTitle: String {
        switch self {
        case .exact: "ТОЧНЫЙ"
        case .semantic: "ПО СМЫСЛУ"
        case .hybrid: "ГИБРИДНЫЙ"
        }
    }
}

@MainActor
final class MetalFilters {
    let input = ZeroKitTextFieldController(regionID: "project-search", placeholder: "ПОИСК ПРОЕКТА",
                                           fontSizePt: 14, fontRole: ControlFont.archive.role, maxLength: 256)
    var kind: FilterMenuKind?
    var picker = SiloSelectState(options: [], selected: nil)
    var scroll = ScrollAxisState()
    var reveal = false
    var pageSize = 1
    static let row: Float = 32

    func search(_ value: String) {
        guard kind == .project, !input.hasMarkedText(), value != picker.query else { return }
        picker.search(value)
        scroll = ScrollAxisState()
        reveal = true
    }

    func configure(height: CGFloat) {
        pageSize = max(1, Int(height / CGFloat(Self.row)))
        scroll.updateExtents(content: Float(picker.matches.count) * Self.row, viewport: Float(height))
        if reveal {
            let top = Float(picker.cursor) * Self.row
            scroll.offset = min(top, max(0, max(scroll.offset, top + Self.row - Float(height))))
            scroll.targetOffset = nil
            scroll.velocity = 0
            reveal = false
        }
    }
}

extension SearchPage {
    var filterIDs: [String] {
        ["exact", "semantic", "hybrid", "project", "role", "period"] + (model.request.hasFilters ? ["reset"] : [])
    }

    func moveFilter(_ delta: Int) {
        let ids = filterIDs
        guard let index = ids.firstIndex(of: focus) else { return }
        setFocus(ids[(index + delta + ids.count) % ids.count])
    }

    func closeFilter(accept index: Int? = nil) {
        guard let kind = filters.kind else { return }
        filters.kind = nil
        filters.input.endEditing()
        filters.scroll = ScrollAxisState()
        if let index { kind.apply(index, from: filters.picker, to: model) }
        setFocus(kind.rawValue)
    }

    func filterAction(_ id: String) -> Bool {
        if filters.kind != nil {
            if id == "project-search" { setFocus(id) }
            else if id.hasPrefix("option-"), let index = Int(id.dropFirst(7)), filters.picker.matches.contains(index) {
                closeFilter(accept: index)
            } else { closeFilter() }
            return true
        }
        guard filterIDs.contains(id), model.inventory != nil else { return false }
        if let kind = FilterMenuKind(rawValue: id) {
            filters.picker = kind.selection(in: model)
            filters.kind = kind
            filters.reveal = true
            filters.input.syncExternalText("")
            setFocus(kind == .project ? "project-search" : id)
        } else if let mode = Request.Mode(rawValue: id) {
            model.request.mode = mode
            setFocus(id)
        } else {
            model.resetFilters()
            setFocus("project")
        }
        return true
    }

    func menuKey(_ event: KeyEvent) -> Bool {
        guard let kind = filters.kind else { return false }
        let code = Int(event.keyCode)
        let count = filters.picker.matches.count
        switch code {
        case kVK_Escape: closeFilter()
        case kVK_Tab:
            closeFilter()
            return tab(backward: event.modifiers.contains(.shift))
        case kVK_Space where kind == .project: return false
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
            if let index = filters.picker.highlighted { closeFilter(accept: index) }
        case kVK_UpArrow: filters.picker.move(by: -1)
        case kVK_DownArrow: filters.picker.move(by: 1)
        case kVK_Home: filters.picker.move(by: -count)
        case kVK_End: filters.picker.move(by: count)
        case kVK_PageUp: filters.picker.move(by: -filters.pageSize)
        case kVK_PageDown: filters.picker.move(by: filters.pageSize)
        default: return false
        }
        filters.reveal = true
        return true
    }
}
