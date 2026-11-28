import SwiftUI
import AppKit
import Combine

/// Borderless panel that can be dragged by its background; reports mouse-up so we can snap.
final class DiscPanel: NSPanel {
    var onMouseUp: (() -> Void)?
    override var canBecomeKey: Bool { false }
    override func sendEvent(_ event: NSEvent) {
        super.sendEvent(event)
        if event.type == .leftMouseUp { onMouseUp?() }
    }
}

final class DiscController {
    private static let discSize = CGSize(width: 210, height: 210)
    private static let lyricsSize = CGSize(width: 380, height: 190)
    private static let margin: CGFloat = 12
    private static let zoomScale: CGFloat = 2.4      // how big the disc gets on a drop
    private static let level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    private static let ringSize: CGFloat = 420

    private let s = Settings.shared
    private let panel: DiscPanel
    private let lyricsPanel: NSPanel
    private var bag = Set<AnyCancellable>()
    private var zooming = false
    private var homeFrame = CGRect.zero
    private var frameTimer: Timer?

    init() {
        panel = DiscPanel(contentRect: CGRect(origin: .zero, size: Self.discSize),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        lyricsPanel = NSPanel(contentRect: CGRect(origin: .zero, size: Self.lyricsSize),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        for p in [panel, lyricsPanel] as [NSPanel] { Self.style(p) }

        panel.contentView = NSHostingView(rootView: DiscView())
        panel.isMovableByWindowBackground = true
        lyricsPanel.contentView = NSHostingView(rootView: LyricsView())
        lyricsPanel.ignoresMouseEvents = true

        panel.onMouseUp = { [weak self] in self?.snap() }
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            self?.updateLyricsFrame()
        }
        s.$anchor.sink { [weak self] a in self?.place(a, animated: true) }.store(in: &bag)
        s.$lyricPlacement.sink { [weak self] _ in
            DispatchQueue.main.async { guard let self else { return }; self.place(self.s.anchor, animated: true) }
        }.store(in: &bag)
        s.$showLyrics.sink { [weak self] _ in
            DispatchQueue.main.async { guard let self else { return }; self.place(self.s.anchor, animated: true) }
        }.store(in: &bag)

        place(s.anchor, animated: false)
        panel.orderFrontRegardless()
        lyricsPanel.orderFrontRegardless()

        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.frameTick() }
        RunLoop.main.add(t, forMode: .common)
        frameTimer = t
    }

    private static func style(_ p: NSPanel) {
        p.isFloatingPanel = true
        p.level = level
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
    }

    // MARK: drop zoom

    /// Flies the disc from its corner to the middle of the screen, then back, following Visualizer.zoom.
    private func frameTick() {
        let v = Visualizer.shared
        v.tick(Date())
        let z: Double = s.dropZoom ? v.zoom : 0
        if z > 0.001 {
            guard let screen = panel.screen ?? NSScreen.main else { return }
            if !zooming {
                zooming = true
                homeFrame = panel.frame
                panel.ignoresMouseEvents = true
            }
            let w = Self.discSize.width * Self.zoomScale
            let h = Self.discSize.height * Self.zoomScale
            let target = CGRect(x: screen.frame.midX - w / 2, y: screen.frame.midY - h / 2, width: w, height: h)
            let k = CGFloat(z)
            let f = CGRect(x: homeFrame.minX + (target.minX - homeFrame.minX) * k,
                           y: homeFrame.minY + (target.minY - homeFrame.minY) * k,
                           width: homeFrame.width + (target.width - homeFrame.width) * k,
                           height: homeFrame.height + (target.height - homeFrame.height) * k)
            panel.setFrame(f, display: true)
        } else if zooming {
            zooming = false
            panel.ignoresMouseEvents = false
            panel.setFrame(homeFrame, display: true)
            updateLyricsFrame()
        }
    }

    // MARK: snapping

    private func origin(for a: Anchor, in vf: CGRect) -> CGPoint {
        let w = Self.discSize.width, h = Self.discSize.height, m = (s.lyricPlacement == .circular && s.showLyrics) ? CGFloat(56) : Self.margin
        switch a {
        case .bottomLeft:  return CGPoint(x: vf.minX + m, y: vf.minY + m)
        case .bottomRight: return CGPoint(x: vf.maxX - w - m, y: vf.minY + m)
        case .topLeft:     return CGPoint(x: vf.minX + m, y: vf.maxY - h - m)
        case .topRight:    return CGPoint(x: vf.maxX - w - m, y: vf.maxY - h - m)
        case .center:      return CGPoint(x: vf.midX - w / 2, y: vf.midY - h / 2)
        }
    }

    private func nearestAnchor() -> Anchor {
        guard let screen = panel.screen ?? NSScreen.main else { return s.anchor }
        let vf = screen.visibleFrame
        let c = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        func dist(_ a: Anchor) -> CGFloat {
            let o = origin(for: a, in: vf)
            return hypot(o.x + Self.discSize.width / 2 - c.x, o.y + Self.discSize.height / 2 - c.y)
        }
        return Anchor.allCases.min { dist($0) < dist($1) } ?? s.anchor
    }

    private func snap() {
        guard !zooming else { return }
        s.anchor = nearestAnchor()
    }

    private func place(_ a: Anchor, animated: Bool) {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let o = origin(for: a, in: screen.visibleFrame)
        if zooming {                                   // mid-zoom: just move the "home" it returns to
            homeFrame = CGRect(origin: o, size: Self.discSize)
            return
        }
        panel.setFrame(CGRect(origin: o, size: Self.discSize), display: true, animate: animated)
        updateLyricsFrame()
    }

    // MARK: lyrics placement

    private func updateLyricsFrame() {
        guard !zooming, let screen = panel.screen ?? NSScreen.main else { return }
        let vf = screen.visibleFrame
        let a = nearestAnchor()
        let d = panel.frame
        let L = Self.lyricsSize
        let layout = LyricsLayout.shared
        if s.lyricPlacement == .circular {
            let R = Self.ringSize
            lyricsPanel.setFrame(CGRect(x: d.midX - R / 2, y: d.midY - R / 2, width: R, height: R), display: true)
            layout.set(h: .center, v: .center)
            return
        }
        var o = CGPoint.zero

        if s.lyricPlacement == .bubble {
            let above = !a.isTop
            o.y = above ? d.maxY : d.minY - L.height
            o.x = a.isLeft ? d.minX : (a.isRight ? d.maxX - L.width : d.midX - L.width / 2)
            layout.set(h: a.isLeft ? .leading : (a.isRight ? .trailing : .center), v: above ? .bottom : .top)
        } else {
            let right = !a.isRight
            o.x = right ? d.maxX : d.minX - L.width
            o.y = d.midY - L.height / 2
            layout.set(h: right ? .leading : .trailing, v: .center)
        }
        o.x = max(vf.minX, min(o.x, vf.maxX - L.width))
        o.y = max(vf.minY, min(o.y, vf.maxY - L.height))
        lyricsPanel.setFrame(CGRect(origin: o, size: L), display: true)
    }
}
