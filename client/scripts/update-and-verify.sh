#!/bin/bash
# Run as the logged-in user. Only the client installation requires sudo.
set -eu
cd "$(dirname "$0")/../.."
[ "$(id -u)" != 0 ] || { echo "Run without sudo"; exit 1; }
defaults read com.ameba.SwiftBar PluginDirectory >/dev/null
python3 -B tests/check-domains.py
python3 -B tests/menubar-traffic.py
bash client/render.sh
sudo bash client/scripts/install.sh
dscacheutil -flushcache
bash menubar/install.sh
python3 -B tests/verify-menubar-macos.py
