#!/bin/bash
# Installs to ~/Applications and starts it automatically at every login.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
mkdir -p ~/Applications ~/Library/LaunchAgents
pkill -x TouchLyrics 2>/dev/null || true
rm -rf ~/Applications/TouchLyrics.app
cp -R build/TouchLyrics.app ~/Applications/

PLIST=~/Library/LaunchAgents/com.touchlyrics.app.plist
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.touchlyrics.app</string>
  <key>ProgramArguments</key><array>
    <string>/usr/bin/open</string><string>-a</string><string>$HOME/Applications/TouchLyrics.app</string>
  </array>
  <key>RunAtLoad</key><true/>
</dict></plist>
PL
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
open ~/Applications/TouchLyrics.app
echo "Installed. Look for the ♪ in your menu bar."
