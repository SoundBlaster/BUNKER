import DialogSearch
import SwiftUI
import Testing
@testable import SiloSearch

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
