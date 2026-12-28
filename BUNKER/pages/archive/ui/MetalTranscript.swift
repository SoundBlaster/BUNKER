import AppKit
import DialogSearch
import ZeroKitCore
import ZeroKitMac

@MainActor
final class MetalTranscript {
    static let lineHeight = 23
    static let headerHeight: Float = 41

    struct Position {
        let messageID: String
        let utf16: Int
        let inset: Float
    }

    struct Row {
        let lines: [WrappedLine]
        let starts: [Int]
        let highlights: IndexSet
        let header: Float
    }

    let selection = NativeTextSelection()
    weak var atlas: GlyphAtlas?
    var body = CGRect.zero
    var layout = VirtualListLayout()
    var rows = [Int: Row]()
    var width: CGFloat = 0
    var pending: Position?
    var current: Position?
    var message = 0
    var fragment: Int?
    var visitedMessage: Int?
    var localTerm = ""
    var localRange: (message: Int, range: Range<Int>)?
    var bases = [Int]()

    func prepare(plan: ReadingPlan, transcript: Transcript, width: CGFloat, height: Float,
                 term: String, atlas: GlyphAtlas, axis: inout ScrollAxisState) -> Range<Int> {
        self.atlas = atlas
        let blocks = plan.blocks
        if self.width != width {
            pending = pending ?? current
            self.width = width
            rows.removeAll()
            var base = 0
            bases = blocks.map { block in
                if block.first { base = 0 }
                defer { base += block.text.utf16.count }
                return base
            }
            layout.rebuild(heights: blocks.map {
                let chars = max(1, Int(width / 10))
                return Float(max(1, ($0.text.utf16.count + chars - 1) / chars) * Self.lineHeight) + ($0.first ? Self.headerHeight : 0)
            })
        }
        func measure(_ i: Int, _ offset: inout Float) {
            guard rows[i] == nil else { return }
            let block = blocks[i]
            let lines = atlas.wrapLines(text: block.text, role: .mono, sizePt: 16, maxWidthPt: width)
            let text = block.text as NSString
            var cursor = 0
            let starts = lines.map { line -> Int in
                let range = text.range(of: line.text, options: .literal,
                                       range: NSRange(location: cursor, length: text.length - cursor))
                guard range.location != NSNotFound else {
                    let start = cursor
                    cursor = min(text.length, cursor + 1)
                    return bases[i] + start
                }
                cursor = NSMaxRange(range)
                if cursor < text.length, text.character(at: cursor) == 10 { cursor += 1 }
                return bases[i] + range.location
            }
            let header: Float = block.first ? Self.headerHeight : 0
            let matches = ReaderMatches(text: block.text, term: term, offset: nil, wrapped: lines)
            var highlights = matches.lines
            // A local phrase can cross a boundary chosen for the global query.
            if let localRange, localRange.message == block.index {
                for j in starts.indices {
                    let span = starts[j]..<(starts[j] + lines[j].text.utf16.count)
                    if span.overlaps(localRange.range) { highlights.insert(j) }
                }
            }
            rows[i] = Row(lines: lines, starts: starts, highlights: highlights, header: header)
            layout.updateHeightPreservingAnchor(at: i, to: header + Float(lines.count * Self.lineHeight),
                                                scrollOffsetY: &offset, viewportHeight: height, pinBottomThresholdPt: -1)
        }
        var offset = axis.offset
        if let target = pending {
            pending = nil
            if let m = transcript.messages.firstIndex(where: { $0.messageId == target.messageID }),
               let i = blocks.lastIndex(where: { $0.index == m && bases[$0.id] <= target.utf16 }) {
                measure(i, &offset)
                if let row = rows[i] {
                    let line = row.starts.lastIndex(where: { $0 <= target.utf16 }) ?? 0
                    offset = max(0, layout.topY(for: i) + row.header + Float(line * Self.lineHeight) + target.inset)
                }
            }
        }
        var visible: Range<Int>
        repeat {
            offset = min(max(0, offset), max(0, layout.totalHeight - height))
            visible = layout.visibleRange(scrollOffsetY: offset, viewportHeight: height)
            if visible.allSatisfy({ rows[$0] != nil }) { break }
            for i in visible { measure(i, &offset) }
        } while true
        axis.updateExtents(content: layout.totalHeight, viewport: height)
        axis.offset = offset
        let top = layout.index(atY: offset)
        if let row = rows[top], !row.starts.isEmpty {
            message = blocks[top].index
            let dy = offset - layout.topY(for: top) - row.header
            let line = min(row.starts.count - 1, max(0, Int(dy / Float(Self.lineHeight))))
            current = Position(messageID: transcript.messages[message].messageId, utf16: row.starts[line],
                               inset: dy - Float(line * Self.lineHeight))
        }
        if rows.count > max(64, visible.count * 3) { rows = rows.filter { visible.contains($0.key) } }
        return visible
    }
}

