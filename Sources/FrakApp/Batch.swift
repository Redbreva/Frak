import CoreGraphics
import FrakCore
import simd

typealias RGBA = SIMD4<Float>

extension FrakColor {
    var tint: RGBA { color(r, g, b, a) }
}

/// sRGB colour helper -> linear, premultiplied.
func color(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1, intensity: Float = 1) -> RGBA {
    func lin(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4) }
    return RGBA(lin(r) * intensity * a, lin(g) * intensity * a, lin(b) * intensity * a, a)
}

/// Additive version of a colour (alpha 0 in premultiplied space).
func glow(_ c: RGBA, _ k: Float = 1) -> RGBA { RGBA(c.x * k, c.y * k, c.z * k, 0) }

func lerp(_ a: RGBA, _ b: RGBA, _ t: Float) -> RGBA { a + (b - a) * t }

enum TextAlign { case left, center, right }

/// Collects sprite instances for one layer.
struct SpriteBatch {
    var items: [SpriteInstance] = []
    let atlas: Atlas

    init(atlas: Atlas) {
        self.atlas = atlas
        items.reserveCapacity(8000)
    }

    mutating func sprite(_ name: String, x: Float, y: Float, w: Float, h: Float, rotation: Float = 0, color c: RGBA = RGBA(1, 1, 1, 1)) {
        let r = atlas.rect(name)
        items.append(SpriteInstance(posSize: SIMD4(x, y, w, h), uv: r.uv, color: c, extra: SIMD4(rotation, 0, 0, 0)))
    }

    mutating func segment(_ name: String, from a: SIMD2<Float>, to b: SIMD2<Float>, thickness: Float, color c: RGBA) {
        let d = b - a
        let len = simd_length(d)
        guard len > 0.01 else { return }
        let mid = (a + b) * 0.5
        sprite(name, x: mid.x, y: mid.y, w: len, h: thickness, rotation: atan2f(d.y, d.x), color: c)
    }

    mutating func rect(x: Float, y: Float, w: Float, h: Float, color c: RGBA) {
        sprite("white", x: x + w / 2, y: y + h / 2, w: w, h: h, color: c)
    }

    func textWidth(_ s: String, size: Float, style: FontStyle = .body, tracking: Float = 0) -> Float {
        guard let table = atlas.glyphs[style] else { return 0 }
        let scale = size / Float(style.pixelSize)
        var w: Float = 0
        for ch in s {
            if let g = table[ch] { w += Float(g.advance) * scale + tracking }
        }
        return max(0, w - tracking)
    }

    mutating func text(_ s: String, x: Float, y: Float, size: Float, style: FontStyle = .body, align: TextAlign = .left,
                       color c: RGBA, tracking: Float = 0) {
        guard let table = atlas.glyphs[style] else { return }
        let scale = size / Float(style.pixelSize)
        var pen = x
        switch align {
        case .left: break
        case .center: pen -= textWidth(s, size: size, style: style, tracking: tracking) / 2
        case .right: pen -= textWidth(s, size: size, style: style, tracking: tracking)
        }
        for ch in s {
            guard let g = table[ch] else { continue }
            if ch != " " {
                let w = Float(g.cell.width) * scale, h = Float(g.cell.height) * scale
                let left = pen - Float(g.pad) * scale
                let bottom = y - Float(g.descentPad) * scale
                items.append(SpriteInstance(posSize: SIMD4(left + w / 2, bottom + h / 2, w, h), uv: g.rect.uv, color: c,
                                            extra: .zero))
            }
            pen += Float(g.advance) * scale + tracking
        }
    }

    mutating func glowText(_ s: String, x: Float, y: Float, size: Float, style: FontStyle = .display, align: TextAlign = .center,
                           color c: RGBA, glowStrength: Float = 0.6, tracking: Float = 0) {
        let w = textWidth(s, size: size, style: style, tracking: tracking)
        var cx = x
        switch align {
        case .left: cx = x + w / 2
        case .center: break
        case .right: cx = x - w / 2
        }
        if glowStrength > 0 {
            sprite("dot", x: cx, y: y + size * 0.3, w: w * 1.3 + size * 2, h: size * 2.2, color: glow(c, glowStrength * 0.25))
        }
        text(s, x: x, y: y, size: size, style: style, align: align, color: c, tracking: tracking)
    }
}
