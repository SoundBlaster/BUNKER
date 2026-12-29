import AppKit
import Carbon.HIToolbox
import SiloComponents
import SiloZeroKit
import SwiftUI
import ZeroKitCore
import ZeroKitMac

/// Replace the archive entirely, including its responder and accessibility tree.
struct MetalLock: View {
    let lock: ArchiveLock
    @Environment(\.displayEffects) private var effects

    var body: some View {
        let state = LockPresentation(lock)
        SiloInteractiveSurface(makePage: {
            LockPage(state: state, input: { lock.input($0) }, cancel: lock.cancel)
        }) { page, canvas in
            page.update(state, effects: effects, canvas: canvas)
        }
    }
}

@MainActor
final class LockPage: ZeroKitPageController {
    private let renderer = SiloSceneRenderer()
    private let finish = MetalFinish()
    private weak var canvas: ZeroKitCanvasView?
    private let input: (String) -> Void
    private let cancel: () -> Void
    private let clock: () -> CFTimeInterval
    private var state: LockPresentation
    private var layout: SiloLayout
    private var brightness = 0.0
    private var panelStart: CFTimeInterval?
    private var slotStart: CFTimeInterval?

    init(state: LockPresentation, clock: @escaping () -> CFTimeInterval = CACurrentMediaTime,
         input: @escaping (String) -> Void, cancel: @escaping () -> Void) {
        self.state = state
        layout = state.layout
        self.clock = clock
        self.input = input
        self.cancel = cancel
    }

    func update(_ next: LockPresentation, effects: DisplayEffects, canvas: ZeroKitCanvasView) {
        finish.update(effects, on: canvas)
        brightness = effects.beamBrightness
        if !effects.beam {
            panelStart = nil
            slotStart = nil
        } else if self.canvas !== canvas {
            panelStart = clock()
        } else if next.enabled && (next.count != state.count || next.phase != state.phase) {
            slotStart = clock()
        }
        self.canvas = canvas
        if state != next {
            state = next
            layout = next.layout
            if !next.enabled { slotStart = nil }
            if !next.enabled || (!next.canCancel && canvas.focusedElementID == "cancel") {
                canvas.setKeyboardFocus(to: nil)
            }
        }
    }

    var accessibilityPageTitle: String? { state.title }

    func step(dt: Float, viewportPt: CGSize, now: CFTimeInterval) -> Bool {
        // buildScene submits the last, fully settled frame before we go idle.
        panelStart != nil || slotStart != nil
    }

    func isWindowDragRegion(pointPt: CGPoint) -> Bool { pointPt.y < 40 }

    func handleAction(id: String, pointPt: CGPoint, modifiers: KeyModifiers, clickCount: Int) {
        if id == "cancel" {
            if state.canCancel { cancel() }
        } else if state.enabled, layout.targets.contains(where: { $0.id == id }) {
            input(id)
        }
    }

    func handleKeyDown(_ event: KeyEvent) -> Bool {
        guard event.modifiers.intersection([.command, .control, .option]).isEmpty else { return false }
        let code = Int(event.keyCode)
        if code == kVK_Escape {
            if state.canCancel && !event.isRepeat { cancel() }
            return true
        }
        // ZeroKit handles Tab, reverse Tab and button activation using the registered regions.
        if code == kVK_Tab { return false }
        if event.isRepeat { return true }
        if code == kVK_ANSI_KeypadEnter, let id = canvas?.visibleFocusedElementID {
            handleAction(id: id, pointPt: .zero, modifiers: [], clickCount: 1)
            return true
        }
        if let id = LockPresentation.inputID(code: code, text: event.charactersIgnoringModifiers) {
            if state.enabled { input(id) }
            return true
        }
        guard state.enabled else { return false }
        let offset: Int
        switch code {
        case kVK_LeftArrow: offset = -1
        case kVK_RightArrow: offset = 1
        case kVK_UpArrow: offset = -3
        case kVK_DownArrow: offset = 3
        default: return false
        }
        let keys = layout.targets
        if let index = keys.firstIndex(where: { $0.id == canvas?.focusedElementID }) {
            let next = index + offset
            if keys.indices.contains(next), abs(offset) == 3 || next / 3 == index / 3 {
                canvas?.setKeyboardFocus(to: keys[next].id)
            }
        } else {
            canvas?.setKeyboardFocus(to: keys.first?.id)
        }
        return true
    }

