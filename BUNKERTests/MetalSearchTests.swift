import AppKit
import CoreText
import Carbon.HIToolbox
import DialogSearch
import Metal
import Testing
import ZeroKitCore
import ZeroKitMac
@testable import BUNKER

@MainActor
private func waitForSearch(_ model: ArchiveModel) async throws {
    for _ in 0..<300 {
        if !model.loading && !model.searching && (model.transcript != nil || model.error != nil || model.readError != nil) {
            break
        }
        try await Task.sleep(for: .milliseconds(20))
    }
    try #require(model.error == nil && model.readError == nil && model.transcript != nil)
}

@MainActor
@Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
func metalSearchTracksKeyboardSelectionAndScroll() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let folder = root.appending(path: "dialogs")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    var items = [[String: String]]()
    for i in 1...16 {
        let id = UUID().uuidString
        let title = "Архив \(i)"
        items.append(["id": id, "title": title, "update_time": String(format: "2026-12-%02dT12:00:00Z", i)])
        let content = String(repeating: "🌐 Векторный дисплей \(i) и прокрутка. ", count: 220)
        let data: [String: Any] = ["conversation_id": id, "title": title,
                                   "messages": i == 1 ? [] : [["message_id": id, "role": "user", "content": content]]]
        try JSONSerialization.data(withJSONObject: data).write(to: folder.appending(path: "\(id).json"))
    }
    let catalog: [String: Any] = ["projects": [String: String](), "conversations": items]
    try JSONSerialization.data(withJSONObject: catalog).write(to: root.appending(path: "catalog.json"))
    let model = ArchiveModel()
    model.open(folder)
    try await waitForSearch(model)
    let page = SearchPage(model: model)
    let canvas = try ZeroKitCanvasView(frame: CGRect(x: 0, y: 0, width: 890, height: 550))
    canvas.controller = page
    func render() throws -> RenderScene {
        page.update(SearchFrame(model), canvas: canvas)
        let scene = try canvas.captureHeadlessSnapshot(scaleOverride: 1).scene
        canvas.installSceneForTesting(scene)
        return scene
    }
    func key(_ code: Int, _ flags: KeyModifiers = []) {
        let event = KeyEvent(keyCode: UInt16(code), characters: "", charactersIgnoringModifiers: "",
                             modifiers: flags, isRepeat: false)
        #expect(page.handleKeyDown(event))
    }
    var syncs = 0
    var reloads = 0
    page.synchronize = { syncs += 1 }
    page.reload = { reloads += 1 }
    key(kVK_ANSI_R, [.shift, .command])
    #expect(syncs == 1 && reloads == 0)
    key(kVK_ANSI_R, .command)
    #expect(syncs == 1 && reloads == 1)
    let initial = try render()
    #expect(initial.hitRegions.contains { $0.id == "query" && $0.role == .searchField })
    #expect(initial.hitRegions.contains { $0.id == "reader" })
    #expect(initial.hitRegions.filter { $0.id.hasPrefix("hit-") }.count < model.hits.count)
    let firstID = SearchPage.rowID(try #require(model.selected))
    func checkCycle(_ tail: [String]) {
        let order = ["query", "submit", "exact", firstID, "reader"] + tail + ["source", "inspect"]
            + (tail.isEmpty ? [] : ["close-inspector"]) + ["help", "lock", "display", "open", "reload"]
        page.setFocus("query")
        for id in order.dropFirst() + ["query"] {
            key(kVK_Tab)
            #expect(page.focus == id)
        }
        for id in order.reversed() {
            key(kVK_Tab, .shift)
            #expect(page.focus == id)
        }
    }
    checkCycle([])
    var changes = [String: Double]()
    page.saveEffect = { changes[$0] = $1 as? Double }
    key(kVK_ANSI_Slash, .command)
    _ = try render()
    #expect(page.focus == "done" && page.showingHelp)
    key(kVK_Tab)
    #expect(page.focus == "done")
    key(kVK_Escape)
    #expect(page.focus == "query")
    key(kVK_ANSI_K, .command)
    key(kVK_Return)
    key(kVK_ANSI_Comma, .command)
    #expect(page.filters.kind == nil && page.focus == "glow")
    key(kVK_Escape)
    #expect(page.focus == "project")
    page.setFocus("exact")
    page.setFocus("query")
    key(kVK_ANSI_Slash, .command)
    let command = DisplayCommand()
    command.page = page
    command.open()
    #expect(!page.showingHelp && page.focus == "glow")
    key(kVK_Escape)
    #expect(page.focus == "query")
    page.handleAction(id: "display", pointPt: .zero, modifiers: [], clickCount: 1)
    command.open()
    _ = try render()
    #expect(page.focus == "glow")
    key(kVK_LeftArrow)
    #expect(changes["display.glow"] == 0.95)
    page.handleAction(id: "lens", pointPt: CGPoint(x: 1000, y: 0), modifiers: [], clickCount: 1)
    #expect(changes["display.lens"] == 0.05)
    let midpoint = CGPoint(x: canvas.bounds.midX + 22, y: 0)
    page.handleAction(id: "lens", pointPt: midpoint, modifiers: [], clickCount: 1)
    #expect(changes["display.lens"] == 0.5)
    page.handleAction(id: "beam", pointPt: midpoint, modifiers: [], clickCount: 1)
    #expect(changes["display.beamBrightness"] == 0.5)
    key(kVK_LeftArrow)
    #expect(changes["display.beamBrightness"] == 0.70)
    page.handleAction(id: "beam", pointPt: CGPoint(x: midpoint.x - 100, y: 0), modifiers: [], clickCount: 1)
    #expect(changes["display.beamBrightness"] == 0)
    #expect(page.beamStart == nil)
    page.setFocus("glow")
    var writes = [String]()
    page.saveEffect = { key, _ in writes.append(key) }
    key(kVK_Tab)
    #expect(page.focus == "lines")
    page.update(SearchFrame(model, reduceMotion: true, highContrast: true), canvas: canvas)
    #expect(page.focus == "glow")
    for id in ["beam", "lines", "lens"] {
        page.handleAction(id: id, pointPt: .zero, modifiers: [], clickCount: 1)
        #expect(page.focus == "glow")
    }
    #expect(writes.isEmpty)
    key(kVK_Tab)
    #expect(page.focus == "preview")
    key(kVK_Tab)
    #expect(page.focus == "defaults")
    key(kVK_Return)
    #expect(writes == ["display.glow"])
    key(kVK_Tab)
    #expect(page.focus == "done")
    key(kVK_Tab)
    key(kVK_Tab, .shift)
    #expect(page.focus == "done")
    key(kVK_Escape)
    #expect(page.focus == "query")
    page.update(SearchFrame(model, effects: .init(glow: 0, lines: 0, beamBrightness: 0)), canvas: canvas)
    page.setFocus("submit")
    #expect(page.beamStart == nil && page.finish.phosphor.lines == 0 && page.finish.phosphor.glow == 0)
    page.setFocus("query")
    _ = try render()
    key(kVK_ANSI_I, .command)
    #expect(page.focus == "find")
    key(kVK_Tab, .shift)
    #expect(page.focus == "reader" && page.inspector != nil)
    _ = try render()
    key(kVK_Tab)
    #expect(page.focus == "find")
    _ = try render()
    key(kVK_Tab, .shift)
    #expect(page.focus == "reader" && !page.local.isEditing)
    key(kVK_Tab, .shift)
    #expect(page.focus == firstID)
    checkCycle(["find", "previous", "next", "inspect-0", "quote"])
    key(kVK_ANSI_I, .command)
    _ = try render()
    key(kVK_ANSI_K, .command)
    #expect(page.focus == "project")
    key(kVK_Tab)
    #expect(page.focus == firstID)
    key(kVK_Tab, .shift)
    #expect(page.focus == "project")
    key(kVK_RightArrow)
    key(kVK_Return)
    let menu = try render()
    let role = try #require(menu.hitRegions.first { $0.id == "option-1" })
    #expect(menu.hitTest(pointPt: role.screenCenterPt)?.id == role.id)
    key(kVK_DownArrow)
    key(kVK_Escape)
    #expect(model.request.role == .any)
    #expect(page.focus == "role")
    key(kVK_RightArrow)
    key(kVK_Return)
    _ = try render()
    key(kVK_Tab)
    #expect(page.focus == firstID)
    _ = try render()
    key(kVK_Tab, .shift)
    #expect(page.focus == "period")
    key(kVK_LeftArrow)
    key(kVK_Return)
    key(kVK_DownArrow)
    key(kVK_Return)
    #expect(model.request.role == .user)
    key(kVK_RightArrow)
    key(kVK_Return)
    key(kVK_End)
    key(kVK_Return)
    #expect(model.days == 365)
    key(kVK_RightArrow)
    key(kVK_Return)
    #expect(!model.request.hasFilters)
    #expect(page.focus == "project")
    key(kVK_LeftArrow)
    key(kVK_Return)
    #expect(model.request.mode == .hybrid)
    page.handleAction(id: "exact", pointPt: .zero, modifiers: [], clickCount: 1)
    key(kVK_ANSI_F, .command)
    _ = try render()
    let point = CGPoint(x: 120, y: 240)
    canvas.processScrollEvent(deltaX: 0, deltaY: 10, locationPt: point, isPrecise: true, phase: .began, momentumPhase: [])
    canvas.processScrollEvent(deltaX: 0, deltaY: 80, locationPt: point, isPrecise: true, phase: .changed, momentumPhase: [])
    canvas.processScrollEvent(deltaX: 0, deltaY: 0, locationPt: point, isPrecise: true, phase: .ended, momentumPhase: [])
    #expect(page.results.offset > 0)
    #expect(page.reader.offset == 0)
    key(kVK_Tab)
    #expect(page.focus == "submit")
    key(kVK_Tab, .shift)
    #expect(page.focus == "query")
    key(kVK_Return)
    for _ in 0..<9 { key(kVK_DownArrow) }
    try await waitForSearch(model)
    let moved = try render()
    #expect(model.selected?.title == "Архив 7")
    #expect(moved.hitRegions.contains { $0.id == page.focus && $0.isSelected })
    #expect(page.results.offset > 0)
    let selectedRow = page.focus
    key(kVK_Tab)
    #expect(page.focus == "reader")
    key(kVK_Tab, .shift)
    #expect(page.focus == selectedRow)
    key(kVK_Return)
    key(kVK_PageDown)
    #expect(page.reader.offset > 0)
    _ = try render()
    let originalPosition = try #require(page.book.current)
    key(kVK_ANSI_G)
    _ = try render()
    #expect(page.reader.offset == 0)
    key(kVK_ANSI_J)
    #expect(page.reader.offset > 0)
    key(kVK_ANSI_K)
    #expect(page.reader.offset == 0)
    key(kVK_Space)
    _ = try render()
    let originalOffset = page.reader.offset
    page.book.rows.removeAll()
    _ = try render()
    #expect(abs(page.reader.offset - originalOffset) <= 1)
    let body = try #require(page.frame.message?.content)
    let selection = page.book.selection
    selection.anchor = TextSelectionAnchor(blockIndex: 0, utf16Offset: 0)
    selection.head = TextSelectionAnchor(blockIndex: 0, utf16Offset: body.utf16.count)
    #expect(page.selectedContent() == body)
    let boundary = try #require(page.book.bases.dropFirst().first)
    let source = body as NSString
    let left = source.rangeOfComposedCharacterSequence(at: boundary - 5).location
    let right = NSMaxRange(source.rangeOfComposedCharacterSequence(at: boundary + 6))
    selection.anchor = TextSelectionAnchor(blockIndex: 0, utf16Offset: right)
    selection.head = TextSelectionAnchor(blockIndex: 0, utf16Offset: left)
    #expect(page.selectedContent() == source.substring(with: NSRange(location: left, length: right - left)))
    #expect(page.book.rows.count < (page.frame.plan?.blocks.count ?? 0))
    key(kVK_ANSI_F, [.command, .shift])
    let inspectorScene = try render()
    #expect(inspectorScene.hitRegions.contains { $0.id == "find" })
    #expect(page.focus == "find")
    canvas.insertText("прокрутка", replacementRange: NSRange(location: NSNotFound, length: 0))
    await page.localTask?.value
    #expect(page.inspector?.count == 220)
    key(kVK_ANSI_G, .command)
    #expect(page.inspector?.cursor == 1)
    key(kVK_ANSI_G, [.command, .shift])
    #expect(page.inspector?.cursor == 0)
    #expect(model.request.query.isEmpty)
    key(kVK_UpArrow)
    let lastMatch = try render()
    #expect(lastMatch.hitRegions.contains { $0.id == "inspect-219" })
    #expect(page.previews.rows.count < 20)
    #expect(page.inspection.offset > 0)
    // Manual scrolling leaves the search cursor on the last hit. A resize
    // preserves the viewport instead of revealing the cursor again.
    page.inspection.offset = page.previews.layout.topY(for: 100) + 4
    _ = try render()
    let beforeResize = page.previews.layout.index(atY: page.inspection.offset)
    let oldSize = canvas.frame.size
    for width: CGFloat in [1200, 940, 1140, oldSize.width] {
        canvas.setFrameSize(CGSize(width: width, height: oldSize.height))
        _ = try render()
        #expect(page.previews.layout.index(atY: page.inspection.offset) == beforeResize)
        #expect(abs(page.inspection.offset - page.previews.layout.topY(for: beforeResize) - 4) <= 1)
        #expect(page.inspector?.cursor == 219)
    }
    page.revealInspector = true
    _ = try render()
    key(kVK_Return)
    _ = try render()
    #expect(page.reader.offset > originalOffset)
    #expect(page.focus == "reader")
    key(kVK_Escape)
    _ = try render()
    #expect(page.inspector == nil)
    #expect(page.previews.rows.isEmpty)
    #expect(page.focus == "reader")
    #expect(page.book.current?.messageID == originalPosition.messageID)
    let saved = try #require(page.book.current)
    key(kVK_ANSI_RightBracket)
    _ = try render()
    try await waitForSearch(model)
    _ = try render()
    #expect(page.focus == "reader" && page.book.current?.messageID != saved.messageID)
    key(kVK_ANSI_LeftBracket)
    try await waitForSearch(model)
    _ = try render()
    #expect(page.focus == "reader" && page.book.current?.messageID == saved.messageID)
    #expect(page.book.current?.utf16 == saved.utf16)
    key(kVK_ANSI_F, .command)
    #expect(page.field.isEditing)
    let range = NSRange(location: NSNotFound, length: 0)
    page.field.setMarkedText("文", selectedRange: NSRange(location: 1, length: 0), replacementRange: range)
    #expect(model.request.query.isEmpty)
    page.field.unmarkText()
    _ = page.step(dt: 0.016, viewportPt: canvas.bounds.size, now: 0)
    #expect(model.request.query == "文")
    key(kVK_Escape)
    #expect(model.request.query.isEmpty)
    let last = try #require(model.hits.last)
    model.select(last)
    let loading = try render()
    #expect(loading.hitRegions.contains { $0.label == "ЧТЕНИЕ…" })
    try await waitForSearch(model)
    let empty = try render()
    #expect(empty.hitRegions.contains { $0.label == last.title && $0.value == "В ДИАЛОГЕ НЕТ СООБЩЕНИЙ" })
    #expect(!empty.hitRegions.contains { $0.id == "reader" })
    page.setFocus(SearchPage.rowID(last))
    key(kVK_Return)
    #expect(page.focus == SearchPage.rowID(last))
    key(kVK_ANSI_F, .command)
    canvas.insertText("Векторный дисплей", replacementRange: range)
    #expect(model.request.query == "Векторный дисплей")
    #expect(SearchFrame(model).hits.isEmpty)
    let pending = try render()
    #expect(!pending.hitRegions.contains { $0.id == "reader" || $0.id.hasPrefix("hit-") })
    #expect(page.activityStart == nil)

    model.request.project = "Терминал"
    key(kVK_ANSI_0, .command)
    #expect(!model.request.hasFilters && model.request.query == "Векторный дисплей")
    #expect(page.focus == "project")
    var opened = 0, reloaded = 0
    page.choose = { opened += 1 }
    page.reload = { reloaded += 1 }
    model.request.mode = .semantic
    var failed = SearchFrame(model)
    failed.notice = .failure(SearchError.index.localizedDescription, archive: false, exactFallback: true)
    page.update(failed, canvas: canvas)
    page.setFocus("period")
    let recovery = try canvas.captureHeadlessSnapshot(scaleOverride: 1).scene
    canvas.installSceneForTesting(recovery)
    let ids = ["notice-exact", "notice-retry", "notice-open"]
    for id in ids {
        let control = try #require(recovery.hitRegions.first { $0.id == id })
        #expect(recovery.hitTest(pointPt: control.screenCenterPt)?.id == id)
        key(kVK_Tab)
        #expect(page.focus == id)
    }
    key(kVK_Return)
    #expect(opened == 1)
    page.setFocus("notice-retry")
    key(kVK_Space)
    #expect(reloaded == 1)
    page.setFocus("notice-exact")
    key(kVK_Return)
    #expect(model.request.mode == .exact && model.request.query == "Векторный дисплей")
    #expect(page.focus == "query")
    page.setFocus("notice-open")
    _ = try render()
    #expect(page.focus == "query")
    page.handleAction(id: "notice-open", pointPt: .zero, modifiers: [], clickCount: 1)
    #expect(opened == 1)
    #expect(SearchNotice.choose.actions == [.open])
    #expect(SearchNotice.failure("", archive: true, exactFallback: false).actions == [.retry, .open])
}

