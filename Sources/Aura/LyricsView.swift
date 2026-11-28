import SwiftUI
import AppKit

/// Where the lyrics sit relative to the disc; updated by DiscController as the disc moves.
final class LyricsLayout: ObservableObject {
    static let shared = LyricsLayout()
    @Published var h: HorizontalAlignment = .leading
    @Published var v: VerticalAlignment = .bottom
    func set(h: HorizontalAlignment, v: VerticalAlignment) {
        if self.h != h { self.h = h }
        if self.v != v { self.v = v }
    }
    var alignment: Alignment { Alignment(horizontal: h, vertical: v) }
    var textAlignment: TextAlignment { h == .leading ? .leading : (h == .trailing ? .trailing : .center) }
}

// MARK: - Ad-lib detection

enum AdLib { case none, shout, sustain }

enum AdLibs {
    /// Signature shouts. Lowercase; punctuation and apostrophes are ignored, repeated letters are squashed
    /// ("yeaaah" matches "yeah"). A lyric line counts as a shout when the WHOLE line is made of these.
    /// Add your own favorites here.
    static let shoutPhrases: [String] = [
        "yeah", "yea", "yuh", "ya", "aye", "ayy", "ay", "uh", "huh", "what", "ha", "hey",
        "its lit", "lit", "straight up", "wheezy outta here", "bnyx",
        "skrt", "skrrt", "brr", "brrr", "grrah", "slatt", "gang", "sheesh", "woo", "pow", "bow",
        "lets go", "turn up", "ugh"
    ]

    /// Drawn-out vowel sounds (OOOOO, AAAAH, AYYYY...) in squashed form. Needs 3+ repeated letters in the lyric.
    static let sustainForms: Set<String> = ["o", "Ooh" , "oh", "a", "ah", "ay", "aye", "woah", "whoa", "wo", "uh", "eh", "e", "m", "hm"]

    private static var cache: [String: AdLib] = [:]

    static func classify(_ text: String) -> AdLib {
        if let c = cache[text] { return c }
        let r = compute(text)
        if cache.count > 500 { cache.removeAll() }
        cache[text] = r
        return r
    }

    private static func tokens(_ text: String) -> [String] {
        var out = ""
        for ch in text.lowercased() {
            if ch.isLetter { out.append(ch) }
            else if ch == "'" || ch == "\u{2019}" { continue }
            else { out.append(" ") }
        }
        return out.split(separator: " ").map { String($0) }
    }

    private static func collapse(_ s: String) -> String {
        var out = ""
        for ch in s where out.last != ch { out.append(ch) }
        return out
    }

    private static func hasRun3(_ s: String) -> Bool {
        var run = 1
        var prev: Character? = nil
        for ch in s {
            if ch == prev { run += 1; if run >= 3 { return true } } else { run = 1 }
            prev = ch
        }
        return false
    }

    private static let phraseTokens: [[String]] = shoutPhrases
        .map { tokens($0).map { collapse($0) } }
        .sorted { $0.count > $1.count }

    private static func compute(_ text: String) -> AdLib {
        let raw = tokens(text)
        if raw.isEmpty || raw.count > 8 { return .none }
        if raw.count <= 3 && raw.allSatisfy({ hasRun3($0) && sustainForms.contains(collapse($0)) }) { return .sustain }
        let toks = raw.map { collapse($0) }
        var i = 0
        while i < toks.count {
            var matched = false
            for p in phraseTokens {
                if i + p.count <= toks.count && Array(toks[i..<(i + p.count)]) == p {
                    i += p.count
                    matched = true
                    break
                }
            }
            if !matched { return .none }
        }
        return .shout
    }
}

private func fract2(_ x: Double) -> Double { x - floor(x) }

/// 0 -> 1 -> 0 pop over the first 0.4 s, then a small decaying wobble.
private func popCurve(_ t: Double) -> Double {
    if t < 0.4 { return sin(t / 0.4 * Double.pi) }
    let u = t - 0.4
    return 0.18 * sin(u * 18) * exp(-u * 3)
}

