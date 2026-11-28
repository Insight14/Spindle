import SwiftUI

struct SettingsView: View {
    @ObservedObject private var s = Settings.shared

    var body: some View {
        Form {
            Section("Disc") {
                Picker("Position", selection: $s.anchor) {
                    ForEach(Anchor.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Pulse on every beat", isOn: $s.beatPulse)
                Toggle("Zoom to center on beat drops", isOn: $s.dropZoom)
                Text("You can also just drag the disc. It snaps to the nearest corner or the center.")
                    .font(.caption).foregroundStyle(.secondary)
                Slider(value: $s.dropSensitivity, in: 0.3...2) { Text("Drop sensitivity") }
                Button("Test drop zoom") { Visualizer.shared.testDrop() }
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    Text(Visualizer.shared.audioLive ? "Audio: live ✓" : "Audio: not detected, using lyric timing")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Lyrics") {
                Toggle("Show lyrics", isOn: $s.showLyrics)
                Picker("Placement", selection: $s.lyricPlacement) {
                    ForEach(LyricPlacement.allCases) { Text($0.label).tag($0) }
                }
                Picker("Lines", selection: $s.lyricLines) {
                    ForEach(LyricLines.allCases) { Text($0.label).tag($0) }
                }
            }
            Section("Screen border") {
                Picker("Effect", selection: $s.borderMode) {
                    ForEach(BorderMode.allCases) { Text($0.label).tag($0) }
                }
                Picker("Pattern", selection: $s.pattern) {
                    ForEach(BorderPattern.allCases) { Text($0.label).tag($0) }
                }
                Slider(value: $s.lineWidth, in: 2...16) { Text("Border thickness") }
                Slider(value: $s.sensitivity, in: 0.3...2) { Text("Spike intensity") }
            }
            Section("Colors") {
                Toggle("Match album cover colors", isOn: $s.useAlbumColors)
                ColorPicker("Custom color 1", selection: $s.color1).disabled(s.useAlbumColors)
                ColorPicker("Custom color 2", selection: $s.color2).disabled(s.useAlbumColors)
                ColorPicker("Custom color 3", selection: $s.color3).disabled(s.useAlbumColors)
            }
            Section("Sides (bars & patterns)") {
                Toggle("Top", isOn: $s.showTop)
                Toggle("Bottom", isOn: $s.showBottom)
                Toggle("Left", isOn: $s.showLeft)
                Toggle("Right", isOn: $s.showRight)
                Button("Whole perimeter") {
                    s.showTop = true; s.showBottom = true; s.showLeft = true; s.showRight = true
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 400, height: 780)
    }
}
