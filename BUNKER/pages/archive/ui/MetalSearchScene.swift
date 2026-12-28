import AppKit
import DialogSearch
import ZeroKitCore

private typealias Ink = SIMD4<Float>
private let mint = Ink(0.32, 0.88, 0.72, 1)
private let light = Ink(0.76, 0.92, 0.96, 1)
private let dim = Ink(0.5, 0.69, 0.72, 1)
private let rule = Ink(0.11, 0.32, 0.30, 1)
private let wash = Ink(0.045, 0.17, 0.16, 1)
private let base = Ink(0.012, 0.047, 0.063, 1)
private let bodyInk = Ink(0.73, 0.86, 0.89, 1)
private let blue = Ink(0.40, 0.81, 0.96, 1)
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
        finish.opaqueMenu = .zero
        if let start = beamStart, CACurrentMediaTime() - start >= 0.4 { beamStart = nil }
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
                        border: focus == id ? gold : mint, borderWidthPt: focus == id ? 2 : 1)
            if focus == id { trace(ctx, rect) }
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
        func tool(_ id: String, _ name: String, _ title: String, _ x: CGFloat, _ y: CGFloat,
                  shortcut: String? = nil) {
            let rect = CGRect(x: x, y: y, width: shortcut == nil ? 32 : 58, height: 28)
            let tint = focus == id ? gold : mint
            if focus == id || hoveredID == id {
                ctx.addRect(rect, fill: wash, border: tint, borderWidthPt: 1)
                if focus == id { trace(ctx, rect) }
            }
            _ = ctx.drawSymbol(name, centerXPt: Float(x + 16), centerYPt: Float(rect.midY),
                               pointSize: 15, color: tint)
            if let shortcut { label(shortcut, x + 31, y + 7, 12, tint) }
            ctx.registerHit(HitRegion(id: id, rectPt: rect, role: .button, label: title,
                                      isFocused: focus == id, suppressDefaultFocusRing: true))
        }
        if let count = frame.count, w >= 840 {
            label("ДИАЛОГИ  \(Panel.count(count))", right - 390, 16, 12, dim, 141)
            label("ПРОЕКТЫ  \(Panel.count(frame.projects))", right - 245, 16, 12, dim, 113)
        }
        ctx.addRect(CGRect(x: right - 123, y: 14, width: 1, height: 19), fill: rule)
        tool("display", "gearshape", "Эффекты дисплея и клавиши ⌘/", right - 102, 9)
        tool("open", "folder", "Выбрать архив", right - 67, 9)
        tool("reload", "arrow.clockwise", "Обновить архив", right - 32, 9)
        for y in [CGFloat(48), h - 13] {
            ctx.addRect(CGRect(x: 15, y: y, width: w - 30, height: 3), fill: mint)
        }
        let query = CGRect(x: 15, y: 66, width: w - 176, height: 46)
        ctx.addRect(query, fill: Ink(0.03, 0.09, 0.11, 1), border: field.isEditing ? blue : rule, borderWidthPt: 1)
        if field.isEditing { trace(ctx, query) }
        _ = ctx.drawSymbol("magnifyingglass", centerXPt: 40, centerYPt: 89, pointSize: 18, color: blue)
        label("⌘ F", query.maxX - 39, 81, 12, dim)
        field.drawTextContents(into: ctx, fieldRect: query, textRect: query.insetBy(dx: 46, dy: 8),
                               textColor: light, placeholderColor: dim, selectionColor: rule, caretColor: mint,
                               caretVisible: canvas?.isCaretBlinkVisible ?? true)
        ctx.registerHit(HitRegion(id: "query", rectPt: query, role: .searchField, label: "Поиск по архиву",
                                  value: field.text, isFocused: field.isEditing, suppressDefaultFocusRing: true))
        action("submit", "НАЙТИ  ↵", CGRect(x: right - 136, y: 66, width: 136, height: 46), primary: true)

        let anchor = filterStrip(ctx, width: w, hover: hoveredID)
        let columns = ArchiveColumns(width: w - 30, inspecting: inspector != nil)
        listRect = CGRect(x: 15, y: 201, width: columns.results, height: h - 260)
        textRect = CGRect(x: listRect.maxX + ArchiveColumns.gap, y: 201, width: columns.reader, height: h - 260)
        func panel(_ box: CGRect, _ title: String, _ count: String, _ active: Bool, reserve: CGFloat = 0) {
            let header = CGRect(x: box.minX, y: 168, width: box.width, height: 33)
            ctx.addRect(header, fill: wash)
            ctx.addRect(box.union(header), fill: .zero, border: active ? mint : rule, borderWidthPt: 1)
            if active && tracePanel { trace(ctx, box.union(header)) }
            label(title, box.minX + 12, 176, 14, mint)
            let length = ctx.atlas.measureWidth(text: count, role: .monoMedium, sizePt: 13)
            let end = box.maxX - length - reserve - 14
            let start = box.minX + 30 + ctx.atlas.measureWidth(text: title, role: .monoMedium, sizePt: 14)
            if end > start + 24 {
                label(String(repeating: "╱", count: Int((end - start) / 7)), start, 178, 10, rule, end - start - 10)
            }
            label(count, end, 177, 13, light)
        }
        panel(listRect, frame.term.isEmpty ? "НЕДАВНИЕ" : "РЕЗУЛЬТАТЫ", String(frame.hits.count), focus.hasPrefix("hit-"))
        panel(textRect, "ПЕРЕПИСКА", frame.message == nil ? "" : "\(frame.total) СООБЩ.", focus == "reader", reserve: 60)
        if frame.message != nil {
            tool("inspect", "sidebar.right", inspector == nil ? "Показать инспектор" : "Скрыть инспектор",
                 textRect.maxX - 60, 170, shortcut: "⌘I")
        }
        if inspector != nil { tool("close-inspector", "xmark", "Закрыть инспектор", right - 34, 170) }
        // ZeroKit traverses hit regions in registration order. Emit the header
        // controls first, then the three panel bodies from left to right.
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
                ctx.addRect(CGRect(x: row.minX + 1, y: y, width: 3, height: row.height), fill: focus == id ? gold : mint, clipPt: clip)
                if focus == id { trace(ctx, CGRect(x: row.minX + 1, y: y, width: 3, height: row.height), stripe: clip) }
            }
            ctx.addRect(CGRect(x: row.minX, y: row.maxY - 1, width: row.width, height: 1), fill: rule, clipPt: clip)
            label(String(format: "%02d", i + 1), 27, y + 13, 13, mint, clip: clip)
            label(hit.title, 60, y + 11, 16, light, row.width - 62, clip: clip)
            label(hit.project?.uppercased() ?? "БЕЗ ПРОЕКТА", 60, y + 36, 12, selected ? mint : dim,
                  row.width - 128, clip: clip)
            label(Panel.date(hit.updated), row.maxX - 74, y + 36, 12, dim, clip: clip)
            ctx.registerHit(HitRegion(id: id, rectPt: row.intersection(clip), role: .button, label: hit.title,
                                      isSelected: selected, isFocused: focus == id, suppressDefaultFocusRing: true,
                                      focusGroupID: "results"))
        }
        let x = textRect.minX + 19, width = textRect.width - 38
        if let hit = frame.selected, let transcript = frame.transcript, let plan = frame.plan, !plan.blocks.isEmpty {
            let titleMatch = !frame.term.isEmpty && hit.title.localizedStandardContains(frame.term)
            label(hit.title, x, 212, 18, titleMatch ? gold : light, width - 118)
            label([hit.project, Panel.date(hit.updated)].compactMap { $0 }.joined(separator: " / "),
                  x, 239, 12, dim, width - 118)
            action("source", "↗ В CHATGPT", CGRect(x: x + width - 109, y: 222, width: 109, height: 29))
            ctx.addRect(CGRect(x: x, y: 267, width: width, height: 1), fill: rule)
            let body = CGRect(x: x, y: 273, width: width, height: max(1, textRect.height - 80))
            book.body = body
            book.selection.beginFrame()
            let visible = book.prepare(plan: plan, transcript: transcript, width: width, height: Float(body.height),
                                       term: book.localTerm.isEmpty ? frame.term : book.localTerm,
                                       atlas: ctx.atlas, axis: &reader)
            let active = transcript.messages[book.message]
            for i in visible {
                guard let row = book.rows[i] else { continue }
                let block = plan.blocks[i]
                let message = transcript.messages[block.index]
                let y = body.minY + CGFloat(book.layout.topY(for: i) - reader.offset)
                if block.first {
                    label(String(format: "%03d", block.index + 1) + "   " + Panel.role(message.role).uppercased(),
                          x, y + 10, 13, message.role == "user" ? mint : blue, width, clip: body)
                    if let time = message.createTime, width >= 251 {
                        let stamp = Date(timeIntervalSince1970: time).formatted(.dateTime.day().month().year()
                            .hour().minute().locale(Locale(identifier: "ru_RU"))).uppercased()
                        let length = ctx.atlas.measureWidth(text: stamp, role: .monoMedium, sizePt: 12)
                        label(stamp, body.maxX - length, y + 10, 12, dim, clip: body)
                        ctx.addRect(CGRect(x: x + 108, y: y + 18, width: width - 122 - length, height: 1),
                                    fill: rule, clipPt: body)
                    }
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
                                 color: row.highlights.contains(j) ? gold : bodyInk, clipPt: body)
                }
            }
            for selection in book.selection.selectionRects(atlas: ctx.atlas) {
                ctx.addRect(selection, fill: Ink(0.2, 0.8, 0.65, 0.28), clipPt: body)
            }
            ctx.registerHit(HitRegion(id: "reader", rectPt: body, role: .button, label: hit.title,
                                      value: active.content, isFocused: focus == "reader", suppressDefaultFocusRing: true))
        } else if frame.emptyConversation, let hit = frame.selected {
            let notice = "В ДИАЛОГЕ НЕТ СООБЩЕНИЙ"
            label(hit.title, x, 221, 20, light, width)
            label(notice, x, 258, 13, dim, width)
            ctx.registerHit(HitRegion(id: "status", rectPt: textRect, role: .staticText, label: hit.title, value: notice))
        } else {
            let status = frame.error ?? (frame.pending ? "ИДЁТ ПОИСК…" : frame.count == nil ? "ОТКРОЙТЕ АРХИВ  ⌘O" :
                frame.selected == nil ? "СОВПАДЕНИЙ НЕТ" : "ЧТЕНИЕ…")
            if !frame.waiting || activityStart != nil {
                let inset: CGFloat = frame.waiting ? 30 : 0
                if frame.waiting {
                    let orbit = CGRect(x: x, y: 222, width: 16, height: 16)
                    ctx.addRect(orbit, fill: .zero, border: mint, borderWidthPt: 1)
                    trace(ctx, orbit, looping: true)
                }
                ctx.drawWrappedText(status, xPt: Float(x + inset), yPt: 222, maxWidthPt: Float(width - inset), role: .mono,
                                sizePt: 15, maxLines: 5, color: frame.error == nil ? dim : gold)
            }
            ctx.registerHit(HitRegion(id: "status", rectPt: textRect, role: .staticText, label: status))
        }
        if let inspector {
            inspectorRect = CGRect(x: textRect.maxX + ArchiveColumns.gap, y: 201,
                                   width: columns.inspector, height: textRect.height)
            let box = inspectorRect
            panel(box, "ИНСПЕКТОР", "#" + inspector.hit.id.uuidString.suffix(8),
                  local.isEditing || focus.hasPrefix("inspect-") || ["previous", "next", "quote"].contains(focus), reserve: 30)
            label("ПРОЕКТ", box.minX + 12, 212, 11, dim)
            label("ОБНОВЛЁН", box.maxX - 72, 212, 11, dim)
            label(inspector.hit.project?.uppercased() ?? "БЕЗ ПРОЕКТА", box.minX + 12, 231, 13, blue, box.width - 105)
            label(Panel.date(inspector.hit.updated), box.maxX - 75, 231, 13, light)
            let input = CGRect(x: box.minX + 10, y: 258, width: box.width - 20, height: 36)
            ctx.addRect(input, fill: base, border: local.isEditing ? gold : rule, borderWidthPt: 1)
            if local.isEditing { trace(ctx, input) }
            _ = ctx.drawSymbol("magnifyingglass", centerXPt: Float(input.minX + 16), centerYPt: Float(input.midY),
                               pointSize: 13, color: mint)
            label("⇧⌘F", input.maxX - 30, 269, 11, dim)
            local.drawTextContents(into: ctx, fieldRect: input, textRect: input.insetBy(dx: 32, dy: 6),
                                   textColor: light, placeholderColor: dim, selectionColor: rule, caretColor: mint,
                                   caretVisible: canvas?.isCaretBlinkVisible ?? true)
            ctx.registerHit(HitRegion(id: "find", rectPt: input, role: .searchField, label: "В этой беседе",
                                      value: local.text, isFocused: local.isEditing, suppressDefaultFocusRing: true))
            label(inspector.term.isEmpty ? "СООБЩЕНИЯ" : "СОВПАДЕНИЯ", input.minX, 304, 12, dim)
            let position = inspector.searching ? "…" : inspector.count == 0 ? "0" : "\(inspector.cursor + 1) / \(inspector.count)"
            label(position, input.maxX - 144, 304, 12, gold, 80)
            tool("previous", "chevron.up", "Предыдущее", input.maxX - 64, 297)
            tool("next", "chevron.down", "Следующее", input.maxX - 32, 297)
            let zone = CGRect(x: box.minX + 1, y: 330, width: box.width - 2, height: max(1, box.height - 181))
            let stride: Float = 96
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
            for i in first..<max(first, min(inspector.count, first + Int(Float(zone.height) / stride) + 2)) {
                guard let loc = inspector.location(at: i) else { continue }
                let msg = inspector.transcript.messages[loc.message]
                let y = zone.minY + CGFloat(Float(i) * stride - inspection.offset)
                let row = CGRect(x: zone.minX, y: y, width: zone.width, height: CGFloat(stride))
                let hit = row.intersection(zone)
                guard !hit.isEmpty else { continue }
                let id = "inspect-\(i)"
                let selected = inspector.cursor == i
                if selected || focus == id {
                    ctx.addRect(row, fill: wash, clipPt: zone)
                    ctx.addRect(CGRect(x: row.minX, y: y, width: 3, height: CGFloat(stride)), fill: focus == id ? gold : mint, clipPt: zone)
                    if focus == id { trace(ctx, CGRect(x: row.minX, y: y, width: 3, height: CGFloat(stride)), stripe: zone) }
                }
                let start = loc.range?.lowerBound ?? msg.content.startIndex
                let preview = String(msg.content[start...].prefix(180)).replacingOccurrences(of: "\n", with: " ")
                label(String(format: "%03d", loc.message + 1) + "  " + Panel.role(msg.role).uppercased(),
                      row.minX + 13, y + 10, 13, msg.role == "user" ? mint : blue, row.width - 128, clip: zone)
                if let time = msg.createTime {
                    let stamp = Date(timeIntervalSince1970: time).formatted(.dateTime.day().month(.twoDigits)
                        .hour().minute().locale(Locale(identifier: "ru_RU")))
                    label(stamp, row.maxX - 104, y + 10, 12, dim, 96, clip: zone)
                }
                let lines = ctx.atlas.wrapLines(text: preview, role: .mono, sizePt: 13, maxWidthPt: row.width - 31)
                for (j, line) in lines.prefix(3).enumerated() {
                    let text = j == 2 && lines.count > 3 ? String(line.text.dropLast()) + "…" : line.text
                    ctx.drawText(text, xPt: Float(row.minX + 13), yPt: Float(y + 32) + Float(j * 18),
                                 role: .mono, sizePt: 13, color: selected ? light : bodyInk, clipPt: zone)
                }
                ctx.addRect(CGRect(x: row.minX, y: row.maxY - 1, width: row.width, height: 1), fill: rule, clipPt: zone)
                ctx.registerHit(HitRegion(id: id, rectPt: hit, role: .button, label: preview,
                                          isSelected: selected, isFocused: focus == id, focusGroupID: "matches"))
            }
            if inspection.maxOffset > 0 {
                let thumb = max(15, zone.height * CGFloat(inspection.viewportExtent / inspection.contentExtent))
                let y = zone.minY + (zone.height - thumb) * CGFloat(inspection.offset / inspection.maxOffset)
                ctx.addRect(CGRect(x: zone.maxX - 5, y: y, width: 3, height: thumb), fill: mint)
            }
            if inspector.canCopy {
                let number = String(format: "%03d", (inspector.location(at: inspector.cursor)?.message ?? 0) + 1)
                action("quote", "❝ КОПИРОВАТЬ № " + number + "   ⇧⌘C",
                       CGRect(x: input.minX, y: box.maxY - 43, width: input.width, height: 33), primary: true)
            }
        }
        for (rect, axis) in [(listRect, results), (textRect, reader)] where axis.maxOffset > 0 {
            let thumb = max(18, rect.height * CGFloat(axis.viewportExtent / axis.contentExtent))
            let y = rect.minY + (rect.height - thumb) * CGFloat(axis.offset / axis.maxOffset)
            ctx.addRect(CGRect(x: rect.maxX - 6, y: y, width: 3, height: thumb), fill: mint)
        }
        label("■  CHATGPTDIALOGS", 15, h - 43, 12, mint)
        label("ЛОКАЛЬНЫЙ АРХИВ", 158, h - 43, 12, dim)
        let hints: String
        if focus == "find" || focus.hasPrefix("inspect-") || ["quote", "previous", "next"].contains(focus) {
            hints = "ИНСПЕКТОР   ↑↓ ВЫБОР   ↵ ПЕРЕЙТИ   ⇧⌘C ЦИТАТА   ESC ЗАКРЫТЬ"
        } else if focus == "reader" {
            hints = "ПЕРЕПИСКА   ↑↓ ПРОКРУТКА   ⌘I ИНСПЕКТОР   ⇧⌘F В БЕСЕДЕ"
        } else if focus == "query" {
            hints = "ПОИСК   ↵ СПИСОК   ⌘K ФИЛЬТРЫ   ESC ОЧИСТИТЬ"
        } else {
            hints = "⌘F ПОИСК   ⌘K ФИЛЬТРЫ   ↑↓ ВЫБОР   ESC НАЗАД"
        }
        let hintWidth = ctx.atlas.measureWidth(text: hints, role: .monoMedium, sizePt: 12)
        label(hints, right - 104 - hintWidth, h - 43, 12, dim)
        label("⌘/ КЛАВИШИ", right - 84, h - 43, 12, blue)
        if returnFocus != nil {
            ctx.activeModalMinZOrder = 10
            ctx.withLayer(.menuOverlay) { displayPanel(ctx, viewportPt) }
        } else if let anchor {
            ctx.activeModalMinZOrder = 10
            ctx.withLayer(.menuOverlay) {
                drawFilterMenu(ctx, anchor: anchor, viewport: viewportPt, hover: hoveredID)
            }
        }
    }
}

