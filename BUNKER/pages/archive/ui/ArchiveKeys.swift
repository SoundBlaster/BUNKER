import AppKit
import Carbon.HIToolbox
import DialogSearch

/// Key positions keep the terminal bindings usable with a Russian input source.
enum ArchiveKey: Equatable {
    case help, search, clear, submit, enterReader, back, filters, activateFilter
    case toggleInspector, findInConversation, preview(Int), previewEdge(Int), visit, visitFollowing
    case cycle(Int), filter(Int), selectMode(Request.Mode), reset, select(Int), page(Int), edge(Int)
    case read(ReadingCommand.Action)

    static func resolve(_ code: Int, modifiers flags: NSEvent.ModifierFlags,
                        in pane: ArchiveNavigation.Pane) -> Self? {
        let modifiers = flags.intersection([.command, .shift, .control, .option])
        let shift = modifiers == .shift
        if modifiers == [.command, .shift], code == kVK_ANSI_F { return .findInConversation }
        if pane == .inspector, (modifiers == .command || modifiers == [.command, .shift]),
           code == kVK_ANSI_G { return .preview(modifiers.contains(.shift) ? -1 : 1) }
        if pane == .inspector, modifiers == .option, code == kVK_DownArrow { return .visitFollowing }
        if pane == .reader && modifiers == .option {
            switch code {
            case kVK_UpArrow: return .read(.message(-1))
            case kVK_DownArrow: return .read(.message(1))
            default: return nil
            }
        }
        if modifiers == .command {
            switch code {
            case kVK_ANSI_F: return .search
            case kVK_ANSI_I: return .toggleInspector
            case kVK_ANSI_Slash: return .help
            case kVK_ANSI_K: return .filters
            case kVK_ANSI_1: return .selectMode(.exact)
            case kVK_ANSI_2: return .selectMode(.semantic)
            case kVK_ANSI_3: return .selectMode(.hybrid)
            case kVK_ANSI_0: return .reset
            case kVK_UpArrow, kVK_DownArrow:
                return boundary(code == kVK_UpArrow ? -1 : 1, in: pane)
            default: return nil
            }
        }
        guard modifiers.isEmpty || shift else { return nil }
        if code == kVK_Tab { return .cycle(shift ? -1 : 1) }
        if code == kVK_F1 || (pane != .query && pane != .inspector && code == kVK_ANSI_Slash && shift) { return .help }
        if code == kVK_Escape { return pane == .query ? .clear : .back }
        if pane == .inspector {
            guard !shift else { return nil }
            switch code {
            case kVK_Return, kVK_ANSI_KeypadEnter: return .visit
            case kVK_UpArrow: return .preview(-1)
            case kVK_DownArrow: return .preview(1)
            default: return nil
            }
        }
        if pane == .query {
            guard !shift else { return nil }
            switch code {
            case kVK_Return, kVK_ANSI_KeypadEnter: return .submit
            case kVK_UpArrow: return .select(-1)
            case kVK_DownArrow: return .select(1)
            case kVK_PageUp: return .page(-1)
            case kVK_PageDown: return .page(1)
            default: return nil
            }
        }
        if code == kVK_ANSI_Slash { return .search }
        if pane == .filters {
            switch code {
            case kVK_LeftArrow, kVK_ANSI_H: return .filter(-1)
            case kVK_RightArrow, kVK_ANSI_L: return .filter(1)
            case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space, kVK_DownArrow: return .activateFilter
            default: return nil
            }
        }
        switch code {
        case kVK_LeftArrow, kVK_ANSI_H: return .back
        case kVK_UpArrow, kVK_ANSI_K: return pane == .reader ? .read(.line(-1)) : .select(-1)
        case kVK_DownArrow, kVK_ANSI_J: return pane == .reader ? .read(.line(1)) : .select(1)
        case kVK_PageUp, kVK_PageDown, kVK_Space:
            let direction = code == kVK_PageUp || (code == kVK_Space && shift) ? -1 : 1
            return pane == .reader ? .read(.page(direction)) : .page(direction)
        case kVK_Home, kVK_End, kVK_ANSI_G:
            return boundary(code == kVK_End || (code == kVK_ANSI_G && shift) ? 1 : -1, in: pane)
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_RightArrow, kVK_ANSI_L:
            return pane == .results ? .enterReader : nil
        case kVK_ANSI_N: return .read(.match(shift ? -1 : 1))
        case kVK_ANSI_LeftBracket: return .select(-1)
        case kVK_ANSI_RightBracket: return .select(1)
        default: return nil
        }
    }

    private static func boundary(_ direction: Int, in pane: ArchiveNavigation.Pane) -> Self? {
        switch pane {
        case .reader: .read(.edge(direction))
        case .results: .edge(direction)
        case .inspector: .previewEdge(direction)
        default: nil
        }
    }

    var repeats: Bool {
        switch self {
        case .select, .page, .filter, .read, .preview: true
        default: false
        }
    }
}
