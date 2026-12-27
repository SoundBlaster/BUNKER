import Foundation
import Testing
@testable import DialogSearch

private func hit(id: UUID, message: String = "abc", index: Int = 0, offset: Int = 0) -> Hit {
    Hit(conversationId: id, title: "Sample", project: nil, role: "user", snippet: nil,
        messageIndex: index, messageId: message, offset: offset, updateTime: nil)
}

@Test func characterOffsetsIncludeExtendedGraphemes() throws {
    let id = UUID()
    let prefix = String(repeating: "ё👩‍🚀", count: 689)
    let text = prefix + "Турбина" + String(repeating: "а", count: 3000)
    let transcript = Transcript(conversationId: id, title: "Sample", messages: [
        .init(messageId: "abc", role: "user", content: text, createTime: nil)
    ])
    let plan = ReadingPlan(transcript, hit: hit(id: id, offset: prefix.count), term: "турбина")
    let anchor = try #require(plan.anchor)
    #expect(plan.blocks[anchor].matches)
    #expect(plan.blocks[anchor].text.contains("Турбина"))
    #expect(plan.blocks.map(\.text).joined() == text)
}

@Test func selectionFollowsMessageIdentity() {
    let id = UUID()
    let transcript = Transcript(conversationId: id, title: "Sample", messages: [
        .init(messageId: "new", role: "user", content: "Other", createTime: nil),
        .init(messageId: "abc", role: "user", content: "Here", createTime: nil)
    ])
    #expect(transcript.index(for: hit(id: id)) == 1)
    #expect(transcript.index(for: hit(id: id, message: "deleted")) == nil)
    #expect(transcript.index(for: hit(id: UUID())) == nil)
}

@Test func rejectBadInputBeforeLaunchingServer() async {
    let engine = SearchEngine(folder: URL(filePath: "/"))
    for text in ["   ", String(repeating: "э", count: 257)] {
        var r = Request()
        r.query = text
        let request = r
        await #expect(throws: SearchError.query) { try await engine.search(request) }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SILO_TEST_DIALOGS"] != nil))
func localLiveSearch() async throws {
    let url = URL(filePath: try #require(ProcessInfo.processInfo.environment["SILO_TEST_DIALOGS"]))
    let archive = LocalArchive(folder: url)
    let inventory = try await archive.inventory()
    let engine = SearchEngine(folder: archive.folder)
    print("Local catalog: \(inventory.recent.count) dialogs, \(inventory.projects.count) projects")
    for mode in Request.Mode.allCases {
        var request = Request()
        request.query = "SiloUI"
        request.mode = mode
        let results = try await engine.search(request)
        let ids = Set(results.map(\.id))
        #expect(!results.isEmpty)
        #expect(ids.count == results.count)
        let top = try #require(results.first)
        let transcript = try await archive.read(top.id)
        let valid = transcript.conversationId == top.id && (top.messageIndex == nil || transcript.index(for: top) != nil)
        #expect(valid)
        print("Mode \(mode.rawValue): \(results.count) distinct dialogs, selected source verified: \(valid)")
    }
    await engine.close()
}

@Test func termsCrossingBlockBoundariesAreHighlightedInFull() {
    let id = UUID()
    let text = String(repeating: "а", count: 1397) + "Новая строка" + String(repeating: "б", count: 700)
    let transcript = Transcript(conversationId: id, title: "Test", messages: [
        .init(messageId: "abc", role: "assistant", content: text, createTime: nil)
    ])
    let plan = ReadingPlan(transcript, hit: hit(id: id, message: "removed"), term: "новая строка")
    #expect(plan.anchor == nil)
    #expect(plan.matches == [1])
    #expect(plan.blocks.map(\.text).joined() == text)
}

@Test func onlyIndexedRegularFilesCanBeRead() async throws {
    let manager = FileManager.default
    let root = manager.temporaryDirectory.appending(path: UUID().uuidString)
    let dialogs = root.appending(path: "dialogs")
    try manager.createDirectory(at: dialogs, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: root) }
    let id = UUID()
    let linkID = UUID()
    let file = dialogs.appending(path: "letters--\(id).json")
    let link = dialogs.appending(path: "external--\(linkID).json")
    let catalog = """
    {"projects":{"xyz":"Sample"},"conversations":[
       {"id":"\(id)","title":"Sample","gizmo_id":"xyz","update_time":"2026-01-02T12:34:56.012Z"},
       {"id":"\(linkID)","title":"Link"}
    ]}
    """
    try Data(catalog.utf8).write(to: root.appending(path: "catalog.json"))
    func dialog(_ id: UUID) -> Data {
        Data(#"{"conversation_id":"\#(id)","title":"Sample","messages":[]}"#.utf8)
    }
    try dialog(id).write(to: file)
    try manager.createSymbolicLink(at: link, withDestinationURL: file)
    let archive = LocalArchive(folder: root)
    let inventory = try await archive.inventory()
    #expect(inventory.recent.map(\.id) == [id])
    let first = try #require(inventory.recent.first)
    #expect(first.project == "Sample")
    #expect(first.updated != nil)
    #expect(first.source.absoluteString == "https://chatgpt.com/c/" + id.uuidString.lowercased())
    let (transcript, plan) = try await archive.reading(first, term: "Sample")
    #expect(transcript.conversationId == id)
    #expect(plan.blocks.isEmpty)
    await #expect(throws: SearchError.unreadable) { try await archive.read(linkID) }
    try dialog(linkID).write(to: file, options: .atomic)
    await #expect(throws: SearchError.invalid) { try await archive.read(id) }
    try manager.removeItem(at: file)
    try manager.createSymbolicLink(at: file, withDestinationURL: root.appending(path: "catalog.json"))
    await #expect(throws: SearchError.unreadable) { try await archive.read(id) }
}

@Test func missingCatalogReportsARecoverableFailure() async {
    let archive = LocalArchive(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    await #expect(throws: SearchError.archive) { try await archive.inventory() }
}
