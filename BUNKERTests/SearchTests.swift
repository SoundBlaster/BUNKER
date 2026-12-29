import DialogSearch
import SiloComponents
import SwiftUI
import Testing
@testable import BUNKER

@MainActor
@Test func periodIncludesTodayAndResetsWithOtherFilters() throws {
    let model = ArchiveModel()
    let now = try Date("2026-01-03T00:01:00Z", strategy: .iso8601)
    model.request.query = "Дисплей"
    model.request.mode = .hybrid
    model.request.project = "Пример"
    model.request.role = .user
    model.setPeriod(7, now: now)
    #expect(model.request.since == "2025-12-28")
    #expect(model.days == 7)
    model.resetFilters()
    #expect(!model.request.hasFilters)
    #expect(model.days == 0)
    #expect(model.request.query == "Дисплей")
    #expect(model.request.mode == .hybrid)
}

@MainActor
@Test func highlightedRangesPreserveOriginalText() {
    let input = "Ёж, 🚀 и ёж"
    let output = MarkedText.mark(input, term: "ЁЖ")
    let highlighted = output.runs.filter { $0.foregroundColor == Panel.amber }
    #expect(highlighted.count == 2)
    #expect(String(output.characters) == input)
    #expect(MarkedText.mark(input, term: "") == AttributedString(input))
}

@Test func terminalButtonsKeepTheirTargetAndUseMonospacedCaptions() throws {
    let size = CGSize(width: 96, height: 30)
    for filled in [true, false] {
        let layout = SiloLayout(size: size) {
            TerminalButton(title: "По смыслу", id: "semantic", label: "По смыслу, выбран",
                           filled: filled, size: 13)
        }
        #expect(layout.targets.count == 1)
        let target = try #require(layout.targets.first)
        #expect(target.id == "semantic")
        #expect(target.label == "По смыслу, выбран")
        #expect(target.frame == CGRect(origin: .zero, size: size))
        let caption = try #require(layout.scene.elements.last)
        #expect(caption.typography == .terminal)
        #expect(caption.ink == (filled ? .background : .phosphor))
        guard case let .text(value, _, _, _) = caption.primitive else {
            Issue.record("Expected a text caption")
            return
        }
        #expect(value == "ПО СМЫСЛУ")
    }
}

@MainActor
@Test func retinaScanlinesRepeatAndLeaveReadingTextBrighter() throws {
    // Use a flat swatch to test the actual masks independently of font rasterization.
    func alpha(_ view: some View) throws -> [CGFloat] {
        let renderer = ImageRenderer(content: view.environment(\.displayScale, 2))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        return try (0..<image.height).map { y in
            try #require(bitmap.colorAt(x: 1, y: y)).alphaComponent
        }
    }

    let swatch = Color.white.frame(width: 4, height: 9)
    let caption = try alpha(swatch.terminalLabel(16))
    let message = try alpha(swatch.terminalContent(16, weight: .regular))
    let stripes = caption.indices.filter { caption[$0] < 0.9 }
    #expect(stripes.count == 6)
    #expect(zip(stripes, stripes.dropFirst()).allSatisfy { $1 - $0 == 3 })
    #expect(message.indices.filter { message[$0] < 0.9 } == stripes)
    #expect(stripes.allSatisfy { message[$0] > caption[$0] })
}