/// Opt in with a synthetic archive generated by Docs/demo.py and a local CloudSearchMCP.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["BUNKER_DEMO_DIALOGS"] != nil))
func metalSearchOpensDemoMatch() async throws {
    let env = ProcessInfo.processInfo.environment
    let folder = URL(filePath: try #require(env["BUNKER_DEMO_DIALOGS"]))
    let model = ArchiveModel()
    model.open(folder)
    try await waitForSearch(model)
    let canvas = try ZeroKitCanvasView(frame: CGRect(x: 0, y: 0, width: 1140, height: 764))
    let page = SearchPage(model: model)
    canvas.controller = page
    page.update(SearchFrame(model), canvas: canvas)
    func capture(_ name: String) throws {
        guard let output = env["BUNKER_DEMO_PNG"] else { return }
        page.beamStart = nil
        let image = try canvas.captureHeadlessSnapshot(scaleOverride: 2, timeOverride: 0).image
        #expect(image.width == 2280 && image.height == 1528)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: URL(filePath: output + "." + name + ".png"))
    }
    try capture("recent")
    var syncing = SearchFrame(model)
    syncing.syncing = true
    syncing.syncStatus = .init(title: "КАТАЛОГ CHATGPT  ЗАГРУЗКА…")
    page.update(syncing, canvas: canvas)
    #expect(page.syncOrbitStart == nil)
    try await Task.sleep(for: .seconds(ActivityBeam.period + 0.15))
    let orbitStart = try #require(page.syncOrbitStart)
    try capture("catalog")
    syncing.syncStatus = .init(title: "КАТАЛОГ CHATGPT  НАЙДЕНО  20")
    page.update(syncing, canvas: canvas)
    #expect(page.syncOrbitStart == orbitStart)
    var report = ArchiveSync.Report()
    syncing.syncStatus = report.consume(#"sync-v1 {"phase":"download","saved":12,"failed":0,"total":20}"#)
    page.update(syncing, canvas: canvas)
    #expect(page.syncOrbitStart == nil)
    try capture("sync")
    _ = report.consume(#"sync-v1 {"phase":"index","updated":12,"reused":1136,"total":1148}"#)
    _ = report.consume(#"sync-v1 {"phase":"done"}"#)
    syncing.syncing = false
    syncing.syncStatus = report.result(exit: 0)
    page.update(syncing, canvas: canvas)
    try capture("sync-summary")
    page.update(SearchFrame(model, effects: .init(lens: 1)), canvas: canvas)
    try capture("lens")
    page.update(SearchFrame(model), canvas: canvas)
    let initial = try canvas.captureHeadlessSnapshot(scaleOverride: 1)
    canvas.installSceneForTesting(initial.scene)
    canvas.insertText("послесвечение", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(model.request.query == "послесвечение")
    page.submit()
    try await waitForSearch(model)
    page.update(SearchFrame(model), canvas: canvas)
    let hit = try #require(model.selected)
    #expect(page.focus == SearchPage.rowID(hit))
    let results = try canvas.captureHeadlessSnapshot(scaleOverride: 1).scene
    canvas.installSceneForTesting(results)
    #expect(page.tab(backward: false))
    #expect(page.focus == "reader")
    #expect(page.tab(backward: true))
    #expect(page.focus == SearchPage.rowID(hit))
    let signal = try #require(results.hitRegions.first { $0.label == "Сигнал входящего письма" })
    canvas.performAccessibilityPress(regionID: signal.id, centerPt: signal.screenCenterPt)
    try await waitForSearch(model)
    page.update(SearchFrame(model), canvas: canvas)
    page.setFocus("reader")
    try capture("next")
    let row = try #require(results.hitRegions.first { $0.label == "Прокрутка журнала" })
    canvas.performAccessibilityPress(regionID: row.id, centerPt: row.screenCenterPt)
    try await waitForSearch(model)
    page.update(SearchFrame(model), canvas: canvas)
    #expect(page.frame.number > 1)
    #expect(page.frame.selected?.title == "Прокрутка журнала")
    page.toggleInspector()
    #expect(page.inspector?.cursor == page.frame.number - 1)
    let snapshot = try canvas.captureHeadlessSnapshot(scaleOverride: 1)
    #expect(snapshot.scene.hitRegions.contains { $0.id == "reader" })
    #expect(page.book.message == page.inspector?.cursor)
    #expect(page.frame.message?.content.localizedStandardContains("послесвечение") == true)
    if let output = env["BUNKER_DEMO_PNG"] {
        let bitmap = NSBitmapImageRep(cgImage: snapshot.image)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(filePath: output))
    }
    page.local.syncExternalText("инерция", force: true)
    page.searchInside("инерция")
    await page.localTask?.value
    let match = try #require(page.inspector?.visit())
    #expect(match.message == 6)
    page.visit(match)
    page.setFocus("find")
    try capture("inspector")
    page.setFocus("reader")
    page.toggleDisplay(help: true)
    try capture("keys")
    page.toggleDisplay()
    #expect(page.focus == "reader")
    page.setFocus("find")
    let matchScene = try canvas.captureHeadlessSnapshot(scaleOverride: 1).scene
    #expect(page.previews.rows[0]?.height == 77)
    #expect(page.previews.rows[1]?.height == 113)
    #expect(page.previews.layout.totalHeight == 190)
    for id in ["clear-query", "clear-find", "origin", "earlier", "later", "following"] {
        let button = try #require(matchScene.hitRegions.first { $0.id == id })
        #expect(matchScene.hitTest(pointPt: button.screenCenterPt)?.id == id)
    }
    #expect(page.book.visitedMessage == 6)
    let lines = page.book.selection.lines
    let from = try #require(lines.first { $0.blockIndex == 6 })
    let to = try #require(lines.first { $0.blockIndex == 7 })
    let start = CGPoint(x: from.rectPt.minX, y: from.rectPt.midY)
    let end = CGPoint(x: to.rectPt.minX + 82, y: to.rectPt.midY)
    #expect(page.handlePointerDown(pointPt: start, clickCount: 1, modifiers: []))
    page.handlePointerDrag(pointPt: end)
    page.handlePointerUp(pointPt: end)
    let selectedText = page.selectedContent()
    let original = try #require(page.frame.transcript?.messages[6].content)
    #expect(selectedText.hasPrefix(original + "\nУбираем"))
    #expect(page.handlePointerDown(pointPt: end, clickCount: 1, modifiers: []))
    page.handlePointerDrag(pointPt: start)
    page.handlePointerUp(pointPt: start)
    #expect(page.selectedContent() == selectedText)
    page.setFocus("find")
    let following = KeyEvent(keyCode: UInt16(kVK_DownArrow), characters: "", charactersIgnoringModifiers: "",
                             modifiers: .option, isRepeat: false)
    #expect(page.handleKeyDown(following))
    #expect(page.inspector?.selection?.message == 7)
    #expect(page.book.visitedMessage == 7)
    page.moveReader("earlier")
    #expect(page.book.visitedMessage == 6)
    page.moveReader("origin")
    #expect(page.book.visitedMessage == nil && page.book.fragment == nil)
    page.handleAction(id: "clear-find", pointPt: .zero, modifiers: [], clickCount: 1)
    #expect(page.local.text.isEmpty && page.inspector?.term.isEmpty == true)
    #expect(model.request.query == "послесвечение")
    page.toggleDisplay()
    let panel = try canvas.captureHeadlessSnapshot(scaleOverride: 1)
    #expect(panel.scene.hitRegions.contains { $0.id == "lens" })
    page.update(SearchFrame(model, effects: .init(lens: 1)), canvas: canvas)
    try capture("lens-settings")
    page.update(SearchFrame(model), canvas: canvas)
    #expect(panel.scene.hitRegions.contains { $0.id == "glow" && $0.isFocused })
    if let output = env["BUNKER_DEMO_PNG"] {
        let bitmap = NSBitmapImageRep(cgImage: panel.image)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(filePath: output + ".display.png"))
    }
    page.toggleDisplay()
    page.handleAction(id: "project", pointPt: .zero, modifiers: [], clickCount: 1)
    let projectMenu = try canvas.captureHeadlessSnapshot(scaleOverride: 1)
    canvas.installSceneForTesting(projectMenu.scene)
    if let output = env["BUNKER_DEMO_PNG"] {
        let bitmap = NSBitmapImageRep(cgImage: projectMenu.image)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(filePath: output + ".filters.png"))
    }
    canvas.insertText("термин", replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(page.filters.picker.matches.count == 1)
    #expect(model.request.query == "послесвечение")
    let filtered = try canvas.captureHeadlessSnapshot(scaleOverride: 1).scene
    let option = try #require(filtered.hitRegions.first { $0.id.hasPrefix("option-") })
    #expect(option.label == "Терминал")
    page.handleAction(id: option.id, pointPt: option.screenCenterPt, modifiers: [], clickCount: 1)
    #expect(model.request.project == "Терминал")
    #expect(page.filters.kind == nil)
    #expect(page.focus == "project")
    model.request.project = "Экспедиция"
    model.search()
    for _ in 0..<300 where model.searching { try await Task.sleep(for: .milliseconds(20)) }
    try #require(!model.searching && model.error == nil && model.hits.isEmpty)
    page.update(SearchFrame(model), canvas: canvas)
    try capture("empty")
    let noResults = try canvas.captureHeadlessSnapshot(scaleOverride: 1).scene
    #expect(noResults.hitRegions.contains { $0.label == "ДИАЛОГИ НЕ НАЙДЕНЫ" })
    #expect(!noResults.hitRegions.contains { $0.id == "reader" || $0.id == "inspect" })

    // Deterministic offline fixture. Never depend on the user's vector index.
    model.request.project = nil
    model.request.mode = .semantic
    var unavailable = SearchFrame(model)
    unavailable.notice = .failure(SearchError.index.localizedDescription, archive: false, exactFallback: true)
    page.update(unavailable, canvas: canvas)
    page.setFocus("semantic")
    try capture("index")
}

@Test
func readerFindsPhraseAcrossSoftBreaks() {
    let prefix = "🌐  Векторный дисплей\n\n"
    let wrapped = ["🌐", "Векторный", "дисплей", "", "Векторный дис", "плей"].map { WrappedLine(text: $0) }
    let matches = ReaderMatches(text: prefix + "Векторный дисплей", term: "векторный дисплей",
                                offset: prefix.count, wrapped: wrapped)
    #expect(Array(matches.lines) == [1, 2, 4, 5])
    #expect(matches.anchor == 4)
}

@Test @MainActor
func archiveRendererAndLensDefaults() {
    #expect(ArchivePage.usesMetal(arguments: [], canvas: false))
    #expect(!ArchivePage.usesMetal(arguments: ["--swiftui"], canvas: false))
    #expect(!ArchivePage.usesMetal(arguments: ["--metal-search"], canvas: true))
    #expect(DisplayEffects().lens == 0)
    #expect(DisplayEffects(lens: 2).resolved(reduceMotion: false, highContrast: false).lens == 1)
    #expect(DisplayEffects(lens: 1).resolved(reduceMotion: false, highContrast: true).lens == 0)
}

@MainActor
@Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
func crtCurvesRailEndsAndRestoresFlatImage() throws {
    let model = ArchiveModel()
    let canvas = try ZeroKitCanvasView(frame: CGRect(x: 0, y: 0, width: 890, height: 550))
    let page = SearchPage(model: model)
    canvas.controller = page
    for scale: Float in [1, 2] {
        func rail(_ strength: Double) throws -> (edge: Int, center: Int) {
            page.update(SearchFrame(model, effects: .init(glow: 0, lines: 0, beamBrightness: 0, lens: strength)), canvas: canvas)
            let snapshot = try canvas.captureHeadlessSnapshot(scaleOverride: scale, timeOverride: 0)
            let bitmap = NSBitmapImageRep(cgImage: snapshot.image)
            let factor = Int(scale)
            func top(_ x: Int) throws -> Int {
                try #require((44 * factor ..< 56 * factor).first { y in
                    (bitmap.colorAt(x: x * factor, y: y)?.greenComponent ?? 0) > 0.45
                })
            }
            return try (top(30), top(445))
        }
        let flat = try rail(0)
        let half = try rail(0.5)
        let curved = try rail(1)
        #expect(half.edge > flat.edge && half.edge < curved.edge)
        let sample = page.finish.lens.scenePoint(CGPoint(x: 30, y: CGFloat(curved.edge) / CGFloat(scale)), size: canvas.bounds.size)
        #expect(abs(sample.y * CGFloat(scale) - CGFloat(flat.edge)) <= 1)
        #expect(curved.edge >= flat.edge + 2 * Int(scale))
        #expect(curved.center == flat.center)
        let reset = try rail(0)
        #expect(reset.edge == flat.edge)
    }
}

@Test
func controlFontTuningScalesWithResolvedFace() {
    let profile = ControlFont(role: .monoMedium, baselineShiftEm: 0.05)
    for name in ["Menlo", "Helvetica"] {
        for size: CGFloat in [12, 20] {
            let font = CTFontCreateWithName(name as CFString, size, nil)
            let y = profile.baseline(center: 30, font: font)
            #expect(abs(y - 30 - CTFontGetCapHeight(font) / 2 - size * 0.05) < 0.001)
        }
    }
}

@MainActor
@Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
func displayButtonsCenterCapitalLetters() throws {
    let model = ArchiveModel()
    let canvas = try ZeroKitCanvasView(frame: CGRect(x: 0, y: 0, width: 890, height: 550))
    let page = SearchPage(model: model)
    canvas.controller = page
    page.update(SearchFrame(model, effects: .init(glow: 0, lines: 0, beamBrightness: 0)), canvas: canvas)
    page.toggleDisplay()
    for scale: Float in [1, 2] {
        let snapshot = try canvas.captureHeadlessSnapshot(scaleOverride: scale, timeOverride: 0)
        let image = NSBitmapImageRep(cgImage: snapshot.image)
        let factor = Int(scale)
        for id in ["defaults", "done", "lines", "lens"] {
            let region = try #require(snapshot.scene.hitRegions.first { $0.id == id })
            let box = region.rectPt
            let top = Int(box.minY) * factor
            let end = Int(box.maxY) * factor
            let x = Int(box.minX) * factor
            // Exclude the border and the adjustment bar. Check actual glyph coverage.
            let rows = ((top + 4 * factor)..<(end - 4 * factor)).filter { y in
                ((x + 8 * factor)..<(x + 122 * factor)).contains { col in
                    (image.colorAt(x: col, y: y)?.greenComponent ?? 0) > 0.45
                }
            }
            let first = try #require(rows.first)
            let last = try #require(rows.last)
            let difference = (first - top) - (end - last - 1)
            #expect(abs(difference) <= 1, "\(id) at \(factor)×")
        }
    }
}

@Test @MainActor
func crtMapsMouseBeforeZeroKitHitTesting() throws {
    let size = CGSize(width: 1140, height: 764)
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let canvas = try ZeroKitCanvasView(frame: CGRect(origin: .zero, size: size))
    window.contentView?.addSubview(canvas)
    let model = ArchiveModel()
    let page = SearchPage(model: model)
    canvas.controller = page
    page.update(SearchFrame(model, effects: .init(lens: 1)), canvas: canvas)
    let scene = try canvas.captureHeadlessSnapshot(scaleOverride: 2, timeOverride: 0).scene
    let button = try #require(scene.hitRegions.first { $0.id == "reload" })
    let point = CGPoint(x: button.rectPt.minX - 4, y: button.rectPt.midY)
    #expect(scene.hitTest(pointPt: point)?.id != "reload")
    let x = 2 * point.x / size.width - 1
    let y = 2 * point.y / size.height - 1
    let debug20 = CGFloat(0.04 * 0.2)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved] {
        let event = try #require(NSEvent.mouseEvent(with: type, location: canvas.convert(point, to: nil),
            modifierFlags: .shift, timestamp: 1, windowNumber: window.windowNumber, context: nil,
            eventNumber: 1, clickCount: 2, pressure: 0))
        let mapped = page.finish.lens.mappedEvent(event, canvas: canvas)
        let result = canvas.convert(mapped.locationInWindow, from: nil)
        #expect(abs(result.x - point.x - debug20 * size.width * x * y * y) < 0.01)
        #expect(abs(result.y - point.y - debug20 * size.height * y * x * x) < 0.01)
        #expect(scene.hitTest(pointPt: result)?.id == "reload")
        #expect(mapped.modifierFlags.contains(.shift))
        #expect(mapped.type == type)
        if type == .leftMouseDown { #expect(mapped.clickCount == 2) }
    }
    page.update(SearchFrame(model), canvas: canvas)
    #expect(page.finish.lens.scenePoint(point, size: size) == point)
}

