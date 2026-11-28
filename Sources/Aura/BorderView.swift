import SwiftUI

private enum Edge: CaseIterable { case top, bottom, left, right }

struct BorderView: View {
    @ObservedObject private var s = Settings.shared

    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                let v = Visualizer.shared
                v.tick(tl.date)
                if s.borderMode == .gradient || s.borderMode == .both {
                    drawGradient(&ctx, size, tl.date, v.energy)
                }
                if s.pattern != .off {
                    let r = PatternRenderer(s: s, size: size,
                                            time: tl.date.timeIntervalSinceReferenceDate,
                                            energy: v.energy, levels: v.levels, edges: activeEdges)
                    r.draw(s.pattern, &ctx)
                }
                if s.borderMode == .bars || s.borderMode == .both {
                    drawBars(&ctx, size, v)
                }
            }
        }
        .ignoresSafeArea()
    }

    private var activeEdges: [Int] {
        var e: [Int] = []
        if s.showTop { e.append(0) }
        if s.showBottom { e.append(1) }
        if s.showLeft { e.append(2) }
        if s.showRight { e.append(3) }
        return e
    }

    private func drawGradient(_ ctx: inout GraphicsContext, _ size: CGSize, _ date: Date, _ e: Double) {
        let w = s.lineWidth + e * s.lineWidth * 2.5 * s.sensitivity
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: w / 2, dy: w / 2)
        let path = Path(roundedRect: rect, cornerRadius: 18)
        let pal = s.palette
        let shading = GraphicsContext.Shading.conicGradient(
            Gradient(colors: pal + [pal[0]]),
            center: CGPoint(x: size.width / 2, y: size.height / 2),
            angle: .degrees(date.timeIntervalSinceReferenceDate * 40))
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: 14 + e * 18))
            l.stroke(path, with: shading, lineWidth: w * 2)
        }
        ctx.stroke(path, with: shading, lineWidth: w)
    }

    private func isOn(_ e: Edge) -> Bool {
        switch e {
        case .top: return s.showTop
        case .bottom: return s.showBottom
        case .left: return s.showLeft
        case .right: return s.showRight
        }
    }

    private func drawBars(_ ctx: inout GraphicsContext, _ size: CGSize, _ v: Visualizer) {
        let maxLen = 110 * s.sensitivity
        for edge in Edge.allCases where isOn(edge) {
            let horizontal = edge == .top || edge == .bottom
            let length = horizontal ? size.width : size.height
            let n = max(2, Int(length / 14))
            let step = length / Double(n)
            let bw = step * 0.62
            for i in 0..<n {
                let t = Double(i) / Double(n - 1)
                let mirrored = abs(t * 2 - 1)
                let lvl = v.levels[min(v.levels.count - 1, Int(mirrored * Double(v.levels.count - 1)))]
                let len = 3 + lvl * maxLen
                let along = (Double(i) + 0.5) * step
                let rect: CGRect
                switch edge {
                case .top:    rect = CGRect(x: along - bw / 2, y: 0, width: bw, height: len)
                case .bottom: rect = CGRect(x: along - bw / 2, y: size.height - len, width: bw, height: len)
                case .left:   rect = CGRect(x: 0, y: along - bw / 2, width: len, height: bw)
                case .right:  rect = CGRect(x: size.width - len, y: along - bw / 2, width: len, height: bw)
                }
                ctx.fill(Path(roundedRect: rect, cornerRadius: bw / 2), with: .color(s.color(at: t).opacity(0.9)))
            }
        }
    }
}
