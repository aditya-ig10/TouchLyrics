import Cocoa
import QuartzCore

// MARK: - Models

struct LyricLine { let time: Double; let text: String }

struct TrackInfo: Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var durationMs: Int
    var artworkURL: String? = nil
}

struct PlayerSnapshot {
    var running: Bool
    var source: String
    var state: String          // playing / paused / stopped
    var track: TrackInfo?
    var positionMs: Int
    var permissionDenied: Bool = false
    var errorDetail: String? = nil
}

// MARK: - Player Bridges (AppleScript + Distributed Notifications)

final class SpotifyBridge {
    private static let scriptSource = """
    tell application id "com.spotify.client"
        set rawState to player state
        set stateText to "stopped"
        try
            if rawState is playing then
                set stateText to "playing"
            else if rawState is paused then
                set stateText to "paused"
            else if rawState is stopped then
                set stateText to "stopped"
            else
                set stateText to (rawState as text)
            end if
        on error
            try
                set stateText to (rawState as text)
            end try
        end try
        if stateText is "stopped" then return {"stopped"}
        set trackID to ""
        set trackName to ""
        set trackArtist to ""
        set trackAlbum to ""
        set trackDuration to 0
        set trackPos to 0
        set trackArtwork to ""
        try
            set currentTr to current track
            try
                set trackID to (id of currentTr as text)
            end try
            try
                set trackName to (name of currentTr as text)
            end try
            try
                set trackArtist to (artist of currentTr as text)
            end try
            try
                set trackAlbum to (album of currentTr as text)
            end try
            try
                set trackDuration to (duration of currentTr)
            end try
            try
                set trackArtwork to (artwork url of currentTr as text)
            end try
        end try
        try
            set trackPos to (round ((player position) * 1000))
        end try
        return {stateText, trackID, trackName, trackArtist, trackAlbum, trackDuration, trackPos, trackArtwork}
    end tell
    """

    private var script: NSAppleScript?
    private var notifSnapshot: PlayerSnapshot?
    private var notifTime: CFTimeInterval = 0
    private var lastLoggedError: String?
    private var didRequestPermission = false