extension SearchPage {
    func toggleInspector(find: Bool = false) {
        if inspector != nil && !find {
            closeInspector()
            setFocus("reader")
            return
        }
        guard let transcript = frame.transcript, let hit = frame.selected, !transcript.messages.isEmpty else { return }
        if inspector == nil {
            let pendingIndex = book.pending.flatMap { position in
                transcript.messages.firstIndex { $0.messageId == position.messageID }
            }
            inspector = ConversationInspector(hit: hit, transcript: transcript, message: pendingIndex ?? book.message)
            revealInspector = true
        }
        setFocus("find")
        local.beginEditing(selectAll: true)
    }

    func closeInspector() {
        localTask?.cancel()
        inspector = nil
        previews = InspectorPreviews()
        local.endEditing()
        local.syncExternalText("")
        inspection = ScrollAxisState()
        inspectorRect = .zero
        book.localTerm = ""
        book.localRange = nil
        book.rows.removeAll()
    }

    func searchInside(_ value: String) {
        guard let inspector, inspector.query != value else { return }
        localTask?.cancel()
        inspector.query = value
        inspection = ScrollAxisState()
        revealInspector = true
        localTask = Task { [weak self] in
            let destination = await inspector.search()
            guard let self, !Task.isCancelled, self.inspector === inspector else { return }
            if let destination { visit(destination) }
            canvas?.requestRender()
        }
    }

    func visit(_ location: Transcript.Location) {
        guard let inspector else { return }
        let message = inspector.transcript.messages[location.message]
        let start = location.range?.lowerBound.utf16Offset(in: message.content) ?? 0
        // Centre a local match with surrounding context, preserving the source anchor on resize.
        let inset: Float = location.range == nil ? -MetalTranscript.headerHeight : -max(MetalTranscript.headerHeight, Float(textRect.height - 112) * 0.56)
        book.pending = .init(messageID: message.messageId, utf16: start, inset: inset)
        book.visitedMessage = location.message
        book.localTerm = inspector.term
        book.localRange = location.range.map { (location.message, start..<$0.upperBound.utf16Offset(in: message.content)) }
        book.rows.removeAll()
        book.selection.clear()
        reader = ScrollAxisState()
        setFocus("reader")
    }

    func moveReader(_ action: String) {
        guard let plan = frame.plan, !plan.blocks.isEmpty, let transcript = frame.transcript else { return }
        let direction = action == "later" ? 1 : -1
        let block: ReadingPlan.Block
        if action == "origin" {
            block = plan.blocks[plan.anchor ?? 0]
            book.fragment = nil
            book.visitedMessage = nil
        } else if let message = book.visitedMessage {
            let next = min(frame.total - 1, max(0, message + direction))
            guard let target = plan.blocks.first(where: { $0.index == next }) else { return }
            block = target
            book.visitedMessage = next
        } else {
            guard !plan.matches.isEmpty else { return }
            let index = (book.fragment ?? plan.matches.firstIndex(of: plan.anchor ?? -1) ?? 0)
            let next = (index + direction + plan.matches.count) % plan.matches.count
            book.fragment = next
            block = plan.blocks[plan.matches[next]]
        }
        let message = transcript.messages[block.index]
        book.pending = .init(messageID: message.messageId,
                             utf16: block.sourceRange.lowerBound.utf16Offset(in: message.content), inset: block.first ? -MetalTranscript.headerHeight : 0)
        book.localRange = nil
        book.localTerm = ""
        book.rows.removeAll()
        book.selection.clear()
        inspector?.follow(message: block.index)
        setFocus("reader")
    }

