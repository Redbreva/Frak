import AppKit
import simd

// The BBC-style frame shared by the games in the collection (as Elite, Revs, Repton, Aviator, Manic Miner
// and Sentinel): a fixed 4:3 game picture (1024 x 768 points) above the 64-point function-key strip,
// letterboxed in black as the window is resized. This file is the same in every game that uses it.

struct FrameLayout {
    static let logical = CGSize(width: 1024, height: 832)
    static let pictureSize = CGSize(width: 1024, height: 768)
    static let stripHeight: CGFloat = 64

    /// The game picture and the strip, in the view's points (y up).
    var picture: CGRect
    var strip: CGRect

    static func fit(_ size: CGSize) -> FrameLayout {
        let s = max(0.05, min(size.width / logical.width, size.height / logical.height))
        let ox = (size.width - logical.width * s) / 2, oy = (size.height - logical.height * s) / 2
        return FrameLayout(picture: CGRect(x: ox, y: oy + stripHeight * s, width: pictureSize.width * s, height: pictureSize.height * s),
                           strip: CGRect(x: ox, y: oy, width: logical.width * s, height: stripHeight * s))
    }

    /// The picture in a target's pixels, from the top left, as the renderer wants it.
    func picturePixels(viewSize: CGSize, targetWidth: Int, targetHeight: Int) -> SIMD4<Float> {
        let kx = CGFloat(targetWidth) / max(1, viewSize.width), ky = CGFloat(targetHeight) / max(1, viewSize.height)
        return SIMD4(Float((picture.minX * kx).rounded()), Float(((viewSize.height - picture.maxY) * ky).rounded()),
                     Float((picture.width * kx).rounded()), Float((picture.height * ky).rounded()))
    }
}

/// One function key on the strip: its key, its title, its setting, and whether it is on or can't be used.
struct StripKey {
    enum State { case normal, on, dim }
    var label: String
    var title: String
    var status: String = ""
    var state: State = .normal

    static func unused(_ f: Int) -> StripKey { StripKey(label: "F\(f)", title: "", state: .dim) }
}

/// The strip of twelve red BBC function keys, in the style of Manic Miner and Sentinel: red bevelled
/// keys on a dark bar, the key in cream, its title in white and its setting in yellow; a key that is
/// on is blue, and one that can't be used is dimmed.
enum KeyStrip {
    static let fKeyCodes: [UInt16: Int] = [122: 1, 120: 2, 99: 3, 118: 4, 96: 5, 97: 6, 98: 7, 100: 8, 101: 9, 109: 10, 103: 11, 111: 12]

    static func buttonRect(_ strip: CGRect, _ i: Int) -> CGRect {
        let s = strip.width / 1024
        let margin = 8 * s, gap = 4 * s
        let bw = (strip.width - 2 * margin - 11 * gap) / 12
        return CGRect(x: strip.minX + margin + CGFloat(i) * (bw + gap), y: strip.minY + 6 * s, width: bw, height: strip.height - 12 * s)
    }

    /// The key (0-11) under a point in the view's points, if any.
    static func hit(_ strip: CGRect, _ p: CGPoint) -> Int? {
        strip.contains(p) ? (0 ..< 12).first { buttonRect(strip, $0).contains(p) } : nil
    }

    private static func c(_ r: Float, _ g: Float, _ b: Float) -> RGBA { color(r / 255, g / 255, b / 255) }

    /// A rectangle with its corners cut to about radius r.
    private static func rounded(_ b: inout SpriteBatch, _ x: Float, _ y: Float, _ w: Float, _ h: Float, _ r: Float, _ col: RGBA) {
        b.rect(x: x + r, y: y, w: w - 2 * r, h: h, color: col)
        b.rect(x: x + r * 0.3, y: y + r * 0.3, w: w - r * 0.6, h: h - r * 0.6, color: col)
        b.rect(x: x, y: y + r, w: w, h: h - 2 * r, color: col)
    }

    /// Draws the strip into a batch whose coordinates are the view's points (y up).
    static func draw(_ keys: [StripKey], into b: inout SpriteBatch, strip: CGRect, hover: Int?) {
        let s = Float(strip.width / 1024)
        let X = Float(strip.minX), Y = Float(strip.minY), W = Float(strip.width), H = Float(strip.height)
        b.rect(x: X, y: Y, w: W, h: H, color: c(28, 26, 24))
        b.rect(x: X, y: Y + H - 2 * s, w: W, h: 2 * s, color: c(110, 98, 82))
        for (i, k) in keys.prefix(12).enumerated() {
            let r = buttonRect(strip, i)
            let x = Float(r.minX), y = Float(r.minY), w = Float(r.width), h = Float(r.height)
            let hovered = hover == i && k.state != .dim
            let base: RGBA, top: RGBA, bottom: RGBA
            switch k.state {
            case .on: base = hovered ? c(64, 158, 228) : c(44, 132, 200); top = c(110, 195, 255); bottom = c(20, 68, 115)
            case .dim: base = c(70, 40, 36); top = c(92, 56, 50); bottom = c(40, 14, 10)
            case .normal: base = hovered ? c(218, 52, 34) : c(186, 36, 22); top = hovered ? c(248, 108, 86) : c(225, 76, 56); bottom = c(112, 16, 10)
            }
            rounded(&b, x - s, y - s, w + 2 * s, h + 2 * s, 5 * s, c(12, 10, 10))
            rounded(&b, x, y, w, h, 4 * s, base)
            b.rect(x: x + 2 * s, y: y + h - 3 * s, w: w - 4 * s, h: 2 * s, color: top)
            b.rect(x: x + 2 * s, y: y + 1 * s, w: w - 4 * s, h: 2 * s, color: bottom)
            let dim = k.state == .dim
            let cx = x + w / 2
            b.text(k.label, x: cx, y: y + h - 14 * s, size: 11 * s, style: .mono, align: .center, color: dim ? c(140, 120, 112) : c(255, 240, 185))
            if !k.title.isEmpty {
                b.text(k.title, x: cx, y: y + h - 28 * s, size: 10 * s, style: .mono, align: .center, color: dim ? c(140, 120, 112) : c(255, 255, 255))
            }
            if !k.status.isEmpty {
                b.text(k.status, x: cx, y: y + h - 42 * s, size: 10 * s, style: .mono, align: .center, color: dim ? c(140, 120, 112) : c(255, 228, 110))
            }
        }
    }
}