    init() {
        script = NSAppleScript(source: Self.scriptSource)
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handlePlaybackNotification(_:)),
            name: Notification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil
        )
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func handlePlaybackNotification(_ note: Notification) {
        guard let info = note.userInfo else { return }
        let rawState = (info["Player State"] as? String ?? "Stopped").lowercased()
        let state: String
        if rawState.contains("play") { state = "playing" }
        else if rawState.contains("paus") { state = "paused" }
        else { state = "stopped" }

        if state == "stopped" {
            notifSnapshot = PlayerSnapshot(running: true, source: "Spotify", state: "stopped", track: nil, positionMs: 0)
            notifTime = CACurrentMediaTime()
            return
        }

        let name = info["Name"] as? String ?? ""
        guard !name.isEmpty else { return }
        let rawDur = (info["Duration"] as? NSNumber)?.doubleValue ?? 0
        let durationMs = rawDur > 10000 ? Int(rawDur.rounded()) : Int((rawDur * 1000).rounded())
        let posSec = (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0
        let artURL = info["Artwork URL"] as? String
        let track = TrackInfo(
            id: info["Track ID"] as? String ?? "",
            title: name,
            artist: info["Artist"] as? String ?? "",
            album: info["Album"] as? String ?? "",
            durationMs: durationMs,
            artworkURL: (artURL?.isEmpty == false) ? artURL : nil
        )
        notifSnapshot = PlayerSnapshot(
            running: true,
            source: "Spotify",
            state: state,
            track: track,
            positionMs: Int((posSec * 1000).rounded())
        )
        notifTime = CACurrentMediaTime()
    }

    private func freshNotificationFallback(errorDetail: String? = nil, permissionDenied: Bool = false) -> PlayerSnapshot? {
        guard var snap = notifSnapshot else { return nil }
        if snap.state == "playing" {
            let elapsedMs = Int(((CACurrentMediaTime() - notifTime) * 1000).rounded())
            snap.positionMs += max(0, elapsedMs)
        }
        snap.errorDetail = errorDetail
        snap.permissionDenied = permissionDenied
        return snap
    }

    private func descriptorInt(_ d: NSAppleEventDescriptor?) -> Int {
        guard let d = d else { return 0 }
        let dbl = d.doubleValue
        if dbl != 0 { return Int(dbl.rounded()) }
        return Int(d.int32Value)
    }

    func snapshot() -> PlayerSnapshot {
        let none = PlayerSnapshot(running: false, source: "Spotify", state: "stopped", track: nil, positionMs: 0)
        // Never `tell` Spotify when it isn't running: that would launch it.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty else {
            notifSnapshot = nil
            return none
        }

        let permStatus = TLCheckAutomationPermission("com.spotify.client", false)
        if permStatus == -1744 && !didRequestPermission {
            didRequestPermission = true
            DispatchQueue.global(qos: .userInitiated).async {
                _ = TLCheckAutomationPermission("com.spotify.client", true)
            }
        }
        if permStatus == -1743 {
            let detail = "Spotify error -1743: Automation permission denied"
            if let fallback = freshNotificationFallback(errorDetail: detail, permissionDenied: true) {
                return fallback
            }
            return PlayerSnapshot(
                running: true,
                source: "Spotify",
                state: "stopped",
                track: nil,
                positionMs: 0,
                permissionDenied: true,
                errorDetail: detail
            )
        }

        if script == nil { script = NSAppleScript(source: Self.scriptSource) }
        var err: NSDictionary?
        var d = script?.executeAndReturnError(&err)

        // Recompile once if Spotify restarted or scripting connection went stale.
        if err != nil {
            script = NSAppleScript(source: Self.scriptSource)
            err = nil
            d = script?.executeAndReturnError(&err)
        }

        if let err = err {
            let code = err[NSAppleScript.errorNumber] as? Int ?? 0
            let msg = err[NSAppleScript.errorBriefMessage] as? String
                ?? err[NSAppleScript.errorMessage] as? String
                ?? "AppleScript error"
            let isPerm = (code == -1743 || code == -1744)
            let detail = "Spotify error \(code): \(msg)"
            if lastLoggedError != detail {
                lastLoggedError = detail
                NSLog("TouchLyrics: %@", detail)
            }
            if let fallback = freshNotificationFallback(errorDetail: detail, permissionDenied: isPerm) {
                return fallback
            }
            return PlayerSnapshot(
                running: true,
                source: "Spotify",
                state: "stopped",
                track: nil,
                positionMs: 0,
                permissionDenied: isPerm,
                errorDetail: detail
            )
        }
        lastLoggedError = nil

        guard let desc = d, desc.numberOfItems >= 1, let rawSt = desc.atIndex(1)?.stringValue else {
            if let fallback = freshNotificationFallback() { return fallback }
            return PlayerSnapshot(running: true, source: "Spotify", state: "stopped", track: nil, positionMs: 0)
        }

        let st: String
        if rawSt.contains("playing") || rawSt.contains("kPSP") { st = "playing" }
        else if rawSt.contains("paused") || rawSt.contains("kPSp") { st = "paused" }
        else { st = "stopped" }

        if st == "stopped" || desc.numberOfItems < 7 {
            if let fallback = freshNotificationFallback(), fallback.state != "stopped" {
                return fallback
            }
            return PlayerSnapshot(running: true, source: "Spotify", state: "stopped", track: nil, positionMs: 0)
        }

        let title = desc.atIndex(3)?.stringValue ?? ""
        if title.isEmpty {
            return PlayerSnapshot(running: true, source: "Spotify", state: "stopped", track: nil, positionMs: 0)
        }

        let artStr = desc.numberOfItems >= 8 ? (desc.atIndex(8)?.stringValue ?? "") : ""
        let track = TrackInfo(
            id: desc.atIndex(2)?.stringValue ?? "",
            title: title,
            artist: desc.atIndex(4)?.stringValue ?? "",
            album: desc.atIndex(5)?.stringValue ?? "",
            durationMs: descriptorInt(desc.atIndex(6)),
            artworkURL: artStr.isEmpty ? nil : artStr
        )
        return PlayerSnapshot(
            running: true,
            source: "Spotify",
            state: st,
            track: track,
            positionMs: descriptorInt(desc.atIndex(7))
        )
    }
}

