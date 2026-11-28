import SwiftUI

@inline(__always) private func rnd(_ n: Int) -> Double {
    var x = UInt64(truncatingIfNeeded: n) &* 0x9E3779B97F4A7C15
    x ^= x >> 30
    x = x &* 0xBF58476D1CE4E5B9
    x ^= x >> 27
    x = x &* 0x94D049BB133111EB
    x ^= x >> 31
    return Double(x >> 11) / 9007199254740992.0
}

@inline(__always) private func fract(_ x: Double) -> Double { x - floor(x) }

/// Draws a pattern along every enabled edge. Edges are mapped into a local space where
/// u runs along the edge and v runs inward from the edge (so every pattern is written once).
struct PatternRenderer {
    let s: Settings
    let size: CGSize
    let time: Double
    let energy: Double
    let levels: [Double]
    let edges: [Int]          // 0 top, 1 bottom, 2 left, 3 right

    private var W: Double { Double(size.width) }
    private var H: Double { Double(size.height) }

    private func level(_ t: Double) -> Double {
        let i = Int(abs(t * 2 - 1) * Double(levels.count - 1))
        return levels[max(0, min(levels.count - 1, i))]
    }
    private func col(_ t: Double, _ a: Double) -> Color { s.color(at: t).opacity(a) }

