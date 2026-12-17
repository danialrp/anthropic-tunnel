#!/bin/bash
# Opt-in per-user SwiftBar supervision. No system services are touched.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
label=local.anthropic-tunnel.swiftbar
domain="gui/$(id -u)"
agent="$HOME/Library/LaunchAgents/$label.plist"
loaded() { launchctl print "$domain/$label" >/dev/null 2>&1; }
running() { pgrep -x -u "$(id -u)" SwiftBar >/dev/null; }

case "${1:-}" in
  disable)
    if loaded; then launchctl bootout "$domain/$label"; fi
    rm -f "$agent"
    exit 0 ;;
  enable)
    test -x /Applications/SwiftBar.app/Contents/MacOS/SwiftBar
    plutil -lint "$here/$label.plist"
    login=$(osascript -e 'tell application "System Events" to count (every login item whose path is "/Applications/SwiftBar.app")')
    if [[ "$login" != 0 ]]; then
      echo "Remove SwiftBar from Open at Login before enabling recovery." >&2
      exit 1
    fi ;;
  *) echo "Usage: bash menubar/recovery.sh enable|disable" >&2; exit 2 ;;
esac

if running; then
  osascript -e 'tell application "SwiftBar" to quit'
  for i in {1..20}; do
    running || break
    sleep 0.5
  done
  if running; then echo "SwiftBar did not quit" >&2; exit 1; fi
fi
if loaded; then launchctl bootout "$domain/$label"; fi
mkdir -p "$(dirname "$agent")"
install -m 644 "$here/$label.plist" "$agent"
if launchctl bootstrap "$domain" "$agent"; then
  for i in {1..10}; do
    sleep 1
    pid=$(launchctl print "$domain/$label" | awk '$1=="pid" {print $3; exit}')
    if [[ -n "$pid" ]] && [[ "$(pgrep -x -u "$(id -u)" SwiftBar)" == "$pid" ]]; then
      echo "SwiftBar running under launchd (PID $pid)"
      exit 0
    fi
  done
fi
echo "SwiftBar supervision failed. Restoring ordinary launch." >&2
bash "$here/recovery.sh" disable
open -a SwiftBar
exit 1