    func buildScene(ctx: RenderContext, viewportPt: CGSize, scale: Float, isLightMode: Bool,
                    hoveredID: String?, focusedID: String?, pointerPt: CGPoint?) {
        ctx.skipDefaultBackdrop = true
        ctx.clearColor = MetalPalette.base
        let now = clock()
        let size = LockPresentation.size
        let height = size.height + 32 + 47 + 47
        let panel = CGRect(x: ((viewportPt.width - size.width) / 2).rounded(),
                           y: ((viewportPt.height - height) / 2).rounded(), width: size.width, height: height)
        let header = CGRect(x: panel.minX, y: panel.minY, width: panel.width, height: 32)
        let title = CGRect(x: panel.minX, y: header.maxY, width: panel.width, height: 47)
        let pad = CGRect(origin: CGPoint(x: panel.minX, y: title.maxY), size: size)
        let footer = CGRect(x: panel.minX, y: pad.maxY, width: panel.width, height: 47)
        let mint = MetalPalette.mint
        ctx.addRect(panel, fill: SIMD4(0.023, 0.076, 0.090, 1), border: mint, borderWidthPt: 1)
        ctx.addRect(header, fill: mint)
        _ = ctx.drawSymbol("lock.fill", centerXPt: Float(header.minX + 22), centerYPt: Float(header.midY),
                           pointSize: 13, color: MetalPalette.base)
        ctx.controlTitle("BUNKER  /  PIN", in: header, x: header.minX + 38, size: 13, color: MetalPalette.base)
        ctx.alignedTitle(state.counter, in: header.insetBy(dx: 15, dy: 0), size: 13, alignment: .trailing,
                         color: MetalPalette.base)
        ctx.alignedTitle(state.title, in: title, size: 19, color: MetalPalette.light)
        ctx.registerHit(HitRegion(id: "pin-status", rectPt: title, role: .staticText,
                                  label: state.title, value: state.status, isInteractive: false))

        let placement = SiloScenePlacement(origin: pad.origin, clip: pad)
        let scene = layout.scene(focusedOn: state.enabled ? focusedID : nil,
                                 pressed: state.enabled ? hoveredID : nil)
        renderer.draw(scene, into: ctx, placement: placement, textures: canvas?.sharedTexturePool) { label in
            ctx.alignedTitle(label.value, in: label.frame, size: label.size, alignment: label.alignment,
                             color: label.color, clip: label.clip)
        }
        if state.enabled {
            for target in layout.targets {
                guard let rect = placement.visibleRect(target.frame) else { continue }
                ctx.registerHit(HitRegion(id: target.id, rectPt: rect, role: .button, label: target.label,
                                          isFocused: focusedID == target.id, suppressDefaultFocusRing: true))
            }
        }
        if state.canCancel {
            let button = footer.insetBy(dx: 31, dy: 5)
            let active = focusedID == "cancel"
            if active || hoveredID == "cancel" {
                ctx.addRect(button, fill: MetalPalette.wash, border: active ? MetalPalette.gold : mint, borderWidthPt: 1)
            }
            ctx.alignedTitle("ESC  ОТМЕНА", in: button, size: 13, color: mint)
            ctx.registerHit(HitRegion(id: "cancel", rectPt: button, role: .button, label: "Отмена",
                                      isFocused: active, suppressDefaultFocusRing: true))
        } else {
            ctx.alignedTitle(state.footer, in: footer, size: 13, color: mint)
        }

        if let start = panelStart {
            MetalBeam.draw(ctx, panel, tint: mint, brightness: brightness, elapsed: now - start)
            if now - start >= MetalBeam.panelDuration { panelStart = nil }
        }
        if let start = slotStart {
            if let slot = scene.elements.first(where: { $0.traceID == SiloPINPanel.focusTraceID }),
               case let .outline(rect, width) = slot.primitive {
                let outline = placement.rect(rect).insetBy(dx: -width / 2, dy: -width / 2)
                MetalBeam.draw(ctx, outline, tint: SiloSceneRenderer.color(slot.ink), brightness: brightness,
                               elapsed: now - start, duration: MetalBeam.shortDuration)
            }
            if now - start >= MetalBeam.shortDuration { slotStart = nil }
        }
    }
}
