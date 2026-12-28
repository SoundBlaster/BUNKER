import AppKit
import DialogSearch
import ZeroKitCore

private typealias Ink = SIMD4<Float>
private let mint = Ink(0.32, 0.88, 0.72, 1)
private let light = Ink(0.76, 0.92, 0.96, 1)
private let dim = Ink(0.5, 0.69, 0.72, 1)
private let rule = Ink(0.11, 0.32, 0.30, 1)
private let wash = Ink(0.045, 0.17, 0.16, 1)
private let base = Ink(0.015, 0.055, 0.07, 1)
private let gold = Ink(1, 0.84, 0.5, 1)

// ZeroKit trims whitespace at soft breaks. Map visible spans back to the original
// message in order so repeated lines and multi-line phrases retain their positions.
struct ReaderMatches {
    var lines = IndexSet()
    var anchor: Int?

    init(text: String, term: String, offset: Int?, wrapped: [WrappedLine]) {
        guard !term.isEmpty else { return }
        let target = offset.flatMap { text.index(text.startIndex, offsetBy: max(0, $0), limitedBy: text.endIndex) }
        func next(from start: String.Index) -> Range<String.Index>? {
            text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                       range: start..<text.endIndex, locale: .current)
        }
        var match = next(from: text.startIndex)
        var cursor = text.startIndex
        for (i, line) in wrapped.enumerated() {
            guard match != nil else { break }
            guard !line.text.isEmpty,
                  let span = text.range(of: line.text, options: .literal, range: cursor..<text.endIndex) else { continue }
            cursor = span.upperBound
            while let range = match, range.lowerBound < cursor {
                if span.overlaps(range) {
                    lines.insert(i)
                    if let target, range.contains(target), span.contains(target) { anchor = i }
                }
                if range.upperBound > cursor { break }
                match = next(from: range.upperBound)
            }
        }
        if anchor == nil { anchor = lines.first }
    }
}

