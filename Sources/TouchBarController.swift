import Cocoa

final class TBController: NSObject, NSTouchBarDelegate {
    static let itemID = NSTouchBarItem.Identifier("com.touchlyrics.item")
    static let trayID = NSTouchBarItem.Identifier("com.touchlyrics.tray")

    let view: LyricsView
    var onTrayTap: (() -> Void)?

    private var bar: NSTouchBar?
    private var trayItem: NSCustomTouchBarItem?
    private var trayRegistered = false
    private(set) var isPresented = false
    private var activePlacement: TouchBarPlacementMode = .fullBar

    override init() {
        let screenSize = TLTouchBarScreenSize()
        let initialWidth = max(2000, screenSize.width)
        view = LyricsView(frame: NSRect(x: 0, y: 0, width: initialWidth, height: 30), preferredWidth: initialWidth)
        view.translatesAutoresizingMaskIntoConstraints = false
        // Allow NSTouchBar to stretch or shrink LyricsView to fill 100% of the available
        // Touch Bar strip on any MacBook Pro (with or without Control Strip / close box).
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        view.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        view.setContentHuggingPriority(.required, for: .vertical)
        view.setContentCompressionResistancePriority(.required, for: .vertical)
        super.init()
    }

    private func makeBar() -> NSTouchBar {
        let b = NSTouchBar()
        b.delegate = self
        b.defaultItemIdentifiers = [TBController.itemID]
        // Do NOT set principalItemIdentifier: AppKit caps principal items to symmetric
        // center width (~445pt) instead of allowing full-strip edge-to-edge width.
        return b
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard identifier == TBController.itemID else { return nil }
        let item = NSCustomTouchBarItem(identifier: identifier)
        item.view = view
        return item
    }

    func updateTrayRegistration(enabled: Bool) {
        if enabled && !trayRegistered {
            let item = NSCustomTouchBarItem(identifier: TBController.trayID)
            let btn = NSButton(title: "♪", target: self, action: #selector(handleTrayTap))
            btn.bezelStyle = .rounded
            btn.font = NSFont.systemFont(ofSize: 15, weight: .medium)
            item.view = btn
            trayItem = item
            TLRegisterTrayItem(item, TBController.trayID.rawValue)
            trayRegistered = true
        } else if !enabled && trayRegistered {
            if let item = trayItem {
                TLUnregisterTrayItem(item, TBController.trayID.rawValue)
            }
            trayItem = nil
            trayRegistered = false
        }
    }

    @objc private func handleTrayTap() {
        onTrayTap?()
    }

    func show(placement: TouchBarPlacementMode, useTrayIdentifier: Bool) {
        if isPresented && activePlacement != placement, let existing = bar {
            TLDismiss(existing)
            bar = nil
            isPresented = false
        }
        if bar == nil {
            bar = makeBar()
        }
        guard let b = bar else { return }
        activePlacement = placement
        let tray = useTrayIdentifier ? TBController.trayID.rawValue : nil
        TLPresent(b, placement.rawValue, tray)
        isPresented = true
    }

    func hide() {
        if let b = bar {
            TLDismiss(b)
        }
        bar = nil
        isPresented = false
    }

    var isSystemBarVisible: Bool {
        bar?.isVisible ?? false
    }
}
