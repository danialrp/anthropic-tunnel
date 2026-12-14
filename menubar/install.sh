#!/bin/bash
# Copy the plugin into SwiftBar's plugin folder (no sudo) and (re)launch SwiftBar.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
DIR=$(defaults read com.ameba.SwiftBar PluginDirectory 2>/dev/null || true)
[ -n "$DIR" ] && [ -d "$DIR" ] || { echo "Choose a SwiftBar plugin directory first" >&2; exit 1; }
PY=$(command -v python3) || { echo "python3 not found" >&2; exit 1; }
DEST="$DIR/anthropic-tunnel.5s.py"
TMP=$(mktemp "$DIR/.anthropic-tunnel.XXXXXX")
trap 'rm -f "$TMP"' EXIT
printf '#!%s\n' "$PY" > "$TMP"
tail -n +2 "$HERE/anthropic-tunnel.5s.py" >> "$TMP"
chmod 755 "$TMP"
mv -f "$TMP" "$DEST"
echo "installed $DIR/anthropic-tunnel.5s.py"
if [ -f "$HOME/Library/LaunchAgents/local.anthropic-tunnel.swiftbar.plist" ]; then
  exec bash "$HERE/recovery.sh" enable
fi
if pgrep -x -u "$(id -u)" SwiftBar >/dev/null; then
  osascript -e 'tell application "SwiftBar" to quit'
  for i in {1..20}; do
    pgrep -x -u "$(id -u)" SwiftBar >/dev/null || break
    sleep 0.5
  done
fi
for i in {1..3}; do
  open -a SwiftBar || true
  sleep 2
  if pgrep -x -u "$(id -u)" SwiftBar >/dev/null; then
    echo "SwiftBar running"
    exit 0
  fi
done
echo "SwiftBar failed to start" >&2
exit 1