extension SearchPage {
    private func filterStrip(_ ctx: RenderContext, width: CGFloat, hover: String?) -> CGRect? {
        let enabled = frame.count != nil
        var x: CGFloat = 15
        var anchor: CGRect?
        func item(_ id: String, _ title: String, _ length: CGFloat, selected: Bool = false,
                  dropdown: Bool = false, available: Bool = true) {
            let rect = CGRect(x: x, y: 124, width: length, height: 32)
            let focused = focus == id || filters.kind?.rawValue == id
            let active = enabled && available
            let solid = selected && !dropdown
            let color = !active ? rule : solid ? base : selected ? gold : light
            ctx.addRect(rect, fill: solid ? mint : hover == id || focused ? wash : base,
                        border: focused ? gold : selected ? mint : rule, borderWidthPt: focused ? 2 : 1)
            if focused { trace(ctx, rect) }
            let size: CGFloat = 13
            let textWidth = ctx.atlas.measureWidth(text: title, role: .monoMedium, sizePt: size)
            let left = dropdown ? x + 31 : max(x + 3, rect.midX - textWidth / 2)
            if let kind = FilterMenuKind(rawValue: id) {
                _ = ctx.drawSymbol(kind.symbol, centerXPt: Float(x + 16), centerYPt: Float(rect.midY),
                                   pointSize: 12, color: color)
            }
            if id == "reset" {
                _ = ctx.drawSymbol("line.3.horizontal.decrease.circle", centerXPt: Float(rect.midX),
                                   centerYPt: Float(rect.midY), pointSize: 15, color: color)
            } else {
                ctx.drawText(title, xPt: Float(left), yPt: 132, role: .monoMedium, sizePt: size,
                             color: color, maxWidthPt: length - (dropdown ? 52 : 6))
            }
            if dropdown {
                let opened = filters.kind?.rawValue == id
                if opened { anchor = rect }
                _ = ctx.drawSymbol(opened ? "chevron.up" : "chevron.down", centerXPt: Float(rect.maxX - 15),
                                   centerYPt: Float(rect.midY), pointSize: 10, color: color)
            }
            ctx.registerHit(HitRegion(id: id, rectPt: rect, role: .button,
                                      label: FilterMenuKind(rawValue: id)?.title ?? title,
                                      value: dropdown ? title : nil, isSelected: selected, isFocused: focused,
                                      isEnabled: active, isInteractive: active, suppressDefaultFocusRing: true))
            x = rect.maxX + 6
        }
        for mode in Request.Mode.allCases {
            item(mode.rawValue, mode.terminalTitle, 91, selected: frame.request.mode == mode)
        }
        for (kind, title, selected) in frame.dropdowns {
            let length: CGFloat = switch kind {
            case .project: max(100, width - x - 15 - 18 - 151 - 136 - 36)
            case .role: 151
            case .period: 136
            }
            item(kind.rawValue, title.uppercased(), length, selected: selected, dropdown: true)
        }
        item("reset", "Сбросить фильтры", 36, available: frame.request.hasFilters)
        return anchor
    }