@MainActor @Test func beamKeepsStrokeTintAcrossBrightnessLevels() {
    for tint in [SIMD4<Float>(0.4, 0.79, 0.65, 1), SIMD4<Float>(1, 0.84, 0.5, 1)] {
        let head = MetalBeam.ink(tint, distance: 0, brightness: 1)
        let dim = MetalBeam.ink(tint, distance: 0, brightness: 0.25)
        #expect(dim == SIMD4(head.x, head.y, head.z, 0.25))
        #expect((head.x > head.y) == (tint.x > tint.y))
        #expect(head.y > head.z)
        let tail = MetalBeam.ink(tint, distance: 0.75, brightness: 1)
        #expect(tail.w == 0.25 && tail.z < head.z)
    }
}

@MainActor
@Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
func displayScaleUsesRenderedOriginAndRefreshesDisabledRows() throws {
    let model = ArchiveModel()
    let canvas = try ZeroKitCanvasView(frame: CGRect(x: 0, y: 0, width: 891, height: 551))
    let page = SearchPage(model: model)
    canvas.controller = page
    page.update(SearchFrame(model, effects: .init(beamBrightness: 0)), canvas: canvas)
    page.toggleDisplay()
    var value: Double?
    page.saveEffect = { key, v in if key == "display.glow" { value = v as? Double } }
    for scale: Float in [1, 2] {
        let snapshot = try canvas.captureHeadlessSnapshot(scaleOverride: scale)
        let rows = snapshot.scene.hitRegions.filter { SearchPage.controls.contains($0.id) }
        #expect(rows.map(\.id) == SearchPage.controls)
        let glow = try #require(rows.first)
        let start = glow.rectPt.minX + 152
        for (offset, expected) in [(0.0, 0.0), (4.75, 0.0), (5, 0.05), (100, 0.5), (200, 1)] {
            let point = CGPoint(x: start + offset, y: glow.rectPt.midY)
            #expect(snapshot.scene.hitTest(pointPt: point)?.id == "glow")
            value = nil
            page.handleAction(id: "glow", pointPt: point, modifiers: [], clickCount: 1)
            #expect(value == expected)
        }
    }
    page.update(SearchFrame(model, reduceMotion: true, highContrast: true), canvas: canvas)
    let scene = try canvas.captureHeadlessSnapshot().scene
    for id in ["lines", "lens", "beam"] {
        let row = try #require(scene.hitRegions.first { $0.id == id })
        #expect(!row.isEnabled && !row.isInteractive)
    }
}