final class AppleMusicBridge {
    private static let scriptSource = """
    tell application id "com.apple.Music"
        set rawState to player state
        set stateText to "stopped"
        try
            if rawState is playing then
                set stateText to "playing"
            else if rawState is paused then
                set stateText to "paused"
            else if rawState is stopped then
                set stateText to "stopped"
            else
                set stateText to (rawState as text)
            end if
        on error
            try
                set stateText to (rawState as text)
            end try
        end try
        if stateText is "stopped" then return {"stopped"}
        set trackID to ""
        set trackName to ""
        set trackArtist to ""
        set trackAlbum to ""
        set trackDuration to 0
        set trackPos to 0
        try
            set currentTr to current track
            try
                set trackID to (persistent ID of currentTr as text)
            end try
            try
                set trackName to (name of currentTr as text)
            end try
            try
                set trackArtist to (artist of currentTr as text)
            end try
            try
                set trackAlbum to (album of currentTr as text)
            end try
            try
                set trackDuration to (round ((duration of currentTr) * 1000))
            end try
        end try
        try
            set trackPos to (round ((player position) * 1000))
        end try
        return {stateText, trackID, trackName, trackArtist, trackAlbum, trackDuration, trackPos}
    end tell
    """

    private var script: NSAppleScript?

    func snapshot() -> PlayerSnapshot {
        let none = PlayerSnapshot(running: false, source: "Apple Music", state: "stopped", track: nil, positionMs: 0)
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else { return none }
        if script == nil { script = NSAppleScript(source: Self.scriptSource) }
        var err: NSDictionary?
        let d = script?.executeAndReturnError(&err)
        if let err = err {
            let code = err[NSAppleScript.errorNumber] as? Int ?? 0
            let msg = err[NSAppleScript.errorBriefMessage] as? String
                ?? err[NSAppleScript.errorMessage] as? String
                ?? "AppleScript error"
            return PlayerSnapshot(
                running: true,
                source: "Apple Music",
                state: "stopped",
                track: nil,
                positionMs: 0,
                permissionDenied: (code == -1743 || code == -1744),
                errorDetail: "Apple Music error \(code): \(msg)"
            )
        }
        guard let desc = d, desc.numberOfItems >= 7, let st = desc.atIndex(1)?.stringValue, st != "stopped" else {
            return PlayerSnapshot(running: true, source: "Apple Music", state: "stopped", track: nil, positionMs: 0)
        }
        let title = desc.atIndex(3)?.stringValue ?? ""
        if title.isEmpty {
            return PlayerSnapshot(running: true, source: "Apple Music", state: "stopped", track: nil, positionMs: 0)
        }
        let track = TrackInfo(
            id: desc.atIndex(2)?.stringValue ?? "",
            title: title,
            artist: desc.atIndex(4)?.stringValue ?? "",
            album: desc.atIndex(5)?.stringValue ?? "",
            durationMs: Int(desc.atIndex(6)?.doubleValue.rounded() ?? Double(desc.atIndex(6)?.int32Value ?? 0))
        )
        return PlayerSnapshot(
            running: true,
            source: "Apple Music",
            state: st,
            track: track,
            positionMs: Int(desc.atIndex(7)?.doubleValue.rounded() ?? Double(desc.atIndex(7)?.int32Value ?? 0))
        )
    }
}

// MARK: - Lyrics (LRCLIB, synced .lrc)

func parseLRC(_ s: String) -> [LyricLine] {
    let re = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#)
    var out: [LyricLine] = []
    for raw in s.components(separatedBy: .newlines) {
        let ns = raw as NSString
        let matches = re.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last else { continue }
        let text = ns.substring(from: last.range.location + last.range.length).trimmingCharacters(in: .whitespaces)
        for m in matches {
            let mm = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let ss = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
            out.append(LyricLine(time: mm * 60 + ss, text: text))
        }
    }
    return out.sorted { $0.time < $1.time }
}

