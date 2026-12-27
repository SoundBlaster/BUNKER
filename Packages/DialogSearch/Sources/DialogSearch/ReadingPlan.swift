import Foundation

/// Break long replies into lazily rendered blocks while keeping message numbers and character offsets.
public struct ReadingPlan: Sendable {
    public struct Block: Identifiable, Sendable {
        public let id: Int
        public let index: Int
        public let first: Bool
        public let text: String
        public let matches: Bool
        /// Original indices, so a local result can target the correct part of a long reply.
        public let sourceRange: Range<String.Index>
    }

    public let blocks: [Block]
    public let anchor: Int?
    public let matches: [Int]

    public init(_ transcript: Transcript, hit: Hit, term: String) {
        let index = transcript.index(for: hit)
        let size = term.count
        var blocks = [Block]()
        var anchor: Int?
        for (number, message) in transcript.messages.enumerated() {
            let body = message.content
            let target = number == index ? body.index(body.startIndex, offsetBy: max(0, hit.offset ?? 0),
                                                      limitedBy: body.endIndex) ?? body.startIndex : nil
            var start = body.startIndex
            repeat {
                var end = body.index(start, offsetBy: 1400, limitedBy: body.endIndex) ?? body.endIndex
                if end < body.endIndex {
                    let lower = body.index(start, offsetBy: 900)
                    if let split = body[lower..<end].lastIndex(where: \.isWhitespace) {
                        end = body.index(after: split)
                    }
                }
                // Place a distant result at the top of the reader, with the server's own lead-in.
                if let target, target < end, target > start, body.distance(from: start, to: target) > 160 {
                    end = target
                }
                // A literal match can straddle a line break or a proposed block boundary.
                if size > 1, end < body.endIndex {
                    let lower = body.index(end, offsetBy: 1 - size, limitedBy: start) ?? start
                    let upper = body.index(end, offsetBy: size - 1, limitedBy: body.endIndex) ?? body.endIndex
                    if let range = body[lower..<upper].range(of: term, options: .caseInsensitive),
                       range.lowerBound > start, range.lowerBound < end, end < range.upperBound {
                        end = range.lowerBound
                    }
                }
                let text = String(body[start..<end])
                let matched = !term.isEmpty && text.range(of: term, options: .caseInsensitive) != nil
                if let target, start <= target, target < end || start == end { anchor = blocks.count }
                blocks.append(Block(id: blocks.count, index: number, first: start == body.startIndex,
                                    text: text, matches: matched, sourceRange: start..<end))
                start = end
            } while start < body.endIndex
        }
        self.anchor = anchor
        self.blocks = blocks
        self.matches = blocks.filter { $0.matches || $0.id == anchor }.map(\.id)
    }

    public func block(for location: Transcript.Location) -> Block? {
        blocks.first { block in
            guard block.index == location.message else { return false }
            return location.range.map { block.sourceRange.contains($0.lowerBound) } ?? block.first
        }
    }
}