    func canCopyReadOnlySelection() -> Bool { focus == "reader" && book.selection.hasSelection }

    func selectedContent() -> String {
        guard let transcript = frame.transcript else { return "" }
        return book.selection.selectedText { i in
            transcript.messages.indices.contains(i) ? transcript.messages[i].content : nil
        }
    }

    func copyReadOnlySelection() -> Bool {
        guard canCopyReadOnlySelection() else { return false }
        return copyText(selectedContent())
    }

    @discardableResult
    func copyText(_ text: String?) -> Bool {
        guard let text, !text.isEmpty else { return false }
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(text, forType: .string)
    }
}

/// Measure just the viewport and the keyboard destination. A long transcript
/// must not require shaping all its excerpts when opening the inspector.
@MainActor
final class InspectorPreviews {
    static let fontSize: CGFloat = 12.8

    struct Row {
        let text: String
        let lines: [String]
        var height: Float { Float(41 + max(1, lines.count) * 18) }
    }

    private weak var owner: ConversationInspector?
    private var term = ""
    private var width: CGFloat = 0
    private var count = 0
    private(set) var layout = VirtualListLayout()
    private(set) var rows = [Int: Row]()

    func prepare(_ inspector: ConversationInspector, zone: CGRect, ctx: RenderContext,
                 axis: inout ScrollAxisState, reveal: inout Bool) -> Range<Int> {
        let total = inspector.count + (inspector.following == nil ? 0 : 1)
        let height = Float(zone.height)
        let target = inspector.showingNext ? inspector.count : inspector.cursor
        if owner !== inspector || width != zone.width || term != inspector.term || count != total {
            owner = inspector
            width = zone.width
            count = total
            term = inspector.term
            rows.removeAll()
            layout.rebuild(heights: Array(repeating: 95, count: total))
            reveal = true
        }
        var offset = min(max(0, axis.offset), max(0, layout.totalHeight - height))
        func measure(_ i: Int) {
            guard rows[i] == nil else { return }
            let following = i == inspector.count
            guard let location = following ? inspector.following : inspector.location(at: i) else { return }
            let text = inspector.transcript.excerpt(at: location)?.text ?? ""
            let wrapped = ctx.atlas.wrapLines(text: text, role: .mono, sizePt: Self.fontSize, maxWidthPt: max(1, width - 31))
            let limit = following ? 6 : 3
            var lines = wrapped.prefix(limit).map(\.text)
            if wrapped.count > limit { lines[limit - 1] = String(lines[limit - 1].dropLast()) + "…" }
            let row = Row(text: text, lines: lines)
            rows[i] = row
            layout.updateHeightPreservingAnchor(at: i, to: row.height, scrollOffsetY: &offset,
                                                viewportHeight: height, pinBottomThresholdPt: -1)
        }
        if reveal && !inspector.searching && (0..<total).contains(target) {
            measure(target)
            let top = layout.topY(for: target)
            offset = min(top, max(offset, top + (rows[target]?.height ?? 0) - height))
            reveal = false
        }
        // Heights may shrink, bringing more rows into view at either end.
        var visible = 0..<0
        repeat {
            offset = min(max(0, offset), max(0, layout.totalHeight - height))
            let range = layout.visibleRange(scrollOffsetY: offset, viewportHeight: height, overscan: 0)
            if range == visible { break }
            visible = range
            for index in range { measure(index) }
        } while true
        axis.updateExtents(content: layout.totalHeight, viewport: height)
        axis.offset = offset
        return visible
    }
}
