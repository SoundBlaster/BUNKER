import SiloCore
import SiloPhosphor
import SwiftUI

/// Just the outline has a timeline. It is mounted once per opening, outside
/// the conversation, search results, text field and their focus changes.
struct InspectorBorder: View {
    let focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayEffects) private var effects
    @State private var elapsed = 0.0

    var body: some View {
        GeometryReader { geometry in
            Sweep(size: geometry.size, focused: focused,
                  elapsed: reduceMotion || !effects.beam ? Sweep.duration : elapsed)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard effects.beam, !reduceMotion else { elapsed = Sweep.duration; return }
            guard elapsed == 0 else { return }
            withAnimation(reduceMotion ? nil : .linear(duration: Sweep.duration)) {
                elapsed = Sweep.duration
            }
        }
    }

    nonisolated struct Sweep: View, Animatable {
        static let pass = 0.56
        static let trail = 0.065
        private static let halfLife = 0.03
        static let duration = pass + halfLife * 8

        let size: CGSize
        let focused: Bool
        var elapsed: Double
        var animatableData: Double {
            get { elapsed }
            set { elapsed = newValue }
        }

        private var rect: CGRect {
            CGRect(origin: .zero, size: size).insetBy(dx: 0.85, dy: 0.85)
        }

        var scene: SiloCore.Scene {
            var outline = SiloCore.Scene(size: size)
            guard !rect.isEmpty else { return outline }
            outline.draw(.outline(rect, width: focused ? 1.5 : 1),
                         ink: .phosphor, intensity: focused ? 0.92 : 0.4,
                         traceID: "inspector.border")
            guard elapsed < Self.duration else { return outline }
            var beam = Phosphor(halfLife: Self.halfLife, sweepDuration: Self.pass)
            beam.update(outline, mode: .beam, at: 0)
            return beam.frame(at: elapsed)
        }

        // On a desktop panel the standard 10 pt tip travels several times
        // its own length between frames. Light the last 65 ms of the same
        // clockwise contour, including both sides when it crosses a corner.
        var light: BeamLight? {
            guard !rect.isEmpty, elapsed > 0, elapsed < Self.pass + Self.trail else { return nil }
            let start = max(0, (elapsed - Self.trail) / Self.pass)
            let end = min(1, elapsed / Self.pass)
            let path = Path(rect)
            let segment = path.trimmedPath(from: start, to: end)
            guard let head = segment.currentPoint else { return nil }
            let tail = path.trimmedPath(from: 0, to: start).currentPoint ?? rect.origin
            let energy = 1 - max(0, elapsed - Self.pass) / Self.trail
            return BeamLight(segment: segment, tail: tail, head: head, energy: energy)
        }

        @MainActor var body: some View {
            // Keep one drawable for the entire contour. Only its outer glow
            // band may cover the native inspector under the opaque Metal layer.
            TerminalSurface(scene: scene, glow: focused ? 0.5 : 0.16, linesEnabled: false)
                .mask {
                    if TerminalSurface.useCanvas {
                        Rectangle()
                    } else {
                        Rectangle().strokeBorder(lineWidth: 6)
                    }
                }
                .overlay { light }
        }
    }

    nonisolated struct BeamLight: View {
        let segment: Path
        let tail: CGPoint
        let head: CGPoint
        let energy: Double
        @Environment(\.displayEffects) private var effects

        init(segment: Path, tail: CGPoint, head: CGPoint, energy: Double) {
            self.segment = segment
            self.tail = tail
            self.head = head
            self.energy = energy
        }

        @MainActor var body: some View {
            // Bound the extra shading to the moving segment. The halo can
            // extend into the gutter without insetting the resting border.
            let bounds = segment.boundingRect.insetBy(dx: -16, dy: -16)
            let glow = effects.glow
            Canvas { context, _ in
                context.translateBy(x: -bounds.minX, y: -bounds.minY)
                context.opacity = energy * effects.beamBrightness
                let color = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [.clear, Panel.mint, Panel.mint.mix(with: .white, by: 0.72)]), startPoint: tail, endPoint: head)
                context.stroke(segment, with: color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                guard glow > 0 else { return }
                context.opacity *= glow
                var halo = context
                halo.addFilter(.blur(radius: 4))
                halo.stroke(segment, with: color, lineWidth: 8)
                let spot = CGRect(x: head.x - 13, y: head.y - 13, width: 26, height: 26)
                context.fill(Path(ellipseIn: spot), with: .radialGradient(
                    Gradient(stops: [.init(color: Panel.mint.mix(with: .white, by: 0.72), location: 0.15),
                                     .init(color: Panel.mint.opacity(0.85), location: 0.32),
                                     .init(color: .clear, location: 1)]),
                    center: head, startRadius: 0, endRadius: 13))
            }
            .frame(width: bounds.width, height: bounds.height)
            .position(x: bounds.midX, y: bounds.midY)
        }
    }
}
