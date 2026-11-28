import SwiftUI

final class Spin {
    static let shared = Spin()
    private var angle = 0.0
    private var last = Date()
    /// `boost` (0...1) speeds the spin up to 8x during a drop zoom.
    func angle(_ now: Date, playing: Bool, boost: Double) -> Double {
        let dt = min(0.1, now.timeIntervalSince(last)); last = now
        if playing || boost > 0.01 {
            angle = (angle + dt * 45 * (1 + 7 * boost)).truncatingRemainder(dividingBy: 360)
        }
        return angle
    }
}

struct DiscView: View {
    @ObservedObject private var np = NowPlaying.shared
    @ObservedObject private var s = Settings.shared
    private let d: Double = 130

    var body: some View {
        // The panel gets resized during a drop zoom; scale the fixed 210pt layout to fit it.
        GeometryReader { geo in
            let k: Double = Double(geo.size.width) / 210.0
            TimelineView(.animation) { tl in
                content(date: tl.date)
            }
            .frame(width: 210, height: 210)
            .scaleEffect(k)
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func content(date: Date) -> some View {
        let v = Visualizer.shared
        v.tick(date)
        let angle: Double = Spin.shared.angle(date, playing: np.isPlaying, boost: s.dropZoom ? v.zoom : 0)
        let bump: Double = s.beatPulse ? 1 + 0.09 * v.pulse : 1.0
        return ZStack {
            ring(date: date)
            face
                .frame(width: d, height: d)
                .clipShape(Circle())
                .rotationEffect(.degrees(angle))
                .scaleEffect(bump)
                .shadow(color: s.color(at: 0).opacity(0.6), radius: 14)
        }
    }

    private func ring(date: Date) -> some View {
        Canvas { ctx, size in
            Visualizer.shared.tick(date)
            drawRing(&ctx, size)
        }
    }

    private func drawRing(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let v = Visualizer.shared
        let cx: Double = Double(size.width) / 2
        let cy: Double = Double(size.height) / 2
        let n = 56
        let r0: Double = d / 2 + 6
        let maxIdx = v.count - 1
        for i in 0..<n {
            let t: Double = Double(i) / Double(n)
            let a: Double = t * 2 * Double.pi - Double.pi / 2
            let mirrored: Double = abs(t * 2 - 1)
            let lvl: Double = v.levels[Int(mirrored * Double(maxIdx))]
            let len: Double = min(34, lvl * 26 * s.sensitivity)
            let r1: Double = r0 + 3 + len
            var p = Path()
            p.move(to: CGPoint(x: cx + cos(a) * r0, y: cy + sin(a) * r0))
            p.addLine(to: CGPoint(x: cx + cos(a) * r1, y: cy + sin(a) * r1))
            let color: Color = s.color(at: t).opacity(0.9)
            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }

    private var face: some View {
        ZStack {
            if let img = np.artwork {
                Image(nsImage: img).resizable().scaledToFill()
            } else {
                LinearGradient(colors: s.palette, startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(Image(systemName: "music.note").font(.system(size: 40)).foregroundStyle(.white.opacity(0.8)))
            }
            ForEach([0.55, 0.75, 0.92], id: \.self) { f in
                Circle().stroke(.black.opacity(0.12), lineWidth: 1).frame(width: d * f, height: d * f)
            }
            Circle().fill(.black).frame(width: 22, height: 22)
            Circle().stroke(.white.opacity(0.35), lineWidth: 1).frame(width: 22, height: 22)
        }
        .frame(width: d, height: d)
        .clipped()
    }
}