final class LyricsStore {
    private let dir: URL

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("TouchLyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func cacheURL(_ t: TrackInfo) -> URL {
        let rawKey = t.id.isEmpty ? "\(t.artist)_\(t.title)_\(t.durationMs)" : t.id
        let safe = rawKey.replacingOccurrences(of: "[^A-Za-z0-9]", with: "_", options: .regularExpression)
        return dir.appendingPathComponent(safe + ".lrc")
    }

    func lyrics(for t: TrackInfo, completion: @escaping ([LyricLine]) -> Void) {
        let url = cacheURL(t)
        if let s = try? String(contentsOf: url, encoding: .utf8) {
            let l = parseLRC(s)
            if !l.isEmpty { completion(l); return }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let lrc = self.fetchSynced(t)
            if let lrc = lrc { try? lrc.write(to: url, atomically: true, encoding: .utf8) }
            let lines = lrc.map(parseLRC) ?? []
            DispatchQueue.main.async { completion(lines) }
        }
    }

    private func get(_ path: String, _ q: [String: String]) -> Any? {
        var c = URLComponents(string: "https://lrclib.net/api/\(path)")!
        c.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
        var req = URLRequest(url: c.url!, timeoutInterval: 8)
        req.setValue("TouchLyrics/1.1 (personal use)", forHTTPHeaderField: "User-Agent")
        let sem = DispatchSemaphore(value: 0)
        var result: Any?
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if let h = resp as? HTTPURLResponse, h.statusCode == 200, let d = data {
                result = try? JSONSerialization.jsonObject(with: d)
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 10)
        return result
    }

    private func cleanTitle(_ s: String) -> String {
        var t = s
        t = t.replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+-\s+.*$"#, with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    private func fetchSynced(_ t: TrackInfo) -> String? {
        let target = Double(t.durationMs) / 1000
        let secs = String(Int(target.rounded()))
        if let o = get("get", ["track_name": t.title, "artist_name": t.artist,
                               "album_name": t.album, "duration": secs]) as? [String: Any],
           let s = o["syncedLyrics"] as? String, !s.isEmpty {
            return s
        }
        let clean = cleanTitle(t.title)
        let queries: [[String: String]] = [
            ["track_name": clean, "artist_name": t.artist],
            ["q": clean + " " + t.artist]
        ]
        for q in queries {
            guard let arr = get("search", q) as? [[String: Any]] else { continue }
            var best: (lrc: String, delta: Double)?
            for item in arr {
                guard let lrc = item["syncedLyrics"] as? String, !lrc.isEmpty else { continue }
                let d = abs((item["duration"] as? Double ?? target) - target)
                if best == nil || d < best!.delta { best = (lrc, d) }
            }
            if let b = best, b.delta < 8 { return b.lrc }
        }
        return nil
    }
}

// MARK: - Engine (polling + clock + line selection + preview)

final class Engine {
    private enum Load { case idle, loading, ready, missing }

    let view: LyricsView
    private let spotify = SpotifyBridge()
    private let appleMusic = AppleMusicBridge()
    private let store = LyricsStore()
    private let artworkStore = ArtworkStore()

    var onWantVisible: ((Bool) -> Void)?
    var onStatusChanged: (() -> Void)?
    var onGradientChanged: ((AccentGradient?) -> Void)?
    private(set) var wanted = false
    var offset = 0.0                         // user sync nudge (seconds)
    var customizeWindowOpen = false

    private var track: TrackInfo?
    private var activeSource = ""
    private var lyrics: [LyricLine] = []
    private var load = Load.idle
    private var state = "stopped"
    private var anchorPos = 0.0
    private var anchorTime = CACurrentMediaTime()
    private var shownKey = ""
    private var missCount = 0
    private var previewStartTime = CACurrentMediaTime()

    private(set) var statusSummary = "No player active"
    private(set) var lyricsSummary = "Waiting for playback"
    private(set) var permissionDeniedApp: String?

    private let previewLines = [
        "TouchLyrics — Live Touch Bar Preview",
        "Customize Left, Center, or Right position",
        "Adjust width, offset, and Control Strip mode"
    ]

    init(view: LyricsView) { self.view = view }

    private var shouldShowPreview: Bool {
        SettingsStore.shared.previewWhenIdle || customizeWindowOpen
    }

