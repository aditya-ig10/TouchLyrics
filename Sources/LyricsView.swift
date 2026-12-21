import Cocoa
import QuartzCore

struct ComputedLyricsLayout {
    let zoneFrame: CGRect
    let backgroundFrame: CGRect
    let isFullWidthBackground: Bool
    let textFrame: CGRect
    let font: NSFont
    let textWidth: CGFloat
    let textStartX: CGFloat
    let noteFrame: CGRect?
    let alignmentMode: CATextLayerAlignmentMode
}

enum LyricsLayoutEngine {
    static func fit(_ text: String, maxWidth: CGFloat, maxFontSize: CGFloat) -> (NSFont, CGFloat) {
        let clampedMax = max(11, floor(maxFontSize))
        let safeMaxWidth = max(20, maxWidth)
        var size = clampedMax
        while size >= 11 {
            let f = NSFont.systemFont(ofSize: size, weight: .semibold)
            let w = (text as NSString).size(withAttributes: [.font: f]).width
            if w <= safeMaxWidth { return (f, w) }
            size -= 1
        }
        let f = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let w = min((text as NSString).size(withAttributes: [.font: f]).width, safeMaxWidth)
        return (f, w)
    }

    static func compute(boundsSize: CGSize, text: String, config: LayoutConfig) -> ComputedLyricsLayout {
        let W = max(80, boundsSize.width)
        let H = max(24, boundsSize.height)
        let margin = min(CGFloat(config.edgeMargin), max(0, (W - 80) / 2))
        let usableLeft = margin
        let usableRight = W - margin
        let usableW = max(60, usableRight - usableLeft)

        let offset = CGFloat(config.horizontalOffset * config.previewWidthScale)
        let hasManualWidth = config.manualWidthPt > 0
        let zoneX: CGFloat
        let zoneW: CGFloat

        if !hasManualWidth {
            switch config.alignment {
            case .left:
                zoneX = min(max(4, usableLeft + offset), max(4, W - 64))
                let rightLimit = offset < 0 ? (W - 4) : usableRight
                zoneW = max(60, rightLimit - zoneX)
            case .right:
                let rightEdge = max(64, min(W - 4, usableRight + offset))
                let leftLimit: CGFloat = offset > 0 ? usableLeft : 4
                zoneX = min(leftLimit, rightEdge - 60)
                zoneW = max(60, rightEdge - zoneX)
            case .center:
                let targetCenter = usableLeft + usableW / 2 + offset
                let clampedCenter = min(max(34, targetCenter), W - 34)
                let halfSpan = max(30, min(clampedCenter - 4, (W - 4) - clampedCenter))
                zoneX = clampedCenter - halfSpan
                zoneW = halfSpan * 2
            }
        } else {
            let scaledManual = CGFloat(config.manualWidthPt * config.previewWidthScale)
            let rawW = max(80, min(W - 8, scaledManual))
            let baseX: CGFloat
            switch config.alignment {
            case .left:   baseX = usableLeft
            case .center: baseX = usableLeft + (usableW - rawW) / 2
            case .right:  baseX = usableRight - rawW
            }
            zoneX = min(max(4, baseX + offset), max(4, W - 4 - rawW))
            zoneW = rawW
        }

        let isFullWidthBg = !hasManualWidth && abs(offset) < 0.5
        let backgroundFrame = isFullWidthBg
            ? CGRect(x: 0, y: 0, width: W, height: H)
            : CGRect(x: zoneX, y: 1, width: zoneW, height: H - 2)

        // Add subtle inner horizontal padding when rendering a manual-width pill.
        let innerPad: CGFloat = (!isFullWidthBg && zoneW > 96) ? 10 : 0
        let contentX = zoneX + innerPad
        let contentW = max(40, zoneW - innerPad * 2)

        let iconReserve: CGFloat = 24
        var textZoneX = contentX
        var textZoneW = contentW

        switch config.noteMode {
        case .hidden:
            break
        case .leftEdge:
            let fixedNoteX = max(8, margin)
            let noteEnd = fixedNoteX + 22
            if contentX < noteEnd && (contentX + contentW) > noteEnd + 40 {
                textZoneX = noteEnd
                textZoneW = max(40, (contentX + contentW) - noteEnd)
            }
        case .besideText:
            if contentW > 84 {
                textZoneX = contentX + iconReserve
                textZoneW = contentW - iconReserve
            }
        }

        let (font, measuredW) = fit(text, maxWidth: textZoneW, maxFontSize: CGFloat(config.maxFontSize))
        let actualW = min(measuredW, textZoneW)

        let textStartX: CGFloat
        let alignmentMode: CATextLayerAlignmentMode
        switch config.alignment {
        case .left:
            textStartX = textZoneX
            alignmentMode = .left
        case .center:
            textStartX = textZoneX + (textZoneW - actualW) / 2
            alignmentMode = .center
        case .right:
            textStartX = textZoneX + (textZoneW - actualW)
            alignmentMode = .right
        }

        let th = ceil(font.ascender - font.descender) + 2
        let textY = (H - th) / 2 + 1 + CGFloat(config.verticalOffset)
        let textFrame = CGRect(x: textZoneX, y: textY, width: textZoneW, height: th)

        let noteFrame: CGRect?
        let noteY = (H - 22) / 2 + CGFloat(config.verticalOffset)
        switch config.noteMode {
        case .hidden:
            noteFrame = nil
        case .leftEdge:
            noteFrame = CGRect(x: max(8, margin), y: noteY, width: 20, height: 22)
        case .besideText:
            if contentW > 84 {
                noteFrame = CGRect(x: max(4, textStartX - 22), y: noteY, width: 20, height: 22)
            } else {
                noteFrame = nil
            }
        }

        return ComputedLyricsLayout(
            zoneFrame: CGRect(x: zoneX, y: 0, width: zoneW, height: H),
            backgroundFrame: backgroundFrame,
            isFullWidthBackground: isFullWidthBg,
            textFrame: textFrame,
            font: font,
            textWidth: actualW,
            textStartX: textStartX,
            noteFrame: noteFrame,
            alignmentMode: alignmentMode
        )
    }
}

