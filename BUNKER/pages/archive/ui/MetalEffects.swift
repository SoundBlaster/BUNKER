import AppKit
import SiloZeroKit
import ZeroKitCore
import ZeroKitMac

enum MetalPalette {
    static let mint = SIMD4<Float>(0.40, 0.79, 0.65, 1)
    static let light = SIMD4<Float>(0.76, 0.92, 0.96, 1)
    static let dim = SIMD4<Float>(0.5, 0.69, 0.72, 1)
    static let rule = SIMD4<Float>(0.13, 0.285, 0.255, 1)
    static let wash = SIMD4<Float>(0.072, 0.158, 0.144, 1)
    static let base = SIMD4<Float>(0.012, 0.047, 0.063, 1)
    static let bodyInk = SIMD4<Float>(0.73, 0.86, 0.89, 1)
    static let blue = SIMD4<Float>(0.43, 0.75, 0.86, 1)
    static let gold = SIMD4<Float>(1, 0.84, 0.5, 1)
}

/// One effects chain per canvas. Warp the finished frame after scanlines and bloom.
@MainActor
final class MetalFinish {
    let phosphor = SiloInteractiveEffects()
    let lens = CRTLens()
    private weak var canvas: ZeroKitCanvasView?

    func update(_ effects: DisplayEffects, on canvas: ZeroKitCanvasView) {
        if self.canvas !== canvas {
            self.canvas = canvas
            phosphor.install(on: canvas)
            lens.install(on: canvas)
        }
        lens.strength = effects.lens
        // Full-frame bloom also affects body text and filled areas.
        phosphor.glow = effects.glow * 0.19
        phosphor.lines = effects.lines * 0.65
    }
}

@MainActor
enum MetalBeam {
    static let panelDuration = 0.4
    static let shortDuration = 0.19

    // Tint is derived from the stroke. Only opacity depends on the slider.
    static func ink(_ tint: SIMD4<Float>, distance: Float, brightness: Double) -> SIMD4<Float> {
        let remaining = 1 - distance
        let highlight = 0.72 * remaining * remaining * remaining
        var color = tint + (SIMD4<Float>(repeating: 1) - tint) * highlight
        color.w = tint.w * remaining * Float(brightness)
        return color
    }

    /// Draw a continuous moving head and a fading tail along the perimeter in points.
    static func draw(_ ctx: RenderContext, _ box: CGRect, tint: SIMD4<Float>, brightness: Double,
                     elapsed: CFTimeInterval, duration: CFTimeInterval = panelDuration,
                     stripe: CGRect? = nil, looping: Bool = false) {
        guard brightness > 0, !box.isEmpty, elapsed >= 0, looping || elapsed < duration else { return }
        let thickness: CGFloat = 3
        let w = box.width, h = box.height
        let length = stripe == nil ? 2 * (w + h) : h
        let tail = min(120, length * 0.32)
        let phase = CGFloat((elapsed / duration).truncatingRemainder(dividingBy: 1))
        let head = phase * (looping ? length : length + tail)
        func segment(_ a: CGFloat, _ b: CGFloat, _ color: SIMD4<Float>) {
            let x = box.minX, y = box.minY
            if stripe != nil {
                ctx.addRect(CGRect(x: x, y: y + a, width: w, height: b - a), fill: color, clipPt: stripe)
                return
            }
            if a < w { ctx.addRect(CGRect(x: x + a, y: y, width: min(b, w) - a, height: thickness), fill: color) }
            if b > w && a < w + h {
                let t = max(0, a - w)
                ctx.addRect(CGRect(x: x + w - thickness, y: y + t, width: thickness, height: min(h, b - w) - t), fill: color)
            }
            if b > w + h && a < 2 * w + h {
                let t = min(w, b - w - h)
                ctx.addRect(CGRect(x: x + w - t, y: y + h - thickness, width: t - max(0, a - w - h), height: thickness), fill: color)
            }
            if b > 2 * w + h {
                ctx.addRect(CGRect(x: x, y: y + length - b, width: thickness, height: b - max(a, 2 * w + h)), fill: color)
            }
        }
        for i in 0..<12 {
            let end = head - tail * CGFloat(i) / 12
            let a = end - tail / 12
            let color = Self.ink(tint, distance: Float(i) / 12, brightness: brightness)
            if looping && a < 0 { segment(length + a, length + min(end, 0), color) }
            if end > 0 && a < length { segment(max(a, 0), min(end, length), color) }
        }
    }
}
