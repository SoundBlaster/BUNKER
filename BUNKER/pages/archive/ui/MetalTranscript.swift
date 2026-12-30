import AppKit
import DialogSearch
import SiloZeroKit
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
        var messageIndex: Int? = nil

        func resolve(in transcript: Transcript) -> Int? {
            if let messageIndex, transcript.messages.indices.contains(messageIndex),
               transcript.messages[messageIndex].messageId == messageID { return messageIndex }
            return transcript.messages.firstIndex { $0.messageId == messageID }
        }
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
    private var list = SiloVirtualList()
    var layout: VirtualListLayout { list.layout }
    var rows = [Int: Row]()
    var width: CGFloat = 0
    var pending: Position?
    var current: Position?
    var message = 0
    var fragment: Int?
    var visitedMessage: Int?
    var localTerm = ""
    var localRange: (message: Int, range: Range<Int>)?
    private(set) var bases = [Int]()
    private var lengths = [Int]()
    private(set) var measurements = 0

    private func indexSources(in plan: ReadingPlan) {
        // One immutable plan per book. A resize changes estimated line counts only.
        guard lengths.isEmpty else { return }
        var base = 0
        lengths = plan.blocks.map { block in
            if block.first { base = 0 }
            bases.append(base)
            let length = block.text.utf16.count
            base += length
            return length
        }
    }

    /// ReadingPlan orders blocks by message, then by UTF-16 source position.
    func blockIndex(for message: Int, utf16: Int, in plan: ReadingPlan) -> Int? {
        indexSources(in: plan)
        var low = 0, high = plan.blocks.count
        while low < high {
            let mid = low + (high - low) / 2
            let block = plan.blocks[mid]
            if block.index < message || (block.index == message && bases[mid] <= utf16) {
                low = mid + 1
            } else {
                high = mid
            }
        }
        guard low > 0, plan.blocks[low - 1].index == message else { return nil }
        return low - 1
    }

    func prepare(plan: ReadingPlan, transcript: Transcript, width: CGFloat, height: Float,
                 term: String, atlas: GlyphAtlas, axis: inout ScrollAxisState) -> Range<Int> {
        self.atlas = atlas
        let blocks = plan.blocks
        indexSources(in: plan)
        if self.width != width {
            pending = pending ?? current
            self.width = width
            rows.removeAll()
            let chars = max(1, Int(width / 10))
            list.rebuild(heights: blocks.map { block in
                let lines = max(1, (lengths[block.id] + chars - 1) / chars)
                return Float(lines * Self.lineHeight) + (block.first ? Self.headerHeight : 0)
            })
        }
        func measure(_ i: Int) -> Float? {
            guard rows[i] == nil else { return nil }
            measurements += 1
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
            return header + Float(lines.count * Self.lineHeight)
        }
        let position = pending
        pending = nil
        let target = position.flatMap { location -> Int? in
            guard let m = location.resolve(in: transcript) else { return nil }
            return blockIndex(for: m, utf16: location.utf16, in: plan)
        }
        let visible = list.prepare(axis: &axis, viewport: height, overscan: 120, target: target, inset: { [self] i in
            guard let position, let row = rows[i] else { return 0 }
            let line = row.starts.lastIndex { $0 <= position.utf16 } ?? 0
            return row.header + Float(line * Self.lineHeight) + position.inset
        }, measure: measure)
        let offset = axis.offset
        let top = layout.index(atY: offset)
        if let row = rows[top], !row.starts.isEmpty {
            message = blocks[top].index
            let dy = offset - layout.topY(for: top) - row.header
            let line = min(row.starts.count - 1, max(0, Int(dy / Float(Self.lineHeight))))
            let id = transcript.messages[message].messageId
            let start = row.starts[line]
            let end = line + 1 < row.starts.count ? row.starts[line + 1] : bases[top] + lengths[top]
            // A reflow can place the source position midway through a wider line.
            // Keep that position rather than repeatedly rounding it back to the line start.
            let source = position ?? current
            let utf16 = source.flatMap { point in
                point.messageID == id && point.utf16 >= start && point.utf16 < end ? point.utf16 : nil
            }
            current = Position(messageID: id, utf16: utf16 ?? start, inset: dy - Float(line * Self.lineHeight),
                               messageIndex: message)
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
            let pendingIndex = book.pending?.resolve(in: transcript)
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
        book.pending = .init(messageID: message.messageId, utf16: start, inset: inset, messageIndex: location.message)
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
            guard let index = book.blockIndex(for: next, utf16: 0, in: plan) else { return }
            block = plan.blocks[index]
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
                             utf16: block.sourceRange.lowerBound.utf16Offset(in: message.content), inset: block.first ? -MetalTranscript.headerHeight : 0,
                             messageIndex: block.index)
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
    private var list = SiloVirtualList()
    var layout: VirtualListLayout { list.layout }
    private(set) var rows = [Int: Row]()

    func prepare(_ inspector: ConversationInspector, zone: CGRect, ctx: RenderContext,
                 axis: inout ScrollAxisState, reveal: inout Bool) -> Range<Int> {
        let total = inspector.count + (inspector.following == nil ? 0 : 1)
        let height = Float(zone.height)
        let target = inspector.showingNext ? inspector.count : inspector.cursor
        let changed = owner !== inspector || term != inspector.term || count != total
        var anchor: Int?
        var inset: Float = 0
        if changed || width != zone.width {
            if !changed && !reveal && total > 0 {
                let top = layout.index(atY: axis.offset)
                anchor = top
                inset = axis.offset - layout.topY(for: top)
            }
            owner = inspector
            width = zone.width
            count = total
            term = inspector.term
            rows.removeAll()
            list.rebuild(heights: Array(repeating: 95, count: total))
            if changed { reveal = true }
        }
        func measure(_ i: Int) -> Float? {
            guard rows[i] == nil else { return nil }
            let following = i == inspector.count
            guard let location = following ? inspector.following : inspector.location(at: i) else { return nil }
            let text = inspector.transcript.excerpt(at: location)?.text ?? ""
            let wrapped = ctx.atlas.wrapLines(text: text, role: .mono, sizePt: Self.fontSize, maxWidthPt: max(1, width - 31))
            let limit = following ? 6 : 3
            var lines = wrapped.prefix(limit).map(\.text)
            if wrapped.count > limit { lines[limit - 1] = String(lines[limit - 1].dropLast()) + "…" }
            let row = Row(text: text, lines: lines)
            rows[i] = row
            return row.height
        }
        let destination = reveal && !inspector.searching && (0..<total).contains(target) ? target : nil
        if destination != nil { reveal = false }
        let visible = list.prepare(axis: &axis, viewport: height, target: destination ?? anchor,
                                   inset: anchor == nil ? nil : { [self] i in
            min(inset, max(0, (rows[i]?.height ?? 1) - 1))
        }, measure: measure)
        if rows.count > max(64, visible.count * 3) { rows = rows.filter { visible.contains($0.key) } }
        return visible
    }
}
