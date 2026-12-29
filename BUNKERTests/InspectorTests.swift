import AppKit
import Carbon.HIToolbox
import DialogSearch
import SwiftUI
import Testing
@testable import BUNKER

@MainActor
private func demoInspector(message: Int = 0) throws -> ConversationInspector {
    let id = UUID()
    let source = """
    {"conversationId":"\(id)", "title":"Разбор списка", "project":"Кабина", "updateTime":1767225600}
    """
    let conversation = #"""
    {"conversationId":"\#(id)", "title":"Разбор списка", "messages":[
      {"messageId":"a", "role":"user", "content":"Список или список?", "createTime":1767225600},
      {"messageId":"b", "role":"assistant", "content":"После жеста\nработает инерция."},
      {"messageId":"c", "role":"user", "content":"Список готов.", "createTime":1767225700}
    ]}
    """#
    let hit = try JSONDecoder().decode(Hit.self, from: Data(source.utf8))
    let text = try JSONDecoder().decode(Transcript.self, from: Data(conversation.utf8))
    return ConversationInspector(hit: hit, transcript: text, message: message)
}

@MainActor
@Test func previewsAndClearingLeaveTheReadingPositionAlone() async throws {
    let state = try demoInspector(message: 1)
    #expect(state.count == 3)
    #expect(state.selection?.message == 1)
    state.query = " СпИСок "
    #expect(state.searching)
    #expect(state.selection == nil)
    #expect(await state.search() == nil)
    #expect(state.count == 3)
    #expect(state.selection?.message == 0)
    let original = state.selection
    state.step(1)
    #expect(state.selection?.message == 0)
    #expect(state.selection != original)
    state.step(1)
    #expect(state.selection?.message == 2)
    #expect(state.following == nil)
    state.step(1)
    #expect(state.selection == original)
    state.step(-1)
    #expect(state.cursor == 2)
    state.query = ""
    #expect(state.selection?.message == 1)
    state.query = "другой запрос"
    #expect(await state.search() == nil)
    #expect(state.selection == nil)
    #expect(state.quote == nil)
    state.step(-1)
    #expect(state.visit() == nil)
}

@MainActor
@Test func returnWhileTypingUsesOnlyTheLastRequestedNeedle() async throws {
    let state = try demoInspector()
    state.query = "инерция"
    #expect(state.visit() == nil)
    state.query = "жеста"
    #expect(await state.search() == nil)
    state.query = "готов"
    #expect(state.visit() == nil)
    let destination = await state.search()
    #expect(destination?.message == 2)
    #expect(state.following == nil)
}

@MainActor
@Test func copyingKeepsTheOriginalMessageAndTheTwoStableIDs() async throws {
    let state = try demoInspector()
    state.query = "инерция"
    _ = await state.search()
    #expect(state.cursor == 0)
    let quote = try #require(state.quote)
    #expect(quote.contains("Разбор списка · № 002 · ChatGPT"))
    #expect(quote.contains("Дата сообщения неизвестна"))
    #expect(quote.contains("> После жеста\n> работает инерция."))
    #expect(quote.contains(state.hit.source.absoluteString))
    #expect(quote.contains("message_id: b"))
    state.selectFollowing()
    #expect(state.visit()?.message == 2)
    #expect(state.query == "инерция")
    let followUp = try #require(state.quote)
    #expect(followUp.contains("№ 003 · Вы"))
    #expect(followUp.contains("> Список готов."))
    #expect(followUp.contains("message_id: c"))
    #expect(!followUp.contains("Дата сообщения неизвестна"))
    state.step(-1)
    #expect(state.quote == quote)
}

@MainActor
@Test func copyUsesThePreviewedMessageAndPreservesPasteboardIfNothingIsSelected() async throws {
    let state = try demoInspector()
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    state.query = "инерция"
    _ = await state.search()
    state.selectFollowing()
    #expect(state.copyQuote(to: pasteboard))
    let copied = try #require(pasteboard.string(forType: .string))
    #expect(copied.contains("> Список готов."))
    #expect(copied.contains(state.hit.source.absoluteString))
    #expect(copied.hasSuffix("message_id: c"))
    state.query = "нет такого слова"
    _ = await state.search()
    #expect(!state.canCopy)
    #expect(!state.copyQuote(to: pasteboard))
    #expect(pasteboard.string(forType: .string) == copied)
}

@Test func inspectorKeysDoNotCaptureNormalTypingOrEditing() {
    for code in [kVK_ANSI_H, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_N, kVK_ANSI_Slash, kVK_ANSI_I,
                 kVK_Space, kVK_LeftArrow, kVK_RightArrow, kVK_ANSI_LeftBracket, kVK_Delete] {
        #expect(ArchiveKey.resolve(code, modifiers: [], in: .inspector) == nil)
        #expect(ArchiveKey.resolve(code, modifiers: .shift, in: .inspector) == nil)
    }
    for code in [kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_Z, kVK_ANSI_Q] {
        #expect(ArchiveKey.resolve(code, modifiers: .command, in: .inspector) == nil)
    }
    #expect(ArchiveKey.resolve(kVK_ANSI_I, modifiers: .command, in: .query) == .toggleInspector)
    #expect(ArchiveKey.resolve(kVK_ANSI_F, modifiers: [.command, .shift], in: .results) == .findInConversation)
    #expect(ArchiveKey.resolve(kVK_ANSI_F, modifiers: .command, in: .inspector) == .search)
    #expect(ArchiveKey.resolve(kVK_DownArrow, modifiers: .option, in: .inspector) == .visitFollowing)
    #expect(ArchiveKey.resolve(kVK_DownArrow, modifiers: [], in: .inspector) == .preview(1))
    #expect(ArchiveKey.resolve(kVK_ANSI_G, modifiers: [.command, .shift], in: .inspector) == .preview(-1))
    #expect(ArchiveKey.resolve(kVK_Return, modifiers: [], in: .inspector) == .visit)
    #expect(ArchiveKey.resolve(kVK_Escape, modifiers: [], in: .inspector) == .back)
}

@Test func inspectorReturnsToReaderWhenDismissed() {
    var nav = ArchiveNavigation()
    nav.focus(.results)
    nav.openInspector()
    #expect(nav.pane == .inspector)
    nav.cycle(-1, content: .ready)
    #expect(nav.pane == .reader)
    nav.cycle(1, content: .ready)
    #expect(nav.pane == .inspector)
    nav.focus(.filters)
    nav.back(content: .ready)
    #expect(nav.pane == .inspector)
    nav.back(content: .ready)
    #expect(!nav.inspectorOpen)
    #expect(nav.pane == .reader)
    nav.openInspector()
    nav.didVisitMessage()
    nav.back(content: .ready)
    #expect(nav.pane == .reader)
    nav.openInspector()
    nav.reconcile(content: .empty)
    #expect(!nav.inspectorOpen)
    #expect(nav.pane == .query)
}

@Test func columnsFitBothCompactAndLargeWindows() {
    for window in stride(from: 890, through: 2600, by: 5) {
        let inner = CGFloat(window - 30)
        let three = ArchiveColumns(width: inner, inspecting: true)
        #expect(three.reader >= 350)
        #expect(three.inspector >= 270)
        #expect(three.results + three.reader + three.inspector + 2 * ArchiveColumns.gap == inner)
        let two = ArchiveColumns(width: inner, inspecting: false)
        #expect(two.inspector == 0)
        #expect(two.reader > three.reader)
    }
}

@Test func beamOnlyTracesOneInspectorOutline() throws {
    typealias Sweep = InspectorBorder.Sweep
    let size = CGSize(width: 320, height: 580)
    let start = Sweep(size: size, focused: true, elapsed: 0).scene
    let halfway = Sweep(size: size, focused: true, elapsed: Sweep.pass / 2).scene
    let end = Sweep(size: size, focused: true, elapsed: Sweep.duration).scene
    #expect(start.elements.isEmpty)
    #expect(halfway.elements.count == 2)
    #expect(halfway.elements.last?.ink == .highlight)
    let stroke = try #require(halfway.elements.first)
    guard case let .path(points, _) = stroke.primitive else {
        Issue.record("Expected a partial outline")
        return
    }
    let corner = try #require(points.last)
    #expect(abs(corner.x - (size.width - 0.85)) < 0.001)
    #expect(abs(corner.y - (size.height - 0.85)) < 0.001)
    #expect(end.elements.count == 1)
    #expect(end.elements.first?.traceID == "inspector.border")
    #expect(Sweep(size: size, focused: true, elapsed: 1000).scene == end)
}

@Test(arguments: [CGSize(width: 272, height: 338), CGSize(width: 383, height: 713),
                  CGSize(width: 416, height: 1040)])
func inspectorLightFollowsTheBeamAroundEveryCorner(size: CGSize) throws {
    typealias Sweep = InspectorBorder.Sweep
    // Sample both sides of each corner, including the closing edge.
    for frame in 1..<60 {
        let t = Sweep.pass * Double(frame) / 60
        let sweep = Sweep(size: size, focused: true, elapsed: t)
        let light = try #require(sweep.light)
        guard case let .path(points, _) = sweep.scene.elements.first?.primitive else {
            Issue.record("Missing active phosphor stroke")
            return
        }
        let tip = try #require(points.last)
        #expect(hypot(tip.x - light.head.x, tip.y - light.head.y) < 0.1)
        let span = light.segment.boundingRect
        let length = 2 * (size.width + size.height - 3.4) * min(t, Sweep.trail) / Sweep.pass
        #expect(abs(span.width + span.height - length) < 0.1)
    }
}

@Test func inspectorLightFadesOnceAndLeavesTheStaticFocusBorder() throws {
    typealias Sweep = InspectorBorder.Sweep
    let size = CGSize(width: 383, height: 713)
    #expect(Sweep(size: .zero, focused: true, elapsed: 0.1).light == nil)
    #expect(Sweep(size: size, focused: true, elapsed: 0).light == nil)
    let fading = Sweep(size: size, focused: true, elapsed: Sweep.pass + Sweep.trail / 2)
    let light = try #require(fading.light)
    #expect(abs(light.energy - 0.5) < 0.001)
    #expect(abs(light.head.x - 0.85) < 0.1)
    #expect(abs(light.head.y - 0.85) < 0.1)
    for focused in [true, false] {
        let final = Sweep(size: size, focused: focused, elapsed: Sweep.duration)
        #expect(final.light == nil)
        #expect(final.scene.elements.count == 1)
        #expect(final.scene.elements.first?.intensity == (focused ? 0.92 : 0.4))
    }
}

@Test func automaticDismissalPreservesSearchFocus() {
    var nav = ArchiveNavigation()
    nav.openInspector()
    nav.focus(.query)
    nav.closeInspector(content: .ready, returnToReader: false)
    #expect(nav.pane == .query)
    nav.openInspector()
    nav.closeInspector(content: .ready)
    #expect(nav.pane == .reader)
}

@Test func displayPreferencesRespectAccessibilityWithoutLosingSettings() {
    let effects = DisplayEffects(glow: 0.45, lines: 0.8, beamBrightness: 0.75)
    #expect(effects.resolved(reduceMotion: true, highContrast: true)
        == DisplayEffects(glow: 0.45, lines: 0, beamBrightness: 0))
    #expect(effects.resolved(reduceMotion: false, highContrast: false) == effects)
    let off = DisplayEffects(glow: 0, lines: 0, beamBrightness: 0)
    #expect(off.resolved(reduceMotion: false, highContrast: false) == off)
}


@MainActor
@Test(arguments: [true, false])
func beamHasVisibleMovingCoreAndStops(stripe: Bool) throws {
    func pixels(_ progress: Double) throws -> Set<Int> {
        let view = Group {
            if stripe {
                StripePass(color: .green, progress: progress, glow: 0)
            } else {
                BeamHighlight.Trace(progress: progress, color: .green, glow: 0)
            }
        }
            .frame(width: stripe ? 3 : 160, height: 60).background(Color.black)
        let image = try #require(ImageRenderer(content: view).cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        var core = Set<Int>()
        for y in 0..<image.height {
            for x in 0..<image.width {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                   color.redComponent > 0.8 {
                    core.insert(y * image.width + x)
                }
            }
        }
        return core
    }
    let early = try pixels(0.2)
    let late = try pixels(0.65)
    #expect(!early.isEmpty && !late.isEmpty)
    #expect(early.isDisjoint(with: late))
    #expect(try pixels(1).isEmpty)
}

@MainActor @Test func stripePaceIsBoundedForShortAndTallRows() {
    #expect(StripePass.duration(height: 28) == 0.14)
    #expect(StripePass.duration(height: 76) == 0.2)
    #expect(StripePass.duration(height: 500) == 0.24)
}

@MainActor
@Test func activityBeamMovesClockwiseAndWrapsWithoutJumping() {
    let box = CGRect(x: 6, y: 6, width: 24, height: 24)
    let corners = [CGPoint(x: 6, y: 6), CGPoint(x: 30, y: 6),
                   CGPoint(x: 30, y: 30), CGPoint(x: 6, y: 30)]
    for step in 0...96 {
        let point = ActivityBeam.Orbit.point(Double(step) / 96, in: box)
        if step.isMultiple(of: 24) { #expect(point == corners[(step / 24) % 4]) }
        let previous = ActivityBeam.Orbit.point(Double(step - 1) / 96, in: box)
        #expect(abs(hypot(point.x - previous.x, point.y - previous.y) - 1) < 0.0001)
    }
}

@MainActor
@Test func activityOnlyAppearsAfterAnUninterruptedOrbit() async throws {
    var appearances = 0
    let short = Task { await ActivityBeam.afterOneOrbit { appearances += 1 } }
    try await Task.sleep(for: .milliseconds(15))
    short.cancel()
    await short.value
    #expect(appearances == 0)

    let start = ContinuousClock.now
    await ActivityBeam.afterOneOrbit { appearances += 1 }
    #expect(start.duration(to: .now) >= .seconds(ActivityBeam.period))
    #expect(appearances == 1)
}

@Test func beamBrightnessPreservesTheLegacySwitch() {
    #expect(DisplayEffects.initialBeamBrightness(legacy: false) == 0)
    #expect(DisplayEffects.initialBeamBrightness(legacy: true) == 0.75)
    #expect(DisplayEffects.initialBeamBrightness(legacy: nil) == 0.75)
    #expect(DisplayEffects(beamBrightness: 0.5).beamGain == 1)
    #expect(!DisplayEffects(beamBrightness: 0).beam)
    #expect(DisplayEffects(beamBrightness: 1).beamGain == 2)
}