    func draw(_ pattern: BorderPattern, _ ctx: inout GraphicsContext) {
        if pattern == .off { return }
        if pattern == .snow { drawSnow(&ctx); return }
        for e in edges {
            var c = ctx
            var len: Double = W
            switch e {
            case 0: break
            case 1: c.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: H))
            case 2: c.concatenate(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)); len = H
            default: c.concatenate(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: W, ty: 0)); len = H
            }
            switch pattern {
            case .waves: waves(&c, len)
            case .electricity: electricity(&c, len)
            case .fire: fire(&c, len)
            case .mist: mist(&c, len)
            case .pixels: pixels(&c, len)
            case .heartbeat: heartbeat(&c, len)
            case .glitter: glitter(&c, len)
            default: break
            }
        }
    }

    // MARK: waves (Siri-style: saturated, opaque-looking, misty soft edges, additive glow)
    private func waveShading(_ layer: Int, _ len: Double) -> GraphicsContext.Shading {
        let L = Double(layer)
        let dir: Double = (layer % 2 == 0) ? 1 : -1
        let stops: [Gradient.Stop] = (0...6).map { (i: Int) -> Gradient.Stop in
            let tt = Double(i) / 6.0
            let x = tt * 1.2 + time * 0.06 * dir + L * 0.23
            let tri = abs(fract(x) * 2 - 1)           // ping-pong so there's no color seam
            return Gradient.Stop(color: s.color(at: tri), location: tt)
        }
        return GraphicsContext.Shading.linearGradient(Gradient(stops: stops),
                                                      startPoint: CGPoint(x: 0, y: 0),
                                                      endPoint: CGPoint(x: len, y: 0))
    }

    private func wavePath(_ layer: Int, _ len: Double) -> Path {
        let L = Double(layer)
        let amp: Double = (0.5 + energy * 1.3) * s.sensitivity
        let base: Double = 22 + L * 16
        let a: Double = (7 + L * 3) * amp
        let freq: Double = 0.010 + L * 0.004
        let speed: Double = (0.9 + L * 0.35) * (1 + energy * 0.8)
        let dir: Double = (layer % 2 == 0) ? 1 : -1
        var p = Path()
        p.move(to: CGPoint(x: -40, y: -40))
        var u: Double = -40
        while u <= len + 40 {
            let lv: Double = level(max(0, min(1, u / len)))
            let w1: Double = sin(u * freq + time * speed * dir + L * 2.1)
            let w2: Double = 0.55 * sin(u * freq * 1.9 - time * speed * 0.8 * dir + L)
            let y: Double = base + a * (0.55 + lv * 1.2) * (w1 + w2)
            p.addLine(to: CGPoint(x: u, y: max(4, y)))
            u += 8
        }
        p.addLine(to: CGPoint(x: len + 40, y: -40))
        p.closeSubpath()
        return p
    }

    private func waves(_ c: inout GraphicsContext, _ len: Double) {
        // back layers: tall, heavily blurred = the mist
        c.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: 16))
            for layer in [3, 2, 1] {
                l.opacity = 0.9 - Double(layer) * 0.15
                l.fill(wavePath(layer, len), with: waveShading(layer, len))
            }
        }
        // front layer: short, bright, softer blur = the glowing core
        c.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: 6))
            l.opacity = 0.95
            l.fill(wavePath(0, len), with: waveShading(0, len))
        }
        // thin bright crest
        c.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: 3))
            l.stroke(wavePath(0, len), with: .color(Color.white.opacity(0.35)), lineWidth: 2)
        }
    }
    // MARK: electricity
    private func electricity(_ c: inout GraphicsContext, _ len: Double) {
        let step = Int(time * 20)
        let bolts = 3 + Int(energy * 5)
        for b in 0..<bolts {
            let seed: Int = step &* 31 &+ b &* 977
            if rnd(seed) > 0.35 + energy { continue }
            var p = Path()
            var u: Double = rnd(seed &+ 1) * len
            p.move(to: CGPoint(x: u, y: 0))
            let segs = 9
            let reach: Double = 70 + 110 * energy * s.sensitivity
            for k in 1...segs {
                u += (rnd(seed &+ 10 &+ k) - 0.5) * 38
                p.addLine(to: CGPoint(x: u, y: reach * Double(k) / Double(segs)))
            }
            c.stroke(p, with: .color(col(0.5, 0.35)), lineWidth: 7)
            c.stroke(p, with: .color(Color.white.opacity(0.95)), lineWidth: 1.6)
        }
        var line = Path()
        line.move(to: CGPoint(x: 0, y: 3))
        var x: Double = 0
        while x < len {
            x += 6
            let j: Double = rnd(Int(x) &+ step &* 4099) * (4 + 14 * energy)
            line.addLine(to: CGPoint(x: x, y: 2 + j))
        }
        c.stroke(line, with: .color(col(0.2, 0.85)), lineWidth: 1.5)
    }

    // MARK: fire
    private func flame(_ u0: Double, _ w: Double, _ h: Double, _ sway: Double) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: u0 - w / 2, y: 0))
        p.addQuadCurve(to: CGPoint(x: u0 + sway, y: h), control: CGPoint(x: u0 - w / 3, y: h * 0.5))
        p.addQuadCurve(to: CGPoint(x: u0 + w / 2, y: 0), control: CGPoint(x: u0 + w / 3, y: h * 0.5))
        p.closeSubpath()
        return p
    }

    private func fire(_ c: inout GraphicsContext, _ len: Double) {
        let n = max(4, Int(len / 16))
        let step = len / Double(n)
        let red = Color(red: 1.0, green: 0.22, blue: 0.05).opacity(0.7)
        let orange = Color(red: 1.0, green: 0.55, blue: 0.1).opacity(0.8)
        let yellow = Color(red: 1.0, green: 0.9, blue: 0.4).opacity(0.9)
        for i in 0..<n {
            let t = Double(i) / Double(max(1, n - 1))
            let lv = level(t)
            let flick: Double = 0.5 + 0.5 * sin(time * 9 + Double(i) * 1.7)
            let h: Double = 22 + lv * 90 * s.sensitivity + energy * 40 + flick * 14
            let u0: Double = (Double(i) + 0.5) * step
            let sway: Double = 7 * sin(time * 4.3 + Double(i) * 0.9)
            let w: Double = step * 1.5
            c.fill(flame(u0, w, h, sway), with: .color(red))
            c.fill(flame(u0, w * 0.7, h * 0.75, sway * 0.7), with: .color(orange))
            c.fill(flame(u0, w * 0.4, h * 0.5, sway * 0.4), with: .color(yellow))
        }
    }

    // MARK: mist
    private func mist(_ c: inout GraphicsContext, _ len: Double) {
        let a: Double = 0.10 + energy * 0.16
        c.drawLayer { l in
            l.addFilter(.blur(radius: 28))
            for i in 0..<12 {
                let r: Double = rnd(i &* 53 &+ 7)
                let speed: Double = 10 + r * 22
                let u: Double = (r * len + time * speed).truncatingRemainder(dividingBy: len)
                let sz: Double = 90 + rnd(i &* 17 &+ 3) * 120
                let v: Double = 10 + rnd(i &* 29 &+ 5) * 50 + 20 * sin(time * 0.4 + Double(i))
                let rect = CGRect(x: u - sz / 2, y: v - sz / 3, width: sz, height: sz * 0.66)
                let color: Color = (i % 2 == 0) ? Color.white.opacity(a) : col(Double(i % 3) / 2.0, a)
                l.fill(Path(ellipseIn: rect), with: .color(color))
            }
        }
    }

    // MARK: pixels
    private func pixels(_ c: inout GraphicsContext, _ len: Double) {
        let cell: Double = 12
        let cols = Int(len / cell)
        let rows = 7
        let tick = Int(time * 10)
        for i in 0..<cols {
            let t = Double(i) / Double(max(1, cols - 1))
            let lv = level(t)
            for j in 0..<rows {
                let fall: Double = 1 - Double(j) / Double(rows)
                let p: Double = fall * (0.10 + lv * 0.9 * s.sensitivity)
                let seed: Int = i &* 131 &+ j &* 7919 &+ tick &* 104729
                if rnd(seed) < p {
                    let rect = CGRect(x: Double(i) * cell + 1, y: Double(j) * cell + 1, width: cell - 2, height: cell - 2)
                    c.fill(Path(rect), with: .color(col(t, 0.35 + 0.6 * fall)))
                }
            }
        }
    }

    // MARK: heart monitor
    private func ecg(_ x: Double) -> Double {
        func g(_ center: Double, _ width: Double, _ amp: Double) -> Double {
            let z = (x - center) / width
            return amp * exp(-z * z)
        }
        return g(0.18, 0.03, 0.12) + g(0.38, 0.008, -0.18) + g(0.42, 0.010, 1.0) + g(0.46, 0.010, -0.30) + g(0.68, 0.05, 0.2)
    }

    private func heartbeat(_ c: inout GraphicsContext, _ len: Double) {
        let period: Double = 420
        let base: Double = 30
        let amp: Double = (40 + 70 * energy) * s.sensitivity
        var p = Path()
        p.move(to: CGPoint(x: 0, y: base))
        var u: Double = 0
        while u <= len {
            let ph: Double = fract((u - time * 160) / period)
            p.addLine(to: CGPoint(x: u, y: max(2, base + ecg(ph) * amp)))
            u += 3
        }
        c.drawLayer { l in
            l.addFilter(.blur(radius: 6))
            l.stroke(p, with: .color(col(0, 0.9)), lineWidth: 5)
        }
        c.stroke(p, with: .color(col(0.5, 1)), lineWidth: 2)
    }

    // MARK: glitter
    private func glitter(_ c: inout GraphicsContext, _ len: Double) {
        let n = 40 + Int(energy * 70)
        for i in 0..<n {
            let rate: Double = 0.5 + rnd(i &* 3 &+ 1) * 1.2
            let ph: Double = time * rate + rnd(i &* 5 &+ 2)
            let cycle = Int(floor(ph))
            let life: Double = fract(ph)
            let sv: Double = sin(life * Double.pi)
            let a: Double = sv * sv
            let u: Double = rnd(i &* 7 &+ cycle &* 1013 &+ 3) * len
            let v: Double = rnd(i &* 11 &+ cycle &* 733 &+ 5) * 120
            let r: Double = (2 + rnd(i &* 13 &+ 9) * 5) * a
            let color: Color = (i % 3 == 0) ? Color.white : s.color(at: rnd(i &* 17 &+ 1))
            var p = Path()
            p.move(to: CGPoint(x: u - r, y: v)); p.addLine(to: CGPoint(x: u + r, y: v))
            p.move(to: CGPoint(x: u, y: v - r)); p.addLine(to: CGPoint(x: u, y: v + r))
            c.stroke(p, with: .color(color.opacity(a)), lineWidth: 1.4)
            c.fill(Path(ellipseIn: CGRect(x: u - 1.2, y: v - 1.2, width: 2.4, height: 2.4)),
                   with: .color(Color.white.opacity(a)))
        }
    }

    // MARK: snow (screen space: always falls downward)
    private func flake(_ x: Double, _ y: Double, _ r: Double, _ a: Double, _ star: Bool, _ rot: Double, _ g: inout GraphicsContext) {
        if star {
            var p = Path()
            for k in 0..<3 {
                let ang: Double = rot + Double(k) * Double.pi / 3
                p.move(to: CGPoint(x: x - cos(ang) * r * 2, y: y - sin(ang) * r * 2))
                p.addLine(to: CGPoint(x: x + cos(ang) * r * 2, y: y + sin(ang) * r * 2))
            }
            g.stroke(p, with: .color(Color.white.opacity(a)), lineWidth: 1)
        } else {
            g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                   with: .color(Color.white.opacity(a)))
        }
    }

    private func drawSnow(_ ctx: inout GraphicsContext) {
        let rate: Double = 0.08 + 0.12 * energy * s.sensitivity
        for e in edges {
            switch e {
            case 0:
                for i in 0..<90 {
                    let x: Double = rnd(i &* 11 &+ 1) * W + 12 * sin(time * 0.8 + Double(i))
                    let y: Double = fract(time * rate * 2 * (0.4 + rnd(i &* 5 &+ 2)) + rnd(i &* 3 &+ 4)) * 170
                    let r: Double = 1 + rnd(i &* 7 &+ 9) * 2.4
                    flake(x, y, r, 1 - y / 170, i % 6 == 0, time + Double(i), &ctx)
                }
            case 2, 3:
                let x0: Double = (e == 2) ? 0 : W - 130
                for i in 0..<60 {
                    let x: Double = x0 + rnd(i &* 13 &+ e) * 130 + 10 * sin(time * 0.7 + Double(i))
                    let y: Double = fract(time * rate * (0.4 + rnd(i &* 19 &+ 3)) + rnd(i &* 23 &+ 5)) * (H + 20) - 10
                    let r: Double = 1 + rnd(i &* 29 &+ 7) * 2.6
                    flake(x, y, r, 0.9, i % 6 == 0, time + Double(i), &ctx)
                }
            default:
                var p = Path()
                p.move(to: CGPoint(x: 0, y: H))
                var u: Double = 0
                while u <= W {
                    let bump: Double = 8 + 6 * sin(u * 0.02 + time * 0.5) + 18 * level(u / W) * s.sensitivity
                    p.addLine(to: CGPoint(x: u, y: H - bump))
                    u += 10
                }
                p.addLine(to: CGPoint(x: W, y: H))
                p.closeSubpath()
                ctx.fill(p, with: .color(Color.white.opacity(0.75)))
            }
        }
    }
}