// MARK: - Animated line layer (dim text + bright "karaoke" sweep)

final class LineLayer: CALayer {
    private let dim = CATextLayer()
    private let bright = CATextLayer()
    private let sweep = CAGradientLayer()
    private(set) var layout: ComputedLyricsLayout
    private var karaokeEnabled: Bool
    private let soft: CGFloat = 16

    override init(layer: Any) {
        self.layout = ComputedLyricsLayout(
            zoneFrame: .zero, backgroundFrame: .zero, isFullWidthBackground: true,
            textFrame: .zero, font: NSFont.systemFont(ofSize: 15),
            textWidth: 0, textStartX: 0, noteFrame: nil, alignmentMode: .center
        )
        self.karaokeEnabled = true
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("unused") }

    init(text: String, size: CGSize, scale: CGFloat, config: LayoutConfig, palette: AdaptivePalette) {
        self.layout = LyricsLayoutEngine.compute(boundsSize: size, text: text, config: config)
        self.karaokeEnabled = config.karaokeSweep
        super.init()
        frame = CGRect(origin: .zero, size: size)

        let layers: [(CATextLayer, NSColor)] = [
            (dim, palette.dimText),
            (bright, palette.brightText)
        ]
        for (l, c) in layers {
            l.string = text
            l.font = layout.font
            l.fontSize = layout.font.pointSize
            l.foregroundColor = c.cgColor
            l.alignmentMode = layout.alignmentMode
            l.truncationMode = .end
            l.contentsScale = scale
            l.frame = layout.textFrame
            addSublayer(l)
        }

        if karaokeEnabled {
            sweep.startPoint = CGPoint(x: 0, y: 0.5)
            sweep.endPoint = CGPoint(x: 1, y: 0.5)
            sweep.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
            bright.mask = sweep
            setProgress(0)
        } else {
            dim.isHidden = true
            bright.mask = nil
        }
    }

    func updatePalette(_ palette: AdaptivePalette) {
        dim.foregroundColor = palette.dimText.cgColor
        bright.foregroundColor = palette.brightText.cgColor
    }

    func setProgress(_ p: CGFloat) {
        guard karaokeEnabled else { return }
        let localStartX = layout.textStartX - layout.textFrame.origin.x
        let w = layout.textWidth * max(0, min(1, p))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sweep.frame = CGRect(x: localStartX, y: 0, width: w + soft, height: bright.bounds.height)
        sweep.locations = [0, NSNumber(value: Double(w / max(1, w + soft))), 1]
        CATransaction.commit()
    }
}

// MARK: - Touch Bar view

final class LyricsView: NSView {
    private let preferredWidth: CGFloat
    override var intrinsicContentSize: NSSize { NSSize(width: preferredWidth, height: 30) }

    var onHoldToggleBackground: (() -> Void)?
    var onBoundsWidthChanged: ((CGFloat) -> Void)?

    private let bgGradient = CAGradientLayer()
    private let host = CALayer()
    private let note = CATextLayer()
    private let trackBar = CALayer()
    private let zoneGuide = CALayer()
    private var current: LineLayer?
    private var config: LayoutConfig
    private var activeGradient: AccentGradient?
    private var lastText = "♪"
    private var lastLit = true
    private var lastProgress: CGFloat = 1.0
    private var lastTrackFraction: Double = 0
    private var lastKnownSize: CGSize = .zero
    private let showZoneGuide: Bool

