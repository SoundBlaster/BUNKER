import AppKit
import DialogSearch
import ZeroKitCore
import SiloComponents
import SiloCore
import SiloZeroKit

private typealias Ink = SIMD4<Float>
private let mint = MetalPalette.mint
private let light = MetalPalette.light
private let dim = MetalPalette.dim
private let rule = MetalPalette.rule
private let wash = MetalPalette.wash
private let base = MetalPalette.base
private let bodyInk = MetalPalette.bodyInk
private let blue = MetalPalette.blue
private let gold = MetalPalette.gold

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
        finish.phosphor.opaqueMenu = .zero
        if let start = beamStart, CACurrentMediaTime() - start >= MetalBeam.panelDuration { beamStart = nil }
        ctx.skipDefaultBackdrop = true
        ctx.clearColor = base
        let w = viewportPt.width, h = viewportPt.height
        guard w >= 700, h >= 350 else { return }
        let right = w - 15
        let left: CGFloat = canvas?.window?.styleMask.contains(.fullScreen) == true ? 15 : 90
        func label(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: Ink,
                   _ limit: CGFloat? = nil, clip: CGRect? = nil) {
            ctx.drawText(value, xPt: Float(x), yPt: Float(y), role: ControlFont.archive.role,
                         sizePt: size, color: color, maxWidthPt: limit, clipPt: clip)
        }
        func marked(_ text: String, at x: CGFloat, y: CGFloat, size: CGFloat, width: CGFloat,
                    clip: CGRect, term: String, role: FontRole = .mono, ink: Ink = bodyInk,
                    local: String = "") {
            let bounds = clip.intersection(CGRect(x: x, y: y, width: width, height: size + 5))
            guard !bounds.isEmpty else { return }
            if term.isEmpty && local.isEmpty {
                ctx.drawText(text, xPt: Float(x), yPt: Float(y), role: role, sizePt: size, color: ink,
                             maxWidthPt: width, clipPt: clip)
                return
            }
            var marks = [(CGRect, Ink)]()
            for (needle, primary) in [(term, false), (local, true)] where !needle.isEmpty {
                var start = text.startIndex
                while start < text.endIndex, let match = text.range(of: needle,
                    options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                    range: start..<text.endIndex, locale: .current), match.upperBound > start {
                    let offset = ctx.atlas.measureWidth(text: String(text[..<match.lowerBound]), role: role, sizePt: size)
                    if offset >= width { break }
                    let length = ctx.atlas.measureWidth(text: String(text[match]), role: role, sizePt: size)
                    let box = CGRect(x: x + offset, y: y, width: length, height: size + 3).intersection(bounds)
                    if !box.isEmpty {
                        ctx.addRect(box, fill: primary ? mint : Ink(0.28, 0.22, 0.12, 1))
                        marks.append((box, primary ? base : gold))
                    }
                    start = match.upperBound
                }
            }
            func draw(_ color: Ink, _ limit: CGRect) {
                ctx.drawText(text, xPt: Float(x), yPt: Float(y), role: role, sizePt: size, color: color,
                             maxWidthPt: width, clipPt: limit)
            }
            draw(ink, bounds)
            for (box, color) in marks { draw(color, box) }
        }
        func action(_ id: String, _ title: String, _ rect: CGRect, primary: Bool = false) {
            let active = focus == id || hoveredID == id
            let stroke = focus == id ? gold : mint
            ctx.addRect(rect, fill: primary ? mint : active ? wash : base,
                        border: stroke, borderWidthPt: focus == id ? 2 : 1)
            if focus == id { trace(ctx, rect, tint: stroke) }
            let size: CGFloat = id == "quote" ? 13 : primary ? 16 : 13
            let width = ctx.atlas.measureWidth(text: title, role: ControlFont.archive.role, sizePt: size)
            ctx.controlTitle(title, in: rect, x: rect.midX - width / 2, size: size, color: primary ? base : mint)
            ctx.registerHit(HitRegion(id: id, rectPt: rect, role: .button, label: title,
                                      isFocused: focus == id, suppressDefaultFocusRing: true))
        }

        for i in 0..<5 {
            ctx.addRect(CGRect(x: left + (i.isMultiple(of: 2) ? 0 : 7), y: CGFloat(i * 5 + 12),
                               width: i == 2 ? 23 : 16, height: 3), fill: mint)
        }
        let bar = CGRect(x: left, y: 9, width: right - left, height: 28)
        ctx.controlTitle("BUNKER", in: bar, x: left + 34, size: 21, color: light)
        let brandWidth = ctx.atlas.measureWidth(text: "BUNKER", role: ControlFont.archive.role, sizePt: 21)
        ctx.controlTitle("/  АРХИВ ДИАЛОГОВ", in: bar, x: left + 34 + brandWidth + 23, size: 14, color: mint)
        func tool(_ id: String, _ name: String, _ title: String, _ x: CGFloat, _ y: CGFloat,
                  shortcut: String? = nil) {
            let rect = CGRect(x: x, y: y, width: shortcut == nil ? 32 : (shortcut?.count ?? 0) > 3 ? 128 : 58, height: 28)
            let tint = focus == id ? gold : mint
            if focus == id || hoveredID == id {
                ctx.addRect(rect, fill: wash, border: tint, borderWidthPt: 1)
                if focus == id { trace(ctx, rect, tint: tint) }
            }
            _ = ctx.drawSymbol(name, centerXPt: Float(x + 16), centerYPt: Float(rect.midY),
                               pointSize: 15, color: tint)
            if let shortcut { ctx.controlTitle(shortcut, in: rect, x: x + 31, size: 12, color: tint) }
            ctx.registerHit(HitRegion(id: id, rectPt: rect, role: .button, label: title,
                                      isFocused: focus == id, suppressDefaultFocusRing: true))
        }
        if let count = frame.count, w >= 840 {
            ctx.controlTitle("ДИАЛОГИ  \(Panel.count(count))", in: bar, x: right - 425, size: 12, color: dim, limit: 141)
            ctx.controlTitle("ПРОЕКТЫ  \(Panel.count(frame.projects))", in: bar, x: right - 280, size: 12, color: dim, limit: 113)
        }
        ctx.addRect(CGRect(x: right - 158, y: 14, width: 1, height: 19), fill: rule)
        tool("lock", "lock", "Заблокировать архив ⌘L", right - 137, 9)
        tool("display", "gearshape", "Эффекты дисплея", right - 102, 9)
        tool("open", "folder", "Выбрать архив", right - 67, 9)
        tool("reload", "arrow.clockwise", "Обновить архив", right - 32, 9)
        for y in [CGFloat(48), h - 13] {
            if frame.effects.glow > 0 {
                // Local falloff along the rails keeps body text crisp.
                for spread in [CGFloat(8), 5, 2] {
                    let halo = Ink(mint.x, mint.y, mint.z, Float(frame.effects.glow) * 0.018)
                    ctx.addRect(CGRect(x: 15, y: y - spread, width: w - 30, height: 3 + 2 * spread), fill: halo)
                }
            }
            ctx.addRect(CGRect(x: 15, y: y, width: w - 30, height: 3), fill: mint)
        }
        let query = CGRect(x: 15, y: 66, width: w - 176, height: 46)
        let stroke = field.isEditing ? mint : blue
        ctx.addRect(query, fill: Ink(0.03, 0.09, 0.11, 1), border: stroke, borderWidthPt: 1)
        if field.isEditing { trace(ctx, query, tint: stroke) }
        _ = ctx.drawSymbol("magnifyingglass", centerXPt: 40, centerYPt: 89, pointSize: 18, color: blue)
        if field.text.isEmpty { ctx.controlTitle("⌘ F", in: query, x: query.maxX - 39, size: 12, color: dim) }
        field.drawTextContents(into: ctx, fieldRect: query,
                               textRect: field.controlTextRect(in: query, dx: 46, dy: 8, context: ctx),
                               textColor: light, placeholderColor: dim, selectionColor: rule, caretColor: mint,
                               caretVisible: canvas?.isCaretBlinkVisible ?? true)
        ctx.registerHit(HitRegion(id: "query", rectPt: query, role: .searchField, label: "Поиск по архиву",
                                  value: field.text, isFocused: field.isEditing, suppressDefaultFocusRing: true))
        if !field.text.isEmpty { tool("clear-query", "xmark", "Очистить запрос", query.maxX - 44, 75) }
        action("submit", "НАЙТИ  ↵", CGRect(x: right - 136, y: 66, width: 136, height: 46), primary: true)

        let anchor = filterStrip(ctx, width: w, hover: hoveredID)
        func footer() {
            let strip = CGRect(x: 15, y: h - 42, width: w - 30, height: 20)
            ctx.controlTitle("■  CHATGPTDIALOGS", in: strip, x: 15, size: 12, color: mint)
            if let status = frame.syncStatus {
                let tint = status.failed ? gold : mint
                let inset: CGFloat = syncOrbitStart == nil ? 0 : 24
                if let syncOrbitStart {
                    let orbit = CGRect(x: 152, y: strip.midY - 8, width: 16, height: 16)
                    ctx.addRect(orbit, fill: .zero, border: rule, borderWidthPt: 1)
                    trace(ctx, orbit, tint: tint, orbitStart: syncOrbitStart)
                }
                let limit = right - (status.fraction == nil ? 268 : 484) - inset
                ctx.controlTitle(status.title, in: strip, x: 152 + inset, size: 12, color: tint, limit: limit)
                if let fraction = status.fraction {
                    for index in 0..<20 {
                        let rect = CGRect(x: right - 318 + CGFloat(index * 10), y: strip.minY + 4, width: 7, height: 12)
                        let lit = index < Int(fraction * 20)
                        ctx.addRect(rect, fill: lit ? mint : rule)
                        if lit { scaleLines(ctx, in: rect) }
                    }
                }
                ctx.registerHit(HitRegion(id: "sync-status", rectPt: CGRect(x: 152, y: strip.minY,
                    width: right - 260, height: strip.height), role: .staticText, label: status.title))
            } else {
                ctx.controlTitle(frame.elapsed.map { "\($0) МС" } ?? "ЛОКАЛЬНЫЙ АРХИВ",
                                 in: strip, x: 152, size: 12, color: dim)
                let hints: String
                if focus == "find" || focus.hasPrefix("inspect-") || ["following", "quote", "previous", "next"].contains(focus) {
                    hints = "ИНСПЕКТОР   ↑↓ ВЫБОР   ↵ ПЕРЕЙТИ   ⇧⌘C ЦИТАТА   ESC ЗАКРЫТЬ"
                } else if focus == "reader" {
                    hints = "ТЕКСТ   ↑↓ СТРОКИ   N ФРАГМЕНТ   ⌘I ИНСПЕКТОР   ⇧⌘F В БЕСЕДЕ"
                } else if filterIDs.contains(focus) {
                    hints = "ФИЛЬТРЫ   ←→ ВЫБОР   ↵ ОТКРЫТЬ   ⌘0 СБРОС   ESC НАЗАД"
                } else if focus == "query" {
                    hints = "ПОИСК   ↵ СПИСОК   ⌘K ФИЛЬТРЫ   ⌘1–3 РЕЖИМ   ESC ОЧИСТИТЬ"
                } else {
                    hints = "⌘F ПОИСК   ⌘K ФИЛЬТРЫ   ↑↓ ВЫБОР   ESC НАЗАД"
                }
                let hintWidth = ctx.atlas.measureWidth(text: hints, role: ControlFont.archive.role, sizePt: 12)
                let parts = hints.components(separatedBy: "   ")
                let start = right - 104 - hintWidth
                let badgeWidth = ctx.atlas.measureWidth(text: parts[0], role: ControlFont.archive.role, sizePt: 12)
                let gap = ctx.atlas.measureWidth(text: "   ", role: ControlFont.archive.role, sizePt: 12)
                ctx.addRect(CGRect(x: start - 6, y: strip.minY, width: badgeWidth + 12, height: strip.height), fill: mint)
                ctx.controlTitle(parts[0], in: strip, x: start, size: 12, color: base)
                ctx.controlTitle(String(hints.dropFirst(parts[0].count + 3)), in: strip,
                                 x: start + badgeWidth + gap, size: 12, color: dim)
            }
            let help = CGRect(x: right - 96, y: h - 47, width: 96, height: 30)
            ctx.controlTitle("⌘/ СПРАВКА", in: help, x: right - 84, size: 12, color: blue)
            ctx.registerHit(HitRegion(id: "help", rectPt: help, role: .button, label: "Справка ⌘/",
                                      isFocused: focus == "help", suppressDefaultFocusRing: true))
            if focus == "help" { ctx.addRect(help, fill: .zero, border: gold, borderWidthPt: 1) }
            if returnFocus != nil {
                ctx.activeModalMinZOrder = 10
                ctx.withLayer(.menuOverlay) {
                    if showingHelp { keyboardPanel(ctx, viewportPt) }
                    else { displayPanel(ctx, viewportPt) }
                }
            } else if let anchor {
                ctx.activeModalMinZOrder = 10
                ctx.withLayer(.menuOverlay) {
                    drawFilterMenu(ctx, anchor: anchor, viewport: viewportPt, hover: hoveredID)
                }
            }
        }
        if let notice = frame.notice {
            listRect = .zero
            textRect = .zero
            inspectorRect = .zero
            drawNotice(notice, in: CGRect(x: 15, y: 165, width: w - 30, height: h - 215),
                       ctx: ctx, hover: hoveredID)
            footer()
            return
        }
        let columns = ArchiveColumns(width: w - 30, inspecting: inspector != nil)
        listRect = CGRect(x: 15, y: 197, width: columns.results, height: h - 247)
        textRect = CGRect(x: listRect.maxX + ArchiveColumns.gap, y: 197, width: columns.reader, height: h - 247)
        func panel(_ box: CGRect, _ title: String, _ count: String, _ active: Bool, reserve: CGFloat = 0) {
            let header = CGRect(x: box.minX, y: 165, width: box.width, height: 32)
            ctx.addRect(header, fill: wash)
            let stroke = active ? mint : rule
            ctx.addRect(box.union(header), fill: .zero, border: stroke, borderWidthPt: 1)
            if active && tracePanel { trace(ctx, box.union(header), tint: stroke) }
            ctx.controlTitle(title, in: header, x: box.minX + 12, size: 14, color: mint)
            let length = ctx.atlas.measureWidth(text: count, role: ControlFont.archive.role, sizePt: 13)
            let end = box.maxX - length - reserve - 14
            let start = box.minX + 30 + ctx.atlas.measureWidth(text: title, role: ControlFont.archive.role, sizePt: 14)
            if end > start + 24 {
                ctx.controlTitle(String(repeating: "╱", count: Int((end - start) / 7)), in: header,
                                 x: start, size: 10, color: rule, limit: end - start - 10)
            }
            ctx.controlTitle(count, in: header, x: end, size: 13, color: light)
        }
        panel(listRect, frame.term.isEmpty ? "НЕДАВНИЕ" : "РЕЗУЛЬТАТЫ", String(frame.hits.count), focus.hasPrefix("hit-"))
        let wide = inspector == nil && textRect.width > 460
        panel(textRect, "ПЕРЕПИСКА", frame.message == nil ? "" : "\(frame.total) СООБЩ.", focus == "reader", reserve: wide ? 129 : 60)
        // Register results and reader before the inspector controls for Tab traversal.
        results.updateExtents(content: resultRows.totalHeight, viewport: Float(listRect.height))
        if revealSelection, let index = frame.hits.firstIndex(where: { $0.id == frame.selected?.id }) {
            let top = resultRows.topY(for: index)
            let bottom = top + Self.rowHeight(frame.hits[index])
            results.offset = max(0, min(top, max(results.offset, bottom - results.viewportExtent)))
            revealSelection = false
        }
        let clip = listRect.insetBy(dx: 1, dy: 1)
        for i in resultRows.visibleRange(scrollOffsetY: results.offset, viewportHeight: results.viewportExtent, overscan: 0) {
            let hit = frame.hits[i], id = Self.rowID(hit)
            let y = listRect.minY + CGFloat(resultRows.topY(for: i) - results.offset)
            let row = CGRect(x: listRect.minX, y: y, width: listRect.width, height: CGFloat(Self.rowHeight(hit)))
            guard row.intersects(clip) else { continue }
            let selected = frame.selected?.id == hit.id
            if selected || hoveredID == id || focus == id {
                ctx.addRect(row, fill: selected ? wash : rule, clipPt: clip)
            }
            if selected || focus == id {
                let stripe = CGRect(x: row.minX + 1, y: y, width: 3, height: row.height)
                let tint = focus == id ? gold : mint
                ctx.addRect(stripe, fill: tint, clipPt: clip)
                if focus == id { trace(ctx, stripe, tint: tint, stripe: clip) }
            }
            ctx.addRect(CGRect(x: row.minX, y: row.maxY - 1, width: row.width, height: 1), fill: rule, clipPt: clip)
            label(String(format: "%02d", i + 1), 27, y + 13, 13, mint, clip: clip)
            marked(hit.title, at: 57, y: y + 11, size: 16, width: row.width - 57,
                   clip: clip, term: frame.term, role: ControlFont.archive.role, ink: light)
            if let snippet = hit.snippet, hit.role != "title" {
                let text = snippet.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                let lines = ctx.atlas.wrapLines(text: text, role: .mono, sizePt: 13, maxWidthPt: row.width - 57)
                for (j, line) in lines.prefix(2).enumerated() {
                    let value = j == 1 && lines.count > 2 ? String(line.text.dropLast()) + "…" : line.text
                    marked(value, at: 57, y: y + 36 + CGFloat(18 * j), size: 13,
                           width: row.width - 57, clip: clip, term: frame.term)
                }
            }
            let project = hit.project ?? (hit.role == nil ? "БЕЗ ПРОЕКТА" : Panel.role(hit.role).uppercased())
            label(project, 57, row.maxY - 25, 12, selected ? mint : blue, row.width - 124, clip: clip)
            label(Panel.date(hit.updated), row.maxX - 74, row.maxY - 25, 12, dim, clip: clip)
            ctx.registerHit(HitRegion(id: id, rectPt: row.intersection(clip), role: .button, label: hit.title,
                                      isSelected: selected, isFocused: focus == id, suppressDefaultFocusRing: true,
                                      focusGroupID: "results"))
        }
        let x = textRect.minX + 17, width = textRect.width - 34
        var readerNavigation: Bool?
        if let hit = frame.selected, let transcript = frame.transcript, let plan = frame.plan, !plan.blocks.isEmpty {
            let titleMatch = !frame.term.isEmpty && hit.title.localizedStandardContains(frame.term)
            label(hit.title, x, 212, 20, titleMatch ? gold : light, width - 118)
            let metadata = [hit.project, Panel.date(hit.updated)].compactMap { $0 }.joined(separator: " / ")
            label(metadata, x, 241, 12, dim, width - 118)
            if let role = hit.role {
                let offset = ctx.atlas.measureWidth(text: metadata, role: ControlFont.archive.role, sizePt: 12)
                if offset + 210 < width { label("· " + Panel.role(role).uppercased(), x + offset + 9, 241, 12, gold) }
            }
            ctx.addRect(CGRect(x: x, y: 267, width: width, height: 1), fill: rule)
            let showNavigation = book.visitedMessage != nil || !plan.matches.isEmpty
            readerNavigation = showNavigation
            if showNavigation {
                let index = book.fragment ?? plan.matches.firstIndex(of: plan.anchor ?? -1) ?? 0
                let title = book.visitedMessage.map { "СООБЩЕНИЕ \($0 + 1) / \(frame.total)" }
                    ?? "ФРАГМЕНТ \(index + 1) / \(plan.matches.count)"
                let strip = CGRect(x: textRect.minX + 1, y: 270, width: textRect.width - 2, height: 32)
                ctx.addRect(strip, fill: Ink(0.066, 0.088, 0.084, 1))
                ctx.controlTitle(title, in: strip, x: x, size: 12, color: gold, limit: width - 96)
            }
            let top: CGFloat = showNavigation ? 308 : 276
            let body = CGRect(x: x, y: top, width: width, height: max(1, textRect.maxY - top - 1))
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
                if book.visitedMessage == block.index {
                    let height = CGFloat(row.header) + CGFloat(row.lines.count * MetalTranscript.lineHeight)
                    let area = CGRect(x: textRect.minX, y: y, width: textRect.width, height: height)
                    let viewport = CGRect(x: textRect.minX, y: body.minY, width: textRect.width, height: body.height)
                    ctx.addRect(area, fill: Ink(0.06, 0.09, 0.085, 1), clipPt: viewport)
                    ctx.addRect(CGRect(x: area.minX, y: y, width: 2, height: height), fill: gold, clipPt: viewport)
                }
                if block.first {
                    let role = Panel.role(message.role).uppercased()
                    label(String(format: "%03d", block.index + 1), x, y + 16, 12, dim, width, clip: body)
                    label(role, x + 31, y + 16, 12, message.role == "user" ? mint : blue, width - 31, clip: body)
                    if let time = message.createTime, width >= 251 {
                        let stamp = Date(timeIntervalSince1970: time).formatted(.dateTime.day().month().year()
                            .hour().minute().locale(Locale(identifier: "ru_RU"))).uppercased()
                        let length = ctx.atlas.measureWidth(text: stamp, role: ControlFont.archive.role, sizePt: 12)
                        label(stamp, body.maxX - length, y + 16, 12, dim, clip: body)
                        let start = x + 40 + ctx.atlas.measureWidth(text: role, role: ControlFont.archive.role, sizePt: 12)
                        let end = body.maxX - length - 9
                        if end > start {
                            ctx.addRect(CGRect(x: start, y: y + 23, width: end - start, height: 1),
                                        fill: rule, clipPt: body)
                        }
                    }
                }
                let top = y + CGFloat(row.header)
                let step = CGFloat(MetalTranscript.lineHeight)
                let first = max(0, Int((body.minY - top) / step))
                for j in row.lines.indices.dropFirst(first).prefix(Int(body.height / step) + 2) {
                    let line = row.lines[j]
                    let rect = CGRect(x: x, y: top + CGFloat(j) * step, width: width, height: step)
                    guard rect.intersects(body) else { continue }
                    book.selection.register(SelectableLine(blockID: message.messageId, blockIndex: block.index,
                        lineOrdinal: j, blockUTF16Start: row.starts[j], text: line.text, rectPt: rect,
                        role: .mono, sizePt: 16, trailingJoin: line.trailingJoin))
                    let needle = book.localTerm.isEmpty ? frame.term : book.localTerm
                    if row.highlights.contains(j) && !needle.isEmpty && !line.text.localizedStandardContains(needle) {
                        ctx.addRect(rect, fill: wash, clipPt: body)
                    }
                    marked(line.text, at: x, y: rect.minY, size: 16, width: width, clip: body, term: frame.term,
                           local: book.localRange?.message == block.index ? book.localTerm : "")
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
            let status = frame.error ?? "ЧТЕНИЕ…"
            if !frame.waiting || activityStart != nil {
                let inset: CGFloat = frame.waiting ? 30 : 0
                if frame.waiting {
                    let orbit = CGRect(x: x, y: 222, width: 16, height: 16)
                    ctx.addRect(orbit, fill: .zero, border: mint, borderWidthPt: 1)
                    trace(ctx, orbit, tint: mint, orbitStart: activityStart)
                }
                ctx.drawWrappedText(status, xPt: Float(x + inset), yPt: 222, maxWidthPt: Float(width - inset), role: .mono,
                                sizePt: 15, maxLines: 5, color: frame.error == nil ? dim : gold)
            }
            ctx.registerHit(HitRegion(id: "status", rectPt: textRect, role: .staticText, label: status))
        }
        if let inspector {
            inspectorRect = CGRect(x: textRect.maxX + ArchiveColumns.gap, y: 197,
                                   width: columns.inspector, height: textRect.height)
            let box = inspectorRect
            panel(box, "ИНСПЕКТОР", "#" + inspector.hit.id.uuidString.suffix(8),
                  local.isEditing || focus.hasPrefix("inspect-") || ["previous", "next", "quote"].contains(focus), reserve: 30)
            label("ПРОЕКТ", box.minX + 12, 212, 11, dim)
            label("ОБНОВЛЁН", box.maxX - 72, 212, 11, dim)
            label(inspector.hit.project ?? "БЕЗ ПРОЕКТА", box.minX + 12, 231, 13, blue, box.width - 105)
            label(Panel.date(inspector.hit.updated), box.maxX - 75, 231, 13, light)
            let input = CGRect(x: box.minX + 10, y: 252, width: box.width - 20, height: 36)
            let stroke = local.isEditing ? mint : rule
            ctx.addRect(input, fill: base, border: stroke, borderWidthPt: 1)
            if local.isEditing { trace(ctx, input, tint: stroke) }
            _ = ctx.drawSymbol("magnifyingglass", centerXPt: Float(input.minX + 16), centerYPt: Float(input.midY),
                               pointSize: 13, color: mint)
            if local.text.isEmpty { ctx.controlTitle("⇧⌘F", in: input, x: input.maxX - 30, size: 11, color: dim) }
            local.drawTextContents(into: ctx, fieldRect: input,
                                   textRect: local.controlTextRect(in: input, dx: 32, dy: 6, context: ctx),
                                   textColor: light, placeholderColor: dim, selectionColor: rule, caretColor: mint,
                                   caretVisible: canvas?.isCaretBlinkVisible ?? true)
            ctx.registerHit(HitRegion(id: "find", rectPt: input, role: .searchField, label: "В этой беседе",
                                      value: local.text, isFocused: local.isEditing, suppressDefaultFocusRing: true))
            if !local.text.isEmpty { tool("clear-find", "xmark", "Очистить поиск в беседе", input.maxX - 32, 256) }
            let navigation = CGRect(x: input.minX, y: 291, width: input.width, height: 28)
            ctx.controlTitle(inspector.term.isEmpty ? "СООБЩЕНИЯ" : "СОВПАДЕНИЯ", in: navigation,
                             x: input.minX, size: 12, color: dim)
            let position = inspector.searching ? "…" : inspector.count == 0 ? "0" : "\(inspector.cursor + 1) / \(inspector.count)"
            let length = ctx.atlas.measureWidth(text: position, role: ControlFont.archive.role, sizePt: 12)
            ctx.controlTitle(position, in: navigation, x: input.maxX - 70 - min(length, 80), size: 12, color: gold, limit: 80)
            tool("previous", "chevron.up", "Предыдущее", input.maxX - 64, navigation.minY)
            tool("next", "chevron.down", "Следующее", input.maxX - 32, navigation.minY)
            let zone = CGRect(x: box.minX + 1, y: 323, width: box.width - 2, height: max(1, box.height - 178))
            let visible = previews.prepare(inspector, zone: zone, ctx: ctx, axis: &inspection, reveal: &revealInspector)
            if inspector.count == 0 {
                label(inspector.searching ? "ПОИСК…" : "СОВПАДЕНИЙ НЕТ", zone.minX + 12, zone.minY + 12, 14, dim)
            }
            for i in visible {
                guard let preview = previews.rows[i] else { continue }
                let following = i == inspector.count
                guard let loc = following ? inspector.following : inspector.location(at: i) else { continue }
                let msg = inspector.transcript.messages[loc.message]
                let y = zone.minY + CGFloat(previews.layout.topY(for: i) - inspection.offset)
                let row = CGRect(x: zone.minX, y: y, width: zone.width, height: CGFloat(preview.height))
                let hit = row.intersection(zone)
                guard !hit.isEmpty else { continue }
                let id = following ? "following" : "inspect-\(i)"
                let selected = inspector.showingNext ? following : inspector.cursor == i
                if selected || focus == id {
                    ctx.addRect(row, fill: wash, clipPt: zone)
                    let stripe = CGRect(x: row.minX, y: y, width: 3, height: row.height)
                    let tint = focus == id ? gold : mint
                    ctx.addRect(stripe, fill: tint, clipPt: zone)
                    if focus == id { trace(ctx, stripe, tint: tint, stripe: zone) }
                }
                label(String(format: "%03d", loc.message + 1) + "  " + Panel.role(msg.role).uppercased(),
                      row.minX + 13, y + 10, 12, msg.role == "user" ? mint : blue, row.width - 128, clip: zone)
                if following { label("СЛЕДОМ ↘", row.maxX - 85, y + 10, 12, dim, clip: zone) }
                else if let time = msg.createTime {
                    let stamp = Date(timeIntervalSince1970: time).formatted(.dateTime.day().month(.twoDigits)
                        .hour().minute().locale(Locale(identifier: "ru_RU")))
                    label(stamp, row.maxX - 104, y + 10, 12, dim, 96, clip: zone)
                }
                for (j, text) in preview.lines.enumerated() {
                    marked(text, at: row.minX + 13, y: y + 31 + CGFloat(j * 18), size: InspectorPreviews.fontSize,
                           width: row.width - 31, clip: zone, term: inspector.term, ink: selected ? light : bodyInk)
                }
                ctx.addRect(CGRect(x: row.minX, y: row.maxY - 1, width: row.width, height: 1), fill: rule, clipPt: zone)
                ctx.registerHit(HitRegion(id: id, rectPt: hit, role: .button, label: preview.text,
                                          isSelected: selected, isFocused: focus == id, focusGroupID: following ? nil : "matches"))
            }
            if inspection.maxOffset > 0 {
                let thumb = max(15, zone.height * CGFloat(inspection.viewportExtent / inspection.contentExtent))
                let y = zone.minY + (zone.height - thumb) * CGFloat(inspection.offset / inspection.maxOffset)
                ctx.addRect(CGRect(x: zone.maxX - 5, y: y, width: 3, height: thumb), fill: mint)
            }
            if inspector.canCopy {
                let number = String(format: "%03d", (inspector.selection?.message ?? 0) + 1)
                action("quote", "❝ КОПИРОВАТЬ № " + number + "    ⇧⌘C",
                       CGRect(x: input.minX, y: box.maxY - 43, width: input.width, height: 33), primary: true)
            }
        }
        // Keep reader and inspector search adjacent in ZeroKit's Tab order.
        if let showNavigation = readerNavigation {
            action("source", "↗ В CHATGPT", CGRect(x: x + width - 109, y: 222, width: 109, height: 29))
            if showNavigation {
                tool("origin", "arrow.up.to.line", "К исходному фрагменту", textRect.maxX - 112, 272)
                tool("earlier", "chevron.up", "Назад по переписке", textRect.maxX - 76, 272)
                tool("later", "chevron.down", "Далее по переписке", textRect.maxX - 40, 272)
            }
        }
        if frame.message != nil {
            tool("inspect", "sidebar.right", inspector == nil ? "Показать инспектор" : "Скрыть инспектор",
                 textRect.maxX - (wide ? 129 : 60), 167, shortcut: wide ? "ИНСПЕКТОР ⌘I" : "⌘I")
        }
        if inspector != nil { tool("close-inspector", "xmark", "Закрыть инспектор", right - 34, 167) }
        for (rect, axis) in [(listRect, results), (textRect, reader)] where axis.maxOffset > 0 {
            let thumb = max(18, rect.height * CGFloat(axis.viewportExtent / axis.contentExtent))
            let y = rect.minY + (rect.height - thumb) * CGFloat(axis.offset / axis.maxOffset)
            ctx.addRect(CGRect(x: rect.maxX - 6, y: y, width: 3, height: thumb), fill: mint)
        }
        footer()
    }
}

