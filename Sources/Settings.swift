import Foundation

enum LyricAlignment: String, CaseIterable {
    case left
    case center
    case right

    var displayName: String {
        switch self {
        case .left: return "Left"
        case .center: return "Center"
        case .right: return "Right"
        }
    }
}

enum TouchBarPlacementMode: Int, CaseIterable {
    case fullBar = 1
    case besideControlStrip = 0

    var displayName: String {
        switch self {
        case .fullBar: return "Full Touch Bar"
        case .besideControlStrip: return "Beside Control Strip"
        }
    }
}

enum NoteIconMode: String, CaseIterable {
    case besideText
    case leftEdge
    case hidden

    var displayName: String {
        switch self {
        case .besideText: return "Beside Lyric"
        case .leftEdge: return "Left Edge"
        case .hidden: return "Hidden"
        }
    }
}

enum TouchBarBackgroundMode: String, CaseIterable {
    case defaultDark
    case coverGradient

    var displayName: String {
        switch self {
        case .defaultDark: return "Default Dark"
        case .coverGradient: return "Cover Art Gradient"
        }
    }
}

struct LayoutConfig: Equatable {
    var alignment: LyricAlignment = .center
    /// 0 means full available width; > 0 sets an explicit width in Touch Bar points (140...1085).
    var manualWidthPt: Double = 0.0
    /// Optional scale factor for proportional preview rendering (1.0 on the real Touch Bar).
    var previewWidthScale: Double = 1.0
    var horizontalOffset: Double = 0.0
    var edgeMargin: Double = 16.0
    var verticalOffset: Double = 0.0
    var maxFontSize: Double = 19.0
    var noteMode: NoteIconMode = .besideText
    var showProgressBar: Bool = true
    var karaokeSweep: Bool = true
    var backgroundMode: TouchBarBackgroundMode = .defaultDark
}

final class SettingsStore {
    static let shared = SettingsStore()
    static let didChangeNotification = Notification.Name("TouchLyricsSettingsDidChange")
    static let placementChangedKey = "placementChanged"
    static let trayChangedKey = "trayChanged"

    private enum Keys {
        static let alignment = "tl.alignment"
        static let placementMode = "tl.placementMode"
        static let manualWidthPt = "tl.manualWidthPt"
        static let horizontalOffset = "tl.horizontalOffset"
        static let edgeMargin = "tl.edgeMargin"
        static let verticalOffset = "tl.verticalOffset"
        static let maxFontSize = "tl.maxFontSize"
        static let noteMode = "tl.noteMode"
        static let showProgressBar = "tl.showProgressBar"
        static let karaokeSweep = "tl.karaokeSweep"
        static let backgroundMode = "tl.backgroundMode"
        static let showControlStripButton = "tl.showControlStripButton"
        static let supportAppleMusic = "tl.supportAppleMusic"
        static let previewWhenIdle = "tl.previewWhenIdle"
    }

    private let defaults = UserDefaults.standard

    var alignment: LyricAlignment {
        get { LyricAlignment(rawValue: defaults.string(forKey: Keys.alignment) ?? "") ?? .center }
        set { defaults.set(newValue.rawValue, forKey: Keys.alignment); notify() }
    }

