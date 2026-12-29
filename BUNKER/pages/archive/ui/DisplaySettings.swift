import SwiftUI

struct DisplaySettings: View {
    @State private var preview = 0
    private var preferences = DisplayPreferences()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Эффекты дисплея").terminalLabel(15, weight: .bold)
                Spacer()
                Button("Сбросить") {
                    let defaults = DisplayEffects()
                    preferences.lines = defaults.lines
                    preferences.glow = defaults.glow
                    preferences.lens = defaults.lens
                    preferences.beam = defaults.beam
                    #if DEBUG
                    if preferences.contrast != .increased { preferences.debugCurve = 0 }
                    #endif
                    preview += 1
                }.buttonStyle(.plain).foregroundStyle(Panel.mint)
            }
            Button { preview += 1 } label: {
                HStack {
                    Text("BUNKER   /   АБВ 012").terminalLabel(18)
                        .terminalGlow(color: Panel.mint, radius: 5)
                    Spacer()
                    ActivityBeam(size: 22)
                }
                .padding(16).background(Panel.well)
                .overlay { Rectangle().strokeBorder(Panel.mint) }
                .beamHighlight(true, duration: 0.5).id(preview)
            }
            .buttonStyle(.plain).foregroundStyle(Panel.mint)
            .accessibilityLabel("Повторить пример луча")
            level("Полосы текста", preferences.$lines)
                .disabled(preferences.contrast == .increased)
            level("Свечение", preferences.$glow)
            if ArchivePage.usesMetal(arguments: ProcessInfo.processInfo.arguments, canvas: TerminalSurface.useCanvas) {
                level("CRT-линза", preferences.$lens)
                    .disabled(preferences.contrast == .increased)
                #if DEBUG
                level("DEBUG · Изгиб", preferences.$debugCurve)
                    .disabled(preferences.contrast == .increased)
                Text("Дополнительный изгиб окна Metal. При сильном изгибе зоны клика могут сместиться относительно изображения.")
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
                #endif
            }
            Toggle("Анимация луча", isOn: preferences.$beam)
                .toggleStyle(.switch).disabled(preferences.reduceMotion)
                .onChange(of: preferences.beam) { preview += 1 }
            if preferences.reduceMotion { Text("В macOS включено уменьшение движения. Луч отключён.") }
            if preferences.contrast == .increased { Text("При повышенном контрасте полосы отключены.") }
        }
        .font(.system(size: 13, design: .monospaced))
        .foregroundStyle(Panel.light).tint(Panel.mint)
        .padding(20).frame(width: 400).background(Panel.base)
        .environment(\.displayEffects, preferences.current)
        .preferredColorScheme(.dark)
    }

    private func level(_ title: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(title).frame(width: 115, alignment: .leading)
            Slider(value: value, in: 0...1, step: 0.05).accessibilityLabel(title)
            Text(value.wrappedValue.formatted(.percent.precision(.fractionLength(0))))
                .frame(width: 48, alignment: .trailing)
        }
    }
}