extension SearchPage {
    private func drawNotice(_ notice: SearchNotice, in area: CGRect, ctx: RenderContext, hover: String?) {
        let (title, detail) = notice.content
        ctx.registerHit(HitRegion(id: "status", rectPt: area, role: .staticText, label: title, value: detail))
        if case .pending = notice, activityStart == nil { return }
        let lines = ctx.atlas.wrapLines(text: detail, role: .mono, sizePt: 14, maxWidthPt: 490, maxLines: 3)
        let actions = notice.actions
        let buttons: CGFloat = actions.isEmpty ? 0 : 29
        let textHeight: CGFloat = detail.isEmpty ? 23 : 35 + CGFloat(lines.count * 21)
        let top = min(area.maxY - textHeight - (actions.isEmpty ? 0 : 53),
                      (area.midY - (textHeight + buttons) / 2).rounded())
        func centered(_ value: String, at y: CGFloat, size: CGFloat, role: FontRole, color: Ink) {
            let width = ctx.atlas.measureWidth(text: value, role: role, sizePt: size)
            ctx.drawText(value, xPt: Float((area.midX - width / 2).rounded()), yPt: Float(y),
                         role: role, sizePt: size, color: color, clipPt: area)
        }
        centered(title, at: top, size: 19, role: ControlFont.archive.role, color: light)
        if case .pending = notice {
            let orbit = CGRect(x: area.midX - 8, y: top - 29, width: 16, height: 16)
            ctx.addRect(orbit, fill: .zero, border: mint, borderWidthPt: 1)
            trace(ctx, orbit, tint: mint, orbitStart: activityStart)
        }
        for (i, line) in lines.enumerated() {
            centered(line.text, at: top + 35 + CGFloat(i * 21), size: 14, role: .mono, color: dim)
        }
        let widths = actions.map { ctx.atlas.measureWidth(text: $0.title, role: ControlFont.archive.role, sizePt: 13) + 24 }
        var x = (area.midX - (widths.reduce(0, +) + CGFloat(max(0, actions.count - 1) * 16)) / 2).rounded()
        for (action, width) in zip(actions, widths) {
            let id = action.rawValue
            let box = CGRect(x: x, y: top + textHeight + 28, width: width, height: 26)
            let focused = focus == id
            let stroke = focused ? gold : .zero
            ctx.addRect(box, radiusPt: 5, fill: focused || hover == id ? wash : Ink(0.09, 0.12, 0.13, 1),
                        border: stroke, borderWidthPt: focused ? 1 : 0)
            if focused { trace(ctx, box, tint: stroke) }
            ctx.controlTitle(action.title, in: box, x: x + 12, size: 13, color: focused ? gold : light)
            ctx.registerHit(HitRegion(id: id, rectPt: box, role: .button, label: action.title,
                                      isFocused: focused, suppressDefaultFocusRing: true))
            x += width + 16
        }
    }

