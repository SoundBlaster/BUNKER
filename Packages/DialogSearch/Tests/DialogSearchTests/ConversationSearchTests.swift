import Foundation
import Testing
@testable import DialogSearch

private func sample(_ messages: String...) -> Transcript {
    Transcript(conversationId: UUID(), title: "Только в названии", messages: messages.enumerated().map {
        .init(messageId: "m\($0.offset)", role: $0.offset.isMultiple(of: 2) ? "user" : "assistant",
              content: $0.element, createTime: nil)
    })
}

@Test func localSearchPreservesOriginalSpellingAndIndexesEveryOccurrence() async throws {
    let transcript = sample("Ёж, ёж 👩🏾‍🚀", "", "Выбран ЁЖ")
    let matches = try await transcript.occurrences(of: "  ёЖ\n")
    #expect(matches.map(\.message) == [0, 0, 2])
    #expect(Set(matches).count == 3)
    let spelling = try matches.map { item in
        let range = try #require(item.range)
        return String(transcript.messages[item.message].content[range])
    }
    #expect(spelling == ["Ёж", "ёж", "ЁЖ"])
    let first = try #require(transcript.excerpt(at: matches[0]))
    let second = try #require(transcript.excerpt(at: matches[1]))
    #expect(first.text == second.text)
    #expect(first.before.isEmpty)
    #expect(first.match == "Ёж")
    #expect(second.before == "Ёж, ")
    #expect(second.match == "ёж")
    #expect(try await transcript.occurrences(of: "названии").isEmpty)
    #expect(try await transcript.occurrences(of: "  \n").isEmpty)
    #expect(try await sample().occurrences(of: "anything").isEmpty)
}

@Test func localSearchTargetsTheOriginalBlockEvenWhenAMatchStraddlesTwo() async throws {
    let prefix = String(repeating: "👩‍🚀", count: 2797)
    let transcript = sample("Начало", prefix + "Инерция" + String(repeating: "с", count: 700))
    let hit = Hit(conversationId: transcript.conversationId, title: transcript.title, project: nil,
                  role: "user", snippet: nil, messageIndex: 0, messageId: "m0", offset: 0, updateTime: nil)
    let plan = ReadingPlan(transcript, hit: hit, term: "начало")
    let results = try await transcript.occurrences(of: "инерция")
    let result = try #require(results.first)
    let block = try #require(plan.block(for: result))
    #expect(block.text.hasSuffix("Ине"))
    #expect(block.first == false)
    #expect(block.index == 1)
    #expect(plan.block(for: .init(message: 1))?.first == true)
    #expect(plan.block(for: .init(message: 42)) == nil)
    #expect(plan.matches == [0])
    let excerpt = try #require(transcript.excerpt(at: result)).text
    #expect(excerpt.hasPrefix("…👩‍🚀"))
    #expect(excerpt.hasSuffix("…"))
    #expect(excerpt.contains("Инерция"))
    #expect(excerpt.count <= 96)
}

@Test func localSearchIsLiteralAndDoesNotCrossMessageBoundaries() async throws {
    let transcript = sample("A [*]  Ввод", "продолжение", "одно\nдва", "aAaA")
    #expect(try await transcript.occurrences(of: "[*]").count == 1)
    #expect(try await transcript.occurrences(of: "вводпродолжение").isEmpty)
    #expect(try await transcript.occurrences(of: "одно\nДВА").count == 1)
    #expect(try await transcript.occurrences(of: "aa").count == 2)
    #expect(transcript.excerpt(at: .init(message: 0))?.text == "A [*] Ввод")
    #expect(transcript.excerpt(at: .init(message: -1)) == nil)
}

@Test func frequentShortTermsInALongAnswerKeepTheirPositions() async throws {
    let transcript = sample(String(repeating: "🚊 Аба ", count: 5000))
    let matches = try await transcript.occurrences(of: "а")
    #expect(matches.count == 10000)
    #expect(matches.first?.range?.lowerBound != matches.last?.range?.lowerBound)
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await transcript.occurrences(of: "а")
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}
