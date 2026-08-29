// Generates the TypeSpeed app icon (a speedometer/tachometer mark) as PNGs for
// an .appiconset, plus a standalone icon.png preview. Pure CoreGraphics, no
// window server needed.
//
//   swift tools/make_icon.swift [outputDir]
//
// Default outputDir: TypeSpeed/Assets.xcassets/AppIcon.appiconset

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let outDir = args.count > 1
    ? args[1]
    : FileManager.default.currentDirectoryPath + "/TypeSpeed/Assets.xcassets/AppIcon.appiconset"

try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

// MARK: - Drawing

func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

func draw(size S: CGFloat) -> CGImage {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: Int(S), height: Int(S),
        bitsPerComponent: 8, bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)

    // macOS icon: art sits in a rounded square with padding around it.
    let inset = S * 0.085
    let art = CGRect(x: inset, y: inset, width: S - inset * 2, height: S - inset * 2)
    let radius = art.width * 0.2237  // Big Sur "squircle"-ish corner

    // Drop shadow under the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -S * 0.012),
                  blur: S * 0.03,
                  color: CGColor(gray: 0, alpha: 0.28))
    let tilePath = CGPath(roundedRect: art, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Background gradient (indigo -> bright blue), clipped to the tile.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let grad = CGGradient(colorsSpace: cs, colors: [
        CGColor(red: 0.36, green: 0.40, blue: 1.00, alpha: 1),   // #5C66FF
        CGColor(red: 0.13, green: 0.55, blue: 0.96, alpha: 1),   // #218CF5
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(grad,
                           start: CGPoint(x: art.minX, y: art.maxY),
                           end: CGPoint(x: art.minX, y: art.minY),
                           options: [])

    // Soft top highlight.
    let hi = CGGradient(colorsSpace: cs, colors: [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.22),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0),
    ] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(hi,
                           startCenter: CGPoint(x: art.midX, y: art.maxY),
                           startRadius: 0,
                           endCenter: CGPoint(x: art.midX, y: art.maxY),
                           endRadius: art.width * 0.9,
                           options: [])
    ctx.restoreGState()

    // MARK: Gauge

    let center = CGPoint(x: art.midX, y: art.minY + art.height * 0.560)
    let gaugeR = art.width * 0.330
    let lineW = art.width * 0.072

    // Sweep across the top: from 205° round to -25° (clockwise), a 230° arc.
    let startAngle = CGFloat(205) * .pi / 180
    let endAngle = CGFloat(-25) * .pi / 180
    func angle(at t: CGFloat) -> CGFloat { startAngle + (endAngle - startAngle) * t }

    ctx.setLineCap(.round)

    // Single clean arc.
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
    ctx.setLineWidth(lineW)
    ctx.addArc(center: center, radius: gaugeR, startAngle: startAngle, endAngle: endAngle, clockwise: true)
    ctx.strokePath()

    // Tick marks just inside the arc.
    let ticks = 8
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.55))
    ctx.setLineWidth(art.width * 0.015)
    for i in 0...ticks {
        let a = angle(at: CGFloat(i) / CGFloat(ticks))
        let inner = gaugeR - lineW * 1.05
        let outer = gaugeR - lineW * 1.95
        ctx.move(to: CGPoint(x: center.x + cos(a) * inner, y: center.y + sin(a) * inner))
        ctx.addLine(to: CGPoint(x: center.x + cos(a) * outer, y: center.y + sin(a) * outer))
    }
    ctx.strokePath()

    // Needle -> points to ~78% of the sweep (fast).
    let needleAngle = angle(at: 0.78)
    let needleLen = gaugeR * 0.86
    let tip = CGPoint(x: center.x + cos(needleAngle) * needleLen,
                      y: center.y + sin(needleAngle) * needleLen)
    let backLen = gaugeR * 0.16
    let perp = needleAngle + .pi / 2
    let baseHalf = art.width * 0.030
    let b1 = CGPoint(x: center.x + cos(perp) * baseHalf - cos(needleAngle) * backLen,
                     y: center.y + sin(perp) * baseHalf - sin(needleAngle) * backLen)
    let b2 = CGPoint(x: center.x - cos(perp) * baseHalf - cos(needleAngle) * backLen,
                     y: center.y - sin(perp) * baseHalf - sin(needleAngle) * backLen)
    ctx.beginPath()
    ctx.move(to: tip); ctx.addLine(to: b1); ctx.addLine(to: b2); ctx.closePath()
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fillPath()

    // Hub.
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: center.x - art.width * 0.050,
                               y: center.y - art.width * 0.050,
                               width: art.width * 0.10, height: art.width * 0.10))
    ctx.setFillColor(CGColor(red: 0.16, green: 0.52, blue: 0.95, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: center.x - art.width * 0.020,
                               y: center.y - art.width * 0.020,
                               width: art.width * 0.040, height: art.width * 0.040))

    // MARK: A row of three keycaps below the gauge — signals "keyboard".
    let keyH = art.width * 0.150
    let keyW = art.width * 0.190
    let gap = art.width * 0.055
    let rowW = keyW * 3 + gap * 2
    let rowY = art.minY + art.height * 0.085
    for i in 0..<3 {
        let kx = art.midX - rowW / 2 + CGFloat(i) * (keyW + gap)
        let r = CGRect(x: kx, y: rowY, width: keyW, height: keyH)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: keyW * 0.26, cornerHeight: keyW * 0.26, transform: nil))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: i == 1 ? 1.0 : 0.82))
        ctx.fillPath()
    }

    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to path: String) {
    let url = URL(fileURLWithPath: path)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("cannot create \(path)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
    print("wrote \(path)")
}

// MARK: - Emit

struct Entry { let name: String; let px: Int }
let entries: [Entry] = [
    .init(name: "icon_16x16.png", px: 16),
    .init(name: "icon_16x16@2x.png", px: 32),
    .init(name: "icon_32x32.png", px: 32),
    .init(name: "icon_32x32@2x.png", px: 64),
    .init(name: "icon_128x128.png", px: 128),
    .init(name: "icon_128x128@2x.png", px: 256),
    .init(name: "icon_256x256.png", px: 256),
    .init(name: "icon_256x256@2x.png", px: 512),
    .init(name: "icon_512x512.png", px: 512),
    .init(name: "icon_512x512@2x.png", px: 1024),
]

var cache: [Int: CGImage] = [:]
for e in entries {
    let img = cache[e.px] ?? draw(size: CGFloat(e.px))
    cache[e.px] = img
    writePNG(img, to: outDir + "/" + e.name)
}

let contents = """
{
  "images" : [
    { "idiom" : "mac", "scale" : "1x", "size" : "16x16", "filename" : "icon_16x16.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "16x16", "filename" : "icon_16x16@2x.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "32x32", "filename" : "icon_32x32.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "32x32", "filename" : "icon_32x32@2x.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "128x128", "filename" : "icon_128x128.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "128x128", "filename" : "icon_128x128@2x.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "256x256", "filename" : "icon_256x256.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "256x256", "filename" : "icon_256x256@2x.png" },
    { "idiom" : "mac", "scale" : "1x", "size" : "512x512", "filename" : "icon_512x512.png" },
    { "idiom" : "mac", "scale" : "2x", "size" : "512x512", "filename" : "icon_512x512@2x.png" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
"""
try! contents.write(toFile: outDir + "/Contents.json", atomically: true, encoding: .utf8)
print("wrote \(outDir)/Contents.json")

// Standalone preview next to the project.
writePNG(draw(size: 512), to: FileManager.default.currentDirectoryPath + "/tools/icon-preview.png")