    private func filterStrip(_ ctx: RenderContext, width: CGFloat, hover: String?) -> CGRect? {
        let enabled = frame.count != nil
        var x: CGFloat = 15
        var anchor: CGRect?
        func item(_ id: String, _ title: String, _ length: CGFloat, selected: Bool = false,
                  dropdown: Bool = false, available: Bool = true) {
            let rect = CGRect(x: x, y: 121, width: length, height: 30)
            let focused = focus == id || filters.kind?.rawValue == id
            let active = enabled && available
            let solid = selected && !dropdown
            let color = !active ? rule : solid ? base : selected ? gold : dropdown ? light : mint
            let stroke = focused ? gold : selected ? mint : rule
            ctx.addRect(rect, fill: solid ? mint : hover == id || focused ? wash : base,
                        border: stroke, borderWidthPt: focused ? 2 : 1)
            if focused {
                let color = solid ? base : gold
                for x in [rect.minX + 3, rect.maxX - 5] {
                    for y in [rect.minY + 3, rect.maxY - 9] {
                        let left = x < rect.midX ? x : x - 4
                        let top = y < rect.midY ? y : y + 4
                        ctx.addRect(CGRect(x: x, y: y, width: 2, height: 6), fill: color)
                        ctx.addRect(CGRect(x: left, y: top, width: 6, height: 2), fill: color)
                    }
                }
                trace(ctx, rect, tint: stroke)
            }
            let size: CGFloat = 13
            let textWidth = ctx.atlas.measureWidth(text: title, role: ControlFont.archive.role, sizePt: size)
            let left = dropdown ? x + 31 : max(x + 3, rect.midX - textWidth / 2)
            if let kind = FilterMenuKind(rawValue: id) {
                _ = ctx.drawSymbol(kind.symbol, centerXPt: Float(x + 16), centerYPt: Float(rect.midY),
                                   pointSize: 12, color: color)
            }
            if id == "reset" {
                _ = ctx.drawSymbol("line.3.horizontal.decrease.circle", centerXPt: Float(rect.midX),
                                   centerYPt: Float(rect.midY), pointSize: 15, color: color)
            } else {
                ctx.controlTitle(title, in: rect, x: left, size: size, color: color,
                                 limit: length - (dropdown ? 52 : 6))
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
                                      isEnabled: active, isInteractive: active, suppressDefaultFocusRing: true,
                                      focusGroupID: "filters"))
            x = rect.maxX + (dropdown || id == "hybrid" ? 10 : 6)
        }
        for mode in Request.Mode.allCases {
            item(mode.rawValue, mode.terminalTitle, 96, selected: frame.request.mode == mode)
        }
        // Match the SwiftUI 162/150 pt controls and shrink them together in narrow windows.
        let available = width - x - 15 - 30 - 28
        let roleWidth = min(162, floor(available * 0.33))
        let periodWidth = min(150, floor(available * 0.31))
        for (kind, title, selected) in frame.dropdowns {
            let length: CGFloat = switch kind {
            case .project: available - roleWidth - periodWidth
            case .role: roleWidth
            case .period: periodWidth
            }
            item(kind.rawValue, title.uppercased(), length, selected: selected, dropdown: true)
        }
        item("reset", "Сбросить фильтры", 28, available: frame.request.hasFilters)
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
        finish.phosphor.opaqueMenu = box
        filters.configure(height: height)
        ctx.registerHit(HitRegion(id: "dismiss", rectPt: CGRect(origin: .zero, size: viewport),
                                  zOrder: 10, label: "Закрыть меню"))
        ctx.addRect(box, fill: base, border: mint, borderWidthPt: 1)
        if searchable {
            let input = CGRect(x: x + 7, y: top + 7, width: width - 14, height: 36)
            ctx.addRect(input, fill: wash, border: mint, borderWidthPt: 1)
            filters.input.drawTextContents(into: ctx, fieldRect: input,
                                           textRect: filters.input.controlTextRect(in: input, dx: 9, dy: 7, context: ctx),
                                           textColor: light, placeholderColor: dim, selectionColor: rule,
                                           caretColor: mint, caretVisible: canvas?.isCaretBlinkVisible ?? true, layer: .menuOverlay)
            ctx.registerHit(HitRegion(id: "project-search", rectPt: input, zOrder: 11, role: .searchField,
                                      label: "Поиск проекта", value: filters.input.text, isFocused: true,
                                      suppressDefaultFocusRing: true))
        }
        let picker = filters.picker
        if picker.matches.isEmpty {
            ctx.controlTitle("СОВПАДЕНИЙ НЕТ", in: clip, x: x + 14, size: 13, color: dim)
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
                trace(ctx, CGRect(x: rect.minX, y: y, width: 3, height: stride), tint: mint, stripe: clip)
            }
            let check = index == picker.selected ? "◆ " : "  "
            ctx.controlTitle(check + picker.options[index].uppercased(), in: rect, x: x + 13, size: 14,
                             color: cursor ? mint : light, limit: width - 28, clip: clip)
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
    private func trace(_ ctx: RenderContext, _ box: CGRect, tint: Ink, stripe: CGRect? = nil, orbitStart: CFTimeInterval? = nil) {
        guard frame.effects.beam, let start = orbitStart ?? beamStart else { return }
        let duration = orbitStart != nil ? ActivityBeam.period : stripe == nil ? MetalBeam.panelDuration : MetalBeam.shortDuration
        MetalBeam.draw(ctx, box, tint: tint, brightness: frame.effects.beamBrightness,
                       elapsed: CACurrentMediaTime() - start, duration: duration, stripe: stripe, looping: orbitStart != nil)
    }

