#!/bin/bash
set -u
PLIST=~/Library/LaunchAgents/com.touchlyrics.app.plist
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null
rm -f "$PLIST"
pkill -x TouchLyrics 2>/dev/null
rm -rf ~/Applications/TouchLyrics.app ~/Library/Caches/TouchLyrics
echo "TouchLyrics removed."