    private func fetchPlayerSnapshot() -> PlayerSnapshot {
        let sp = spotify.snapshot()
        if sp.running && sp.state != "stopped" && sp.track != nil {
            return sp
        }
        if SettingsStore.shared.supportAppleMusic {
            let am = appleMusic.snapshot()
            if am.running && am.state != "stopped" && am.track != nil {
                return am
            }
            if sp.permissionDenied { return sp }
            if am.permissionDenied { return am }
            if sp.running { return sp }
            if am.running { return am }
        }
        return sp
    }

    func updatePreviewState() {
        if track == nil || state == "stopped" {
            if shouldShowPreview {
                if !wanted {
                    wanted = true
                    previewStartTime = CACurrentMediaTime()
                    shownKey = ""
                    onWantVisible?(true)
                }
            } else if wanted {
                wanted = false
                shownKey = ""
                onWantVisible?(false)
            }
        }
        onStatusChanged?()
    }

    func poll() {
        let t0 = CACurrentMediaTime()
        let s = fetchPlayerSnapshot()
        let t1 = CACurrentMediaTime()

        if s.permissionDenied {
            permissionDeniedApp = s.source
            statusSummary = "\(s.source): Automation permission denied"
        } else {
            permissionDeniedApp = nil
        }

        guard s.running, s.state != "stopped", let tr = s.track else {
            missCount += 1
            if !s.permissionDenied {
                if let detail = s.errorDetail {
                    statusSummary = detail
                } else {
                    statusSummary = s.running ? "\(s.source): Stopped" : "Spotify not running"
                }
            }
            if missCount >= 3 {
                state = "stopped"
                track = nil
                lyrics = []
                load = .idle
                view.setBackgroundGradient(nil)
                onGradientChanged?(nil)
                lyricsSummary = shouldShowPreview ? "Preview mode active" : "Waiting for playback"
                if shouldShowPreview {
                    if !wanted {
                        wanted = true
                        previewStartTime = CACurrentMediaTime()
                        shownKey = ""
                        onWantVisible?(true)
                    }
                } else if wanted {
                    wanted = false
                    shownKey = ""
                    onWantVisible?(false)
                }
            }
            onStatusChanged?()
            return
        }

        missCount = 0
        activeSource = s.source
        if !wanted {
            wanted = true
            shownKey = ""
            onWantVisible?(true)
        }

        state = s.state
        anchorPos = Double(s.positionMs) / 1000
        anchorTime = (t0 + t1) / 2           // compensate for AppleScript latency
        view.setPlaying(state == "playing")

        let stateLabel = state == "playing" ? "Playing" : "Paused"
        statusSummary = "\(s.source): \(stateLabel) — \(tr.title)"

        if tr != track {
            track = tr
            lyrics = []
            load = .loading
            shownKey = ""
            lyricsSummary = "Lyrics: Searching LRCLIB..."
            artworkStore.gradient(for: tr, source: s.source) { [weak self] grad in
                guard let self = self, self.track == tr else { return }
                self.view.setBackgroundGradient(grad)
                self.onGradientChanged?(grad)
            }
            store.lyrics(for: tr) { [weak self] lines in
                guard let self = self, self.track == tr else { return }
                self.lyrics = lines
                self.load = lines.isEmpty ? .missing : .ready
                self.lyricsSummary = lines.isEmpty
                    ? "Lyrics: No synced lyrics found"
                    : "Lyrics: Synced (\(lines.count) lines)"
                self.onStatusChanged?()
            }
        } else {
            switch load {
            case .idle: lyricsSummary = "Lyrics: Idle"
            case .loading: lyricsSummary = "Lyrics: Searching LRCLIB..."
            case .ready: lyricsSummary = "Lyrics: Synced (\(lyrics.count) lines)"
            case .missing: lyricsSummary = "Lyrics: No synced lyrics found"
            }
        }
        onStatusChanged?()
    }