    var placementMode: TouchBarPlacementMode {
        get {
            guard defaults.object(forKey: Keys.placementMode) != nil else { return .fullBar }
            return TouchBarPlacementMode(rawValue: defaults.integer(forKey: Keys.placementMode)) ?? .fullBar
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.placementMode); notify(placementChanged: true) }
    }

    /// 0 = Full available Touch Bar width; otherwise clamped to 140...1085 pt.
    var manualWidthPt: Double {
        get {
            let v = defaults.double(forKey: Keys.manualWidthPt)
            if v <= 0 { return 0 }
            return min(1085, max(140, v))
        }
        set {
            let clamped = newValue <= 0 ? 0 : min(1085, max(140, newValue))
            defaults.set(clamped, forKey: Keys.manualWidthPt)
            notify()
        }
    }

    var horizontalOffset: Double {
        get { min(400, max(-400, defaults.double(forKey: Keys.horizontalOffset))) }
        set { defaults.set(min(400, max(-400, newValue)), forKey: Keys.horizontalOffset); notify() }
    }

    var edgeMargin: Double {
        get {
            guard defaults.object(forKey: Keys.edgeMargin) != nil else { return 16.0 }
            return min(100, max(0, defaults.double(forKey: Keys.edgeMargin)))
        }
        set { defaults.set(min(100, max(0, newValue)), forKey: Keys.edgeMargin); notify() }
    }

    var verticalOffset: Double {
        get { min(8, max(-8, defaults.double(forKey: Keys.verticalOffset))) }
        set { defaults.set(min(8, max(-8, newValue)), forKey: Keys.verticalOffset); notify() }
    }

    var maxFontSize: Double {
        get {
            guard defaults.object(forKey: Keys.maxFontSize) != nil else { return 19.0 }
            return min(22, max(12, defaults.double(forKey: Keys.maxFontSize)))
        }
        set { defaults.set(min(22, max(12, newValue)), forKey: Keys.maxFontSize); notify() }
    }

    var noteMode: NoteIconMode {
        get { NoteIconMode(rawValue: defaults.string(forKey: Keys.noteMode) ?? "") ?? .besideText }
        set { defaults.set(newValue.rawValue, forKey: Keys.noteMode); notify() }
    }

    var showProgressBar: Bool {
        get { defaults.object(forKey: Keys.showProgressBar) == nil ? true : defaults.bool(forKey: Keys.showProgressBar) }
        set { defaults.set(newValue, forKey: Keys.showProgressBar); notify() }
    }

    var karaokeSweep: Bool {
        get { defaults.object(forKey: Keys.karaokeSweep) == nil ? true : defaults.bool(forKey: Keys.karaokeSweep) }
        set { defaults.set(newValue, forKey: Keys.karaokeSweep); notify() }
    }

    var backgroundMode: TouchBarBackgroundMode {
        get { TouchBarBackgroundMode(rawValue: defaults.string(forKey: Keys.backgroundMode) ?? "") ?? .defaultDark }
        set { defaults.set(newValue.rawValue, forKey: Keys.backgroundMode); notify() }
    }

    func toggleBackgroundMode() {
        backgroundMode = (backgroundMode == .defaultDark) ? .coverGradient : .defaultDark
    }

    var showControlStripButton: Bool {
        get { defaults.object(forKey: Keys.showControlStripButton) == nil ? true : defaults.bool(forKey: Keys.showControlStripButton) }
        set { defaults.set(newValue, forKey: Keys.showControlStripButton); notify(trayChanged: true) }
    }

    var supportAppleMusic: Bool {
        get { defaults.object(forKey: Keys.supportAppleMusic) == nil ? true : defaults.bool(forKey: Keys.supportAppleMusic) }
        set { defaults.set(newValue, forKey: Keys.supportAppleMusic); notify() }
    }

    var previewWhenIdle: Bool {
        get { defaults.bool(forKey: Keys.previewWhenIdle) }
        set { defaults.set(newValue, forKey: Keys.previewWhenIdle); notify() }
    }

    var layoutConfig: LayoutConfig {
        LayoutConfig(
            alignment: alignment,
            manualWidthPt: manualWidthPt,
            previewWidthScale: 1.0,
            horizontalOffset: horizontalOffset,
            edgeMargin: edgeMargin,
            verticalOffset: verticalOffset,
            maxFontSize: maxFontSize,
            noteMode: noteMode,
            showProgressBar: showProgressBar,
            karaokeSweep: karaokeSweep,
            backgroundMode: backgroundMode
        )
    }

    func resetLayoutDefaults() {
        defaults.removeObject(forKey: Keys.alignment)
        defaults.removeObject(forKey: Keys.placementMode)
        defaults.removeObject(forKey: Keys.manualWidthPt)
        defaults.removeObject(forKey: Keys.horizontalOffset)
        defaults.removeObject(forKey: Keys.edgeMargin)
        defaults.removeObject(forKey: Keys.verticalOffset)
        defaults.removeObject(forKey: Keys.maxFontSize)
        defaults.removeObject(forKey: Keys.noteMode)
        defaults.removeObject(forKey: Keys.showProgressBar)
        defaults.removeObject(forKey: Keys.karaokeSweep)
        defaults.removeObject(forKey: Keys.backgroundMode)
        notify(placementChanged: true)
    }

    private func notify(placementChanged: Bool = false, trayChanged: Bool = false) {
        NotificationCenter.default.post(
            name: Self.didChangeNotification,
            object: self,
            userInfo: [
                Self.placementChangedKey: placementChanged,
                Self.trayChangedKey: trayChanged
            ]
        )
    }
}