@MainActor
@Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
func scaleLinesFollowTextSettingsAndLeaveEmptySegmentsSmooth() throws {
    let model = ArchiveModel()
    let canvas = try ZeroKitCanvasView(frame: CGRect(x: 0, y: 0, width: 1140, height: 764))
    let page = SearchPage(model: model)
    canvas.controller = page
    for panel in [false, true] {
        if panel { page.toggleDisplay() }
        for scale in [1, 2] {
            func sample(_ lines: Double, contrast: Bool = false) throws -> (lit: [CGFloat], empty: [CGFloat]) {
                var frame = SearchFrame(model, effects: .init(glow: 0, lines: lines, beamBrightness: 0.5),
                                        highContrast: contrast)
                frame.syncing = !panel
                if !panel { frame.syncStatus = .init(title: "SYNC", fraction: 0.5) }
                page.update(frame, canvas: canvas)
                page.beamStart = nil
                let shot = try canvas.captureHeadlessSnapshot(scaleOverride: Float(scale), timeOverride: 0)
                let image = NSBitmapImageRep(cgImage: shot.image)
                let x: Int, y: Int
                if panel {
                    let row = try #require(shot.scene.hitRegions.first { $0.id == "beam" })
                    x = Int(row.rectPt.minX) + 155
                    y = Int(row.rectPt.minY) + 15
                } else {
                    x = Int(canvas.bounds.width) - 330
                    y = Int(canvas.bounds.height) - 37
                }
                func column(_ point: Int) throws -> [CGFloat] {
                    try (0..<(10 * scale)).map { offset in
                        try #require(image.colorAt(x: point * scale, y: y * scale + offset)).greenComponent
                    }
                }
                return try (column(x), column(x + 150))
            }
            let off = try sample(0)
            let normal = try sample(0.7)
            let full = try sample(1)
            let accessible = try sample(1, contrast: true)
            #expect(Set(off.lit).count == 1)
            #expect(off.lit == accessible.lit)
            #expect(normal.empty == off.empty && full.empty == off.empty)
            #expect(normal.lit.min()! < off.lit.min()!)
            #expect(full.lit.min()! < normal.lit.min()!)
            #expect(full.lit.max() == off.lit.max())
        }
    }
}

