import AppKit
import CoreGraphics

let outputDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
let fm = FileManager.default
try? fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

func makeIcon(size: Int) -> Data? {
    let sz = CGFloat(size)
    let scale = sz / 1024.0
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.scaleBy(x: scale, y: scale)
    ctx.setShouldAntialias(true)

    // Soft shadow behind the rounded square.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 28, color: CGColor(red: 0, green: 0.25, blue: 0.1, alpha: 0.28))
    let card = CGPath(roundedRect: CGRect(x: 90, y: 90, width: 844, height: 844), cornerWidth: 190, cornerHeight: 190, transform: nil)
    ctx.addPath(card)
    ctx.setFillColor(CGColor(red: 0.15, green: 0.62, blue: 0.3, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Green gradient body.
    ctx.saveGState()
    ctx.addPath(card)
    ctx.clip()
    let colors = [
        CGColor(red: 0.47, green: 0.89, blue: 0.50, alpha: 1),
        CGColor(red: 0.16, green: 0.68, blue: 0.35, alpha: 1),
        CGColor(red: 0.07, green: 0.52, blue: 0.27, alpha: 1),
    ] as CFArray
    let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 934), end: CGPoint(x: 512, y: 90), options: [])
    ctx.restoreGState()

    // White serif T.
    ctx.saveGState()
    let font = NSFont(name: "NewYork-Bold", size: 580) ?? NSFont(name: "Georgia-Bold", size: 580) ?? NSFont.systemFont(ofSize: 580, weight: .bold)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white,
    ]
    let text = "T" as NSString
    let textSize = text.size(withAttributes: attrs)
    let rect = CGRect(x: (1024 - textSize.width) / 2, y: (1024 - textSize.height) / 2 - 26, width: textSize.width, height: textSize.height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    text.draw(in: rect, withAttributes: attrs)
    NSGraphicsContext.restoreGraphicsState()
    ctx.restoreGState()

    guard let image = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: image)
    return rep.representation(using: .png, properties: [:])
}

let entries: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]
for (name, size) in entries {
    guard let data = makeIcon(size: size) else { fatalError("icon render failed") }
    try data.write(to: URL(fileURLWithPath: outputDir).appendingPathComponent(name))
}
print("Wrote \(entries.count) icon files to \(outputDir)")