@Test func syncEventsRequireACompleteSuccessfulRun() {
    var report = ArchiveSync.Report()
    #expect(report.consume("Catalog: private") == nil)
    #expect(report.consume(#"sync-v1 {"phase":"download","saved":7,"failed":1,"total":10}"#)?.fraction == 0.8)
    #expect(report.consume(#"sync-v1 {"phase":"index"}"#)?.fraction == nil)
    #expect(report.consume(#"sync-v1 {"phase":"rag","fragments":390}"#)?.title.contains("390") == true)
    #expect(report.result(exit: 0).failed)
    _ = report.consume(#"sync-v1 {"phase":"done"}"#)
    #expect(report.result(exit: 1).failed)
    #expect(!report.result(exit: 0).failed)
    _ = report.consume(#"sync-v1 {"phase":"mismatch"}"#)
    #expect(report.result(exit: 1).title.contains("АРХИВ"))
    _ = report.consume(#"sync-v1 {"phase":"indexError"}"#)
    #expect(report.result(exit: 1).title.contains("ИНДЕКСА"))
}

@MainActor
@Test func syncRefreshesSelectedConversationOnce() async throws {
    let checkout = FileManager.default.temporaryDirectory.appending(path: "Mock checkout " + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: checkout) }
    let folder = checkout.appending(path: "account/dialogs")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let ids = [UUID(), UUID()]
    let items = ids.enumerated().map { ["id": $1.uuidString, "title": "Example \($0)"] }
    let catalog: [String: Any] = ["projects": [String: String](), "conversations": items]
    try JSONSerialization.data(withJSONObject: catalog).write(to: folder.deletingLastPathComponent().appending(path: "catalog.json"))
    for id in ids {
        let data: [String: Any] = ["conversation_id": id.uuidString, "title": "Example", "messages": []]
        try JSONSerialization.data(withJSONObject: data).write(to: folder.appending(path: id.uuidString + ".json"))
    }
    let makefile = """
    sync-ui:
    \t@test "$$CHATGPTDIALOGS_EXPECTED_FOLDER" -ef account/dialogs
    \t@echo ran >> calls
    \t@echo 'sync-v1 {"phase":"download","saved":1,"total":1,"failed":0}'
    \t@for i in 1 2 3 4 5 6 7 8 9 10; do test ! -e acknowledged || break; sleep 0.1; done
    \t@test -e acknowledged
    \t@echo 'sync-v1 {"phase":"done"}'
    """
    try makefile.write(to: checkout.appending(path: "Makefile"), atomically: true, encoding: .utf8)
    let model = ArchiveModel()
    model.open(folder)
    for _ in 0..<500 where model.loading { try await Task.sleep(for: .milliseconds(10)) }
    let last = try #require(model.hits.last)
    model.select(last)
    let before = model.readingID
    model.synchronize(checkout: checkout)
    model.synchronize(checkout: checkout)
    let ack = checkout.appending(path: "acknowledged")
    for _ in 0..<500 {
        if !model.syncing && !model.loading { break }
        if model.syncStatus?.fraction == 1 { try Data().write(to: ack) }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(model.syncStatus?.failed == false, "Status: \(model.syncStatus?.title ?? "missing")")
    #expect(!model.syncing)
    #expect(model.readingID != before)
    #expect(model.selected?.id == last.id)
    #expect(try String(contentsOf: checkout.appending(path: "calls"), encoding: .utf8) == "ran\n")
}

@Test func syncCountersSeparateTransfersFromIndexReuse() {
    var report = ArchiveSync.Report()
    #expect(report.consume(#"sync-v1 {"phase":"catalog","total":967}"#)?.fraction == nil)
    #expect(report.consume(#"sync-v1 {"phase":"compare","checked":50,"total":100}"#)?.fraction == 0.5)
    #expect(report.consume(#"sync-v1 {"phase":"download","saved":3,"failed":0,"total":7}"#)?.title.contains("3 / 7") == true)
    #expect(report.consume(#"sync-v1 {"phase":"index","updated":2,"reused":48,"total":100}"#)?.fraction == 0.5)
    #expect(report.consume(#"sync-v1 {"phase":"index","updated":2,"reused":99,"total":100}"#) == nil)
    _ = report.consume(#"sync-v1 {"phase":"index","updated":2,"reused":98,"total":100}"#)
    _ = report.consume(#"sync-v1 {"phase":"rag","fragments":12}"#)
    _ = report.consume(#"sync-v1 {"phase":"done"}"#)
    let title = report.result(exit: 0).title
    #expect(title == "СОХРАНЕНО ДИАЛОГОВ 3 · ИНДЕКС · 2 ОБНОВЛЕНО · 98 БЕЗ ИЗМЕНЕНИЙ")
}

@MainActor @Test func manualLockSurvivesRelaunchAndThrottlesAttempts() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var item: Data?
    let store = LockCredential(exists: { item != nil }, create: { item = $0 }, matches: { item == $0 })
    var lock = ArchiveLock(credential: store, defaults: defaults)
    let now = Date()
    func enter(_ text: String, after interval: Double = 0) {
        for digit in text { lock.input("key." + String(digit), now: now.addingTimeInterval(interval)) }
    }
    lock.lock()
    #expect(lock.phase == .setup)
    enter("01")
    lock.input("erase")
    #expect(lock.count == 1)
    lock.input("clearCode")
    enter("012345")
    #expect(lock.phase == .confirm)
    enter("000000")
    #expect(lock.phase == .setup && item == nil)
    lock.cancel()
    #expect(lock.phase == .open)
    lock.lock()
    enter("012345")
    enter("012345")
    lock.cancel()
    #expect(lock.phase == .locked && lock.count == 0)
    for _ in 0..<5 { enter("000000") }
    lock = ArchiveLock(credential: store, defaults: defaults)
    enter("012345")
    #expect(lock.phase == .locked)
    enter("012345", after: 31)
    #expect(lock.phase == .open)
    lock.lock()
    #expect(lock.phase == .locked)
}

@MainActor @Test func failedKeychainReadCannotUnlock() throws {
    struct Denied: Error {}
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = LockCredential(exists: { true }, create: { _ in throw Denied() }, matches: { _ in throw Denied() })
    let lock = ArchiveLock(credential: store, defaults: defaults)
    lock.lock()
    for _ in 0..<6 { lock.input("key.1") }
    lock.cancel()
    #expect(lock.phase == .locked && lock.error != nil)
}
