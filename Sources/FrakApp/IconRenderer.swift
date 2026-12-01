import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Procedural 1024x1024 macOS app icon for Frak! evoking the classic BBC Micro sky-island scene.
enum IconRenderer {
    static func write(to path: String) {
        let px = 1024
        var bytes = [UInt8](repeating: 0, count: px * px * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: &bytes, width: px, height: px, bitsPerComponent: 8, bytesPerRow: px * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.clear(CGRect(x: 0, y: 0, width: px, height: px))

        let pad: CGFloat = 100
        let side = CGFloat(px) - pad * 2
        let squircle = CGPath(roundedRect: CGRect(x: pad, y: pad, width: side, height: side),
                              cornerWidth: side * 0.223, cornerHeight: side * 0.223, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.55))
        ctx.addPath(squircle)
        ctx.setFillColor(CGColor(srgbRed: 0.04, green: 0.78, blue: 0.95, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(squircle)
        ctx.clip()

        // Electric BBC cyan sky gradient
        let skyCols = [
            CGColor(srgbRed: 0.04, green: 0.78, blue: 0.95, alpha: 1),
            CGColor(srgbRed: 0.34, green: 0.96, blue: 1.00, alpha: 1)
        ] as CFArray
        let bg = CGGradient(colorsSpace: cs, colors: skyCols, locations: [0, 1])!
        ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 120), options: [])

        let atlas = Atlas.build()
        let data = Data(atlas.pixels) as CFData
        if let dp = CGDataProvider(data: data),
           let atlasCG = CGImage(width: atlas.width, height: atlas.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                 bytesPerRow: atlas.width * 4, space: cs,
                                 bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                 provider: dp, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
            func drawAtlas(_ name: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, flipX: Bool = false) {
                let r = atlas.rect(name)
                let srcPx = CGRect(
                    x: CGFloat(r.uv.x) * CGFloat(atlas.width),
                    y: CGFloat(r.uv.y) * CGFloat(atlas.height),
                    width: CGFloat(r.uv.z - r.uv.x) * CGFloat(atlas.width),
                    height: CGFloat(r.uv.w - r.uv.y) * CGFloat(atlas.height)
                )
                if let sub = atlasCG.cropping(to: srcPx) {
                    ctx.saveGState()
                    if flipX {
                        ctx.translateBy(x: x, y: y)
                        ctx.scaleBy(x: -1, y: 1)
                        ctx.draw(sub, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
                    } else {
                        ctx.draw(sub, in: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
                    }
                    ctx.restoreGState()
                }
            }

            // Iconic magenta-lipped golden basket pods
            for col in 0..<7 {
                drawAtlas("tileStone", x: 185 + CGFloat(col) * 108, y: 205, w: 110, h: 110)
            }
            // Giant magenta Scrubbly on the right side
            drawAtlas("scrubbly", x: 750, y: 390, w: 230, h: 250)

            // Trogg throwing yo-yo cleanly on the left
            ctx.setStrokeColor(CGColor(srgbRed: 0.04, green: 0.04, blue: 0.08, alpha: 1))
            ctx.setLineWidth(14)
            ctx.move(to: CGPoint(x: 375, y: 395))
            ctx.addLine(to: CGPoint(x: 590, y: 395))
            ctx.strokePath()
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 0.96, blue: 0.45, alpha: 1))
            ctx.setLineWidth(6)
            ctx.move(to: CGPoint(x: 375, y: 395))
            ctx.addLine(to: CGPoint(x: 590, y: 395))
            ctx.strokePath()
            drawAtlas("yoyo", x: 590, y: 395, w: 94, h: 72)
            drawAtlas("troggThrowR", x: 300, y: 382, w: 220, h: 268)

            // Key, Bulb & "FRAK!" comic burst up in sky
            drawAtlas("key", x: 240, y: 740, w: 160, h: 72)
            drawAtlas("frakBubble", x: 545, y: 745, w: 360, h: 136)
            drawAtlas("lightBulb", x: 795, y: 700, w: 112, h: 138)
        }

        ctx.restoreGState()
        ctx.addPath(squircle)
        ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 0.18, blue: 0.86, alpha: 0.75))
        ctx.setLineWidth(5)
        ctx.strokePath()

        guard let img = ctx.makeImage() else { return }
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
        }
    }
}
