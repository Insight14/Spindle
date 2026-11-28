<p align="center">
  <img src="assets/banner.png" alt="Spindle: a living desktop music visualizer for macOS" width="100%">
</p>

# Spindle

A living desktop music visualizer for macOS. Whatever is playing in Spotify shows up as a spinning album disc on your desktop, with synced lyrics and a screen border that moves with the music.

## Features

- **Spinning album disc** with a live sound-bar ring. Drag it anywhere and it snaps to a screen corner (above the Dock) or the exact center.
- **Synced lyrics** in three styles: a text bubble, beside the disc, or curved around the disc. Show the current line only, or four lines with the current one in bold.
- **Ad-lib effects.** Shouts like "YEAH!" or "IT'S LIT!" flash from white to your gradient and pop up. Drawn-out "OOOOO" sounds grow into a spinning, waving ring of text. The word lists are easy to edit.
- **Reactive screen border:** a color gradient, sound bars on any side or the whole perimeter, or both together.
- **8 border patterns:** Siri-style ocean waves, electricity, fire, mist, pixels, falling snow, heart monitor, and glitter.
- **Album-color gradients.** The gradient follows the dominant colors of the current cover, or use your own three colors.
- **Beat reactions.** The disc pulses on every beat and flies to the center of the screen on a beat drop, spinning faster, then returns.
- Real audio reactivity through system audio capture. Without it, Spindle falls back to lyric timing.

## Requirements

- macOS 13 or later
- Xcode 15 or later (or Swift 5.9 toolchain)
- The Spotify desktop app

## Run it

```bash
git clone https://github.com/Insight14/Spindle.git
cd Spindle
swift run
```

Or open `Package.swift` in Xcode and press ⌘R.

Spindle lives in the menu bar (disc icon). Choose **Settings…** there to customize everything.

### Permissions

- **Automation:** the first launch asks to control Spotify, which is how it reads the current song.
- **Screen & System Audio Recording:** lets Spindle listen to your system audio for beats and bars. Spindle only analyzes the audio; it never records or stores it. Grant it, then quit and relaunch. If you decline, the visuals still work from lyric timing.

## Customizing

- Everything common is in **Settings…**: disc position, lyric style, border effect, pattern, colors, spike intensity, drop sensitivity, and which screen sides to use.
- Add your own ad-libs in `AdLibs.shoutPhrases` in `LyricsView.swift`.
- Change how big the beat-drop zoom gets with `zoomScale` in `DiscController.swift`.

## How it works

| Piece | What it does |
|---|---|
| `NowPlaying` | Reads Spotify via AppleScript, fetches synced lyrics from [LRCLIB](https://lrclib.net) |
| `AudioTap` | Captures system audio with ScreenCaptureKit, runs an FFT and beat/drop detection |
| `Visualizer` | Turns audio (or lyric timing) into levels, pulses, and the drop-zoom envelope |
| `BorderView` / `BorderPatterns` | Draws the click-through full-screen border overlay |
| `DiscController` | The draggable, snapping disc window and the lyrics window |
| `ColorExtractor` | Picks gradient colors from the album cover |

## Notes

- Spindle is an independent project and is not affiliated with or endorsed by Spotify. Lyrics come from the community-run LRCLIB service.
- Beat-drop detection is heuristic. If it fires too often or too rarely, adjust **Drop sensitivity** in Settings.
