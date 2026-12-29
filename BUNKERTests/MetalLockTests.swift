import AppKit
import Carbon.HIToolbox
import Metal
import SwiftUI
import Testing
import ZeroKitCore
import ZeroKitMac
@testable import BUNKER

@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct MetalLockTests {
    /// Exercise the production scene and input path without touching the app's credentials.
    @MainActor private final class Fixture {
        let lock: ArchiveLock
        let canvas: ZeroKitCanvasView
        let page: LockPage
        let suite = UUID().uuidString
        let defaults: UserDefaults
        var effects = DisplayEffects()
        final class Clock { var time = 0.0 }
        let clock = Clock()

        init(unavailable: Bool = false) throws {
            struct Denied: Error {}
            var item: Data?
            let store = LockCredential(exists: {
                if unavailable { throw Denied() }
                return item != nil
            }, create: { item = $0 }, matches: { item == $0 })
            defaults = try #require(UserDefaults(suiteName: suite))
            lock = ArchiveLock(credential: store, defaults: defaults)
            lock.lock()
            canvas = try ZeroKitCanvasView(frame: CGRect(x: 0, y: 0, width: 890, height: 550))
            page = LockPage(state: LockPresentation(lock), clock: { [clock] in clock.time },
                            input: { [lock] in lock.input($0) }, cancel: lock.cancel)
            canvas.controller = page
            update()
        }

        isolated deinit { defaults.removePersistentDomain(forName: suite) }

        func update() {
            page.update(LockPresentation(lock), effects: effects, canvas: canvas)
        }

        func render(at time: Double, scale: Float = 1, save: String? = nil) throws -> (image: CGImage, scene: RenderScene) {
            clock.time = time
            update()
            let frame = try canvas.captureHeadlessSnapshot(scaleOverride: scale, timeOverride: 0)
            canvas.installSceneForTesting(frame.scene)
            if let save, let prefix = ProcessInfo.processInfo.environment["BUNKER_DEMO_PNG"] {
                let data = try #require(NSBitmapImageRep(cgImage: frame.image).representation(using: .png, properties: [:]))
                try data.write(to: URL(filePath: prefix + "." + save + ".png"))
            }
            return (frame.image, frame.scene)
        }

        func enter(_ string: String) {
            for digit in string {
                let key = KeyEvent(keyCode: 0, charactersIgnoringModifiers: String(digit))
                #expect(page.handleKeyDown(key))
                update()
            }
        }

        var animating: Bool {
            page.step(dt: 1 / 120, viewportPt: canvas.bounds.size, now: clock.time)
        }
    }

    @Test func keypadIsTheOnlyInteractiveContent() throws {
        let f = try Fixture()
        let scene = try f.render(at: 1, save: "setup").scene
        let keys = (1...9).map { "key.\($0)" } + ["clearCode", "key.0", "erase"]
        #expect(FocusCoordinator.tabStops(in: scene).map(\.id) == keys + ["cancel"])
        #expect(scene.hitRegions.count == keys.count + 2)
        #expect(f.page.textInputDelegate == nil)
        for region in scene.hitRegions where region.role == .button {
            #expect(scene.hitTest(pointPt: region.screenCenterPt)?.id == region.id)
            #expect(!region.label.isEmpty)
        }
        let zero = try #require(scene.hitRegions.first { $0.id == "key.0" })
        f.canvas.performAccessibilityPress(regionID: zero.id, centerPt: zero.screenCenterPt)
        #expect(f.lock.count == 1)
        #expect(f.page.handleKeyDown(.init(keyCode: UInt16(kVK_Delete))))
        #expect(f.lock.count == 0)
        #expect(!f.page.handleKeyDown(.init(keyCode: 0, charactersIgnoringModifiers: "1", modifiers: .command)))
        #expect(f.page.handleKeyDown(.init(keyCode: 0, charactersIgnoringModifiers: "1", isRepeat: true)))
        #expect(f.lock.count == 0)
        f.enter("012345")
        #expect(f.lock.phase == .confirm)
        f.enter("012345")
        #expect(f.lock.phase == .locked)
        f.enter("012")
        let locked = try f.render(at: 2, scale: 2, save: "locked").scene
        #expect(FocusCoordinator.tabStops(in: locked).map(\.id) == keys)
        #expect(locked.hitRegions.allSatisfy { !$0.label.contains("012") && $0.value?.contains("012") != true })
        #expect(locked.hitRegions.first { $0.id == "pin-status" }?.value?.contains("3 из 6") == true)
        #expect(f.page.handleKeyDown(.init(keyCode: UInt16(kVK_Escape))))
        f.page.handleAction(id: "cancel", pointPt: .zero, modifiers: [], clickCount: 1)
        #expect(f.lock.phase == .locked)
        f.enter("000")
        #expect(f.lock.error != nil && f.lock.count == 0)
        _ = try f.render(at: 3, save: "error")
        f.enter("012345")
        #expect(f.lock.phase == .open)
    }

    @Test func unavailableCredentialOffersOnlyCancel() throws {
        let f = try Fixture(unavailable: true)
        let scene = try f.render(at: 1, save: "unavailable").scene
        #expect(FocusCoordinator.tabStops(in: scene).map(\.id) == ["cancel"])
        #expect(f.page.handleKeyDown(.init(keyCode: UInt16(kVK_Escape))))
        #expect(f.lock.phase == .open)
    }

    @Test func maskDependsOnlyOnCount() throws {
        let f = try Fixture()
        func pixels(at time: Double) throws -> Data {
            let image = try f.render(at: time).image
            return try #require(image.dataProvider?.data) as Data
        }
        f.enter("012")
        let first = try pixels(at: 1)
        let status = LockPresentation(f.lock)
        f.lock.input("clearCode")
        f.update()
        f.enter("789")
        #expect(LockPresentation(f.lock) == status)
        #expect(try pixels(at: 2) == first)
        f.enter("0")
        #expect(try pixels(at: 3) != first)
    }

    @Test func cooldownDisablesAllActionsAndExpiresWithoutInput() throws {
        let f = try Fixture()
        f.enter("012345012345")
        let now = Date()
        for _ in 0..<30 { f.lock.input("key.7", now: now) }
        #expect(f.lock.retrySeconds == 30)
        let paused = try f.render(at: 2, save: "retry").scene
        #expect(FocusCoordinator.tabStops(in: paused).isEmpty)
        #expect(!f.animating)
        f.lock.refreshRetry(now: now.addingTimeInterval(29.9))
        let last = try f.render(at: 31.9).scene
        #expect(last.hitRegions.first?.value?.contains("ЧЕРЕЗ 1 С") == true)
        f.lock.refreshRetry(now: now.addingTimeInterval(30))
        let ready = try f.render(at: 32).scene
        #expect(FocusCoordinator.tabStops(in: ready).count == 12)
        #expect(f.lock.phase == .locked && f.lock.retrySeconds == 0)
        #expect(!f.animating)
    }

    @Test func focusFollowsKeypadGeometry() throws {
        let f = try Fixture()
        _ = try f.render(at: 1)
        func move(_ key: Int, _ id: String) {
            #expect(f.page.handleKeyDown(.init(keyCode: UInt16(key))))
            #expect(f.canvas.visibleFocusedElementID == id)
        }
        move(kVK_RightArrow, "key.1")
        move(kVK_DownArrow, "key.4")
        move(kVK_LeftArrow, "key.4")
        move(kVK_RightArrow, "key.5")
        move(kVK_DownArrow, "key.8")
        move(kVK_DownArrow, "key.0")
        #expect(f.page.handleKeyDown(.init(keyCode: UInt16(kVK_ANSI_KeypadEnter))))
        #expect(f.lock.count == 1)
        move(kVK_RightArrow, "erase")
        #expect(f.page.handleKeyDown(.init(keyCode: UInt16(kVK_ANSI_KeypadEnter))))
        #expect(f.lock.count == 0)
    }

    @Test func tracesSettleAndRespectDisplayPreferences() throws {
        let f = try Fixture()
        let opening = try f.render(at: 0.12, save: "opening")
        #expect(f.animating)
        let still = try f.render(at: 0.42)
        #expect(!f.animating)
        #expect(opening.scene.cachedTotalUIInstances > still.scene.cachedTotalUIInstances)
        f.enter("12")
        let active = try f.render(at: 0.50, save: "slot")
        #expect(f.animating)
        let settled = try f.render(at: 0.63)
        #expect(!f.animating)
        #expect(active.scene.cachedTotalUIInstances > settled.scene.cachedTotalUIInstances)
        #expect(active.scene.cachedTotalGlyphQuads == settled.scene.cachedTotalGlyphQuads)
        f.enter("3")
        f.effects = f.effects.resolved(reduceMotion: true, highContrast: true)
        _ = try f.render(at: 0.66)
        #expect(!f.animating)
        f.enter("4")
        #expect(!f.animating)
        f.effects = .init(beamBrightness: 0)
        f.enter("5")
        #expect(!f.animating)
    }

    @Test func lockUsesOneCanvasWithNativeTabAndActivation() throws {
        let f = try Fixture()
        let host = NSHostingView(rootView: ArchivePage(lock: f.lock))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 890, height: 550),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        let views = descendants(host)
        let canvases = views.compactMap { $0 as? ZeroKitCanvasView }
        #expect(canvases.count == 1)
        #expect(!views.contains { $0 is NSButton || $0 is NSTextField })
        let canvas = try #require(canvases.first)
        #expect(canvas.controller is LockPage)
        #expect(canvas.bounds.size == host.bounds.size)
        let frame = try canvas.captureHeadlessSnapshot()
        canvas.installSceneForTesting(frame.scene)
        func key(_ code: Int, shift: Bool = false) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: shift ? .shift : [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                keyCode: UInt16(code)))
            canvas.keyDown(with: event)
        }
        try key(kVK_Tab)
        #expect(canvas.visibleFocusedElementID == "key.1")
        try key(kVK_Return)
        #expect(f.lock.count == 1)
        try key(kVK_Tab, shift: true)
        #expect(canvas.visibleFocusedElementID == "cancel")
        try key(kVK_Tab, shift: true)
        #expect(canvas.visibleFocusedElementID == "erase")
        try key(kVK_Space)
        #expect(f.lock.count == 0)
    }

    @Test func lockEffectsAreReversibleAtBothScales() throws {
        let f = try Fixture()
        f.enter("123")
        for scale: Float in [1, 2] {
            func pixels(_ effects: DisplayEffects) throws -> Data {
                f.effects = effects
                let image = try f.render(at: 1, scale: scale).image
                return try #require(image.dataProvider?.data) as Data
            }
            let plain = DisplayEffects(glow: 0, lines: 0, beamBrightness: 0)
            let flat = try pixels(plain)
            #expect(try pixels(.init(glow: 0, lines: 0, beamBrightness: 0, lens: 1)) != flat)
            #expect(try pixels(.init(glow: 0, lines: 1, beamBrightness: 0)) != flat)
            #expect(try pixels(.init(glow: 1, lines: 0, beamBrightness: 0)) != flat)
            #expect(try pixels(plain) == flat)
        }
    }
}
