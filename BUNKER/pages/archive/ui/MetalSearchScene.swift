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

        let columns = ArchiveColumns(width: w - 30, inspecting: false)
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
        panel(textRect, "СООБЩЕНИЕ", frame.total > 0 ? "\(frame.number) / \(frame.total)" : "—", focus == "reader")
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
        if let hit = frame.selected, let message = frame.message {
            let titleMatch = !frame.term.isEmpty && hit.title.localizedStandardContains(frame.term)
            label(hit.title, x, 181, 20, titleMatch ? gold : light, width)
            if titleMatch { label("СОВПАДЕНИЕ В ЗАГОЛОВКЕ", x + 130, 218, 12, gold, width - 130) }
            label(message.role == "user" ? "ВЫ" : message.role.uppercased(), x, 218, 13, mint, width)
            ctx.addRect(CGRect(x: x, y: 246, width: width, height: 1), fill: rule)
            let body = CGRect(x: x, y: 264, width: width, height: max(1, textRect.height - 119))
            if width != wrapWidth {
                let initial = wrapWidth == 0
                wrapWidth = width
                lines = ctx.atlas.wrapLines(text: message.content, role: .mono, sizePt: 16, maxWidthPt: width)
                let matches = ReaderMatches(text: message.content, term: frame.term, offset: hit.offset, wrapped: lines)
                matchedLines = matches.lines
                reader.updateExtents(content: Float(lines.count * 24), viewport: Float(body.height))
                if initial, let index = matches.anchor {
                    reader.offset = min(reader.maxOffset, Float(max(0, index - 2) * 24))
                }
            } else {
                reader.updateExtents(content: Float(lines.count * 24), viewport: Float(body.height))
            }
            let start = max(0, Int(reader.offset / 24))
            for i in lines.indices.dropFirst(start).prefix(Int(body.height / 24) + 2) {
                let line = lines[i]
                let matched = matchedLines.contains(i)
                ctx.drawText(line.text, xPt: Float(x), yPt: Float(body.minY) + Float(i * 24) - reader.offset,
                             role: .mono, sizePt: 16, color: matched ? gold : light, clipPt: body)
            }
            ctx.registerHit(HitRegion(id: "reader", rectPt: textRect, role: .button, label: hit.title,
                                      value: message.content, isFocused: focus == "reader", suppressDefaultFocusRing: true))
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
        label("⌘F ПОИСК    TAB ФОКУС    ↑↓ ВЫБОР    ↵ ЧИТАТЬ    ESC НАЗАД", right - 465, h - 43, 13, dim)
    }
}
