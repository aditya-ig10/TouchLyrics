import Cocoa

final class CustomizeWindowController: NSWindowController, NSWindowDelegate {
    var onWindowVisibilityChanged: ((Bool) -> Void)?

    private let settings = SettingsStore.shared
    private var previewLyricsView: LyricsView!
    private var controlStripMock: NSView!
    private var previewWidthConstraint: NSLayoutConstraint!
    private var previewTimer: Timer?
    private var previewProgress: CGFloat = 0.35

    private var alignmentControl: NSSegmentedControl!
    private var placementControl: NSSegmentedControl!
    private var widthSlider: NSSlider!
    private var widthValueLabel: NSTextField!
    private var offsetSlider: NSSlider!
    private var offsetValueLabel: NSTextField!
    private var marginSlider: NSSlider!
    private var marginValueLabel: NSTextField!
    private var verticalSlider: NSSlider!
    private var verticalValueLabel: NSTextField!
    private var fontSlider: NSSlider!
    private var fontValueLabel: NSTextField!
    private var noteControl: NSSegmentedControl!
    private var progressCheck: NSButton!
    private var karaokeCheck: NSButton!
    private var trayCheck: NSButton!
    private var previewIdleCheck: NSButton!

    init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 500),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Customize Touch Bar Position & Layout"
        win.isReleasedWhenClosed = false
        win.center()
        super.init(window: win)
        win.delegate = self
        buildUI()
        syncControlsFromSettings()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSettingsChanged),
            name: SettingsStore.didChangeNotification,
            object: nil
        )
    }

    required init?(coder: NSCoder) { fatalError("unused") }

    deinit {
        NotificationCenter.default.removeObserver(self)
        previewTimer?.invalidate()
    }

    func showWindowAndActivate() {
        syncControlsFromSettings()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        startPreviewAnimation()
        onWindowVisibilityChanged?(true)
    }

    func windowWillClose(_ notification: Notification) {
        previewTimer?.invalidate()
        previewTimer = nil
        onWindowVisibilityChanged?(false)
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 14
        root.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        root.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: content.topAnchor),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor),
        ])

        // Preview header
        let previewLabel = NSTextField(labelWithString: "Live Touch Bar Preview (dashed box = lyrics zone)")
        previewLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        previewLabel.textColor = .secondaryLabelColor
        root.addArrangedSubview(previewLabel)

        // Mock Touch Bar bezel
        let bezel = NSView()
        bezel.wantsLayer = true
        bezel.layer?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 1).cgColor
        bezel.layer?.cornerRadius = 8
        bezel.layer?.borderWidth = 1
        bezel.layer?.borderColor = NSColor(white: 1, alpha: 0.14).cgColor
        bezel.translatesAutoresizingMaskIntoConstraints = false
        bezel.heightAnchor.constraint(equalToConstant: 42).isActive = true
        root.addArrangedSubview(bezel)
        bezel.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -40).isActive = true

        // Inner Touch Bar row (lyrics + optional mock control strip)
        let barRow = NSStackView()
        barRow.orientation = .horizontal
        barRow.spacing = 6
        barRow.alignment = .centerY
        barRow.translatesAutoresizingMaskIntoConstraints = false
        bezel.addSubview(barRow)
        NSLayoutConstraint.activate([
            barRow.leadingAnchor.constraint(equalTo: bezel.leadingAnchor, constant: 8),
            barRow.trailingAnchor.constraint(equalTo: bezel.trailingAnchor, constant: -8),
            barRow.centerYAnchor.constraint(equalTo: bezel.centerYAnchor),
            barRow.heightAnchor.constraint(equalToConstant: 30)
        ])

        // System close button (X) hint on left
        let closeHint = NSTextField(labelWithString: "✕")
        closeHint.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        closeHint.alignment = .center
        closeHint.textColor = NSColor(white: 1, alpha: 0.55)
        closeHint.wantsLayer = true
        closeHint.layer?.backgroundColor = NSColor(white: 1, alpha: 0.12).cgColor
        closeHint.layer?.cornerRadius = 6
        closeHint.translatesAutoresizingMaskIntoConstraints = false
        closeHint.widthAnchor.constraint(equalToConstant: 24).isActive = true
        closeHint.heightAnchor.constraint(equalToConstant: 24).isActive = true
        barRow.addArrangedSubview(closeHint)

        previewLyricsView = LyricsView(
            frame: NSRect(x: 0, y: 0, width: 490, height: 30),
            config: settings.layoutConfig,
            preferredWidth: 490,
            showZoneGuide: true
        )
        previewLyricsView.translatesAutoresizingMaskIntoConstraints = false
        previewLyricsView.setContentHuggingPriority(.init(1), for: .horizontal)
        previewLyricsView.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        previewLyricsView.heightAnchor.constraint(equalToConstant: 30).isActive = true
        previewWidthConstraint = previewLyricsView.widthAnchor.constraint(greaterThanOrEqualToConstant: 120)
        previewWidthConstraint.isActive = true
        barRow.addArrangedSubview(previewLyricsView)

        controlStripMock = NSView()
        controlStripMock.wantsLayer = true
        controlStripMock.layer?.backgroundColor = NSColor(white: 1, alpha: 0.10).cgColor
        controlStripMock.layer?.cornerRadius = 6
        controlStripMock.translatesAutoresizingMaskIntoConstraints = false
        controlStripMock.widthAnchor.constraint(equalToConstant: 130).isActive = true
        controlStripMock.heightAnchor.constraint(equalToConstant: 26).isActive = true
        let csLabel = NSTextField(labelWithString: "☀︎  🔊  ♪  ⋮")
        csLabel.font = NSFont.systemFont(ofSize: 11)
        csLabel.textColor = NSColor(white: 1, alpha: 0.65)
        csLabel.alignment = .center
        csLabel.translatesAutoresizingMaskIntoConstraints = false
        controlStripMock.addSubview(csLabel)
        NSLayoutConstraint.activate([
            csLabel.centerXAnchor.constraint(equalTo: controlStripMock.centerXAnchor),
            csLabel.centerYAnchor.constraint(equalTo: controlStripMock.centerYAnchor)
        ])
        barRow.addArrangedSubview(controlStripMock)

        // Controls grid
        alignmentControl = NSSegmentedControl(labels: ["Left", "Center", "Right"], trackingMode: .selectOne, target: self, action: #selector(alignmentChanged))
        placementControl = NSSegmentedControl(labels: ["Full Touch Bar", "Beside Control Strip"], trackingMode: .selectOne, target: self, action: #selector(placementChanged))
        noteControl = NSSegmentedControl(labels: ["Beside Lyric", "Left Edge", "Hidden"], trackingMode: .selectOne, target: self, action: #selector(noteChanged))

        (widthSlider, widthValueLabel) = makeSliderRow(min: 25, max: 100, value: 100, action: #selector(widthChanged))
        (offsetSlider, offsetValueLabel) = makeSliderRow(min: -300, max: 300, value: 0, action: #selector(offsetChanged))
        (marginSlider, marginValueLabel) = makeSliderRow(min: 0, max: 80, value: 16, action: #selector(marginChanged))
        (verticalSlider, verticalValueLabel) = makeSliderRow(min: -6, max: 6, value: 0, action: #selector(verticalChanged))
        (fontSlider, fontValueLabel) = makeSliderRow(min: 12, max: 22, value: 19, action: #selector(fontChanged))

        let zeroOffsetBtn = NSButton(title: "0", target: self, action: #selector(zeroOffset))
        zeroOffsetBtn.bezelStyle = .rounded
        zeroOffsetBtn.controlSize = .small

        let offsetContainer = NSStackView(views: [offsetSlider, offsetValueLabel, zeroOffsetBtn])
        offsetContainer.orientation = .horizontal
        offsetContainer.spacing = 8

        let grid = NSGridView(views: [
            [makeTitle("Position"), alignmentControl],
            [makeTitle("Touch Bar Mode"), placementControl],
            [makeTitle("Lyrics Width"), makeSliderContainer(widthSlider, widthValueLabel)],
            [makeTitle("Horizontal Offset"), offsetContainer],
            [makeTitle("Edge Padding"), makeSliderContainer(marginSlider, marginValueLabel)],
            [makeTitle("Vertical Offset"), makeSliderContainer(verticalSlider, verticalValueLabel)],
            [makeTitle("Max Font Size"), makeSliderContainer(fontSlider, fontValueLabel)],
            [makeTitle("♪ Icon"), noteControl],
        ])
        grid.rowSpacing = 10
        grid.columnSpacing = 14
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        root.addArrangedSubview(grid)
        grid.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -40).isActive = true

        // Checkboxes
        progressCheck = NSButton(checkboxWithTitle: "Show bottom progress bar", target: self, action: #selector(toggleProgress))
        karaokeCheck = NSButton(checkboxWithTitle: "Karaoke sweep highlight", target: self, action: #selector(toggleKaraoke))
        trayCheck = NSButton(checkboxWithTitle: "Show ♪ toggle button in Control Strip", target: self, action: #selector(toggleTray))
        previewIdleCheck = NSButton(checkboxWithTitle: "Preview lyrics on Touch Bar when idle", target: self, action: #selector(togglePreviewIdle))

        let checkCol1 = NSStackView(views: [progressCheck, karaokeCheck])
        checkCol1.orientation = .vertical
        checkCol1.alignment = .leading
        checkCol1.spacing = 6

        let checkCol2 = NSStackView(views: [trayCheck, previewIdleCheck])
        checkCol2.orientation = .vertical
        checkCol2.alignment = .leading
        checkCol2.spacing = 6

        let checkRow = NSStackView(views: [checkCol1, checkCol2])
        checkRow.orientation = .horizontal
        checkRow.spacing = 24
        checkRow.alignment = .top
        root.addArrangedSubview(checkRow)

        // Bottom buttons
        let resetBtn = NSButton(title: "Reset Defaults", target: self, action: #selector(resetDefaults))
        resetBtn.bezelStyle = .rounded

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)

        let doneBtn = NSButton(title: "Done", target: self, action: #selector(closeWindow))
        doneBtn.bezelStyle = .rounded
        doneBtn.keyEquivalent = "\r"

        let footer = NSStackView(views: [resetBtn, spacer, doneBtn])
        footer.orientation = .horizontal
        footer.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -40).isActive = true

        previewLyricsView.present("Dancing through the night — TouchLyrics", lit: false)
        previewLyricsView.setTrackProgress(0.45)
        previewLyricsView.setPlaying(true)
    }

    private func makeTitle(_ text: String) -> NSTextField {
        let f = NSTextField(labelWithString: text)
        f.font = NSFont.systemFont(ofSize: 13)
        f.alignment = .right
        f.widthAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
        return f
    }

    private func makeSliderRow(min: Double, max: Double, value: Double, action: Selector) -> (NSSlider, NSTextField) {
        let s = NSSlider(value: value, minValue: min, maxValue: max, target: self, action: action)
        s.isContinuous = true
        s.widthAnchor.constraint(equalToConstant: 240).isActive = true
        let label = NSTextField(labelWithString: "")
        label.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.widthAnchor.constraint(equalToConstant: 64).isActive = true
        return (s, label)
    }

    private func makeSliderContainer(_ slider: NSSlider, _ label: NSTextField) -> NSStackView {
        let st = NSStackView(views: [slider, label])
        st.orientation = .horizontal
        st.spacing = 8
        return st
    }

    private func startPreviewAnimation() {
        previewTimer?.invalidate()
        previewTimer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.previewProgress += 0.01
            if self.previewProgress > 1.15 { self.previewProgress = 0 }
            self.previewLyricsView.setLineProgress(self.previewProgress)
        }
        if let t = previewTimer { RunLoop.main.add(t, forMode: .common) }
    }

    @objc private func handleSettingsChanged() {
        syncControlsFromSettings()
    }

    private func syncControlsFromSettings() {
        switch settings.alignment {
        case .left: alignmentControl.selectedSegment = 0
        case .center: alignmentControl.selectedSegment = 1
        case .right: alignmentControl.selectedSegment = 2
        }
        placementControl.selectedSegment = settings.placementMode == .fullBar ? 0 : 1
        controlStripMock.isHidden = (settings.placementMode == .fullBar)

        widthSlider.doubleValue = settings.widthFraction * 100
        widthValueLabel.stringValue = "\(Int((settings.widthFraction * 100).rounded()))%"

        offsetSlider.doubleValue = settings.horizontalOffset
        offsetValueLabel.stringValue = String(format: "%+.0f pt", settings.horizontalOffset)

        marginSlider.doubleValue = settings.edgeMargin
        marginValueLabel.stringValue = String(format: "%.0f pt", settings.edgeMargin)

        verticalSlider.doubleValue = settings.verticalOffset
        verticalValueLabel.stringValue = String(format: "%+.0f pt", settings.verticalOffset)

        fontSlider.doubleValue = settings.maxFontSize
        fontValueLabel.stringValue = String(format: "%.0f pt", settings.maxFontSize)

        switch settings.noteMode {
        case .besideText: noteControl.selectedSegment = 0
        case .leftEdge: noteControl.selectedSegment = 1
        case .hidden: noteControl.selectedSegment = 2
        }

        progressCheck.state = settings.showProgressBar ? .on : .off
        karaokeCheck.state = settings.karaokeSweep ? .on : .off
        trayCheck.state = settings.showControlStripButton ? .on : .off
        previewIdleCheck.state = settings.previewWhenIdle ? .on : .off

        previewLyricsView.applyConfig(settings.layoutConfig)
    }

    @objc private func alignmentChanged() {
        let map: [LyricAlignment] = [.left, .center, .right]
        let idx = alignmentControl.selectedSegment
        if idx >= 0 && idx < map.count { settings.alignment = map[idx] }
    }

    @objc private func placementChanged() {
        settings.placementMode = placementControl.selectedSegment == 0 ? .fullBar : .besideControlStrip
    }

    @objc private func widthChanged() {
        settings.widthFraction = widthSlider.doubleValue / 100.0
    }

    @objc private func offsetChanged() {
        settings.horizontalOffset = offsetSlider.doubleValue.rounded()
    }

    @objc private func zeroOffset() {
        settings.horizontalOffset = 0
    }

    @objc private func marginChanged() {
        settings.edgeMargin = marginSlider.doubleValue.rounded()
    }

    @objc private func verticalChanged() {
        settings.verticalOffset = verticalSlider.doubleValue.rounded()
    }

    @objc private func fontChanged() {
        settings.maxFontSize = fontSlider.doubleValue.rounded()
    }

    @objc private func noteChanged() {
        let map: [NoteIconMode] = [.besideText, .leftEdge, .hidden]
        let idx = noteControl.selectedSegment
        if idx >= 0 && idx < map.count { settings.noteMode = map[idx] }
    }

    @objc private func toggleProgress() {
        settings.showProgressBar = progressCheck.state == .on
    }

    @objc private func toggleKaraoke() {
        settings.karaokeSweep = karaokeCheck.state == .on
    }

    @objc private func toggleTray() {
        settings.showControlStripButton = trayCheck.state == .on
    }

    @objc private func togglePreviewIdle() {
        settings.previewWhenIdle = previewIdleCheck.state == .on
    }

    @objc private func resetDefaults() {
        settings.resetLayoutDefaults()
    }

    @objc private func closeWindow() {
        window?.close()
    }
}