    private func modal(_ ctx: RenderContext, _ size: CGSize, height: CGFloat, width: CGFloat) -> CGRect {
        let box = CGRect(x: ((size.width - width) / 2).rounded(), y: ((size.height - height) / 2).rounded(),
                         width: width, height: height)
        let screen = CGRect(origin: .zero, size: size)
        finish.phosphor.opaqueMenu = box
        ctx.registerHit(HitRegion(id: "dismiss", rectPt: screen, zOrder: 10, label: "Закрыть"))
        ctx.registerHit(HitRegion(id: "panel", rectPt: box, zOrder: 11, role: .staticText, label: showingHelp ? "Клавиатура" : "Эффекты"))
        ctx.addRect(screen, fill: Ink(0, 0, 0, 0.68))
        ctx.addRect(box, fill: base, border: mint, borderWidthPt: 1)
        return box
    }

    private func keyboardPanel(_ ctx: RenderContext, _ size: CGSize) {
        let box = modal(ctx, size, height: 514, width: 816)
        let header = CGRect(origin: box.origin, size: CGSize(width: box.width, height: 40))
        ctx.addRect(header, fill: mint)
        ctx.controlTitle("КЛАВИАТУРА", in: header, x: box.minX + 18, size: 18, color: base)
        ctx.controlTitle("ESC   ЗАКРЫТЬ", in: header, x: box.minX + 701, size: 12, color: base)
        ctx.registerHit(HitRegion(id: "done", rectPt: CGRect(x: box.maxX - 130, y: box.minY, width: 130, height: 40),
                                  zOrder: 12, role: .button, label: "Закрыть", isFocused: true, suppressDefaultFocusRing: true))
        ctx.addRect(CGRect(x: box.midX, y: box.minY + 54, width: 1, height: 412), fill: rule)
        for (column, rows) in [KeyboardGuide.left, KeyboardGuide.right].enumerated() {
            let x = CGFloat(21 + column * 412)
            var y: CGFloat = 54
            for (i, row) in rows.enumerated() {
                let heading = row.0.isEmpty
                if heading { y += 6 }
                let line = CGRect(x: box.minX + x, y: box.minY + y, width: 360, height: 20)
                if !heading {
                    ctx.controlTitle(row.0.uppercased(), in: line, x: line.minX, size: 12, color: gold)
                }
                ctx.controlTitle(row.1.uppercased(), in: line, x: line.minX + (heading ? 0 : 107),
                                 size: heading ? 14 : 13, color: heading ? mint : light)
                ctx.registerHit(HitRegion(id: "guide-\(column)-\(i)", rectPt: line,
                                          zOrder: 12, role: .staticText, label: row.0 + " " + row.1))
                y += 25
            }
        }
        ctx.addRect(CGRect(x: box.minX, y: box.maxY - 34, width: box.width, height: 1), fill: rule)
        let footer = CGRect(x: box.minX, y: box.maxY - 34, width: box.width, height: 34)
        ctx.controlTitle("БУКВЫ И / РАБОТАЮТ ВНЕ ПОЛЕЙ ВВОДА.   ⌘/   СПРАВКА", in: footer,
                         x: box.minX + 196, size: 12, color: dim)
    }

