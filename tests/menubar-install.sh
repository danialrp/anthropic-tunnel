#!/bin/bash
# Exercise the real installer with a private plugin folder and simulated app lifecycle.
set -eu
cd "$(dirname "$0")/.."
export TMPDIR_TEST=$(mktemp -d)
trap 'rm -rf "$TMPDIR_TEST"' EXIT
export HOME="$TMPDIR_TEST"
mkdir "$TMPDIR_TEST/Test Plugins"
defaults() { echo "$TMPDIR_TEST/Test Plugins"; }
pgrep() { test -f "$TMPDIR_TEST/running"; }
osascript() { rm "$TMPDIR_TEST/running"; }
open() { touch "$TMPDIR_TEST/running"; }
sleep() { :; }
export -f defaults pgrep osascript open sleep
for mode in stopped running; do
  bash menubar/install.sh
  plugin="$TMPDIR_TEST/Test Plugins/anthropic-tunnel.5s.py"
  test -x "$plugin"
  test "$(head -1 "$plugin")" = "#!$(command -v python3)"
  cmp <(tail -n +2 "$plugin") <(tail -n +2 menubar/anthropic-tunnel.5s.py)
  echo "PASS: simulated SwiftBar $mode"
done
