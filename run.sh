#!/bin/bash
# Build and launch. On first launch macOS asks to let TouchLyrics control Spotify: click OK.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
pkill -x TouchLyrics 2>/dev/null || true
open build/TouchLyrics.app
