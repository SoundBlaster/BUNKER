import Foundation
import CoreGraphics
import ImageIO

// Compare in sRGB after averaging 8 x 8 physical pixels (4 pt).
// Report each pane separately so large black margins cannot hide a missing pane.
func pixels(_ url: URL) -> [UInt8] {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          image.width == 2280, image.height == 1528 else {
        fatalError("Expected 2280 x 1528 image at \(url.path)")
    }
    var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
    data.withUnsafeMutableBytes { bytes in
        let context = CGContext(data: bytes.baseAddress, width: image.width, height: image.height,
                                bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return data
}

func error(_ a: [UInt8], _ b: [UInt8], x: Range<Int>, y: Range<Int>) -> Double {
    var total = 0, count = 0
    for top in stride(from: y.lowerBound * 2, through: y.upperBound * 2 - 8, by: 8) {
        for left in stride(from: x.lowerBound * 2, through: x.upperBound * 2 - 8, by: 8) {
            for channel in 0..<3 {
                var delta = 0
                for j in top..<(top + 8) {
                    for i in left..<(left + 8) {
                        let index = (j * 2280 + i) * 4 + channel
                        delta += Int(a[index]) - Int(b[index])
                    }
                }
                total += abs(delta)
                count += 64
            }
        }
    }
    return Double(total) / Double(count)
}

guard CommandLine.arguments.count == 2 else { fatalError("Pass the BUNKER_DEMO_PNG output prefix") }
for scene in ["recent", "inspector", "next", "empty", "index", "keys"] {
    let original = pixels(URL(filePath: "Docs/screens/\(scene).png"))
    let candidate = pixels(URL(filePath: "\(CommandLine.arguments[1]).\(scene).png"))
    let split = scene != "inspector" ? 414 : 298
    let end = scene != "inspector" ? 1126 : 815
    var regions = [("toolbar", 14..<1126, 0..<165), ("results", 14..<split, 165..<714),
                   ("reader", split..<end, 165..<714), ("footer", 14..<1126, 714..<764)]
    if scene == "inspector" { regions.append(("inspector", end..<1126, 165..<714)) }
    if scene == "empty" || scene == "index" {
        // Limit the notice measurement to the centre, excluding blank space.
        regions = [("toolbar", 14..<1126, 0..<165), ("notice", 310..<830, 350..<530),
                   ("footer", 14..<1126, 714..<764)]
    }
    if scene == "keys" {
        regions = [("guide", 162..<978, 125..<639)]
    }
    for (name, x, y) in regions {
        let value = error(original, candidate, x: x, y: y)
        print(scene, name, String(format: "%.2f", value))
    }
}