// MARK: - Lyrics view

struct LyricsView: View {
    @ObservedObject private var np = NowPlaying.shared
    @ObservedObject private var s = Settings.shared
    @ObservedObject private var layout = LyricsLayout.shared

    var body: some View {
        TimelineView(.animation) { tl in
            let cur = np.lineIndex(at: tl.date) ?? -1
            Group {
                if s.showLyrics && np.isPlaying && !np.lyrics.isEmpty {
                    if s.lyricPlacement == .circular {
                        if cur >= 0 { ring(cur, tl.date) }
                    } else {
                        block(cur, tl.date)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: layout.alignment)
        }
    }

    private func fxTime(_ i: Int, _ date: Date) -> Double {
        guard i >= 0, i < np.lyrics.count else { return 0 }
        return max(0, np.position(at: date) - np.lyrics[i].time)
    }

    // Circular placement: text wraps around the disc
    @ViewBuilder private func ring(_ cur: Int, _ date: Date) -> some View {
        let raw = np.lyrics[cur].text
        let text = raw.isEmpty ? "\u{266A}" : raw
        let kind = AdLibs.classify(raw)
        let t = fxTime(cur, date)
        let pop: Double = kind == .shout ? popCurve(t) : 0
        let mix: Double = kind == .none ? 0 : min(1, t / 0.08)
        RingText(text: text, radius: 126, fontSize: 18, t: t, loop: kind == .sustain, pop: pop, mix: mix, s: s)
    }

    // Bubble / beside placement
    @ViewBuilder private func block(_ cur: Int, _ date: Date) -> some View {
        let t = fxTime(cur, date)
        if cur >= 0 && cur < np.lyrics.count && AdLibs.classify(np.lyrics[cur].text) == .sustain {
            // drawn-out "OOOOO": the word forms a spinning, waving, gradient ring
            RingText(text: np.lyrics[cur].text, radius: 62, fontSize: 17, t: t, loop: true, pop: 0, mix: 1, s: s)
                .frame(width: 180, height: 180)
        } else {
            let wanted = s.lyricLines == .single ? [cur] : Array((cur - 1)...(cur + 2))
            let visible = wanted.filter { $0 >= 0 && $0 < np.lyrics.count }
            if !visible.isEmpty {
                let stack = VStack(alignment: layout.h, spacing: 6) {
                    ForEach(visible, id: \.self) { i in line(i, cur, t) }
                }
                .foregroundStyle(.white)
                .animation(.easeOut(duration: 0.25), value: cur)

                if s.lyricPlacement == .bubble {
                    stack
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                } else {
                    stack.shadow(color: .black.opacity(0.85), radius: 4)
                }
            }
        }
    }

    @ViewBuilder private func line(_ i: Int, _ cur: Int, _ t: Double) -> some View {
        let isCur = i == cur
        let text = np.lyrics[i].text.isEmpty ? "\u{266A}" : np.lyrics[i].text
        if isCur && AdLibs.classify(text) == .shout {
            shoutText(text, t)
        } else {
            Text(text)
                .font(.system(size: isCur ? 20 : 14, weight: isCur ? .heavy : .regular, design: .rounded))
                .opacity(isCur ? 1 : 0.5)
                .multilineTextAlignment(layout.textAlignment)
        }
    }

    /// White -> gradient, pops up and returns while pulsing bigger.
    private func shoutText(_ text: String, _ t: Double) -> some View {
        let pop: Double = popCurve(t)
        let m: Double = min(1, t / 0.08)
        let word = Text(text.uppercased()).font(.system(size: 24, weight: .black, design: .rounded))
        return ZStack {
            word.foregroundStyle(Color.white).opacity(1 - m)
            word.foregroundStyle(LinearGradient(colors: s.palette, startPoint: .leading, endPoint: .trailing)).opacity(m)
        }
        .scaleEffect(1 + 0.45 * pop)
        .offset(y: -22 * pop)
        .shadow(color: s.color(at: 0.5).opacity(0.8 * m), radius: 10)
    }
}

// MARK: - Text on a circle

/// Draws text along a circle.
/// - `loop == false`: the line is centered on the top of the ring (shrinks to fit); `pop` pushes it outward and bigger.
/// - `loop == true`: the text repeats around the whole ring, grows in, spins and ripples (for "OOOOO" sounds).
/// - `mix`: 0 = white, 1 = full gradient.
struct RingText: View {
    let text: String
    let radius: Double
    let fontSize: Double
    let t: Double
    let loop: Bool
    let pop: Double
    let mix: Double
    let s: Settings

    var body: some View {
        Canvas { ctx, size in
            draw(&ctx, size)
        }
        .allowsHitTesting(false)
    }

    private func mixed(_ g: Color) -> Color {
        let gc = NSColor(g).usingColorSpace(.sRGB) ?? NSColor.white
        let c = NSColor.white.blended(withFraction: CGFloat(mix), of: gc) ?? gc
        return Color(nsColor: c)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let cx: Double = Double(size.width) / 2
        let cy: Double = Double(size.height) / 2
        let grow: Double = loop ? min(1, t / 0.25) : 0
        let r0: Double = radius * (1 + 0.10 * pop)
        let fs: Double = fontSize * (1 + 0.6 * grow + 0.45 * pop)
        let src: String = mix > 0 ? text.uppercased() : text
        let unit: [Character] = loop ? Array(src + "   ") : Array(src)
        if unit.isEmpty { return }

        // measure each glyph at the base size
        var widths: [Double] = []
        for ch in unit {
            if ch == " " { widths.append(fs * 0.32); continue }
            let f = Font.system(size: fs, weight: .heavy, design: .rounded)
            let w = ctx.resolve(Text(String(ch)).font(f)).measure(in: CGSize(width: 400, height: 400)).width
            widths.append(Double(w))
        }
        let unitW: Double = max(1, widths.reduce(0, +))
        let circ: Double = 2 * Double.pi * r0

        var scale: Double = 1
        var reps: Int = 1
        if loop {
            reps = max(1, Int((circ / unitW).rounded()))
            scale = circ / (unitW * Double(reps))          // fit the ring exactly, no seam
        } else if unitW > circ * 0.8 {
            scale = circ * 0.8 / unitW                      // long line: shrink to fit the arc
        }
        let total: Double = unitW * scale * Double(reps)
        let spin: Double = loop ? t * 1.6 + 4.0 * (1 - exp(-t * 2.5)) : 0
        var a: Double = loop ? -Double.pi / 2 + spin : -Double.pi / 2 - total / (2 * r0)
        let count: Int = unit.count * reps

        var base = ctx
        base.addFilter(.shadow(color: Color.black.opacity(0.7), radius: 3))
        let font = Font.system(size: fs * scale, weight: .heavy, design: .rounded)
        var idx = 0
        for _ in 0..<reps {
            for k in 0..<unit.count {
                let w: Double = widths[k] * scale
                let mid: Double = a + (w / 2) / r0
                a += w / r0
                idx += 1
                if unit[k] == " " { continue }
                let wave: Double = loop ? 9 * sin(t * 6 + Double(idx) * 0.6) : 0
                let rr: Double = r0 + wave
                let tri: Double = abs(fract2(Double(idx) / Double(count) + t * 0.25) * 2 - 1)
                let color: Color = mixed(s.color(at: tri))
                let glyph = base.resolve(Text(String(unit[k])).font(font).foregroundColor(color))
                var g = base
                g.translateBy(x: cx + cos(mid) * rr, y: cy + sin(mid) * rr)
                g.rotate(by: .radians(mid + Double.pi / 2))
                g.draw(glyph, at: .zero, anchor: .center)
            }
        }
    }
}
