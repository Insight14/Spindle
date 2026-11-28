import Foundation
import ScreenCaptureKit
import CoreMedia
import Accelerate

/// Captures system audio (whatever Spotify is playing) via ScreenCaptureKit and runs a small
/// FFT + onset detector. Needs the Screen & System Audio Recording permission. If it isn't granted,
/// `snapshot().live` stays false and the visuals fall back to lyric timing.
final class AudioTap: NSObject, SCStreamOutput, SCStreamDelegate {
    static let shared = AudioTap()

    struct Snapshot {
        var live = false
        var bands = [Double](repeating: 0, count: 64)
        var beatID = 0
        var beatStrength = 0.0
        var dropID = 0
        var interval = 0.5      // seconds between recent beats
    }

    private let lock = NSLock()
    private var snap = Snapshot()
    private var lastSampleTime = Date.distantPast
    private var stream: SCStream?
    private var starting = false
    private let queue = DispatchQueue(label: "aura.audio")

    // analysis state (touched only on `queue`)
    private let n = 1024
    private let hop = 512
    private var fftSetup: FFTSetup
    private var window: [Float]
    private var pending: [Float] = []
    private var prevMags = [Float](repeating: 0, count: 512)
    private var fluxHist: [Double] = []
    private var peak = 1.0
    private var frames: Int64 = 0
    private var lastBeatT = -10.0
    private var intervalEMA = 0.5
    private var fast = 0.0
    private var slow = 0.0
    private var quietFrames = 0
    private var quietLatchT = -100.0
    private var lastDropT = -100.0
    private var beatID = 0
    private var dropID = 0
    var dropSensitivity = 1.0

    private override init() {
        fftSetup = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))!
        window = [Float](repeating: 0, count: 1024)
        super.init()
        vDSP_hann_window(&window, 1024, Int32(vDSP_HANN_NORM))
    }

    func start() {
        guard !starting, stream == nil else { return }
        starting = true
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first else { self.starting = false; return }
                let filter = SCContentFilter(display: display, excludingWindows: [])
                let cfg = SCStreamConfiguration()
                cfg.capturesAudio = true
                cfg.excludesCurrentProcessAudio = true
                cfg.sampleRate = 44100
                cfg.channelCount = 1
                cfg.width = 2
                cfg.height = 2
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: 2)
                let st = SCStream(filter: filter, configuration: cfg, delegate: self)
                try st.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                try st.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
                try await st.startCapture()
                self.stream = st
            } catch {
                print("Aura: system audio capture unavailable (\(error.localizedDescription)). Using lyric-driven visuals.")
            }
            self.starting = false
        }
    }

    func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        var s = snap
        s.live = Date().timeIntervalSince(lastSampleTime) < 0.7
        return s
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        self.stream = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        var abl = AudioBufferList()
        var block: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &abl,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: UInt32(kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment),
            blockBufferOut: &block)
        guard status == noErr, let raw = abl.mBuffers.mData else { return }
        let count = Int(abl.mBuffers.mDataByteSize) / MemoryLayout<Float>.size
        let p = raw.assumingMemoryBound(to: Float.self)
        pending.append(contentsOf: UnsafeBufferPointer(start: p, count: count))
        frames += Int64(count)
        while pending.count >= n {
            analyze(Array(pending[0..<n]))
            pending.removeFirst(hop)
        }
        lock.lock(); lastSampleTime = Date(); lock.unlock()
    }

    private func analyze(_ x: [Float]) {
        var windowed = [Float](repeating: 0, count: n)
        vDSP_vmul(x, 1, window, 1, &windowed, 1, vDSP_Length(n))
        var rms: Float = 0
        vDSP_rmsqv(x, 1, &rms, vDSP_Length(n))

        var real = [Float](repeating: 0, count: n / 2)
        var imag = [Float](repeating: 0, count: n / 2)
        var mags = [Float](repeating: 0, count: n / 2)
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { cp in
                        vDSP_ctoz(cp, 2, &split, 1, vDSP_Length(n / 2))
                    }
                }
                vDSP_fft_zrip(fftSetup, &split, 1, 10, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &mags, 1, vDSP_Length(n / 2))
            }
        }

        // 64 log-spaced bands (~43 Hz to ~17 kHz) with a gentle treble tilt, auto-gain normalized
        var raw = [Double](repeating: 0, count: 64)
        for k in 0..<64 {
            let lo = max(1, Int(pow(400.0, Double(k) / 64.0)))
            let hi = max(lo + 1, Int(pow(400.0, Double(k + 1) / 64.0)))
            var sum: Float = 0
            for bin in lo..<hi { sum += mags[bin] }
            let avg = sum / Float(hi - lo)
            raw[k] = Double(avg).squareRoot() * (1 + Double(k) / 64.0 * 2.0)
        }
        let m = raw.max() ?? 0
        peak = max(peak * 0.9985, m, 1.0)
        let bands = raw.map { min(1.0, $0 / peak) }

        // onset detection on the low end (kick/bass): spectral flux vs. adaptive threshold
        var flux = 0.0
        var bassE = 0.0
        for i in 1..<14 {
            let d = Double(mags[i] - prevMags[i])
            if d > 0 { flux += d }
            bassE += Double(mags[i])
        }
        prevMags = mags
        fluxHist.append(flux)
        if fluxHist.count > 90 { fluxHist.removeFirst() }
        let mean = fluxHist.reduce(0, +) / Double(fluxHist.count)
        let variance = fluxHist.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(fluxHist.count)
        let thr = mean + 1.4 * variance.squareRoot() + 1e-6

        let t = Double(frames) / 44100.0
        var beat = false
        var strength = 0.0
        if flux > thr && t - lastBeatT > 0.2 && fluxHist.count > 20 && rms > 0.004 {
            beat = true
            strength = min(1.0, (flux - thr) / (thr + 1e-6) + 0.3)
            let iv = t - lastBeatT
            if iv < 1.2 { intervalEMA = intervalEMA * 0.8 + iv * 0.2 }
            lastBeatT = t
            beatID += 1
        }

        // "drop" = strong hit right after a quiet/breakdown section, or an extremely strong hit
        fast += (bassE - fast) * 0.045
        slow += (bassE - slow) * 0.0023
        let k = max(0.3, dropSensitivity)
        if fast < slow * 0.75 { quietFrames += 1 } else { quietFrames = 0 }
        if quietFrames > 25 { quietLatchT = t }
        var drop = false
        if beat && t - lastDropT > 3 {
            let afterBreak = t - quietLatchT < 4 && quietLatchT > lastDropT && strength > 0.4 && bassE > slow * 1.3
            let huge = strength > max(0.4, 0.8 / k) && fast > slow * max(1.15, 1.5 / k) && t - lastDropT > max(3.0, 6.0 / k)
            if afterBreak || huge {
                drop = true
                lastDropT = t
                dropID += 1
                quietFrames = 0
            }
        }

        lock.lock()
        snap.bands = bands
        if beat { snap.beatID = beatID; snap.beatStrength = strength }
        if drop { snap.dropID = dropID }
        snap.interval = intervalEMA
        lock.unlock()
    }
}
