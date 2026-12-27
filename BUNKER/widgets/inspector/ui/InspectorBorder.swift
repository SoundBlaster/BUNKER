import SiloCanvas
import SiloCore
import SiloPhosphor
import SwiftUI

/// Just the outline has a timeline. It is mounted once per opening, outside
/// the conversation, search results, text field and their focus changes.
struct InspectorBorder: View {
    let focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var elapsed = 0.0

    var body: some View {
        GeometryReader { geometry in
            Sweep(size: geometry.size, focused: focused,
                  elapsed: reduceMotion ? Sweep.duration : elapsed)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard elapsed == 0 else { return }
            withAnimation(reduceMotion ? nil : .linear(duration: Sweep.duration)) {
                elapsed = Sweep.duration
            }
        }
    }

    nonisolated struct Sweep: View, Animatable {
        static let pass = 0.22
        private static let halfLife = 0.03
        static let duration = pass + halfLife * 8

        let size: CGSize
        let focused: Bool
        var elapsed: Double
        var animatableData: Double {
            get { elapsed }
            set { elapsed = newValue }
        }

        var scene: SiloCore.Scene {
            var outline = SiloCore.Scene(size: size)
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 0.85, dy: 0.85)
            guard rect.width > 0, rect.height > 0 else { return outline }
            outline.draw(.outline(rect, width: focused ? 1.5 : 1),
                         ink: .phosphor, intensity: focused ? 0.92 : 0.4,
                         traceID: "inspector.border")
            guard elapsed < Self.duration else { return outline }
            var beam = Phosphor(halfLife: Self.halfLife, sweepDuration: Self.pass)
            beam.update(outline, mode: .beam, at: 0)
            return beam.frame(at: elapsed)
        }

        @MainActor var body: some View {
            SiloSurface(scene: scene, glow: focused ? 0.5 : 0.16)
        }
    }
}
