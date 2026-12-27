import DialogSearch
import Foundation
import Observation

/// Lives only for an open inspector and one immutable transcript. Previewing a
/// match never issues a reader command or changes the archive search request.
@MainActor
@Observable
final class ConversationInspector {
    let hit: Hit
    let transcript: Transcript
    private(set) var cursor: Int
    private(set) var matches = [Transcript.Location]()
    private(set) var searching = false
    private(set) var showingNext = false
    private var readingMessage: Int
    private var visitWhenReady = false

    var query = "" {
        didSet {
            guard term != oldValue.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            matches = []
            showingNext = false
            cursor = term.isEmpty ? readingMessage : 0
            searching = !term.isEmpty
            visitWhenReady = false
        }
    }

    init(hit: Hit, transcript: Transcript, message: Int) {
        self.hit = hit
        self.transcript = transcript
        let start = transcript.messages.indices.contains(message) ? message : 0
        self.cursor = start
        self.readingMessage = start
    }

    var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var count: Int { term.isEmpty ? transcript.messages.count : matches.count }
    var selection: Transcript.Location? { showingNext ? following : location(at: cursor) }

    var following: Transcript.Location? {
        guard matches.count == 1, let first = matches.first,
              transcript.messages.indices.contains(first.message + 1) else { return nil }
        return Transcript.Location(message: first.message + 1)
    }

    func selectFollowing() {
        if following != nil { showingNext = true }
    }

    func location(at index: Int) -> Transcript.Location? {
        guard (0..<count).contains(index) else { return nil }
        return term.isEmpty ? Transcript.Location(message: index) : matches[index]
    }

    /// SwiftUI cancels this task on a new query or when the inspector closes.
    /// A Return pressed while the search is pending applies to this query only.
    func search() async -> Transcript.Location? {
        let needle = term
        guard !needle.isEmpty else { return nil }
        do {
            try await Task.sleep(for: .milliseconds(90))
            let results = try await transcript.occurrences(of: needle)
            try Task.checkCancellation()
            guard term == needle else { return nil }
            matches = results
            searching = false
            defer { visitWhenReady = false }
            return visitWhenReady ? selection : nil
        } catch {
            // A replacement task owns the next selection.
            return nil
        }
    }

    func select(_ index: Int) {
        guard (0..<count).contains(index) else { return }
        showingNext = false
        cursor = index
    }

    func step(_ step: Int) {
        guard count > 0 else { return }
        select((cursor + step % count + count) % count)
    }

    func visit() -> Transcript.Location? {
        if searching { visitWhenReady = true }
        return selection
    }

    func follow(message: Int) {
        guard transcript.messages.indices.contains(message) else { return }
        readingMessage = message
        if term.isEmpty { cursor = message }
    }

    var canCopy: Bool {
        guard let location = selection, transcript.conversationId == hit.id else { return false }
        return transcript.messages[location.message].content.contains { !$0.isWhitespace }
    }

    var quote: String? {
        guard let location = selection, canCopy else { return nil }
        let message = transcript.messages[location.message]
        let number = String(format: "%03d", location.message + 1)
        let date = message.createTime.map {
            Date(timeIntervalSince1970: $0).formatted(.dateTime.day().month().year().hour().minute()
                .locale(Locale(identifier: "ru_RU")))
        } ?? "Дата сообщения неизвестна"
        let lines = message.content.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
        return """
        \(transcript.title) · № \(number) · \(Panel.role(message.role)) · \(date)

        \(lines)

        \(hit.source.absoluteString)
        message_id: \(message.messageId)
        """
    }
}