@MainActor
@Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
func searchPanelsKeepStatusActionsAndModalTargetsAtBothScales() throws {
    let model = ArchiveModel()
    let size = CGSize(width: 901, height: 565)
    let canvas = try ZeroKitCanvasView(frame: CGRect(origin: .zero, size: size))
    let page = SearchPage(model: model)
    canvas.controller = page
    var frame = SearchFrame(model, reduceMotion: true)
    frame.notice = .failure("TEST", archive: false, exactFallback: true)
    frame.syncing = true
    frame.syncStatus = .init(title: "PROGRESS", fraction: 0.549)
    page.update(frame, canvas: canvas)
    page.setFocus("notice-retry")
    for scale: Float in [1, 2] {
        let scene = try canvas.captureHeadlessSnapshot(scaleOverride: scale).scene
        let status = try #require(scene.hitRegions.first { $0.id == "sync-status" })
        #expect(status.rectPt == CGRect(x: 152, y: 523, width: 626, height: 20))
        #expect(status.label == "PROGRESS" && status.role == .staticText)
        let help = try #require(scene.hitRegions.first { $0.id == "help" })
        #expect(help.rectPt == CGRect(x: 790, y: 518, width: 96, height: 30))
        let controls = scene.hitRegions.filter { $0.id.hasPrefix("notice-") }
        #expect(controls.map(\.id) == ["notice-exact", "notice-retry", "notice-open"])
        #expect(controls.filter(\.isFocused).map(\.id) == ["notice-retry"])
        for button in controls {
            #expect(scene.hitTest(pointPt: button.screenCenterPt)?.id == button.id)
        }
        page.toggleDisplay(help: true)
        let modal = try canvas.captureHeadlessSnapshot(scaleOverride: scale).scene
        let done = try #require(modal.hitRegions.first { $0.id == "done" })
        #expect(done.rectPt == CGRect(x: 729, y: 26, width: 130, height: 40))
        #expect(done.isFocused && done.label == "Закрыть")
        #expect(modal.hitTest(pointPt: done.screenCenterPt)?.id == done.id)
        #expect(modal.hitRegions.filter { $0.id.hasPrefix("guide-") }.count == KeyboardGuide.left.count + KeyboardGuide.right.count)
        page.toggleDisplay()
        #expect(page.focus == "notice-retry")
    }
}

