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
                BeamHighlight(color: color, duration: duration)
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
    let duration: Double

    var body: some View {
        Color.clear.overlay {
            if let start, effects.beam {
                TimelineView(.animation) { frame in
                    Trace(progress: frame.date.timeIntervalSince(start) / duration,
                          color: color, glow: effects.glow)
                }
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
        let glow: Double
        @MainActor var body: some View {
            if progress >= 0, progress < 1 {
                Canvas { context, size in
                    let path = Path(CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2))
                    let end = 0.04 + progress * 1.16
                    let tail = path.trimmedPath(from: max(0, end - 0.2), to: min(1, end))
                    let head = path.trimmedPath(from: max(0, end - 0.045), to: min(1, end))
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

/// Translate a single strip. Only the offset changes during the pass.
struct StripePass: View {
    let color: Color
    let progress: Double
    let glow: Double

    static func duration(height: CGFloat) -> TimeInterval {
        min(0.24, max(0.14, height / 380))
    }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let tip = min(14, max(6, height * 0.16))
            VStack(spacing: 0) {
                color.frame(height: height)
                LinearGradient(colors: [color, .white, .white, color.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: tip)
                    .shadow(color: color.opacity(glow), radius: glow > 0 ? 3 : 0)
            }
            .offset(y: (progress - 1) * (height + tip))
        }
        .clipped()
    }
}

private struct AnimatedStripe: View {
    @Environment(\.displayEffects) private var effects
    @State private var finished = false
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            if effects.beam {
                StripePass(color: color, progress: finished ? 1 : 0, glow: effects.glow)
                    .onAppear {
                        withAnimation(.linear(duration: StripePass.duration(height: geometry.size.height))) {
                            finished = true
                        }
                    }
            } else {
                color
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
                    AnimatedStripe(color: color)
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
