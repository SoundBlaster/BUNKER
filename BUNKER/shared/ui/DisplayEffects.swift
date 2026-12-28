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

    func beamHighlight(_ active: Bool, color: Color = Panel.mint,
                       duration: Double = 0.48) -> some View {
        overlay {
            if active {
                BeamHighlight(color: color, stripe: false, duration: duration)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// Only the highlight moves. Its underlying control is usable from the first frame.
struct BeamHighlight: View {
    @Environment(\.displayEffects) var effects
    @State private var start: Date?
    @State private var played = false
    let color: Color
    let stripe: Bool
    let duration: Double

    var body: some View {
        Color.clear.overlay {
            if let start, effects.beam {
                TimelineView(.animation) { frame in
                    Trace(progress: frame.date.timeIntervalSince(start) / duration,
                          color: color, stripe: stripe, glow: effects.glow)
                }
            } else if stripe {
                color
            }
        }
        // A newly inserted overlay can skip both endpoints of an implicit animation.
        // Drive only the moving trace and remove its clock when the pass ends.
        .task {
            guard !played else { return }
            played = true
            guard effects.beam else { return }
            start = Date()
            defer { start = nil }
            try? await Task.sleep(for: .seconds(duration))
        }
    }

    struct Trace: View {
        let progress: Double
        let color: Color
        let stripe: Bool
        let glow: Double
        @MainActor var body: some View {
            if stripe && progress >= 1 {
                color
            } else if progress >= 0, progress < 1 {
                Canvas { context, size in
                    var path = Path()
                    if stripe {
                        path.move(to: CGPoint(x: size.width / 2, y: 0))
                        path.addLine(to: CGPoint(x: size.width / 2, y: size.height))
                    } else {
                        path.addRect(CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2))
                    }
                    let end = stripe ? progress * 1.14 : 0.04 + progress * 1.16
                    if stripe {
                        context.stroke(path.trimmedPath(from: 0, to: min(1, end)),
                                       with: .color(color), lineWidth: size.width)
                    }
                    let tail = path.trimmedPath(from: max(0, end - 0.2), to: min(1, end))
                    let head = path.trimmedPath(from: max(0, end - (stripe ? 0.14 : 0.045)), to: min(1, end))
                    if glow > 0 {
                        var halo = context
                        halo.addFilter(.blur(radius: 3))
                        halo.stroke(tail, with: .color(color.opacity(glow)), lineWidth: 7)
                    }
                    context.stroke(tail, with: .color(color), lineWidth: 2.5)
                    context.stroke(head, with: .color(.white), lineWidth: 4)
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
    var focused = false
    @State private var replay = 0

    var body: some View {
        Color.clear.frame(width: width)
            .overlay {
                if active {
                    BeamHighlight(color: color, stripe: true, duration: 0.5)
                        .id(replay)
                }
            }
            .onChange(of: focused) {
                if focused && active { replay += 1 }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