    private var layerScale: CGFloat {
        window?.backingScaleFactor ?? 2.0
    }

    private var currentPalette: AdaptivePalette {
        AccentExtractor.adaptivePalette(for: activeGradient, backgroundMode: config.backgroundMode)
    }

    init(
        frame frameRect: NSRect,
        config: LayoutConfig = SettingsStore.shared.layoutConfig,
        preferredWidth: CGFloat = max(600, TLTouchBarScreenSize().width),
        showZoneGuide: Bool = false,
        enableHoldGesture: Bool = true
    ) {
        self.config = config
        self.preferredWidth = preferredWidth
        self.showZoneGuide = showZoneGuide
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true

        bgGradient.startPoint = CGPoint(x: 0, y: 0.5)
        bgGradient.endPoint = CGPoint(x: 1, y: 0.5)
        bgGradient.masksToBounds = true
        bgGradient.opacity = 0
        layer?.addSublayer(bgGradient)

        host.frame = bounds
        layer?.addSublayer(host)

        if showZoneGuide {
            zoneGuide.borderWidth = 1
            zoneGuide.borderColor = NSColor(white: 1, alpha: 0.18).cgColor
            zoneGuide.backgroundColor = NSColor(white: 1, alpha: 0.05).cgColor
            zoneGuide.cornerRadius = 6
            layer?.addSublayer(zoneGuide)
        }

        note.string = "♪"
        note.fontSize = 15
        note.alignmentMode = .center
        note.foregroundColor = AdaptivePalette.darkBackground.noteColor.cgColor
        note.contentsScale = 2
        note.frame = CGRect(x: 14, y: 4, width: 20, height: 22)
        layer?.addSublayer(note)

        trackBar.backgroundColor = AdaptivePalette.darkBackground.progressColor.cgColor
        trackBar.frame = CGRect(x: 0, y: 0, width: 0, height: 1.5)
        layer?.addSublayer(trackBar)

        if enableHoldGesture {
            allowedTouchTypes = [.direct]
            let hold = NSPressGestureRecognizer(target: self, action: #selector(handleHoldGesture(_:)))
            hold.minimumPressDuration = 0.45
            hold.allowedTouchTypes = [.direct]
            addGestureRecognizer(hold)
        }

        lastKnownSize = bounds.size
    }

    required init?(coder: NSCoder) { fatalError("unused") }

    @objc private func handleHoldGesture(_ sender: NSPressGestureRecognizer) {
        guard sender.state == .began else { return }
        onHoldToggleBackground?()
    }

    override func layout() {
        super.layout()
        guard bounds.size != lastKnownSize else { return }
        lastKnownSize = bounds.size
        host.frame = bounds
        relayoutCurrent(animatedNote: false)
        setTrackProgress(lastTrackFraction)
        if bounds.width > 100 {
            onBoundsWidthChanged?(bounds.width)
        }
    }

    func applyConfig(_ newConfig: LayoutConfig) {
        guard newConfig != config else { return }
        let bgChanged = newConfig.backgroundMode != config.backgroundMode
        config = newConfig
        relayoutCurrent(animatedNote: false, animateBackground: bgChanged)
        setTrackProgress(lastTrackFraction)
    }

    func setBackgroundGradient(_ gradient: AccentGradient?, animated: Bool = true) {
        guard gradient != activeGradient else { return }
        activeGradient = gradient
        updateAppearance(for: current?.layout, animated: animated)
    }

    func setTrackProgress(_ f: Double) {
        lastTrackFraction = f
        let palette = currentPalette
        let layout = current?.layout
        let barRect: CGRect
        if config.backgroundMode == .coverGradient, let layout = layout, !layout.isFullWidthBackground {
            let bg = layout.backgroundFrame
            barRect = CGRect(x: bg.minX + 4, y: bg.minY, width: max(0, bg.width - 8) * CGFloat(max(0, min(1, f))), height: 1.5)
        } else {
            barRect = CGRect(x: 0, y: 0, width: bounds.width * CGFloat(max(0, min(1, f))), height: 1.5)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackBar.isHidden = !config.showProgressBar
        trackBar.backgroundColor = palette.progressColor.cgColor
        trackBar.frame = barRect
        CATransaction.commit()
    }

    func setPlaying(_ playing: Bool) {
        host.opacity = playing ? 1 : 0.55
        if playing {
            if note.animation(forKey: "pulse") == nil {
                let a = CABasicAnimation(keyPath: "opacity")
                a.fromValue = 0.35; a.toValue = 1.0
                a.duration = 0.7; a.autoreverses = true; a.repeatCount = .infinity
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                note.add(a, forKey: "pulse")
            }
        } else {
            note.removeAnimation(forKey: "pulse")
            note.opacity = 0.65
        }
    }

    func setLineProgress(_ p: CGFloat) {
        lastProgress = p
        current?.setProgress(p)
    }

    private func updateAppearance(for layout: ComputedLyricsLayout?, animated: Bool) {
        let palette = currentPalette
        let grad = activeGradient ?? .previewDark
        let showGrad = (config.backgroundMode == .coverGradient)

        CATransaction.begin()
        if !animated {
            CATransaction.setDisableActions(true)
        } else {
            CATransaction.setAnimationDuration(0.28)
        }

        if let layout = layout {
            bgGradient.frame = layout.backgroundFrame
            bgGradient.cornerRadius = layout.isFullWidthBackground ? 0 : 7
        } else {
            bgGradient.frame = bounds
            bgGradient.cornerRadius = 0
        }

        bgGradient.colors = [grad.color1.cgColor, grad.color2.cgColor]
        bgGradient.opacity = showGrad ? 1.0 : 0.0
        bgGradient.borderWidth = (showGrad && layout?.isFullWidthBackground == false) ? 0.75 : 0
        bgGradient.borderColor = palette.borderColor.cgColor

        note.foregroundColor = palette.noteColor.cgColor
        trackBar.backgroundColor = palette.progressColor.cgColor
        current?.updatePalette(palette)

        if showZoneGuide {
            zoneGuide.borderColor = palette.borderColor.cgColor
        }
        CATransaction.commit()
    }

    private func updateNoteAndGuide(for layout: ComputedLyricsLayout, animatedNote: Bool, animateBackground: Bool) {
        CATransaction.begin()
        if !animatedNote { CATransaction.setDisableActions(true) }
        else { CATransaction.setAnimationDuration(0.18) }
        if let nf = layout.noteFrame {
            note.isHidden = false
            note.contentsScale = layerScale
            note.frame = nf
        } else {
            note.isHidden = true
        }
        if showZoneGuide {
            zoneGuide.frame = layout.zoneFrame.insetBy(dx: 0, dy: 2)
        }
        CATransaction.commit()
        updateAppearance(for: layout, animated: animateBackground)
    }

    private func relayoutCurrent(animatedNote: Bool, animateBackground: Bool = false) {
        guard bounds.width > 10 && bounds.height > 10 else { return }
        host.frame = bounds
        current?.removeFromSuperlayer()
        let palette = currentPalette
        let rebuilt = LineLayer(text: lastText, size: bounds.size, scale: layerScale, config: config, palette: palette)
        rebuilt.setProgress(lastLit ? 1 : lastProgress)
        host.addSublayer(rebuilt)
        current = rebuilt
        updateNoteAndGuide(for: rebuilt.layout, animatedNote: animatedNote, animateBackground: animateBackground)
    }

    /// Swap in a new line: the old one floats up and fades, the new one springs in from below.
    func present(_ text: String, lit: Bool) {
        lastText = text
        lastLit = lit
        lastProgress = lit ? 1 : 0

        guard bounds.width > 10 && bounds.height > 10 else { return }
        host.frame = bounds

        let palette = currentPalette
        let new = LineLayer(text: text, size: bounds.size, scale: layerScale, config: config, palette: palette)
        if lit { new.setProgress(1) }
        host.addSublayer(new)
        let old = current
        current = new
        updateNoteAndGuide(for: new.layout, animatedNote: true, animateBackground: false)

        CATransaction.begin()
        if let old = old {
            CATransaction.setCompletionBlock { old.removeFromSuperlayer() }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1; fade.toValue = 0; fade.duration = 0.22
            fade.fillMode = .forwards; fade.isRemovedOnCompletion = false
            let up = CABasicAnimation(keyPath: "transform.translation.y")
            up.fromValue = 0; up.toValue = 14; up.duration = 0.22
            up.timingFunction = CAMediaTimingFunction(name: .easeIn)
            up.fillMode = .forwards; up.isRemovedOnCompletion = false
            old.add(fade, forKey: "fade")
            old.add(up, forKey: "up")
        }
        let spring = CASpringAnimation(keyPath: "transform.translation.y")
        spring.fromValue = -16; spring.toValue = 0
        spring.mass = 1; spring.stiffness = 220; spring.damping = 16
        spring.duration = spring.settlingDuration
        let fadeIn = CABasicAnimation(keyPath: "opacity")
        fadeIn.fromValue = 0; fadeIn.toValue = 1; fadeIn.duration = 0.25
        new.add(spring, forKey: "in")
        new.add(fadeIn, forKey: "fadeIn")
        CATransaction.commit()
    }
}