@MainActor
@Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
func syncDelayKeepsOneOrbitAndStopsAtFirstDeterminateFrame() async throws {
    let model = ArchiveModel()
    let size = CGSize(width: 900, height: 564)
    let canvas = try ZeroKitCanvasView(frame: CGRect(origin: .zero, size: size))
    let page = SearchPage(model: model)
    canvas.controller = page
    var frame = SearchFrame(model, reduceMotion: true)
    frame.syncing = true
    frame.syncStatus = .init(title: "START")
    page.update(frame, canvas: canvas)
    #expect(page.syncOrbitStart == nil)
    try await Task.sleep(for: .seconds(ActivityBeam.period + 0.2))
    let start = try #require(page.syncOrbitStart)
    frame.syncStatus = .init(title: "NEXT")
    page.update(frame, canvas: canvas)
    #expect(page.syncOrbitStart == start)
    let scene = try canvas.captureHeadlessSnapshot(scaleOverride: 2).scene
    #expect(scene.hitRegions.contains { $0.id == "sync-status" && $0.label == "NEXT" })
    #expect(!page.step(dt: 0.016, viewportPt: size, now: 0))
    frame.syncStatus = .init(title: "DONE", fraction: 1)
    page.update(frame, canvas: canvas)
    #expect(page.syncOrbitStart == nil)
    #expect(!page.step(dt: 0.016, viewportPt: size, now: 0))
}