    private func index(at p: Double) -> Int {
        var lo = 0, hi = lyrics.count - 1, ans = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lyrics[mid].time <= p { ans = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return ans
    }

    func tick() {
        guard wanted else { return }

        guard let tr = track, state != "stopped" else {
            guard shouldShowPreview else { return }
            let elapsed = CACurrentMediaTime() - previewStartTime
            let lineDuration = 4.0
            let idx = Int(elapsed / lineDuration) % previewLines.count
            let progress = (elapsed.truncatingRemainder(dividingBy: lineDuration)) / (lineDuration * 0.85)
            let key = "preview#\(idx)"
            view.setPlaying(true)
            view.setTrackProgress(Double(idx + 1) / Double(previewLines.count))
            if key != shownKey {
                let sampleGrad: AccentGradient = (idx == 2) ? .previewLight : .previewDark
                view.setBackgroundGradient(sampleGrad)
                view.present(previewLines[idx], lit: false)
                shownKey = key
            }
            view.setLineProgress(CGFloat(progress))
            return
        }

        let now = CACurrentMediaTime()
        let pos = state == "playing" ? anchorPos + (now - anchorTime) : anchorPos
        let p = pos + offset + 0.1                      // small look-ahead to hide render latency
        let dur = Double(tr.durationMs) / 1000
        view.setTrackProgress(dur > 0 ? pos / dur : 0)

        let idx = load == .ready ? index(at: p) : -1
        let key: String
        let text: String
        if idx >= 0 {
            key = "\(tr.id)#\(idx)"
            text = lyrics[idx].text.isEmpty ? "♪" : lyrics[idx].text
        } else {
            let headline = tr.title + " — " + tr.artist
            key = "\(tr.id)#head\(load)"
            text = load == .missing ? headline + "   ·   no synced lyrics" : headline
        }
        if key != shownKey {
            view.present(text, lit: idx < 0)
            shownKey = key
        }
        if idx >= 0 {
            let start = lyrics[idx].time
            let end = idx + 1 < lyrics.count ? lyrics[idx + 1].time : dur
            let gap = max(0.5, end - start)
            let span = min(gap * 0.85, Double(text.count) * 0.13 + 0.5)
            view.setLineProgress(CGFloat((p - start) / span))
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = SettingsStore.shared
    private let tb = TBController()
    private lazy var engine = Engine(view: tb.view)
    private lazy var customizeWindow = CustomizeWindowController()

    private var statusItem: NSStatusItem!
    private var statusInfoItem: NSMenuItem!
    private var lyricsInfoItem: NSMenuItem!
    private var permissionItem: NSMenuItem!
    private var toggleItem: NSMenuItem!
    private var previewItem: NSMenuItem!
    private var gradientBgItem: NSMenuItem!
    private var offsetItem: NSMenuItem!
    private var appleMusicItem: NSMenuItem!
    private var positionItems: [LyricAlignment: NSMenuItem] = [:]
    private var placementItems: [TouchBarPlacementMode: NSMenuItem] = [:]

    private var enabled = true
    private var visible = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "♪"
        buildMenu()

        tb.onTrayTap = { [weak self] in self?.toggleFromTray() }
        tb.view.onHoldToggleBackground = { SettingsStore.shared.toggleBackgroundMode() }
        tb.view.onBoundsWidthChanged = { [weak self] w in self?.customizeWindow.updateDetectedStripWidth(w) }
        tb.updateTrayRegistration(enabled: settings.showControlStripButton)

        engine.onWantVisible = { [weak self] v in self?.setVisible(v) }
        engine.onStatusChanged = { [weak self] in self?.refreshMenuStatus() }
        engine.onGradientChanged = { [weak self] grad in self?.customizeWindow.updateLiveTrackGradient(grad) }

        customizeWindow.onWindowVisibilityChanged = { [weak self] isOpen in
            guard let self = self else { return }
            self.engine.customizeWindowOpen = isOpen
            self.engine.updatePreviewState()
            if isOpen && self.enabled {
                self.setVisible(true)
            }
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSettingsChanged(_:)),
            name: SettingsStore.didChangeNotification,
            object: nil
        )

        let poll = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.engine.poll() }
        let tick = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.engine.tick() }
        RunLoop.main.add(poll, forMode: .common)
        RunLoop.main.add(tick, forMode: .common)

