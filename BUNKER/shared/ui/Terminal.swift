import SiloCanvas
import SiloComponents
import SiloCore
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
    static let mono = Font.system(size: 12, weight: .medium, design: .monospaced)
    static let label = Font.system(size: 14, weight: .semibold).width(.condensed)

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

/// The same SiloUI display list draws static instruments and actionable controls.
struct Instrument: View {
    let glow: Double
    let content: () -> [any SiloComponent]

    init(glow: Double = 0.34, @SiloBuilder content: @escaping () -> [any SiloComponent]) {
        self.glow = glow
        self.content = content
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = SiloLayout(size: proxy.size) { content() }
            SiloSurface(scene: layout.scene, glow: glow, lines: GlyphLines(strength: 0.48))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct Rail: View {
    var body: some View {
        Instrument(glow: 0.55) {
            SiloShape(ink: .phosphor, intensity: 0.95) { .fill($0) }
        }
        .frame(height: 3)
        .shadow(color: Panel.mint.opacity(0.5), radius: 4)
    }
}

struct SectionBar: View {
    let title: String
    let value: String

    var body: some View {
        Instrument {
            SiloShape(ink: .phosphor, intensity: 0.115) { .fill($0) }
            SiloHStack(spacing: 12) {
                SiloText(title, size: 14, ink: .phosphor).frame(width: 100, height: 19)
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
            Text(title).font(.system(size: 20, weight: .medium).width(.condensed)).foregroundStyle(Panel.light)
            Text(detail).font(.system(size: 14)).foregroundStyle(Panel.dim).lineSpacing(4)
                .multilineTextAlignment(.center).frame(maxWidth: 385)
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
