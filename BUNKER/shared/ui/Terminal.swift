import Metal
import SiloCanvas
import SiloComponents
import SiloCore
import SiloZeroKit
import SwiftUI

enum Panel {
    static let base = Color(red: 0.012, green: 0.047, blue: 0.063)
    static let well = Color(red: 0.023, green: 0.076, blue: 0.090)
    static let mint = Color(red: 0.326, green: 0.90, blue: 0.724)
    static let blue = Color(red: 0.40, green: 0.81, blue: 0.96)
    static let light = Color(red: 0.80, green: 0.94, blue: 0.98)
    static let body = Color(red: 0.73, green: 0.86, blue: 0.89)
    static let dim = Color(red: 0.47, green: 0.68, blue: 0.70)
    static let amber = Color(red: 1, green: 0.85, blue: 0.54)
    static let rule = mint.opacity(0.31)

    static func role(_ key: String?) -> String {
        switch key {
        case "title": "Заголовок"
        case "user": "Вы"
        case "assistant": "ChatGPT"
        default: key ?? "Диалог"
        }
    }

    static func count(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "ru_RU")))
    }

    static func date(_ value: Date?) -> String {
        guard let value else { return "—" }
        return value.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year(.twoDigits)
            .locale(Locale(identifier: "ru_RU")))
    }
}

/// Keep the pattern local to the glyphs so it scrolls with the text.
/// Native text still owns layout, selection, copying and input.
private struct GlyphMask: View {
    let size: CGFloat
    var strength = 1.0
    @Environment(\.displayEffects) var effects
    @Environment(\.displayScale) private var scale
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast == .increased || effects.lines == 0 {
            Color.white
        } else {
            Canvas { context, bounds in
                // One dim pixel per period. Snap to the display grid to prevent
                // a beat pattern between the mask and the text while scrolling.
                let depth = GlyphLines(strength: effects.lines).depth(at: size) * strength
                let pitch = max(2, (GlyphLines.pitch * scale).rounded()) / scale
                let full = Path(CGRect(origin: .zero, size: bounds))
                context.fill(full, with: .color(.white.opacity(1 - depth)))
                var bands = Path()
                for y in stride(from: CGFloat.zero, to: bounds.height, by: pitch) {
                    bands.addRect(CGRect(x: 0, y: y, width: bounds.width, height: pitch - 1 / scale))
                }
                context.fill(bands, with: .color(.white), style: FillStyle(antialiased: false))
            }
        }
    }
}

extension View {
    func terminalLabel(_ size: CGFloat = 12, weight: Font.Weight = .medium) -> some View {
        font(.system(size: size, weight: weight, design: .monospaced))
            .textCase(.uppercase)
            .mask { GlyphMask(size: size) }
    }

    func terminalContent(_ size: CGFloat, weight: Font.Weight = .medium) -> some View {
        let strength = weight == .regular ? 0.55 : 0.85
        return font(.system(size: size, weight: weight, design: .monospaced))
            .mask { GlyphMask(size: size, strength: strength) }
    }
}

/// SiloButton draws its own caption in condensed type. Keep its hit target and
/// button geometry, and supply the terminal caption separately.
struct TerminalButton: SiloComponent {
    let title: String
    let id: String
    var label: String?
    let filled: Bool
    let size: CGFloat

    func render(in layout: inout SiloLayout) {
        SiloButton("", id: id, label: label ?? title, style: filled ? .filled : .outline)
            .render(in: &layout)
        SiloText(title.uppercased(), in: layout.bounds.insetBy(dx: 6, dy: 2), size: size,
                 ink: filled ? .background : .phosphor, alignment: .center, font: .terminal)
            .render(in: &layout)
    }
}

/// Only the display list changes renderer. Native views and SiloInteractionLayer
/// keep ownership of focus, accessibility and input.
struct TerminalSurface: View {
    static let useCanvas = ProcessInfo.processInfo.arguments.contains("--canvas")
        || MTLCreateSystemDefaultDevice() == nil

    let scene: SiloCore.Scene
    let glow: Double
    @Environment(\.displayEffects) private var effects
    var linesEnabled = true

    var body: some View {
        let lines = GlyphLines(strength: linesEnabled ? effects.lines : 0)
        Group {
            if Self.useCanvas {
                SiloSurface(scene: scene, glow: glow * effects.glow, lines: lines)
            } else {
                SiloMetalSurface(scene: scene, glow: glow * effects.glow, motion: .instant, lines: lines)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The same SiloUI display list draws static instruments and actionable controls.
struct Instrument: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let glow: Double
    let content: () -> [any SiloComponent]

    init(glow: Double = 0.34, @SiloBuilder content: @escaping () -> [any SiloComponent]) {
        self.glow = glow
        self.content = content
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = SiloLayout(size: proxy.size) { content() }
            TerminalSurface(scene: layout.scene, glow: glow, linesEnabled: contrast != .increased)
        }
    }
}

struct Rail: View {
    var body: some View {
        // A solid rule needs no separate Metal drawable.
        Panel.mint
            .frame(height: 3)
            .terminalGlow(color: Panel.mint.opacity(0.5), radius: 4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct SectionBar: View {
    let title: String
    let value: String

    var body: some View {
        Instrument {
            SiloShape(ink: .phosphor, intensity: 0.115) { .fill($0) }
            SiloHStack(spacing: 12) {
                SiloText(title.uppercased(), size: 14, ink: .phosphor, font: .terminal)
                    .frame(width: 100, height: 19)
                SiloShape(ink: .phosphor, intensity: 0.47) { .hatch($0, spacing: 4) }.frame(height: 7)
                SiloText(value, size: 13, ink: .highlight, alignment: .trailing, font: .terminal)
                    .frame(width: max(36, CGFloat(value.count) * 8.6), height: 17)
            }
            .padding(horizontal: 12)
        }
        .frame(height: 32)
        .overlay(alignment: .bottom) { Panel.rule.frame(height: 1) }
        .accessibilityElement()
        .accessibilityLabel(title + " " + value)
    }
}

struct Tool: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(hover ? Panel.light : Panel.mint)
                .frame(width: 31, height: 28)
                .background(Panel.mint.opacity(hover ? 0.17 : 0))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct Notice: View {
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 12) {
            Text(title).terminalLabel(19, weight: .semibold).foregroundStyle(Panel.light)
            Text(detail).terminalContent(14).foregroundStyle(Panel.dim).lineSpacing(4)
                .multilineTextAlignment(.center).frame(maxWidth: 490)
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MarkedText: View {
    let text: String
    let term: String
    var body: some View {
        Text(Self.mark(text, term: term))
    }

    static func mark(_ text: String, term: String) -> AttributedString {
        var output = AttributedString(text)
        guard !term.isEmpty else { return output }
        var start = output.startIndex
        while start < output.endIndex,
              let range = output[start...].range(of: term, options: .caseInsensitive),
              !range.isEmpty {
            output[range].foregroundColor = Panel.amber
            output[range].backgroundColor = Panel.amber.opacity(0.14)
            start = range.upperBound
        }
        return output
    }
}