        // Defer initial presentation until AppKit finishes setting up NSApplicationFunctionRowController.
        DispatchQueue.main.async { [weak self] in
            self?.engine.poll()
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.rePresentIfVisible()
        }
        wsCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.rePresentIfVisible()
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.rePresentIfVisible()
        }
    }

    private func rePresentIfVisible() {
        guard enabled && visible else { return }
        tb.show(placement: settings.placementMode, useTrayIdentifier: settings.showControlStripButton)
    }

    private func setVisible(_ v: Bool) {
        guard enabled else { return }
        if v && !visible {
            tb.show(placement: settings.placementMode, useTrayIdentifier: settings.showControlStripButton)
            visible = true
        } else if !v && visible {
            tb.hide()
            visible = false
        }
    }

    private func toggleFromTray() {
        if enabled && visible && tb.isSystemBarVisible {
            enabled = false
            tb.hide()
            visible = false
        } else {
            enabled = true
            visible = false
            if engine.wanted {
                setVisible(true)
            } else {
                settings.previewWhenIdle = true
                engine.updatePreviewState()
                setVisible(true)
            }
        }
        refreshMenuStatus()
    }

    @objc private func handleSettingsChanged(_ note: Notification) {
        tb.view.applyConfig(settings.layoutConfig)
        let placementChanged = (note.userInfo?[SettingsStore.placementChangedKey] as? Bool) ?? false
        let trayChanged = (note.userInfo?[SettingsStore.trayChangedKey] as? Bool) ?? false
        if trayChanged {
            tb.updateTrayRegistration(enabled: settings.showControlStripButton)
        }
        if (placementChanged || trayChanged) && enabled && visible {
            tb.show(placement: settings.placementMode, useTrayIdentifier: settings.showControlStripButton)
        }
        engine.updatePreviewState()
        refreshMenuStatus()
    }

    private func buildMenu() {
        let m = NSMenu()

        statusInfoItem = NSMenuItem(title: "Spotify: Checking...", action: nil, keyEquivalent: "")
        statusInfoItem.isEnabled = false
        m.addItem(statusInfoItem)

        lyricsInfoItem = NSMenuItem(title: "Lyrics: Idle", action: nil, keyEquivalent: "")
        lyricsInfoItem.isEnabled = false
        m.addItem(lyricsInfoItem)

        permissionItem = NSMenuItem(title: "⚠ Grant Automation Permission...", action: #selector(openAutomationSettings), keyEquivalent: "")
        permissionItem.target = self
        permissionItem.isHidden = true
        m.addItem(permissionItem)

        m.addItem(.separator())

        toggleItem = NSMenuItem(title: "Show Lyrics on Touch Bar", action: #selector(toggleEnabled(_:)), keyEquivalent: "")
        toggleItem.target = self
        toggleItem.state = .on
        m.addItem(toggleItem)

        previewItem = NSMenuItem(title: "Preview on Touch Bar", action: #selector(togglePreview(_:)), keyEquivalent: "")
        previewItem.target = self
        m.addItem(previewItem)

        gradientBgItem = NSMenuItem(title: "Cover Art Gradient Background", action: #selector(toggleCoverBackground), keyEquivalent: "")
        gradientBgItem.target = self
        m.addItem(gradientBgItem)

        m.addItem(.separator())

        // Position submenu
        let posMenu = NSMenu()
        for align in LyricAlignment.allCases {
            let item = NSMenuItem(title: align.displayName, action: #selector(selectAlignment(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = align.rawValue
            positionItems[align] = item
            posMenu.addItem(item)
        }
        posMenu.addItem(.separator())
        for mode in TouchBarPlacementMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(selectPlacement(_:)), keyEquivalent: "")
            item.target = self
            item.tag = mode.rawValue
            placementItems[mode] = item
            posMenu.addItem(item)
        }
        let posRoot = NSMenuItem(title: "Position", action: nil, keyEquivalent: "")
        posRoot.submenu = posMenu
        m.addItem(posRoot)

        let customizeItem = NSMenuItem(title: "Customize Position & Layout...", action: #selector(openCustomize), keyEquivalent: ",")
        customizeItem.target = self
        m.addItem(customizeItem)

        m.addItem(.separator())

        let early = NSMenuItem(title: "Lyrics earlier (−0.25s)", action: #selector(earlier), keyEquivalent: "")
        let later = NSMenuItem(title: "Lyrics later (+0.25s)", action: #selector(later), keyEquivalent: "")
        let reset = NSMenuItem(title: "Reset sync", action: #selector(resetSync), keyEquivalent: "")
        [early, later, reset].forEach { $0.target = self; m.addItem($0) }
        offsetItem = NSMenuItem(title: "Sync offset: +0.00s", action: nil, keyEquivalent: "")
        offsetItem.isEnabled = false
        m.addItem(offsetItem)

        m.addItem(.separator())

        appleMusicItem = NSMenuItem(title: "Also Read Apple Music", action: #selector(toggleAppleMusic), keyEquivalent: "")
        appleMusicItem.target = self
        m.addItem(appleMusicItem)

        let quit = NSMenuItem(title: "Quit TouchLyrics", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        m.addItem(quit)

        statusItem.menu = m
        refreshMenuStatus()
    }

    private func refreshMenuStatus() {
        statusInfoItem.title = engine.statusSummary
        lyricsInfoItem.title = engine.lyricsSummary
        if let appName = engine.permissionDeniedApp {
            permissionItem.title = "⚠ Allow TouchLyrics to control \(appName)..."
            permissionItem.isHidden = false
        } else {
            permissionItem.isHidden = true
        }
        toggleItem.state = enabled ? .on : .off
        previewItem.state = settings.previewWhenIdle ? .on : .off
        gradientBgItem.state = (settings.backgroundMode == .coverGradient) ? .on : .off
        appleMusicItem.state = settings.supportAppleMusic ? .on : .off

        for (align, item) in positionItems {
            item.state = (settings.alignment == align) ? .on : .off
        }
        for (mode, item) in placementItems {
            item.state = (settings.placementMode == mode) ? .on : .off
        }
    }

    private func updateOffsetLabel() {
        offsetItem.title = String(format: "Sync offset: %+.2fs", engine.offset)
    }

    @objc private func openAutomationSettings() {
        let bundleID = (engine.permissionDeniedApp == "Apple Music") ? "com.apple.Music" : "com.spotify.client"
        DispatchQueue.global(qos: .userInitiated).async {
            let st = TLCheckAutomationPermission(bundleID, true)
            DispatchQueue.main.async {
                if st == -1743, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                    NSWorkspace.shared.open(url)
                } else {
                    self.engine.poll()
                }
            }
        }
    }

    @objc private func toggleEnabled(_ sender: NSMenuItem) {
        enabled.toggle()
        if !enabled {
            if visible { tb.hide(); visible = false }
        } else {
            setVisible(engine.wanted)
        }
        refreshMenuStatus()
    }

    @objc private func togglePreview(_ sender: NSMenuItem) {
        settings.previewWhenIdle.toggle()
        if settings.previewWhenIdle && !enabled {
            enabled = true
        }
        engine.updatePreviewState()
        refreshMenuStatus()
    }

    @objc private func toggleCoverBackground() {
        settings.toggleBackgroundMode()
    }

    @objc private func selectAlignment(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let align = LyricAlignment(rawValue: raw) {
            settings.alignment = align
        }
    }

    @objc private func selectPlacement(_ sender: NSMenuItem) {
        if let mode = TouchBarPlacementMode(rawValue: sender.tag) {
            settings.placementMode = mode
        }
    }

    @objc private func openCustomize() {
        customizeWindow.showWindowAndActivate()
        if tb.isPresented && tb.view.bounds.width > 120 {
            customizeWindow.updateDetectedStripWidth(tb.view.bounds.width)
        }
    }

    @objc private func toggleAppleMusic() {
        settings.supportAppleMusic.toggle()
        engine.poll()
    }

    // Positive offset shows lyrics earlier, negative later.
    @objc private func earlier() { engine.offset += 0.25; updateOffsetLabel() }
    @objc private func later() { engine.offset -= 0.25; updateOffsetLabel() }
    @objc private func resetSync() { engine.offset = 0; updateOffsetLabel() }
    @objc private func quitApp() {
        if visible { tb.hide() }
        tb.updateTrayRegistration(enabled: false)
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