@MainActor
@Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
func tenThousandMessagesKeepSourceAnchorsAcrossReflowAndJumps() throws {
    let id = UUID()
    let messages = (0..<10_000).map { index in
        let line = "Строка \(index) 👨‍👩‍👧‍👦 и е\u{301}.\n"
        let text = index == 8_000 ? String(repeating: String(line.dropLast()), count: 180) : line
        return ["messageId": String(index), "role": "user", "content": text]
    }
    let decoder = JSONDecoder()
    let record: [String: Any] = ["conversationId": id.uuidString, "title": "Synthetic", "messages": messages]
    let transcript = try decoder.decode(Transcript.self, from: JSONSerialization.data(withJSONObject: record))
    let hit = try decoder.decode(Hit.self, from: Data(#"{"conversationId":"\#(id)","title":"Synthetic"}"#.utf8))
    let plan = ReadingPlan(transcript, hit: hit, term: "")
    let atlas = GlyphAtlas(device: try #require(MTLCreateSystemDefaultDevice()))
    let book = MetalTranscript()
    var axis = ScrollAxisState()
    let first = try #require(book.blockIndex(for: 8_000, utf16: 0, in: plan))
    #expect(plan.blocks[first].first)
    let cut = book.bases[first + 1]
    #expect(cut > 0)
    #expect(book.blockIndex(for: 8_000, utf16: cut, in: plan) == first + 1)
    let source = cut + 311
    book.pending = .init(messageID: "8000", utf16: source, inset: 3)
    book.selection.anchor = TextSelectionAnchor(blockIndex: 8_000, utf16Offset: cut - 2)
    book.selection.head = TextSelectionAnchor(blockIndex: 8_000, utf16Offset: cut + 2)

    func render(_ width: CGFloat, _ height: Float) {
        let before = book.measurements
        let visible = book.prepare(plan: plan, transcript: transcript, width: width, height: height,
                                   term: "", atlas: atlas, axis: &axis)
        #expect(visible.allSatisfy { book.rows[$0] != nil })
        #expect(visible.count < 32)
        #expect(book.measurements - before < 40)
        #expect(book.rows.count <= 64)
        #expect(axis.viewportExtent == height)
    }
    for width: CGFloat in [380, 740, 305, 525, 380] {
        render(width, 430)
        #expect(book.current?.messageID == "8000")
        #expect(book.current?.utf16 == source)
        #expect(abs((book.current?.inset ?? 100) - 3) <= 1)
        let offset = axis.offset
        let measured = book.measurements
        render(width, 430)
        #expect(book.measurements == measured)
        #expect(abs(axis.offset - offset) <= 1)
    }
    let saved = try #require(book.current)
    for destination in stride(from: 0, to: 9_999, by: 500) {
        book.pending = .init(messageID: String(destination), utf16: 0, inset: -MetalTranscript.headerHeight,
                             messageIndex: destination)
        render(380, 290)
        #expect(book.current?.messageID == String(destination))
    }
    book.pending = saved
    render(380, 430)
    #expect(book.current?.messageID == saved.messageID && book.current?.utf16 == saved.utf16)
    #expect(abs((book.current?.inset ?? 100) - saved.inset) <= 1)
    #expect(book.selection.anchor?.utf16Offset == cut - 2)
    #expect(book.selection.head?.utf16Offset == cut + 2)
}
