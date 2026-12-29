import CoreText
import Foundation
import SiloCore
import ZeroKitCore
import ZeroKitMac

/// Single-line archive controls. Vertical tuning is in em, positive downwards.
/// Keep the face, horizontal measurements and optical calibration together.
struct ControlFont {
    static let archive = ControlFont(role: .monoMedium, baselineShiftEm: 0)

    let role: FontRole
    let baselineShiftEm: CGFloat

    func baseline(center: CGFloat, font: CTFont) -> CGFloat {
        center + CTFontGetCapHeight(font) / 2 + CTFontGetSize(font) * baselineShiftEm
    }

    @MainActor
    func originY(_ text: String, in rect: CGRect, size: CGFloat, context: RenderContext) -> CGFloat {
        let font = context.atlas.font(role: role, sizePt: size)
        // drawText adds the shaped ascent (including fallback glyphs) and snaps
        // the resulting baseline once at the actual backing scale.
        let line = context.atlas.shapeLine(text: text, role: role, sizePt: size, scale: context.scale)
        return baseline(center: rect.midY, font: font) - CGFloat(line.ascentPt)
    }
}

@MainActor
extension RenderContext {
    func controlTitle(_ title: String, in rect: CGRect, x: CGFloat, size: CGFloat,
                      color: SIMD4<Float>, limit: CGFloat? = nil, clip: CGRect? = nil) {
        let profile = ControlFont.archive
        let y = profile.originY(title, in: rect, size: size, context: self)
        drawText(title, xPt: Float(x), yPt: Float(y), role: profile.role, sizePt: size,
                 color: color, maxWidthPt: limit, clipPt: clip)
    }
}

@MainActor
extension ZeroKitTextFieldController {
    func controlTextRect(in rect: CGRect, dx: CGFloat, dy: CGFloat, context: RenderContext) -> CGRect {
        // ZeroKit 1.3 draws a single line at textRect.midY - 0.58 em.
        // Move its whole editing area with the text, including caret and selection.
        let shown = currentText.isEmpty ? placeholder : currentText
        let y = ControlFont.archive.originY(shown, in: rect, size: fontSizePt, context: context)
        let offset = y + fontSizePt * 0.58 - rect.midY
        return rect.insetBy(dx: dx, dy: dy).offsetBy(dx: 0, dy: min(dy, max(-dy, offset)))
    }
}

@MainActor
extension RenderContext {
    func alignedTitle(_ title: String, in rect: CGRect, size: CGFloat,
                      alignment: SiloCore.Primitive.Alignment = .center,
                      color: SIMD4<Float>, clip: CGRect? = nil) {
        let width = atlas.measureWidth(text: title, role: ControlFont.archive.role, sizePt: size)
        let spare = max(0, rect.width - width)
        let offset: CGFloat = switch alignment {
        case .leading: 0
        case .center: spare / 2
        case .trailing: spare
        }
        controlTitle(title, in: rect, x: rect.minX + offset, size: size, color: color,
                     limit: rect.width, clip: clip)
    }
}