    /// Match the text pass in physical pixels before bloom and lens distortion.
    private func scaleLines(_ ctx: RenderContext, in rect: CGRect) {
        guard finish.phosphor.lines > 0 else { return }
        let scale = CGFloat(ctx.scale)
        let pitch = max(3, (GlyphLines.pitch * scale).rounded())
        let depth = GlyphLines(strength: finish.phosphor.lines).depth(at: 17)
        let ink = Ink(0, 0, 0, Float(depth))
        var y = ceil(rect.minY * scale / pitch) * pitch
        while y + 1 <= rect.maxY * scale {
            ctx.addRect(CGRect(x: rect.minX, y: y / scale, width: rect.width, height: 1 / scale), fill: ink)
            y += pitch
        }
    }

    private func displayPanel(_ ctx: RenderContext, _ viewport: CGSize) {
        let size = DisplayPanel.size
        let box = modal(ctx, viewport, height: size.height, width: size.width)
        let layout = display.layout(frame, focus: focus)
        let placement = SiloScenePlacement(origin: box.origin, clip: box)
        for target in layout.targets {
            let id = target.id
            guard let rect = placement.visibleRect(target.frame) else { continue }
            let active = focus == id
            let enabled = frame.allows(id)
            ctx.addRect(rect, fill: active ? wash : base, border: active ? gold : rule, borderWidthPt: 1)
            if active { trace(ctx, rect, tint: gold) }
            let value = DisplayPanel.levels.contains(id) ? DisplayPanel.percent(frame.effects.level(id)) : nil
            ctx.registerHit(HitRegion(id: id, rectPt: rect, zOrder: 12, role: .button, label: target.label, value: value,
                                      isFocused: active, isEnabled: enabled, isInteractive: enabled,
                                      suppressDefaultFocusRing: true))
        }
        display.renderer.draw(layout.scene, into: ctx, placement: placement, textures: nil) { label in
            // Static rows use the window scanline phase. A per-label clip would reset it.
            ctx.alignedTitle(label.value, in: label.frame, size: label.size, alignment: label.alignment,
                             color: label.color)
        }
        if finish.phosphor.lines > 0 {
            for element in layout.scene.elements where element.ink == .phosphor {
                if case let .fill(segment) = element.primitive {
                    scaleLines(ctx, in: placement.rect(segment))
                }
            }
        }
    }
}