    private func drawFilterMenu(_ ctx: RenderContext, anchor: CGRect, viewport: CGSize, hover: String?) {
        guard let kind = filters.kind else { return }
        let searchable = kind == .project
        let header: CGFloat = searchable ? 50 : 4
        let width = max(anchor.width, searchable ? 290 : 160)
        let x = min(anchor.minX, viewport.width - width - 15)
        let top = anchor.maxY + 4
        let stride = CGFloat(MetalFilters.row)
        let capacity = max(1, min(10, Int((viewport.height - top - header - 25) / stride)))
        let height = stride * CGFloat(min(capacity, max(1, filters.picker.matches.count)))
        let box = CGRect(x: x, y: top, width: width, height: header + height + 4)
        let clip = CGRect(x: x + 4, y: top + header, width: width - 8, height: height)
        finish.opaqueMenu = box
        filters.configure(height: height)
        ctx.registerHit(HitRegion(id: "dismiss", rectPt: CGRect(origin: .zero, size: viewport),
                                  zOrder: 10, label: "Закрыть меню"))
        ctx.addRect(box, fill: base, border: mint, borderWidthPt: 1)
        if searchable {
            let input = CGRect(x: x + 7, y: top + 7, width: width - 14, height: 36)
            ctx.addRect(input, fill: wash, border: mint, borderWidthPt: 1)
            filters.input.drawTextContents(into: ctx, fieldRect: input, textRect: input.insetBy(dx: 9, dy: 7),
                                           textColor: light, placeholderColor: dim, selectionColor: rule,
                                           caretColor: mint, caretVisible: canvas?.isCaretBlinkVisible ?? true, layer: .menuOverlay)
            ctx.registerHit(HitRegion(id: "project-search", rectPt: input, zOrder: 11, role: .searchField,
                                      label: "Поиск проекта", value: filters.input.text, isFocused: true,
                                      suppressDefaultFocusRing: true))
        }
        let picker = filters.picker
        if picker.matches.isEmpty {
            ctx.drawText("СОВПАДЕНИЙ НЕТ", xPt: Float(x + 14), yPt: Float(clip.minY + 7),
                         role: .monoMedium, sizePt: 13, color: dim)
        }
        let first = max(0, Int(filters.scroll.offset / MetalFilters.row))
        for i in picker.matches.indices.dropFirst(first).prefix(capacity + 1) {
            let index = picker.matches[i]
            let id = "option-\(index)"
            let y = clip.minY + CGFloat(i) * stride - CGFloat(filters.scroll.offset)
            let rect = CGRect(x: clip.minX, y: y, width: clip.width, height: stride)
            let hit = rect.intersection(clip)
            guard !hit.isEmpty else { continue }
            let cursor = i == picker.cursor
            if cursor || hover == id { ctx.addRect(rect, fill: wash, clipPt: clip) }
            if cursor {
                ctx.addRect(CGRect(x: rect.minX, y: y, width: 3, height: stride), fill: mint, clipPt: clip)
                trace(ctx, CGRect(x: rect.minX, y: y, width: 3, height: stride), stripe: clip)
            }
            let check = index == picker.selected ? "◆ " : "  "
            ctx.drawText(check + picker.options[index].uppercased(), xPt: Float(x + 13), yPt: Float(y + 7),
                         role: .monoMedium, sizePt: 14, color: cursor ? mint : light, maxWidthPt: width - 28, clipPt: clip)
            ctx.registerHit(HitRegion(id: id, rectPt: hit, zOrder: 11, label: picker.options[index],
                                      isSelected: index == picker.selected, isFocused: cursor && !searchable,
                                      suppressDefaultFocusRing: true))
        }
        if filters.scroll.maxOffset > 0 {
            let thumb = max(12, height * height / CGFloat(filters.scroll.contentExtent))
            let y = clip.minY + (height - thumb) * CGFloat(filters.scroll.offset / filters.scroll.maxOffset)
            ctx.addRect(CGRect(x: clip.maxX - 3, y: y, width: 3, height: thumb), fill: mint)
        }
    }
}

