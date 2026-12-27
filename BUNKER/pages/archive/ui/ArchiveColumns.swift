import CoreGraphics

/// Keep all three columns visible down to the minimum window width (890 pt).
struct ArchiveColumns {
    static let gap: CGFloat = 10
    let results: CGFloat
    let reader: CGFloat
    let inspector: CGFloat

    init(width: CGFloat, inspecting: Bool) {
        if inspecting {
            results = min(480, max(216, (width * 0.25).rounded()))
            inspector = min(416, max(272, (width * 0.275).rounded()))
        } else {
            results = min(max(345, width * 0.355), 565)
            inspector = 0
        }
        reader = max(0, width - results - inspector - Self.gap * (inspecting ? 2 : 1))
    }
}
