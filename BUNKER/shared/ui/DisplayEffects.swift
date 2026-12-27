import SwiftUI

struct DisplayEffects: Equatable {
    var glow = 1.0
    var lines = 0.7
    var beam = true

    func resolved(reduceMotion: Bool, highContrast: Bool) -> Self {
        Self(glow: min(1, max(0, glow)), lines: highContrast ? 0 : min(1, max(0, lines)),
             beam: beam && !reduceMotion)
    }
}

extension EnvironmentValues {
    @Entry var displayEffects = DisplayEffects()
}

struct DisplayPreferences: DynamicProperty {
    @AppStorage("display.glow") var glow = DisplayEffects().glow
    @AppStorage("display.lines") var lines = DisplayEffects().lines
    @AppStorage("display.beam") var beam = DisplayEffects().beam
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.colorSchemeContrast) var contrast

    var current: DisplayEffects {
        DisplayEffects(glow: glow, lines: lines, beam: beam)
            .resolved(reduceMotion: reduceMotion, highContrast: contrast == .increased)
    }
}

private struct TerminalGlow<Base: View>: View {
    @Environment(\.displayEffects) var effects
    let color: Color
    let radius: CGFloat
    let content: Base
    var body: some View {
        content.shadow(color: color.opacity(effects.glow), radius: effects.glow == 0 ? 0 : radius)
    }
}

extension View {
    func terminalGlow(color: Color, radius: CGFloat) -> some View {
        TerminalGlow(color: color, radius: radius, content: self)
    }

    func beamHighlight(_ active: Bool, color: Color = Panel.mint, stripe: Bool = false,
                       duration: Double = 0.30) -> some View {
        overlay {
            if active {
                BeamHighlight(color: color, stripe: stripe, duration: duration)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// Only the highlight moves. Its underlying control is usable from the first frame.
private struct BeamHighlight: View {
    @Environment(\.displayEffects) var effects
    @State private var progress = 0.0
    let color: Color
    let stripe: Bool
    let duration: Double

    var body: some View {
        Group {
            if effects.beam {
                Trace(progress: progress, color: color, stripe: stripe, glow: effects.glow)
            }
        }
        .onAppear {
            guard progress == 0 else { return }
            guard effects.beam else { progress = 1; return }
            withAnimation(.linear(duration: duration)) { progress = 1 }
        }
    }

    nonisolated struct Trace: View, Animatable {
        var progress: Double
        let color: Color
        let stripe: Bool
        let glow: Double
        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        @MainActor var body: some View {
            if progress > 0, progress < 1 {
                Canvas { context, size in
                    var path = Path()
                    if stripe {
                        path.move(to: CGPoint(x: size.width / 2, y: 0))
                        path.addLine(to: CGPoint(x: size.width / 2, y: size.height))
                    } else {
                        path.addRect(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1))
                    }
                    let end = progress * 1.2
                    let tail = path.trimmedPath(from: max(0, end - 0.2), to: min(1, end))
                    let head = path.trimmedPath(from: max(0, end - 0.04), to: min(1, end))
                    if glow > 0 {
                        var halo = context
                        halo.addFilter(.blur(radius: 3))
                        halo.stroke(tail, with: .color(color.opacity(glow)), lineWidth: 7)
                    }
                    context.stroke(tail, with: .color(color), lineWidth: 2.5)
                    context.stroke(head, with: .color(.white), lineWidth: 3)
                }
            }
        }
    }
}

/// A lazy row returning to the viewport should not replay its selection.
struct SelectionStripe: View {
    let active: Bool
    var color = Panel.mint
    var width: CGFloat = 3
    @State private var sweep = false

    var body: some View {
        color.frame(width: width)
            .opacity(active ? 1 : 0)
            .beamHighlight(active && sweep, color: color, stripe: true, duration: 0.22)
            .onChange(of: active) { sweep = active }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
