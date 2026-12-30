import AppKit
import ZeroKitCore
import SiloComponents
import SiloCore
import SiloZeroKit

/// Local display lists contain no animation phase. Beam timing and hit dispatch
/// stay with the page that owns the canvas.
@MainActor
final class SearchPanels {
    let renderer = SiloSceneRenderer(insetBorders: true) { ink in
        switch ink {
        case .phosphor: MetalPalette.mint
        case .background: MetalPalette.rule
        case .cyan: MetalPalette.dim
        case .highlight: MetalPalette.light
        case .amber: MetalPalette.gold
        }
    }

    let indicator = SiloLayout(size: CGSize(width: 16, height: 16)) {
        SiloActivityIndicator()
    }

    lazy var keyboard = KeyboardPanel()

    private struct FooterKey: Equatable {
        let width: CGFloat
        let scale: Float
        let title: String
        let tint: SiloCore.Ink
        let fraction: Double?
        let activity: Bool
        let hints: String?
    }
    private var footerCache: (FooterKey, SiloLayout)?

    func footer(_ ctx: RenderContext, width: CGFloat, frame: SearchFrame,
                activity: Bool, hints: String) -> SiloLayout {
        let status = frame.syncStatus
        let title = status?.title ?? frame.elapsed.map { "\($0) МС" } ?? "ЛОКАЛЬНЫЙ АРХИВ"
        let tint: SiloCore.Ink = status == nil ? .cyan : status?.failed == true ? .amber : .phosphor
        let key = FooterKey(width: width, scale: ctx.scale, title: title, tint: tint,
                            fraction: status?.fraction, activity: activity, hints: status == nil ? hints : nil)
        if let footerCache, footerCache.0 == key { return footerCache.1 }

        let command = SiloButton("⌘/ СПРАВКА", id: "help", in: CGRect(x: width - 96, y: 0, width: 96, height: 30),
                                 label: "Справка ⌘/", style: .plain, ink: .highlight, size: 12, alignment: .leading, titleInset: 12)
        func widthOf(_ value: String) -> CGFloat {
            ctx.atlas.measureWidth(text: value, role: ControlFont.archive.role, sizePt: 12)
        }
        let bar = SiloLayout(size: CGSize(width: width, height: 30)) {
            SiloStatusBar("■  CHATGPTDIALOGS", message: title, captionWidth: 137,
                          trailingWidth: status?.fraction == nil ? 116 : 332,
                          ink: tint, activity: activity, activityInk: .background, action: command)
            if let fraction = status?.fraction {
                let track = CGRect(x: width - 318, y: 9, width: 200, height: 12)
                SiloLevelScale(steps: 20).bar(level: fraction, in: track, rounding: .down)
            } else if status == nil {
                let badge = hints.components(separatedBy: "   ")[0]
                let start = width - 104 - widthOf(hints)
                let badgeWidth = widthOf(badge)
                let x = start + badgeWidth + widthOf("   ")
                SiloShape(.fill(CGRect(x: start - 6, y: 5, width: badgeWidth + 12, height: 20)))
                SiloText(badge, in: CGRect(x: start, y: 5, width: badgeWidth, height: 20), size: 12, ink: .background)
                SiloText(String(hints.dropFirst(badge.count + 3)),
                         in: CGRect(x: x, y: 5, width: width - x, height: 20), size: 12, ink: .cyan)
            }
        }
        footerCache = (key, bar)
        return bar
    }
}

@MainActor
struct KeyboardPanel {
    static let size = CGSize(width: 816, height: 514)
    struct GuideRow {
        let id: String
        let key: String
        let title: String
        let frame: CGRect
    }

    let lines: [GuideRow]
    let layout: SiloLayout

    init() {
        var rows = [GuideRow]()
        for (column, entries) in [KeyboardGuide.left, KeyboardGuide.right].enumerated() {
            let x = CGFloat(21 + column * 412)
            var y: CGFloat = 54
            for (index, entry) in entries.enumerated() {
                if entry.0.isEmpty { y += 6 }
                let rect = CGRect(x: x, y: y, width: 360, height: 20)
                rows.append(GuideRow(id: "guide-\(column)-\(index)", key: entry.0, title: entry.1, frame: rect))
                y += 25
            }
        }
        lines = rows
        layout = SiloLayout(size: Self.size) {
            SiloPanel(border: nil) {
                SiloShape(.fill(CGRect(x: 0, y: 0, width: 816, height: 40)))
                SiloText("КЛАВИАТУРА", in: CGRect(x: 18, y: 0, width: 650, height: 40), size: 18, ink: .background)
                SiloButton("ESC   ЗАКРЫТЬ", id: "done", in: CGRect(x: 686, y: 0, width: 130, height: 40),
                           label: "Закрыть", style: .plain, ink: .background, size: 12, alignment: .leading, titleInset: 15)
                SiloShape(.fill(CGRect(x: 408, y: 54, width: 1, height: 412)), ink: .background)
                for line in rows {
                    let heading = line.key.isEmpty
                    if !heading {
                        SiloText(line.key.uppercased(), in: line.frame, size: 12, ink: .amber)
                    }
                    SiloText(line.title.uppercased(), in: line.frame.offsetBy(dx: heading ? 0 : 107, dy: 0),
                             size: heading ? 14 : 13, ink: heading ? .phosphor : .highlight)
                }
                SiloShape(.fill(CGRect(x: 0, y: 480, width: 816, height: 1)), ink: .background)
                SiloText("БУКВЫ И / РАБОТАЮТ ВНЕ ПОЛЕЙ ВВОДА.   ⌘/   СПРАВКА",
                         in: CGRect(x: 196, y: 480, width: 620, height: 34), size: 12, ink: .cyan)
            }
        }
    }
}