/// Local panel geometry stays independent of the viewport and the animated beam.
@MainActor
final class DisplayPanel {
    static let size = CGSize(width: 500, height: 444)
    static let scale = SiloLevelScale(steps: 20)
    static let levels: Set<String> = ["glow", "lines", "lens", "beam"]
    static let rows: [(id: String, title: String)] = [
        ("glow", "СВЕЧЕНИЕ"), ("lines", "ПОЛОСЫ"), ("lens", "CRT-ЛИНЗА"), ("beam", "ЯРКОСТЬ ЛУЧА"),
        ("preview", "BUNKER  /  АБВ 012      ↵ ПОВТОРИТЬ ЛУЧ"), ("defaults", "СБРОСИТЬ"), ("done", "ЗАКРЫТЬ    ESC")
    ]
    private static let track = CGRect(x: 172, y: 14, width: 200, height: 14)

    static func step(atX x: CGFloat, viewportWidth: CGFloat) -> Int? {
        let origin = ((viewportWidth - size.width) / 2).rounded()
        return scale.step(atX: x - origin, in: track)
    }

    static func percent(_ level: Double) -> String { "\(Int((level * 100).rounded()))%" }

    let renderer = SiloSceneRenderer { ink in
        switch ink {
        case .phosphor: mint
        case .background: rule
        case .cyan: dim
        case .highlight: light
        case .amber: gold
        }
    }