extension SearchPage {
    /// Draw a continuous moving head and a fading tail along the perimeter in points.
    private func trace(_ ctx: RenderContext, _ box: CGRect, stripe: CGRect? = nil, looping: Bool = false) {
        guard frame.effects.beam, let start = looping ? activityStart : beamStart else { return }
        let elapsed = CACurrentMediaTime() - start
        let duration = looping ? ActivityBeam.period : stripe == nil ? 0.4 : 0.19
        guard looping || elapsed < duration else { return }
        let w = box.width, h = box.height
        let length = stripe == nil ? 2 * (w + h) : h
        let tail = min(120, length * 0.32)
        let phase = CGFloat((elapsed / duration).truncatingRemainder(dividingBy: 1))
        let head = phase * (looping ? length : length + tail)
        func segment(_ a: CGFloat, _ b: CGFloat, _ color: Ink) {
            let x = box.minX, y = box.minY
            if stripe != nil {
                ctx.addRect(CGRect(x: x, y: y + a, width: w, height: b - a), fill: color, clipPt: stripe)
                return
            }
            if a < w { ctx.addRect(CGRect(x: x + a, y: y, width: min(b, w) - a, height: 2), fill: color) }
            if b > w && a < w + h {
                let t = max(0, a - w)
                ctx.addRect(CGRect(x: x + w - 2, y: y + t, width: 2, height: min(h, b - w) - t), fill: color)
            }
            if b > w + h && a < 2 * w + h {
                let t = min(w, b - w - h)
                ctx.addRect(CGRect(x: x + w - t, y: y + h - 2, width: t - max(0, a - w - h), height: 2), fill: color)
            }
            if b > 2 * w + h {
                ctx.addRect(CGRect(x: x, y: y + length - b, width: 2, height: b - max(a, 2 * w + h)), fill: color)
            }
        }
        for i in 0..<12 {
            let end = head - tail * CGFloat(i) / 12
            let a = end - tail / 12
            let color = Ink(0.9, 1, 1, 1 - Float(i) / 12)
            if looping && a < 0 { segment(length + a, length + min(end, 0), color) }
            if end > 0 && a < length { segment(max(a, 0), min(end, length), color) }
        }
    }

