import Foundation

/// Drives the border, disc ring, beat pulse, drop zoom and live album colors.
/// Uses real system audio (AudioTap) when available, otherwise lyric timing.
final class Visualizer {
    static let shared = Visualizer()
    let count = 64
    private(set) var levels: [Double]
    private(set) var energy = 0.0
    private(set) var pulse = 0.0          // quick 0...1 bump on each beat
    private(set) var zoom = 0.0           // 0...1 envelope of the drop zoom
    private(set) var audioLive = false
    private(set) var liveRGB: [[Double]] = []   // smoothed album colors
    var albumTarget: [[Double]] = []             // set by NowPlaying when art loads

    private var last = Date.distantPast
    private var lastLine: Int?
    private var lastWord = -1
    private var lastBeat = -1
    private var seenBeat = 0
    private var seenDrop = 0
    private var zoomStart = Date.distantPast
    private var zAtk = 0.14
    private var zHold = 0.15
    private var zRet = 1.0
    private var lastDrop = Date.distantPast

    private init() { levels = Array(repeating: 0, count: 64) }

    func tick(_ now: Date) {
        let dt = now.timeIntervalSince(last)
        if dt < 0.005 { return }            // several callers per frame; only advance once
        last = now
        let dtc = min(dt, 0.1)
        let np = NowPlaying.shared

        let snap = AudioTap.shared.snapshot()
        audioLive = snap.live && np.isPlaying
        if audioLive {
            stepAudio(snap, now, dtc)
        } else {
            stepLyrics(np, now, dtc)
        }
        pulse *= exp(-dtc * 9)
        zoom = zoomCurve(now.timeIntervalSince(zoomStart))

        if Settings.shared.useAlbumColors && !albumTarget.isEmpty {
            if liveRGB.count != albumTarget.count { liveRGB = albumTarget }
            let k = 1 - exp(-dtc * 2.5)
            for i in 0..<liveRGB.count {
                for j in 0..<3 { liveRGB[i][j] += (albumTarget[i][j] - liveRGB[i][j]) * k }
            }
        }
    }

    // MARK: audio-driven

    private func stepAudio(_ snap: AudioTap.Snapshot, _ now: Date, _ dt: Double) {
        var sum = 0.0
        for i in 0..<count {
            let target = snap.bands[i]
            let rate = target > levels[i] ? 35.0 : 9.0
            levels[i] += (target - levels[i]) * (1 - exp(-dt * rate))
            sum += target
        }
        energy *= exp(-dt * 2.2)
        energy = max(energy, min(1.0, sum / Double(count) * 2.2))
        if snap.beatID != seenBeat {
            seenBeat = snap.beatID
            energy = max(energy, 0.5 + 0.5 * snap.beatStrength)
            pulse = max(pulse, 0.45 + 0.55 * snap.beatStrength)
        }
        if snap.dropID != seenDrop {
            seenDrop = snap.dropID
            triggerDrop(now, interval: snap.interval)
        }
    }

    // MARK: lyric-driven fallback

    private func stepLyrics(_ np: NowPlaying, _ now: Date, _ dt: Double) {
        if np.isPlaying {
            let pos = np.position(at: now)
            let idx = np.lineIndex(at: now)
            if idx != lastLine {
                let prev = lastLine
                lastLine = idx
                lastWord = -1
                if let i = idx, !np.lyrics[i].text.isEmpty {
                    energy = 1
                    pulse = max(pulse, 0.6)
                    var gap = 0.0
                    if let p = prev, p >= 0, p < np.lyrics.count { gap = np.lyrics[i].time - np.lyrics[p].time }
                    if gap > 9 { triggerDrop(now, interval: 0.5) }   // vocals return after a long instrumental
                }
            }
            if let i = idx, !np.lyrics[i].text.isEmpty {
                let line = np.lyrics[i]
                let end = i + 1 < np.lyrics.count ? np.lyrics[i + 1].time : line.time + 4
                let words = max(1, line.text.split(separator: " ").count)
                let prog = (pos - line.time) / max(0.5, end - line.time)
                let w = min(words - 1, max(0, Int(prog * Double(words))))
                if w != lastWord {
                    lastWord = w
                    energy = max(energy, 0.45 + 0.4 * Double.random(in: 0...1))
                    pulse = max(pulse, 0.3)
                }
            } else {
                let b = Int(pos * 2)
                if b != lastBeat { lastBeat = b; energy = max(energy, 0.35) }
            }
        }

        energy *= exp(-dt * (np.isPlaying ? 2.2 : 6))

        let t = now.timeIntervalSinceReferenceDate
        for i in 0..<count {
            let f = Double(i)
            let wob = abs(sin(t * 3.1 + f * 0.9) * cos(t * 1.7 + f * 0.37))
            let tilt = 1 - f / Double(count) * 0.5
            let target = min(1.0, (0.03 + energy * (0.3 + 0.7 * wob)) * tilt * 1.1)
            let rate = target > levels[i] ? 30.0 : 7.0
            levels[i] += (target - levels[i]) * (1 - exp(-dt * rate))
        }
    }

    // MARK: drop zoom

    /// Faster beats => snappier zoom in, shorter hold, quicker return.
    private func triggerDrop(_ now: Date, interval: Double) {
        guard Settings.shared.dropZoom, now.timeIntervalSince(lastDrop) > 3 else { return }
        lastDrop = now
        let iv = min(1.0, max(0.3, interval))
        zAtk = 0.08 + 0.12 * iv
        zHold = 0.25 * iv
        zRet = 0.2 + 1.6 * iv
        zoomStart = now
        energy = 1
        pulse = 1
    }

    private func zoomCurve(_ t: Double) -> Double {
        if t < 0 { return 0 }
        if t < zAtk {
            let x = t / zAtk
            return 1 - (1 - x) * (1 - x)           // ease-out: shoots in fast
        }
        let r = (t - zAtk - zHold) / zRet
        if r <= 0 { return 1 }
        if r >= 1 { return 0 }
        return 1 - r * r * (3 - 2 * r)              // smooth return
    }
    
    func testDrop() { lastDrop = .distantPast; triggerDrop(Date(), interval: 0.5) }
}
