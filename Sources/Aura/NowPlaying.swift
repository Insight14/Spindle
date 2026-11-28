import SwiftUI
import AppKit

struct LyricLine { let time: Double; let text: String }

/// Polls Spotify (via AppleScript), then fetches artwork + synced lyrics (LRCLIB) on track change.
final class NowPlaying: ObservableObject {
    static let shared = NowPlaying()

    @Published var title = ""
    @Published var artist = ""
    @Published var artwork: NSImage?
    @Published var isPlaying = false
    @Published var lyrics: [LyricLine] = []

    private var basePosition = 0.0
    private var baseDate = Date()
    private var trackKey = ""

    private static let script = """
    tell application "Spotify"
      if player state is stopped then return "stopped"
      set t to current track
      set art to ""
      try
        set art to artwork url of t
      end try
      return (player state as string) & "|||" & (name of t) & "|||" & (artist of t) & "|||" & art & "|||" & (duration of t) & "|||" & (player position)
    end tell
    """

    func start() {
        poll()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
    }

    func position(at date: Date) -> Double {
        isPlaying ? basePosition + date.timeIntervalSince(baseDate) : basePosition
    }

    func lineIndex(at date: Date) -> Int? {
        guard !lyrics.isEmpty else { return nil }
        let p = position(at: date) + 0.2
        return lyrics.lastIndex { $0.time <= p }
    }

    private func poll() {
        // Don't talk to Spotify unless it's running (AppleScript would launch it).
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty else {
            if isPlaying { isPlaying = false }
            return
        }
        var err: NSDictionary?
        guard let out = NSAppleScript(source: Self.script)?.executeAndReturnError(&err).stringValue else { return }
        if out == "stopped" { if isPlaying { isPlaying = false }; return }
        let p = out.components(separatedBy: "|||")
        guard p.count == 6 else { return }

        let playing = p[0] == "playing"
        let dur = (Double(p[4].replacingOccurrences(of: ",", with: ".")) ?? 0) / 1000
        basePosition = Double(p[5].replacingOccurrences(of: ",", with: ".")) ?? 0
        baseDate = Date()
        if isPlaying != playing { isPlaying = playing }

        let key = "\(p[1])—\(p[2])"
        if key != trackKey {
            trackKey = key
            title = p[1]; artist = p[2]
            lyrics = []; artwork = nil
            loadArtwork(p[3], key)
            loadLyrics(title: p[1], artist: p[2], duration: dur, key: key)
        }
    }

    private func loadArtwork(_ urlString: String, _ key: String) {
        guard let url = URL(string: urlString) else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let img = NSImage(data: data) else { return }
            let colors = ColorExtractor.dominant(from: img)
            DispatchQueue.main.async {
                if self?.trackKey == key {
                    self?.artwork = img
                    if !colors.isEmpty { Visualizer.shared.albumTarget = colors }
                }
            }
        }.resume()
    }

    private func loadLyrics(title: String, artist: String, duration: Double, key: String) {
        Task {
            let lines = await LRCLib.fetch(title: title, artist: artist, duration: duration)
            DispatchQueue.main.async { if self.trackKey == key { self.lyrics = lines } }
        }
    }
}

enum LRCLib {
    static func fetch(title: String, artist: String, duration: Double) async -> [LyricLine] {
        if let o = await json("get", ["track_name": title, "artist_name": artist, "duration": "\(Int(duration.rounded()))"]) as? [String: Any],
           let s = o["syncedLyrics"] as? String {
            let l = parse(s); if !l.isEmpty { return l }
        }
        if let arr = await json("search", ["track_name": title, "artist_name": artist]) as? [[String: Any]] {
            for o in arr {
                if let s = o["syncedLyrics"] as? String { let l = parse(s); if !l.isEmpty { return l } }
            }
        }
        return []
    }

    private static func json(_ path: String, _ q: [String: String]) async -> Any? {
        var c = URLComponents(string: "https://lrclib.net/api/\(path)")!
        c.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = c.url else { return nil }
        var r = URLRequest(url: url)
        r.setValue("Aura/0.1 (personal desktop visualizer)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: r),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    /// Parses "[mm:ss.xx] text" lines.
    static func parse(_ s: String) -> [LyricLine] {
        var out: [LyricLine] = []
        for raw in s.split(separator: "\n") {
            guard raw.hasPrefix("["), let close = raw.firstIndex(of: "]") else { continue }
            let stamp = raw[raw.index(after: raw.startIndex)..<close].split(separator: ":")
            guard stamp.count == 2, let m = Double(stamp[0]), let sec = Double(stamp[1]) else { continue }
            let text = raw[raw.index(after: close)...].trimmingCharacters(in: .whitespaces)
            out.append(LyricLine(time: m * 60 + sec, text: text))
        }
        return out.sorted { $0.time < $1.time }
    }
}
