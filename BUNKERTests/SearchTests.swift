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
