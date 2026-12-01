import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// Sprite registry combining:
/// 1) Authentic 1984 BBC Micro Mode 1 sprites decoded directly from the original disk bank (`bbc_*`).
/// 2) 8x Hi-Res thin-ink sprites with matching palette & silhouettes (`trogg*`, `scrubbly`, etc.).
/// 3) Additive lighting FX sprites and title marquee logo.
enum Art {
    typealias Add = (String, Int, Int, CGSize?, @escaping (CGContext) -> Void) -> Void

    static func register(_ add: Add) {
        let d64 = CGSize(width: 64, height: 64)
        let d48 = CGSize(width: 48, height: 48)

        // Solids & FX
        add("white", 8, 8, nil) { ctx in ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
        add("dot", 64, 64, d64) { drawDot($0) }
        add("ring", 96, 96, d64) { drawRing($0) }
        add("flare", 128, 128, d64) { drawFlare($0) }
        add("bolt", 96, 32, CGSize(width: 96, height: 32)) { drawBolt($0) }
        add("spark", 48, 24, CGSize(width: 48, height: 24)) { drawSpark($0) }
        add("vignetteBar", 64, 16, CGSize(width: 64, height: 16)) { drawVignetteBar($0) }
        add("reticle", 48, 48, CGSize(width: 32, height: 32)) { drawReticle($0) }

        // HUD Head icon + Marquee Logo
        add("bbc_troggHead", 112, 112, d48) { drawTroggHeadIcon($0) }
        add("logo", 1024, 280, CGSize(width: 1024, height: 280)) { drawLogo($0) }

        // Additive glow halos (used only in Modern HD / CRT modes)
        add("yoyoGlow", 96, 96, CGSize(width: 32, height: 32)) { drawYoYoGlow($0) }
        add("scrubblyGlow", 160, 160, d64) { drawScrubblyGlow($0) }
        add("pogletGlow", 160, 160, d64) { drawPogletGlow($0) }
        add("hooterGlow", 160, 160, d64) { drawHooterGlow($0) }
        add("balloonGlow", 128, 128, d48) { drawBalloonGlow($0) }
        add("daggerGlow", 128, 128, d48) { drawDaggerGlow($0) }
        add("keyGlow", 128, 128, d48) { drawKeyGlow($0) }
        add("lightBulbGlow", 128, 128, d48) { drawLightBulbGlow($0) }
        add("gemGlow", 128, 128, d48) { drawGemGlow($0) }

        // Register Hi-Res Thin-Ink HD sprites from SpriteBankData
        var hiImages: [String: CGImage] = [:]
        for (key, b64) in SpriteBankData.hiResSpritesPNG {
            if let data = Data(base64Encoded: b64) as CFData?,
               let src = CGImageSourceCreateWithData(data, nil),
               let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
                hiImages[key] = img
                addCGImage(key, img, add: add)
            }
        }
        // Convenient state/bridge aliases pointing at exact HD images
        let hiAliases: [(String, String)] = [
            ("troggIdle", "troggIdleR"),
            ("troggFall", "troggThrowR"),
            ("troggDead", "troggThrowR"),
            ("yoyo", "yoyo0"),
            ("dagger", "dagger0"),
            ("tileBridgeStone", "tileStone"),
            ("tileBridgeLog", "tileLog"),
            ("tileBridgeGirder", "tileGirder"),
            ("ladderChain", "ladderChainMid"),
        ]
        for (alias, target) in hiAliases {
            if let img = hiImages[target] { addCGImage(alias, img, add: add) }
        }
        if hiImages["troggHead"] == nil {
            add("troggHead", 112, 112, d48) { drawTroggHeadIcon($0) }
        }

        // Decode and register authentic 1984 BBC Micro Mode 1 sprites (`bbc_*`)
        if let bank = Data(base64Encoded: SpriteBankData.originalSpriteBankBase64) {
            let decoder = Mode1BankDecoder(bank: [UInt8](bank))
            let bbcSpecs: [(String, [Int])] = [
                ("bbc_troggWalkR0", [0x34]),
                ("bbc_troggWalkR1", [0x35]),
                ("bbc_troggWalkR2", [0x36]),
                ("bbc_troggWalkR3", [0x37]),
                ("bbc_troggWalkL0", [0x38]),
                ("bbc_troggWalkL1", [0x39]),
                ("bbc_troggWalkL2", [0x3A]),
                ("bbc_troggWalkL3", [0x3B]),
                ("bbc_troggThrowR", [0x3C]),
                ("bbc_troggThrowL", [0x3D]),
                ("bbc_troggClimb0", [0x13]),
                ("bbc_troggClimb1", [0x14]),
                ("bbc_troggIdle",   [0x35]),
                ("bbc_troggFall",   [0x3C]),
                ("bbc_troggDead",   [0x3C]),
                ("bbc_yoyo0",       [0x0D]),
                ("bbc_yoyo1",       [0x0E]),
                ("bbc_yoyo",        [0x0D]),
                ("bbc_scrubbly",    [0x12]),
                ("bbc_hooter",      [0x1D]),
                ("bbc_poglet",      [0x1E]),
                ("bbc_key",         [0x17]),
                ("bbc_gem",         [0x16]),
                ("bbc_lightBulb",   [0x23]),
                ("bbc_balloon",     [0x27]),
                ("bbc_dagger0",     [0x25]),
                ("bbc_dagger1",     [0x26]),
                ("bbc_dagger",      [0x25]),
                ("bbc_frakBubble",  [0x22]),
                ("bbc_tileStone",   [0x11]),
                ("bbc_tileBridgeStone", [0x11]),
                ("bbc_ladderWood",  [0x24]),
                ("bbc_tileLogLeft", [0x18, 0x1A]),
                ("bbc_tileLogMid0", [0x1A]),
                ("bbc_tileLogMid1", [0x1B]),
                ("bbc_tileLogMid2", [0x1C]),
                ("bbc_tileLogRight",[0x1A, 0x19]),
                ("bbc_tileLog",     [0x49]),
                ("bbc_tileBridgeLog",[0x49]),
                ("bbc_log44",       [0x44]),
                ("bbc_log45",       [0x45]),
                ("bbc_log46",       [0x46]),
                ("bbc_log47",       [0x47]),
                ("bbc_log48",       [0x48]),
                ("bbc_log49",       [0x49]),
                ("bbc_ladderRope",  [0x00]),
                ("bbc_tileGirder",  [0x15]),
                ("bbc_tileBridgeGirder", [0x15]),
                ("bbc_ladderChainTop", [0x21]),
                ("bbc_ladderChainMid", [0x20]),
                ("bbc_ladderChain",    [0x20]),
                ("bbc_ladderChainBot", [0x1F]),
            ]
            let bbcScale = 4
            for (name, ids) in bbcSpecs {
                if let cg = ids.count == 1 ? decoder.renderCGImage(spriteId: ids[0]) : decoder.renderJoinedHorizontal(ids: ids) {
                    add(name, cg.width * bbcScale, cg.height * bbcScale, nil) { ctx in
                        ctx.interpolationQuality = .none
                        ctx.setShouldAntialias(false)
                        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width * bbcScale, height: cg.height * bbcScale))
                    }
                }
            }
        }
    }

    private static func addCGImage(_ name: String, _ img: CGImage, add: Add) {
        add(name, img.width, img.height, nil) { ctx in
            ctx.interpolationQuality = .high
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        }
    }

    // MARK: - 1984 BBC Micro Mode 1 Sprite Decoder

    private struct Mode1BankDecoder {
        let bank: [UInt8]
        private static let count = 0x5C

        private struct Pixel { let x: Int; let yUp: Int; let c: UInt8 }

        private func s8(_ b: UInt8) -> Int { b < 128 ? Int(b) : Int(b) - 256 }

        private func collectDraws(spriteId: Int, bxBytes: Int = 0, byUp: Int = 0) -> [Pixel] {
            guard spriteId >= 0, spriteId < Self.count else { return [] }
            let dx = s8(bank[spriteId])
            let dy = s8(bank[0x5C + spriteId])
            let lo = Int(bank[0xB8 + spriteId])
            let hi = Int(bank[0x114 + spriteId])
            let wf = Int(bank[0x170 + spriteId])
            let h = Int(bank[0x1CC + spriteId])
            let w = wf & 0x7F
            let vflip = (wf & 0x80) != 0
            var out: [Pixel] = []

            if w == 0 {
                let off = lo | (hi << 8)
                for k in 0..<h {
                    let subId = Int(bank[off + k * 3])
                    let sdx = s8(bank[off + k * 3 + 1])
                    let sdy = s8(bank[off + k * 3 + 2])
                    out.append(contentsOf: collectDraws(spriteId: subId, bxBytes: bxBytes + sdx, byUp: byUp + sdy))
                }
                return out
            }

            let x0Bytes = bxBytes + dx
            let y0Up = byUp + dy
            if (hi & 0x80) != 0 { return [] }

            let off = lo | (hi << 8)
            for col in 0..<w {
                for row in 0..<h {
                    let srcRow = vflip ? row : (h - 1 - row)
                    let idx = off + col * h + srcRow
                    guard idx >= 0, idx < bank.count else { continue }
                    let byteVal = Int(bank[idx])
                    let y = y0Up + row
                    for p in 0..<4 {
                        let b0 = (byteVal >> (3 - p)) & 1
                        let b1 = (byteVal >> (7 - p)) & 1
                        let c = UInt8((b1 << 1) | b0)
                        if c != 0 {
                            out.append(Pixel(x: (x0Bytes + col) * 4 + p, yUp: y, c: c))
                        }
                    }
                }
            }
            return out
        }

        private func buildGrid(_ pts: [Pixel]) -> (w: Int, h: Int, grid: [UInt8])? {
            guard !pts.isEmpty else { return nil }
            let minX = pts.map(\.x).min()!
            let maxX = pts.map(\.x).max()!
            let minY = pts.map(\.yUp).min()!
            let maxY = pts.map(\.yUp).max()!
            let w = maxX - minX + 1
            let h = maxY - minY + 1
            var g = [UInt8](repeating: 0, count: w * h)
            for p in pts {
                let row = maxY - p.yUp
                let col = p.x - minX
                g[row * w + col] = p.c
            }
            return (w, h, g)
        }

        func renderCGImage(spriteId: Int) -> CGImage? {
            guard let (w, h, g) = buildGrid(collectDraws(spriteId: spriteId)) else { return nil }
            return makeImage(w: w, h: h, grid: g)
        }

        func renderJoinedHorizontal(ids: [Int]) -> CGImage? {
            let grids = ids.compactMap { buildGrid(collectDraws(spriteId: $0)) }
            guard !grids.isEmpty else { return nil }
            let h = grids.map(\.h).max()!
            let totalW = grids.map(\.w).reduce(0, +)
            var combined = [UInt8](repeating: 0, count: totalW * h)
            var xOff = 0
            for gr in grids {
                for r in 0..<gr.h {
                    for c in 0..<gr.w {
                        combined[r * totalW + xOff + c] = gr.grid[r * gr.w + c]
                    }
                }
                xOff += gr.w
            }
            return makeImage(w: totalW, h: h, grid: combined)
        }

        private func makeImage(w: Int, h: Int, grid: [UInt8]) -> CGImage? {
            let pad = 1
            let pw = w + pad * 2
            let ph = h + pad * 2
            var bytes = [UInt8](repeating: 0, count: pw * ph * 4)
            let pal: [(UInt8, UInt8, UInt8, UInt8)] = [
                (0, 0, 0, 0),
                (255, 0, 255, 255),
                (255, 255, 0, 255),
                (0, 0, 0, 255),
            ]
            for r in 0..<h {
                for c in 0..<w {
                    let cid = Int(grid[r * w + c])
                    if cid != 0 {
                        let o = ((r + pad) * pw + (c + pad)) * 4
                        let p = pal[cid]
                        bytes[o] = p.0; bytes[o + 1] = p.1; bytes[o + 2] = p.2; bytes[o + 3] = p.3
                    }
                }
            }
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            guard let dp = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
            return CGImage(
                width: pw, height: ph, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pw * 4,
                space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: dp, decode: nil, shouldInterpolate: false, intent: .defaultIntent
            )
        }
    }

    // MARK: - Helpers (FX, Icon & Marquee)

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    private static let ink = CGColor(srgbRed: 0.04, green: 0.04, blue: 0.07, alpha: 1)

    private static func path(_ pts: [(CGFloat, CGFloat)], close: Bool = true) -> CGMutablePath {
        let p = CGMutablePath()
        for (i, pt) in pts.enumerated() {
            if i == 0 { p.move(to: CGPoint(x: pt.0, y: pt.1)) }
            else { p.addLine(to: CGPoint(x: pt.0, y: pt.1)) }
        }
        if close { p.closeSubpath() }
        return p
    }

    private static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat = 0) -> CGPath {
        CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), transform: nil)
    }

    private static func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2), transform: nil)
    }

    private static func fill(_ ctx: CGContext, _ p: CGPath, _ c: CGColor) {
        ctx.addPath(p); ctx.setFillColor(c); ctx.fillPath()
    }

    private static func stroke(_ ctx: CGContext, _ p: CGPath, _ c: CGColor, _ w: CGFloat) {
        ctx.addPath(p); ctx.setStrokeColor(c); ctx.setLineWidth(w)
        ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
    }

    private static func line(_ ctx: CGContext, _ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ c: CGColor, _ w: CGFloat) {
        stroke(ctx, path([a, b], close: false), c, w)
    }

    private static func linear(_ ctx: CGContext, _ p: CGPath, _ cols: [CGColor], _ a: CGPoint, _ b: CGPoint, locations: [CGFloat]? = nil) {
        ctx.saveGState(); ctx.addPath(p); ctx.clip()
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: cols as CFArray, locations: locations)!
        ctx.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    private static func radial(_ ctx: CGContext, _ cols: [CGColor], center: CGPoint, radius: CGFloat, locations: [CGFloat]? = nil) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: cols as CFArray, locations: locations)!
        ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [.drawsAfterEndLocation])
    }

    private static func drawDot(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0.35), rgb(1, 1, 1, 0)], center: CGPoint(x: 32, y: 32), radius: 31, locations: [0, 0.35, 1])
    }

    private static func drawRing(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 1, 1, 0), rgb(1, 1, 1, 0.85), rgb(1, 1, 1, 0)], center: CGPoint(x: 32, y: 32), radius: 30, locations: [0.58, 0.84, 1.0])
    }

    private static func drawFlare(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 1, 1, 1), rgb(1, 1, 1, 0.35), rgb(1, 1, 1, 0)], center: CGPoint(x: 32, y: 32), radius: 28, locations: [0, 0.28, 1])
    }

    private static func drawBolt(_ ctx: CGContext) {
        linear(ctx, rect(0, 8, 96, 16, r: 8), [rgb(1, 1, 1, 0.1), rgb(1, 1, 1, 0.95), rgb(1, 1, 1, 0.1)],
               CGPoint(x: 48, y: 8), CGPoint(x: 48, y: 24))
    }

    private static func drawSpark(_ ctx: CGContext) {
        linear(ctx, oval(24, 12, 22, 5.5), [rgb(1, 1, 1, 0.15), rgb(1, 1, 1, 1), rgb(1, 1, 1, 0.15)],
               CGPoint(x: 2, y: 12), CGPoint(x: 46, y: 12))
    }

    private static func drawVignetteBar(_ ctx: CGContext) {
        linear(ctx, rect(0, 0, 64, 16), [rgb(1, 1, 1, 0), rgb(1, 1, 1, 0.95), rgb(1, 1, 1, 0)],
               CGPoint(x: 0, y: 8), CGPoint(x: 64, y: 8))
    }

    private static func drawReticle(_ ctx: CGContext) {
        let c = rgb(1, 1, 1, 0.95)
        line(ctx, (16, 4), (16, 11), c, 2.2); line(ctx, (16, 21), (16, 28), c, 2.2)
        line(ctx, (4, 16), (11, 16), c, 2.2); line(ctx, (21, 16), (28, 16), c, 2.2)
        stroke(ctx, circle(16, 16, 8), c, 1.5)
    }

    private static func drawTroggHeadIcon(_ ctx: CGContext) {
        let skinHi = rgb(1.00, 0.44, 0.94), skinMid = rgb(0.96, 0.10, 0.90)
        fill(ctx, circle(20, 22, 13), skinMid); stroke(ctx, circle(20, 22, 13), ink, 1.8)
        let hair = path([(26, 33), (12, 34), (6, 22), (8, 12), (16, 14), (20, 27)])
        fill(ctx, hair, rgb(0.04, 0.04, 0.06)); stroke(ctx, hair, ink, 1.6)
        let nose = rect(26, 20, 18, 7.5, r: 3.7)
        linear(ctx, nose, [skinHi, skinMid], CGPoint(x: 34, y: 27), CGPoint(x: 34, y: 20))
        stroke(ctx, nose, ink, 1.7)
        fill(ctx, circle(25.5, 27, 4.2), rgb(1, 0.94, 0.14)); stroke(ctx, circle(25.5, 27, 4.2), ink, 1.4)
        fill(ctx, circle(27.2, 27, 1.8), ink)
    }

    private static func drawYoYoGlow(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 0.94, 0.35, 0.9), rgb(0.25, 0.95, 1.0, 0)], center: CGPoint(x: 16, y: 16), radius: 16)
    }

    private static func drawScrubblyGlow(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 0.25, 0.9, 0.65), rgb(1, 0.1, 0.85, 0)], center: CGPoint(x: 32, y: 34), radius: 28)
    }

    private static func drawPogletGlow(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 0.35, 0.65, 0.6), rgb(1, 0.1, 0.35, 0)], center: CGPoint(x: 32, y: 32), radius: 26)
    }

    private static func drawHooterGlow(_ ctx: CGContext) {
        radial(ctx, [rgb(0.85, 0.35, 1, 0.6), rgb(0.6, 0.1, 1, 0)], center: CGPoint(x: 32, y: 34), radius: 28)
    }

    private static func drawBalloonGlow(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 0.25, 0.92, 0.55), rgb(1, 0.1, 0.8, 0)], center: CGPoint(x: 24, y: 25), radius: 22)
    }

    private static func drawDaggerGlow(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 0.92, 0.3, 0.6), rgb(1, 0.6, 0.1, 0)], center: CGPoint(x: 28, y: 24), radius: 20)
    }

    private static func drawKeyGlow(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 0.92, 0.25, 0.75), rgb(1, 0.65, 0.05, 0)], center: CGPoint(x: 24, y: 24), radius: 22)
    }

    private static func drawLightBulbGlow(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 0.96, 0.35, 0.8), rgb(1, 0.78, 0.1, 0)], center: CGPoint(x: 24, y: 18), radius: 23)
    }

    private static func drawGemGlow(_ ctx: CGContext) {
        radial(ctx, [rgb(1, 0.95, 0.25, 0.75), rgb(1, 0.72, 0.05, 0)], center: CGPoint(x: 24, y: 22), radius: 20)
    }

    private static func drawLogo(_ ctx: CGContext) {
        let slab = rect(28, 22, 968, 42, r: 10)
        linear(ctx, slab, [rgb(0.98, 0.24, 0.86), rgb(0.62, 0.08, 0.56)], CGPoint(x: 512, y: 64), CGPoint(x: 512, y: 22))
        stroke(ctx, slab, ink, 5.0)
        for rx in stride(from: 64 as CGFloat, through: 960, by: 64) {
            fill(ctx, circle(rx, 43, 6.5), rgb(1.0, 0.92, 0.24))
            stroke(ctx, circle(rx, 43, 6.5), ink, 2.0)
        }

        let font = CTFontCreateWithName("Futura-CondensedExtraBold" as CFString, 210, nil)
        let title = "FRAK!"
        let ctLine = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font
        ]))
        let tw = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
        let tx = (1024 - tw) / 2 - 16, ty: CGFloat = 80

        let shAttr = NSAttributedString(string: title, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): rgb(0.04, 0.04, 0.08)
        ])
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: tx + 10, y: ty - 10)
        CTLineDraw(CTLineCreateWithAttributedString(shAttr), ctx)

        let outAttr = NSAttributedString(string: title, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTStrokeColorAttributeName as String): ink,
            NSAttributedString.Key(kCTStrokeWidthAttributeName as String): -6.0,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): rgb(1.0, 0.94, 0.22)
        ])
        ctx.textPosition = CGPoint(x: tx, y: ty)
        CTLineDraw(CTLineCreateWithAttributedString(outAttr), ctx)

        let yx = tx + tw + 40, yy: CGFloat = 95
        line(ctx, (yx - 22, 225), (yx, yy), ink, 7.0)
        line(ctx, (yx - 22, 225), (yx, yy), rgb(1, 1, 1), 3.0)
        fill(ctx, circle(yx, yy, 26), rgb(0.18, 0.90, 1.0))
        stroke(ctx, circle(yx, yy, 26), ink, 4.0)
        stroke(ctx, circle(yx, yy, 17), rgb(1.0, 0.88, 0.22), 4.5)
        fill(ctx, circle(yx, yy, 8), rgb(0.98, 0.16, 0.72))
    }
}
