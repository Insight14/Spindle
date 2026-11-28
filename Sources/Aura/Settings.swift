import SwiftUI
import AppKit

enum Anchor: String, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight, center
    var id: String { rawValue }
    var isLeft: Bool { self == .topLeft || self == .bottomLeft }
    var isRight: Bool { self == .topRight || self == .bottomRight }
    var isTop: Bool { self == .topLeft || self == .topRight }
    var label: String {
        switch self {
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        case .center: return "Center"
        }
    }
}

enum LyricPlacement: String, CaseIterable, Identifiable {
    case bubble, beside, circular
    var id: String { rawValue }
    var label: String {
        switch self {
        case .bubble: return "Text bubble"
        case .beside: return "Beside the disc"
        case .circular: return "Circular around the disc"
        }
    }
}

enum LyricLines: String, CaseIterable, Identifiable {
    case single, multi
    var id: String { rawValue }
    var label: String { self == .single ? "Current line only" : "4 lines, current bold" }
}

enum BorderMode: String, CaseIterable, Identifiable {
    case off, gradient, bars, both
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: return "Off"
        case .gradient: return "Gradient"
        case .bars: return "Sound bars"
        case .both: return "Gradient + bars"
        }
    }
}

enum BorderPattern: String, CaseIterable, Identifiable {
    case off, waves, electricity, fire, mist, pixels, snow, heartbeat, glitter
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: return "None"
        case .waves: return "Ocean waves"
        case .electricity: return "Electricity"
        case .fire: return "Fire"
        case .mist: return "Mist"
        case .pixels: return "Pixels"
        case .snow: return "Snow & snowflakes"
        case .heartbeat: return "Heart monitor"
        case .glitter: return "Glitter"
        }
    }
}

extension Color {
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }
    var hex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}

final class Settings: ObservableObject {
    static let shared = Settings()
    private static func save(_ v: Any, _ k: String) { UserDefaults.standard.set(v, forKey: k) }

    @Published var anchor: Anchor { didSet { Self.save(anchor.rawValue, "anchor") } }
    @Published var showLyrics: Bool { didSet { Self.save(showLyrics, "showLyrics") } }
    @Published var lyricPlacement: LyricPlacement { didSet { Self.save(lyricPlacement.rawValue, "placement") } }
    @Published var lyricLines: LyricLines { didSet { Self.save(lyricLines.rawValue, "lines") } }
    @Published var borderMode: BorderMode { didSet { Self.save(borderMode.rawValue, "borderMode") } }
    @Published var pattern: BorderPattern { didSet { Self.save(pattern.rawValue, "pattern") } }
    @Published var useAlbumColors: Bool { didSet { Self.save(useAlbumColors, "albumColors") } }
    @Published var beatPulse: Bool { didSet { Self.save(beatPulse, "beatPulse") } }
    @Published var dropZoom: Bool { didSet { Self.save(dropZoom, "dropZoom") } }
    @Published var color1: Color { didSet { Self.save(color1.hex, "c1"); refreshCustom() } }
    @Published var color2: Color { didSet { Self.save(color2.hex, "c2"); refreshCustom() } }
    @Published var color3: Color { didSet { Self.save(color3.hex, "c3"); refreshCustom() } }
    @Published var lineWidth: Double { didSet { Self.save(lineWidth, "lineWidth") } }
    @Published var sensitivity: Double { didSet { Self.save(sensitivity, "sens") } }
    @Published var showTop: Bool { didSet { Self.save(showTop, "top") } }
    @Published var showBottom: Bool { didSet { Self.save(showBottom, "bottom") } }
    @Published var showLeft: Bool { didSet { Self.save(showLeft, "left") } }
    @Published var showRight: Bool { didSet { Self.save(showRight, "right") } }
    @Published var dropSensitivity: Double { didSet { Self.save(dropSensitivity, "dropSens"); AudioTap.shared.dropSensitivity = dropSensitivity } }

    private var customRGB: [[Double]] = []

    private init() {
        let d = UserDefaults.standard
        func e<T: RawRepresentable>(_ k: String, _ def: T) -> T where T.RawValue == String {
            d.string(forKey: k).flatMap(T.init(rawValue:)) ?? def
        }
        func b(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) as? Bool ?? def }
        func n(_ k: String, _ def: Double) -> Double { d.object(forKey: k) as? Double ?? def }
        func c(_ k: String, _ def: String) -> Color { Color(hex: d.string(forKey: k) ?? def) }

        anchor = e("anchor", Anchor.bottomLeft)
        showLyrics = b("showLyrics", true)
        lyricPlacement = e("placement", LyricPlacement.bubble)
        lyricLines = e("lines", LyricLines.multi)
        borderMode = e("borderMode", BorderMode.both)
        pattern = e("pattern", BorderPattern.off)
        useAlbumColors = b("albumColors", true)
        beatPulse = b("beatPulse", true)
        dropZoom = b("dropZoom", true)
        color1 = c("c1", "FF4D6D")
        color2 = c("c2", "FFB703")
        color3 = c("c3", "8E7CFF")
        lineWidth = n("lineWidth", 5)
        sensitivity = n("sens", 1)
        showTop = b("top", true)
        showBottom = b("bottom", true)
        showLeft = b("left", true)
        showRight = b("right", true)
        dropSensitivity = n("dropSens", 1.0)
        refreshCustom()
        AudioTap.shared.dropSensitivity = dropSensitivity
    }

    private func refreshCustom() {
        customRGB = [color1, color2, color3].map { col in
            let n = NSColor(col).usingColorSpace(.sRGB) ?? NSColor.white
            return [Double(n.redComponent), Double(n.greenComponent), Double(n.blueComponent)]
        }
    }

    /// Album colors (smoothly animated by Visualizer) when enabled and available, else the custom colors.
    private var paletteRGB: [[Double]] {
        if useAlbumColors {
            let live = Visualizer.shared.liveRGB
            if live.count >= 3 { return live }
        }
        return customRGB
    }

    var palette: [Color] {
        paletteRGB.map { Color(red: $0[0], green: $0[1], blue: $0[2]) }
    }

    /// Smoothly sample the 3-color gradient at t in 0...1
    func color(at t: Double) -> Color {
        let cs = paletteRGB
        let p = max(0, min(1, t)) * Double(cs.count - 1)
        let i = min(Int(p), cs.count - 2)
        let f = p - Double(i)
        let a = cs[i], b = cs[i + 1]
        return Color(red: a[0] + (b[0] - a[0]) * f,
                     green: a[1] + (b[1] - a[1]) * f,
                     blue: a[2] + (b[2] - a[2]) * f)
    }
}
