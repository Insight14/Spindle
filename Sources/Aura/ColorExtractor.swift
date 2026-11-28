import AppKit

/// Picks up to 3 vivid, distinct dominant colors from album art. Returns [r,g,b] arrays in 0...1.
enum ColorExtractor {
    private struct Bucket { var w = 0.0; var r = 0.0; var g = 0.0; var b = 0.0 }

    static func dominant(from image: NSImage) -> [[Double]] {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let w = 48, h = 48
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }

        var buckets = [Bucket](repeating: Bucket(), count: 12)
        for i in 0..<(w * h) {
            let r = Double(px[i * 4]) / 255
            let g = Double(px[i * 4 + 1]) / 255
            let b = Double(px[i * 4 + 2]) / 255
            let mx = max(r, max(g, b))
            let mn = min(r, min(g, b))
            let d = mx - mn
            let sat = mx == 0 ? 0 : d / mx
            if sat < 0.25 || mx < 0.2 { continue }
            var hue: Double
            if mx == r { hue = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { hue = (b - r) / d + 2 }
            else { hue = (r - g) / d + 4 }
            if hue < 0 { hue += 6 }
            let bin = min(11, Int(hue / 6 * 12))
            let weight = sat * mx
            buckets[bin].w += weight
            buckets[bin].r += r * weight
            buckets[bin].g += g * weight
            buckets[bin].b += b * weight
        }

        let order = buckets.indices.sorted { buckets[$0].w > buckets[$1].w }
        var picks: [Int] = []
        for i in order where buckets[i].w > 0 {
            let far = picks.allSatisfy { p in
                let dd = abs(p - i)
                return min(dd, 12 - dd) >= 2
            }
            if far { picks.append(i) }
            if picks.count == 3 { break }
        }

        var out: [[Double]] = picks.map { i in
            let bk = buckets[i]
            return vivid(bk.r / bk.w, bk.g / bk.w, bk.b / bk.w, shift: 0)
        }
        if out.isEmpty {                      // black & white / grayscale cover
            return [[0.95, 0.95, 1.0], [0.62, 0.68, 0.85], [0.38, 0.42, 0.62]]
        }
        var k = 1.0
        while out.count < 3 {                 // mono-color cover: derive neighbors by shifting hue
            let base = out[0]
            out.append(vivid(base[0], base[1], base[2], shift: 0.07 * k))
            k += 1
        }
        return out
    }

    /// Boost saturation/brightness so colors look good on a dark screen border.
    private static func vivid(_ r: Double, _ g: Double, _ b: Double, shift: Double) -> [Double] {
        let c = NSColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        var hh = Double(h) + shift
        hh -= floor(hh)
        let out = NSColor(hue: CGFloat(hh), saturation: max(s, 0.55), brightness: max(v, 0.9), alpha: 1)
            .usingColorSpace(.sRGB) ?? c
        return [Double(out.redComponent), Double(out.greenComponent), Double(out.blueComponent)]
    }
}
