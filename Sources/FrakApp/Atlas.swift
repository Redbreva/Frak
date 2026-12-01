import AppKit
import CoreGraphics
import CoreText

struct AtlasRect {
    var uv: SIMD4<Float>
    var pixelSize: CGSize
}

struct Glyph {
    var rect: AtlasRect
    var advance: CGFloat
    var cell: CGSize
    var descentPad: CGFloat
    var pad: CGFloat
}

enum FontStyle: Int, CaseIterable {
    case display, body, mono

    var names: [String] {
        switch self {
        case .display: return ["AvenirNextCondensed-Heavy", "Futura-CondensedExtraBold", "HelveticaNeue-CondensedBlack"]
        case .body: return ["AvenirNextCondensed-DemiBold", "AvenirNext-DemiBold", "HelveticaNeue-Medium"]
        case .mono: return ["Menlo-Bold", "Monaco"]
        }
    }

    var pixelSize: CGFloat { 72 }
}

/// Builds the single texture atlas holding every procedural sprite and font glyph.
final class Atlas {
    let width = 4096
    let height = 4096
    private(set) var pixels: [UInt8] = []
    private(set) var rects: [String: AtlasRect] = [:]
    private(set) var glyphs: [FontStyle: [Character: Glyph]] = [:]
    private(set) var fontMetrics: [FontStyle: (ascent: CGFloat, descent: CGFloat)] = [:]

    private struct Job {
        var name: String
        var w: Int
        var h: Int
        var draw: (CGContext) -> Void
    }

    func rect(_ name: String) -> AtlasRect {
        if let r = rects[name] { return r }
        return rects["white"]!
    }

    static func build() -> Atlas {
        let a = Atlas()
        a.assemble()
        return a
    }

    private func assemble() {
        var jobs: [Job] = []
        func add(_ name: String, _ w: Int, _ h: Int, design: CGSize? = nil, _ draw: @escaping (CGContext) -> Void) {
            jobs.append(Job(name: name, w: w, h: h, draw: { ctx in
                if let design {
                    ctx.scaleBy(x: CGFloat(w) / design.width, y: CGFloat(h) / design.height)
                }
                draw(ctx)
            }))
        }

        Art.register(add)

        for style in FontStyle.allCases {
            let font = Atlas.font(style)
            let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
            fontMetrics[style] = (ascent, descent)
            let pad: CGFloat = 6
            let extra: [UInt32] = [0x2190, 0x2191, 0x2192, 0x2193, 0xB7, 0xD7, 0x2013, 0x2014, 0x203A, 0x2715, 0x25A1, 0x25CB, 0x25B3]
            for scalar in Array(32...126).map(UInt32.init) + extra {
                let ch = Character(UnicodeScalar(scalar)!)
                let str = String(ch)
                let attr = NSAttributedString(string: str, attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1)
                ])
                let line = CTLineCreateWithAttributedString(attr)
                let adv = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                let w = Int(ceil(adv + pad * 2)), h = Int(ceil(ascent + descent + pad * 2))
                let name = "glyph.\(style.rawValue).\(scalar)"
                glyphs[style, default: [:]][ch] = Glyph(rect: AtlasRect(uv: .zero, pixelSize: .zero), advance: adv,
                                                         cell: CGSize(width: w, height: h), descentPad: descent + pad, pad: pad)
                jobs.append(Job(name: name, w: w, h: h, draw: { ctx in
                    ctx.textMatrix = .identity
                    ctx.textPosition = CGPoint(x: pad, y: pad + descent)
                    CTLineDraw(line, ctx)
                }))
            }
        }

        let order = jobs.indices.sorted { jobs[$0].h > jobs[$1].h }
        var placed = [Int: (Int, Int)]()
        var x = 0, y = 0, shelf = 0
        let gap = 4
        for i in order {
            let j = jobs[i]
            if x + j.w + gap > width {
                x = 0
                y += shelf + gap
                shelf = 0
            }
            precondition(y + j.h <= height, "Atlas overflow at \(y + j.h) > \(height)")
            placed[i] = (x, y)
            x += j.w + gap
            shelf = max(shelf, j.h)
        }

        pixels = [UInt8](repeating: 0, count: width * height * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        pixels.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: cs,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
            for i in jobs.indices {
                let j = jobs[i], (px, py) = placed[i]!
                ctx.saveGState()
                ctx.clip(to: CGRect(x: px, y: py, width: j.w, height: j.h))
                ctx.translateBy(x: CGFloat(px), y: CGFloat(py))
                j.draw(ctx)
                ctx.restoreGState()
            }
        }

        let invW = 1 / Float(width), invH = 1 / Float(height)
        for i in jobs.indices {
            let j = jobs[i], (px, py) = placed[i]!
            let top = height - (py + j.h)
            let u0 = Float(px) * invW, v0 = Float(top) * invH
            let u1 = Float(px + j.w) * invW, v1 = Float(top + j.h) * invH
            let r = AtlasRect(uv: SIMD4(u0, v0, u1, v1), pixelSize: CGSize(width: j.w, height: j.h))
            rects[j.name] = r
            if j.name.hasPrefix("glyph.") {
                let parts = j.name.split(separator: ".")
                if parts.count == 3, let st = Int(parts[1]).flatMap(FontStyle.init(rawValue:)),
                   let sc = UInt32(parts[2]).flatMap(UnicodeScalar.init) {
                    glyphs[st]?[Character(sc)]?.rect = r
                }
            }
        }
    }

    private static func font(_ style: FontStyle) -> CTFont {
        for n in style.names {
            let f = CTFontCreateWithName(n as CFString, style.pixelSize, nil)
            if CTFontCopyPostScriptName(f) as String == n { return f }
        }
        return CTFontCreateWithName("HelveticaNeue-Bold" as CFString, style.pixelSize, nil)
    }
}