    private struct DisplayLayoutKey: Equatable {
        let effects: DisplayEffects
        let focus: String
        let reduceMotion: Bool
        let highContrast: Bool
    }
    private var cache: (DisplayLayoutKey, SiloLayout)?

    func layout(_ frame: SearchFrame, focus: String) -> SiloLayout {
        let state = DisplayLayoutKey(effects: frame.effects, focus: focus, reduceMotion: frame.reduceMotion,
                          highContrast: frame.highContrast)
        if let cache, cache.0 == state { return cache.1 }
        let layout = SiloLayout(size: Self.size) {
            SiloPanel(border: nil) {
                SiloText("ЭФФЕКТЫ ДИСПЛЕЯ", in: CGRect(x: 22, y: 0, width: 456, height: 58), size: 17, ink: .phosphor)
                for (index, row) in Self.rows.enumerated() {
                    let bottom = row.id == "defaults" || row.id == "done"
                    let rect = CGRect(x: row.id == "done" ? 256 : 20, y: bottom ? 384 : 58 + index * 54,
                                      width: bottom ? 224 : 460, height: 42)
                    let enabled = frame.allows(row.id)
                    let tint: SiloCore.Ink = !enabled ? .cyan : focus == row.id ? .amber : .highlight
                    // Preserve disabled rows for accessibility. ZeroKit gates their actions and focus.
                    SiloButton(row.title, id: row.id, in: rect, style: .plain,
                               ink: row.id == "preview" ? .phosphor : tint, size: 14, alignment: .leading, titleInset: 14)
                    if Self.levels.contains(row.id) {
                        if enabled {
                            let level = frame.effects.level(row.id)
                            SiloText("−", in: CGRect(x: 150, y: rect.minY, width: 22, height: 42), ink: tint)
                            Self.scale.bar(level: level, in: Self.track.offsetBy(dx: 0, dy: rect.minY))
                            SiloText("+", in: CGRect(x: 386, y: rect.minY, width: 22, height: 42), ink: tint)
                            SiloText(Self.percent(level), in: CGRect(x: 426, y: rect.minY, width: 54, height: 42), ink: tint)
                        } else {
                            SiloText(row.id == "beam" ? "УМЕНЬШЕНИЕ ДВИЖЕНИЯ" : "ПОВЫШЕННЫЙ КОНТРАСТ",
                                     in: CGRect(x: 173, y: rect.minY, width: 300, height: 42), ink: .cyan)
                        }
                    }
                }
                SiloText("↑↓ ВЫБОР    ←→ ШАГ 5%    ПРОБЕЛ ПРИМЕНИТЬ",
                         in: CGRect(x: 30, y: 316, width: 440, height: 68), size: 13, ink: .cyan)
            }
        }
        cache = (state, layout)
        return layout
    }
}