extension SearchPage {
    func buildScene(ctx: RenderContext, viewportPt: CGSize, scale: Float, isLightMode: Bool,
                    hoveredID: String?, focusedID: String?, pointerPt: CGPoint?) {
        ctx.skipDefaultBackdrop = true
        ctx.clearColor = base
        let w = viewportPt.width, h = viewportPt.height
        guard w >= 700, h >= 350 else { return }
        let right = w - 15
        let left: CGFloat = canvas?.window?.styleMask.contains(.fullScreen) == true ? 15 : 90
        func label(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: Ink,
                   _ limit: CGFloat? = nil, clip: CGRect? = nil) {
            ctx.drawText(value, xPt: Float(x), yPt: Float(y), role: .monoMedium,
                         sizePt: size, color: color, maxWidthPt: limit, clipPt: clip)
        }
        func action(_ id: String, _ title: String, _ rect: CGRect, primary: Bool = false) {
            let active = focus == id || hoveredID == id
            ctx.addRect(rect, fill: primary ? mint : active ? wash : base,
                        border: focus == id ? gold : mint, borderWidthPt: 1)
            let size: CGFloat = primary ? 16 : 13
            let width = ctx.atlas.measureWidth(text: title, role: .monoMedium, sizePt: size)
            label(title, rect.midX - width / 2, rect.midY - size * 0.61, size, primary ? base : mint)
            ctx.registerHit(HitRegion(id: id, rectPt: rect, role: .button, label: title,
                                      isFocused: focus == id, suppressDefaultFocusRing: true))
        }

        for i in 0..<5 {
            ctx.addRect(CGRect(x: left + (i.isMultiple(of: 2) ? 0 : 7), y: CGFloat(i * 5 + 12),
                               width: i == 2 ? 23 : 16, height: 3), fill: mint)
        }
        label("BUNKER", left + 34, 11, 21, light)
        label("/  АРХИВ ДИАЛОГОВ", left + 135, 15, 14, mint)
        if let count = frame.count { label("ДИАЛОГИ  \(count)", right - 348, 16, 13, dim) }
        action("open", "ОТКРЫТЬ", CGRect(x: right - 197, y: 9, width: 93, height: 29))
        action("reload", "ОБНОВИТЬ", CGRect(x: right - 96, y: 9, width: 96, height: 29))
        for y in [CGFloat(48), h - 13] {
            ctx.addRect(CGRect(x: 15, y: y, width: w - 30, height: 3), fill: mint)
        }
        let query = CGRect(x: 15, y: 66, width: w - 176, height: 46)
        ctx.addRect(query, fill: Ink(0.03, 0.09, 0.11, 1), border: field.isEditing ? mint : rule, borderWidthPt: 1)
        label(">", 29, 78, 18, mint)
        field.drawTextContents(into: ctx, fieldRect: query, textRect: query.insetBy(dx: 35, dy: 8),
                               textColor: light, placeholderColor: dim, selectionColor: rule, caretColor: mint,
                               caretVisible: canvas?.isCaretBlinkVisible ?? true)
        ctx.registerHit(HitRegion(id: "query", rectPt: query, role: .searchField, label: "Поиск по архиву",
                                  value: field.text, isFocused: field.isEditing, suppressDefaultFocusRing: true))
        action("submit", "НАЙТИ  ↵", CGRect(x: right - 136, y: 66, width: 136, height: 46), primary: true)

        let columns = ArchiveColumns(width: w - 30, inspecting: inspector != nil)
        listRect = CGRect(x: 15, y: 161, width: columns.results, height: h - 220)
        textRect = CGRect(x: listRect.maxX + ArchiveColumns.gap, y: 161, width: columns.reader, height: h - 220)
        func panel(_ box: CGRect, _ title: String, _ count: String, _ active: Bool) {
            let header = CGRect(x: box.minX, y: 128, width: box.width, height: 33)
            ctx.addRect(header, fill: wash)
            ctx.addRect(box.union(header), fill: .zero, border: active ? mint : rule, borderWidthPt: 1)
            label(title, box.minX + 12, 136, 14, mint)
            let length = ctx.atlas.measureWidth(text: count, role: .monoMedium, sizePt: 13)
            label(count, box.maxX - length - 14, 137, 13, light)
        }
        panel(listRect, frame.term.isEmpty ? "НЕДАВНИЕ" : "РЕЗУЛЬТАТЫ", String(frame.hits.count), focus.hasPrefix("hit-"))
        panel(textRect, "ПЕРЕПИСКА", "", focus == "reader")
        if frame.message != nil {
            action("inspect", inspector == nil ? "ИНСПЕКТОР ⌘I" : "ЗАКРЫТЬ ⌘I",
                   CGRect(x: textRect.maxX - 139, y: 131, width: 135, height: 27))
        }
        if let inspector {
            inspectorRect = CGRect(x: textRect.maxX + ArchiveColumns.gap, y: 161,
                                   width: columns.inspector, height: textRect.height)
            let box = inspectorRect
            panel(box, "ИНСПЕКТОР", inspector.searching ? "…" : inspector.count == 0 ? "0" :
                    "\(inspector.cursor + 1) / \(inspector.count)", local.isEditing || focus.hasPrefix("inspect-"))
            let input = CGRect(x: box.minX + 10, y: box.minY + 10, width: box.width - 20, height: 36)
            ctx.addRect(input, fill: base, border: local.isEditing ? mint : rule, borderWidthPt: 1)
            local.drawTextContents(into: ctx, fieldRect: input, textRect: input.insetBy(dx: 9, dy: 6),
                                   textColor: light, placeholderColor: dim, selectionColor: rule, caretColor: mint,
                                   caretVisible: canvas?.isCaretBlinkVisible ?? true)
            ctx.registerHit(HitRegion(id: "find", rectPt: input, role: .searchField, label: "В этой беседе",
                                      value: local.text, isFocused: local.isEditing, suppressDefaultFocusRing: true))
            let zone = CGRect(x: box.minX + 1, y: input.maxY + 10, width: box.width - 2, height: box.height - 108)
            let stride: Float = 66
            inspection.updateExtents(content: Float(inspector.count) * stride, viewport: Float(zone.height))
            if revealInspector && !inspector.searching {
                let top = Float(inspector.cursor) * stride
                inspection.offset = max(0, min(top, max(inspection.offset, top + stride - inspection.viewportExtent)))
                revealInspector = false
            }
            if inspector.count == 0 {
                label(inspector.searching ? "ПОИСК…" : "СОВПАДЕНИЙ НЕТ", zone.minX + 12, zone.minY + 12, 14, dim)
            }
            let first = max(0, Int(inspection.offset / stride))
            for i in first..<max(first, min(inspector.count, first + Int(zone.height / 66) + 2)) {
                guard let loc = inspector.location(at: i) else { continue }
                let msg = inspector.transcript.messages[loc.message]
                let y = zone.minY + CGFloat(Float(i) * stride - inspection.offset)
                let row = CGRect(x: zone.minX, y: y, width: zone.width, height: 66)
                let hit = row.intersection(zone)
                guard !hit.isEmpty else { continue }
                let id = "inspect-\(i)"
                let selected = inspector.cursor == i
                if selected || focus == id {
                    ctx.addRect(row, fill: wash, clipPt: zone)
                    ctx.addRect(CGRect(x: row.minX, y: y, width: 3, height: 66), fill: focus == id ? gold : mint, clipPt: zone)
                }
                let start = loc.range?.lowerBound ?? msg.content.startIndex
                let preview = String(msg.content[start...].prefix(90)).replacingOccurrences(of: "\n", with: " ")
                label(String(format: "%03d", loc.message + 1) + "  " + Panel.role(msg.role).uppercased(),
                      row.minX + 13, y + 10, 13, mint, row.width - 26, clip: zone)
                label(preview, row.minX + 13, y + 34, 14, light, row.width - 26, clip: zone)
                ctx.registerHit(HitRegion(id: id, rectPt: hit, role: .button, label: preview,
                                          isSelected: selected, isFocused: focus == id, focusGroupID: "matches"))
            }
            if inspection.maxOffset > 0 {
                let thumb = max(15, zone.height * CGFloat(inspection.viewportExtent / inspection.contentExtent))
                let y = zone.minY + (zone.height - thumb) * CGFloat(inspection.offset / inspection.maxOffset)
                ctx.addRect(CGRect(x: zone.maxX - 5, y: y, width: 3, height: thumb), fill: mint)
            }
            if inspector.canCopy {
                action("quote", "КОПИРОВАТЬ  ⇧⌘C", CGRect(x: input.minX, y: box.maxY - 43, width: input.width, height: 33))
            }
        }
        results.updateExtents(content: Float(frame.hits.count) * Float(Self.rowHeight), viewport: Float(listRect.height))
        if revealSelection, let index = frame.hits.firstIndex(where: { $0.id == frame.selected?.id }) {
            let top = Float(index) * Float(Self.rowHeight)
            results.offset = max(0, min(top, max(results.offset, top + Float(Self.rowHeight) - results.viewportExtent)))
            revealSelection = false
        }
        let first = max(0, Int(CGFloat(results.offset) / Self.rowHeight))
        let end = min(frame.hits.count, first + Int(listRect.height / Self.rowHeight) + 2)
        let clip = listRect.insetBy(dx: 1, dy: 1)
        for i in first..<max(first, end) {
            let hit = frame.hits[i], id = Self.rowID(hit)
            let y = listRect.minY + CGFloat(i) * Self.rowHeight - CGFloat(results.offset)
            let row = CGRect(x: listRect.minX, y: y, width: listRect.width, height: Self.rowHeight)
            guard row.intersects(clip) else { continue }
            let selected = frame.selected?.id == hit.id
            if selected || hoveredID == id || focus == id {
                ctx.addRect(row, fill: selected ? wash : rule, clipPt: clip)
            }
            if selected || focus == id {
                ctx.addRect(CGRect(x: row.minX + 1, y: y, width: 3, height: row.height), fill: mint, clipPt: clip)
            }
            ctx.addRect(CGRect(x: row.minX, y: row.maxY - 1, width: row.width, height: 1), fill: rule, clipPt: clip)
            label(String(format: "%02d", i + 1), 27, y + 13, 13, mint, clip: clip)
            label(hit.title, 60, y + 11, 16, light, row.width - 62, clip: clip)
            label(hit.project?.uppercased() ?? "БЕЗ ПРОЕКТА", 60, y + 36, 12, selected ? mint : dim,
                  row.width - 62, clip: clip)
            ctx.registerHit(HitRegion(id: id, rectPt: row.intersection(clip), role: .button, label: hit.title,
                                      isSelected: selected, isFocused: focus == id, suppressDefaultFocusRing: true,
                                      focusGroupID: "results"))
        }
        let x = textRect.minX + 19, width = textRect.width - 38
        if let hit = frame.selected, let transcript = frame.transcript, let plan = frame.plan, !plan.blocks.isEmpty {
            let titleMatch = !frame.term.isEmpty && hit.title.localizedStandardContains(frame.term)
            label(hit.title, x, 179, 18, titleMatch ? gold : light, width)
            ctx.addRect(CGRect(x: x, y: 211, width: width, height: 1), fill: rule)
            let body = CGRect(x: x, y: 217, width: width, height: max(1, textRect.height - 64))
            book.body = body
            book.selection.beginFrame()
            let visible = book.prepare(plan: plan, transcript: transcript, width: width, height: Float(body.height),
                                       term: book.localTerm.isEmpty ? frame.term : book.localTerm,
                                       atlas: ctx.atlas, axis: &reader)
            let active = transcript.messages[book.message]
            label("\(book.message + 1)/\(frame.total)", x + 92, 137, 12, dim, width - 224)
            for i in visible {
                guard let row = book.rows[i] else { continue }
                let block = plan.blocks[i]
                let message = transcript.messages[block.index]
                let y = body.minY + CGFloat(book.layout.topY(for: i) - reader.offset)
                if block.first {
                    label(String(format: "%03d", block.index + 1) + "   " + Panel.role(message.role).uppercased(),
                          x, y + 10, 13, message.role == "user" ? mint : dim, width, clip: body)
                }
                let top = y + CGFloat(row.header)
                let first = max(0, Int((body.minY - top) / 24))
                for j in row.lines.indices.dropFirst(first).prefix(Int(body.height / 24) + 2) {
                    let line = row.lines[j]
                    let rect = CGRect(x: x, y: top + CGFloat(j * 24), width: width, height: 24)
                    guard rect.intersects(body) else { continue }
                    book.selection.register(SelectableLine(blockID: message.messageId, blockIndex: block.index,
                        lineOrdinal: j, blockUTF16Start: row.starts[j], text: line.text, rectPt: rect,
                        role: .mono, sizePt: 16, trailingJoin: line.trailingJoin))
                    ctx.drawText(line.text, xPt: Float(x), yPt: Float(rect.minY), role: .mono, sizePt: 16,
                                 color: row.highlights.contains(j) ? gold : light, clipPt: body)
                }
            }
            for selection in book.selection.selectionRects(atlas: ctx.atlas) {
                ctx.addRect(selection, fill: Ink(0.2, 0.8, 0.65, 0.28), clipPt: body)
            }
            ctx.registerHit(HitRegion(id: "reader", rectPt: textRect, role: .button, label: hit.title,
                                      value: active.content, isFocused: focus == "reader", suppressDefaultFocusRing: true))
        } else if frame.emptyConversation, let hit = frame.selected {
            let notice = "В ДИАЛОГЕ НЕТ СООБЩЕНИЙ"
            label(hit.title, x, 181, 20, light, width)
            label(notice, x, 218, 13, dim, width)
            ctx.registerHit(HitRegion(id: "status", rectPt: textRect, role: .staticText, label: hit.title, value: notice))
        } else {
            let status = frame.error ?? (frame.pending ? "ИДЁТ ПОИСК…" : frame.count == nil ? "ОТКРОЙТЕ АРХИВ  ⌘O" :
                frame.selected == nil ? "СОВПАДЕНИЙ НЕТ" : "ЧТЕНИЕ…")
            ctx.drawWrappedText(status, xPt: Float(x), yPt: 182, maxWidthPt: Float(width), role: .mono,
                                sizePt: 15, maxLines: 5, color: frame.error == nil ? dim : gold)
            ctx.registerHit(HitRegion(id: "status", rectPt: textRect, role: .staticText, label: status))
        }
        for (rect, axis) in [(listRect, results), (textRect, reader)] where axis.maxOffset > 0 {
            let thumb = max(18, rect.height * CGFloat(axis.viewportExtent / axis.contentExtent))
            let y = rect.minY + (rect.height - thumb) * CGFloat(axis.offset / axis.maxOffset)
            ctx.addRect(CGRect(x: rect.maxX - 6, y: y, width: 3, height: thumb), fill: mint)
        }
        label("■  METAL  /  ТОЧНЫЙ ПОИСК", 15, h - 43, 13, mint)
        label("⌘F ПОИСК   ⇧⌘F В БЕСЕДЕ   ↑↓ ВЫБОР   ↵ ЧИТАТЬ   ESC НАЗАД", right - 465, h - 43, 13, dim)
    }
}
