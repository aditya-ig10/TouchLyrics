<div align="center">

# ♪ TouchLyrics

**Real-time synced lyrics for Spotify & Apple Music right on your MacBook Pro's Touch Bar.**

![macOS](https://img.shields.io/badge/macOS-11.0%2B-000000?style=flat-square&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-AppKit%20%2B%20QuartzCore-F05138?style=flat-square&logo=swift&logoColor=white)
![Lyrics](https://img.shields.io/badge/Lyrics-LRCLIB-1DB954?style=flat-square)
![Dependencies](https://img.shields.io/badge/Dependencies-Zero-blue?style=flat-square)

</div>

---

## ✨ Features

- **Live Synced Lyrics** — Fetches time-synced `.lrc` lyrics automatically from [LRCLIB](https://lrclib.net) (no API key required) and caches them locally in `~/Library/Caches/TouchLyrics`.
- **Smooth Karaoke Animations** — Outgoing lines float up and fade out while incoming lines spring in from below, with a left-to-right karaoke highlight sweep, pulsing `♪` indicator, and thin bottom track progress bar.
- **Spotify & Apple Music Support** — Reads live playback state and position from **Spotify** (via AppleScript + `PlaybackStateChanged` distributed notifications) and **Apple Music** (when running), without ever launching players in the background.
- **Fully Customizable Touch Bar Positioning** — Tailor where and how lyrics sit via **♪ → Position** or **♪ → Customize Position & Layout...** with an interactive live Touch Bar preview:
  - **Alignment:** `Left`, `Center`, or `Right`
  - **Touch Bar Mode:** `Full Touch Bar` (full width) or `Beside Control Strip` (keeps volume/brightness/Siri controls visible)
  - **Fine Layout Controls:** Zone width (`25%–100%`), horizontal offset (`-300` to `+300 pt`), edge padding (`0–80 pt`), vertical offset (`-6` to `+6 pt`), and max font size (`12–22 pt`)
  - **Visual & Behavior Toggles:** `♪` icon placement (`Beside Lyric`, `Left Edge`, or `Hidden`), karaoke sweep toggle, bottom progress bar toggle, Control Strip `♪` quick-toggle button, and idle Touch Bar preview mode.
- **Sync Calibration** — Nudge lyric timing by `±0.25s` directly from the menu bar if a track's lyrics run slightly early or late.
- **Zero External Dependencies** — Built purely with native macOS frameworks (`Cocoa`, `QuartzCore`, and `DFRFoundation`) using Xcode Command Line Tools.

---

## 📋 Requirements

- **MacBook Pro with Touch Bar** running **macOS 11.0 (Big Sur) or later** (supports both Intel and Apple Silicon M1/M2 Touch Bar Macs)
- **Xcode** or **Xcode Command Line Tools** (`swiftc`, `clang`, `codesign`)
- **Spotify** desktop app and/or **Apple Music**

---

## 🚀 Installation & Setup

### 1. Install Command Line Tools (one-time)

If you don't already have Xcode or the macOS Command Line Tools installed:

```bash
xcode-select --install
```

### 2. Clone the Repository

```bash
git clone https://github.com/aditya-ig10/TouchLyrics.git
cd TouchLyrics
chmod +x *.sh
```

### 3. Quick Try (Build & Run Once)

Builds `build/TouchLyrics.app` and launches it immediately in your menu bar:

```bash
./run.sh
```

### 4. Permanent Install (Auto-Start at Login)

Builds the app, copies it to `~/Applications/TouchLyrics.app`, and registers a `LaunchAgent` (`~/Library/LaunchAgents/com.touchlyrics.app.plist`) so TouchLyrics starts automatically whenever you log in:

```bash
./install.sh
```

### 5. Uninstall

Stops TouchLyrics, removes the login `LaunchAgent`, deletes `~/Applications/TouchLyrics.app`, and clears cached `.lrc` files:

```bash
./uninstall.sh
```

---

## 🔐 First-Launch Permissions Setup

Because TouchLyrics reads the currently playing song and playback timestamp from your music player, macOS requires **Automation** permission on first run:

1. Start playing a track in **Spotify** (or **Apple Music**), then run `./run.sh` or `./install.sh`.
2. When macOS asks **"TouchLyrics wants to control Spotify"** (or **Music**), click **OK**.
3. If you accidentally clicked **Don't Allow**, you can grant it anytime:
   - Click the **`♪`** icon in your macOS menu bar → **`⚠ Allow TouchLyrics to control Spotify...`**, **or**
   - Open **System Settings → Privacy & Security → Automation → TouchLyrics** and turn on **Spotify** (and/or **Music**).

> **Note:** Because `./build.sh` ad-hoc signs the app locally (`codesign --sign -`), rebuilding after code edits updates the local signature and may prompt for Automation permission once more.

---

## 🎛️ Customizing Position & Controls

Click the **`♪`** icon in the macOS menu bar:

| Menu Item | What It Does |
| :--- | :--- |
| **Show Lyrics on Touch Bar** | Enable or temporarily hide the Touch Bar overlay |
| **Preview on Touch Bar** | Show a live animated preview on your Touch Bar even when paused/idle |
| **Position → Left / Center / Right** | Quickly snap lyrics to the left, center, or right |
| **Position → Full Touch Bar / Beside Control Strip** | Choose full-width lyrics or keep the macOS Control Strip visible |
| **Customize Position & Layout...** (`⌘,`) | Open the layout window with live preview and sliders for width, offsets, padding, font size, and icon style |
| **Lyrics earlier / later (±0.25s)** | Adjust lyric sync timing on the fly |
| **Also Read Apple Music** | Toggle Apple Music support alongside Spotify |

You can also tap the **`♪`** button inside the Touch Bar's Control Strip (enabled by default) to toggle TouchLyrics directly from the Touch Bar.

---

## 🏗️ Project Structure

```text
TouchLyrics/
├── Sources/
│   ├── Bridging-Header.h     # Exposes ObjC Touch Bar & Automation helpers to Swift
│   ├── Shim.h / Shim.m       # Runtime-resolved system-modal Touch Bar & DFRFoundation shim
│   ├── Settings.swift        # UserDefaults-backed layout & behavior preferences
│   ├── TouchBarController.swift # Manages NSTouchBar presentation & Control Strip tray item
│   ├── LyricsView.swift      # Flexible-width Touch Bar view, geometry engine, & karaoke layers
│   ├── CustomizeWindow.swift # Preferences window with interactive live Touch Bar preview
│   └── main.swift            # Spotify/Apple Music bridges, LRCLIB store, sync engine, & menu bar
├── Info.plist                # LSUIElement accessory bundle config & usage descriptions
├── build.sh                  # Compiles ObjC shim + Swift sources and ad-hoc signs the .app
├── run.sh                    # Builds and launches build/TouchLyrics.app
├── install.sh                # Installs to ~/Applications and registers login LaunchAgent
└── uninstall.sh              # Cleanly removes app, LaunchAgent, and lyric cache
```

---

## 🛠️ Troubleshooting

- **Nothing appears on the Touch Bar:**
  - Look at the **`♪`** menu bar dropdown — the top two status lines show the exact player state, any Automation permission error, and LRCLIB fetch status.
  - Try enabling **Preview on Touch Bar** in the `♪` menu to verify Touch Bar rendering independently of Spotify.
- **Song shows `Title — Artist · no synced lyrics`:**
  - LRCLIB does not currently have time-synced `.lrc` lyrics for that track (or the title/duration couldn't be matched).
- **Diagnostics:**
  - Check **Console.app** filtered by `TouchLyrics` for any runtime messages.
  - TouchLyrics uses Apple's private system-modal Touch Bar APIs (`presentSystemModalTouchBar:placement:systemTrayItemIdentifier:`), which are resolved dynamically at runtime so future macOS updates degrade gracefully instead of crashing.
