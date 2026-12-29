import SwiftUI

struct DisplayEffects: Equatable {
    var glow = 1.0
    var lines = 0.7
    var beamBrightness = 0.75
    var beam: Bool { beamBrightness > 0 }

    // Half scale matches the original pass. Above it, widen the saturated core.
    var beamGain: Double { beamBrightness * 2 }
    var lens = 0.0

    static func initialBeamBrightness(legacy: Bool?) -> Double {
        legacy == false ? 0 : Self().beamBrightness
    }

    func level(_ id: String) -> Double {
        switch id {
        case "beam": beamBrightness
        case "lens": lens
        case "lines": lines
        default: glow
        }
    }

    func resolved(reduceMotion: Bool, highContrast: Bool) -> Self {
        Self(glow: min(1, max(0, glow)), lines: highContrast ? 0 : min(1, max(0, lines)),
             beamBrightness: reduceMotion ? 0 : min(1, max(0, beamBrightness)), lens: highContrast ? 0 : min(1, max(0, lens)))
    }
}

extension EnvironmentValues {
    @Entry var displayEffects = DisplayEffects()
}

struct DisplayPreferences: DynamicProperty {
    @AppStorage("display.glow") var glow = DisplayEffects().glow
    @AppStorage("display.lines") var lines = DisplayEffects().lines
    @AppStorage("display.lens") var lens = DisplayEffects().lens
    // Read the legacy switch only as a fallback until the first brightness change.
    @AppStorage("display.beamBrightness") var beamBrightness =
        DisplayEffects.initialBeamBrightness(legacy: UserDefaults.standard.object(forKey: "display.beam") as? Bool)
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.colorSchemeContrast) var contrast

    var current: DisplayEffects {
        DisplayEffects(glow: glow, lines: lines, beamBrightness: beamBrightness, lens: lens)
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
                          color: color, glow: effects.glow, gain: effects.beamGain)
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
        var gain = 1.0
        @MainActor var body: some View {
            if progress >= 0, progress < 1 {
                Canvas { context, size in
                    context.opacity = min(1, gain)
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
                    context.stroke(head, with: .color(.white), lineWidth: 4 * max(1, gain))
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

    var gain = 1.0

    static func duration(height: CGFloat) -> TimeInterval {
        min(0.24, max(0.14, height / 380))
    }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let tip = min(14, max(6, height * 0.16)) * max(1, gain)
            VStack(spacing: 0) {
                color.frame(height: height)
                LinearGradient(colors: [color, .white, .white, color.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: tip)
                    .opacity(min(1, gain))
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
                StripePass(color: color, progress: finished ? 1 : 0, glow: effects.glow, gain: effects.beamGain)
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

/// Indeterminate work only. Keep the system progress semantics and label.
struct BeamActivityStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        DelayedActivity {
            VStack(spacing: 8) {
                ActivityBeam()
                configuration.label?.terminalLabel(14).foregroundStyle(Panel.mint)
            }
        }
    }
}

/// The task belongs to this wait. Removing the view cancels it before a short
/// operation can start a timeline or flash its label.
struct DelayedActivity<Indicator: View>: View {
    @State private var visible = false
    @ViewBuilder let content: () -> Indicator

    var body: some View {
        Color.clear
            .overlay { if visible { content() } }
            .task { await ActivityBeam.afterOneOrbit { visible = true } }
    }
}

struct ActivityBeam: View {
    static let period = 1.2

    static func afterOneOrbit(_ show: () -> Void) async {
        do {
            try await Task.sleep(for: .seconds(period))
            try Task.checkCancellation()
            show()
        } catch { return }
    }

    @Environment(\.displayEffects) private var effects
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    var size: CGFloat = 36

    var body: some View {
        Group {
            if effects.beam && !reduceMotion && scene == .active {
                TimelineView(.animation) { frame in
                    let time = frame.date.timeIntervalSinceReferenceDate
                    Orbit(phase: time.truncatingRemainder(dividingBy: Self.period) / Self.period, glow: effects.glow, gain: effects.beamGain)
                }
            } else {
                Orbit(phase: 0.125, glow: effects.glow)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    struct Orbit: View {
        let phase: Double
        let glow: Double
        var gain = 1.0

        // Linear distance along the perimeter keeps the speed constant through corners.
        static func point(_ phase: Double, in box: CGRect) -> CGPoint {
            let t = (phase - floor(phase)) * 4
            switch t {
            case ..<1: return CGPoint(x: box.minX + box.width * t, y: box.minY)
            case ..<2: return CGPoint(x: box.maxX, y: box.minY + box.height * (t - 1))
            case ..<3: return CGPoint(x: box.maxX - box.width * (t - 2), y: box.maxY)
            default: return CGPoint(x: box.minX, y: box.maxY - box.height * (t - 3))
            }
        }

        var body: some View {
            Canvas { context, size in
                let pad = size.width / 6
                let box = CGRect(origin: .zero, size: size).insetBy(dx: pad, dy: pad)
                let tip = Self.point(phase, in: box)
                let angle = Angle(radians: atan2(tip.y - box.midY, tip.x - box.midX))
                let gradient = Gradient(stops: [
                    .init(color: Panel.rule, location: 0),
                    .init(color: Panel.rule, location: 0.58),
                    .init(color: Panel.mint, location: 0.94),
                    .init(color: .white, location: 1)
                ])
                let trail = GraphicsContext.Shading.conicGradient(gradient,
                    center: CGPoint(x: box.midX, y: box.midY), angle: angle)
                let track = Path(box)
                let radius = max(1.5, size.width / 16) * max(1, gain)
                let core = Path(ellipseIn: CGRect(x: tip.x - radius, y: tip.y - radius,
                                                  width: radius * 2, height: radius * 2))
                context.stroke(track, with: .color(Panel.rule), lineWidth: 1)
                context.opacity = min(1, gain)
                if glow > 0 {
                    var halo = context
                    halo.opacity *= glow
                    halo.addFilter(.blur(radius: pad * 0.48))
                    halo.stroke(track, with: trail, lineWidth: 3)
                    halo.fill(core, with: .color(Panel.mint))
                }
                context.stroke(track, with: trail, lineWidth: max(1, size.width / 24))
                context.fill(core, with: .color(.white))
            }
        }
    }
}