    private func displayPanel(_ ctx: RenderContext, _ viewport: CGSize) {
        let box = CGRect(x: (viewport.width - 560) / 2, y: (viewport.height - 310) / 2, width: 560, height: 310)
        finish.opaqueMenu = box
        ctx.registerHit(HitRegion(id: "dismiss", rectPt: CGRect(origin: .zero, size: viewport),
                                  zOrder: 10, label: "Закрыть настройки"))
        ctx.addRect(box, fill: base, border: mint, borderWidthPt: 2)
        func text(_ value: String, _ y: CGFloat, _ ink: Ink) {
            ctx.drawText(value, xPt: Float(box.minX + 28), yPt: Float(box.minY + y),
                         role: .monoMedium, sizePt: 14, color: ink)
        }
        text("BUNKER  /  ЭКРАН И КЛАВИШИ                         ⌘/", 17, mint)
        let values = frame.effects
        let titles = ["СВЕЧЕНИЕ       ‹  \(Int((values.glow * 100).rounded()))%  ›",
                      "ПОЛОСЫ         ‹  \(Int((values.lines * 100).rounded()))%  ›",
                      "ЛУЧ            " + (values.beam ? "ВКЛ" : "ВЫКЛ"), "ЗАКРЫТЬ   ESC"]
        for (i, id) in Self.controls.enumerated() {
            let y: CGFloat = i == 3 ? 255 : 48 + CGFloat(i) * 42
            let rect = CGRect(x: box.minX + 16, y: box.minY + y, width: 528, height: 34)
            let active = focus == id
            ctx.addRect(rect, fill: active ? wash : base, border: active ? gold : rule, borderWidthPt: 1)
            if active { trace(ctx, rect) }
            text(titles[i], y + 8, active ? gold : light)
            ctx.registerHit(HitRegion(id: id, rectPt: rect, zOrder: 11, role: .button, label: titles[i],
                                      isFocused: active, suppressDefaultFocusRing: true))
        }
        text("↑↓ ВЫБОР    ←→ ИЗМЕНИТЬ    ПРОБЕЛ / КЛИК СЛЕДУЮЩЕЕ", 181, light)
        text("⌘O АРХИВ    ⌘R ОБНОВИТЬ    ⌘F ПОИСК    ⌘K ФИЛЬТРЫ", 207, dim)
        text("⌘I ИНСПЕКТОР    ⇧⌘F В БЕСЕДЕ    ⇧⌘C ЦИТАТА", 229, dim)
    }
}
