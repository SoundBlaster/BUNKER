import Foundation

extension Transcript {
    /// A point in this specific snapshot of the conversation. The range belongs to
    /// the original message, not to a folded or shortened copy of the string.
    public struct Location: Identifiable, Hashable, Sendable {
        public let message: Int
        public let range: Range<String.Index>?
        public var id: Self { self }

        public init(message: Int) {
            self.message = message
            self.range = nil
        }

        fileprivate init(message: Int, range: Range<String.Index>) {
            self.message = message
            self.range = range
        }
    }

    /// Search the already loaded branch, including text across reading block boundaries.
    /// Make no request to the archive search server, even for semantic archive results.
    @concurrent
    public func occurrences(of query: String) async throws -> [Location] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        var found = [Location]()
        for (index, message) in messages.enumerated() {
            try Task.checkCancellation()
            let text = message.content
            var start = text.startIndex
            while start < text.endIndex,
                  let match = text.range(of: term, options: .caseInsensitive, range: start..<text.endIndex),
                  !match.isEmpty {
                try Task.checkCancellation()
                found.append(Location(message: index, range: match))
                start = match.upperBound
            }
        }
        return found
    }

    /// Keep the exact occurrence distinct when the same word appears twice in a preview.
    public struct Excerpt: Sendable {
        public let before: String
        public let match: String
        public let after: String
        public var text: String { before + match + after }
    }

    /// Bound work to a few words around a match. The full content is retained for quoting.
    public func excerpt(at location: Location) -> Excerpt? {
        guard messages.indices.contains(location.message) else { return nil }
        let body = messages[location.message].content
        guard let range = location.range else {
            let prefix = body.prefix(192)
            let fragment = prefix.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return Excerpt(before: fragment, match: "", after: prefix.endIndex < body.endIndex ? "…" : "")
        }
        guard range.lowerBound >= body.startIndex, range.upperBound <= body.endIndex else { return nil }
        let start = range.lowerBound
        let lower = body.index(start, offsetBy: -26, limitedBy: body.startIndex) ?? body.startIndex
        let upper = body.index(start, offsetBy: 68, limitedBy: body.endIndex) ?? body.endIndex
        let end = min(range.upperBound, upper)
        func singleLine(_ span: Substring) -> String {
            String(span.map { $0.isWhitespace ? " " : $0 })
        }
        return Excerpt(before: (lower > body.startIndex ? "…" : "") + singleLine(body[lower..<start]),
                       match: singleLine(body[start..<end]),
                       after: singleLine(body[end..<upper]) + (upper < body.endIndex ? "…" : ""))
    }
}
