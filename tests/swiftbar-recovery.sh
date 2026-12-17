#!/bin/bash
# Exercise the actual launchd policy with an isolated job, never the user's app.
set -eu
cd "$(dirname "$0")/.."
domain="gui/$(id -u)"
label="local.anthropic-tunnel.swiftbar-test.$$"
tmp=$(mktemp -d)
plist="$tmp/$label.plist"
cleanup() {
  launchctl bootout "$domain/$label" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT
python3 - "$plist" "$label" <<'PY'
import plistlib, sys
with open("menubar/local.anthropic-tunnel.swiftbar.plist", "rb") as src:
    job = plistlib.load(src)
assert job["ThrottleInterval"] == 30
assert job["KeepAlive"] == {"Crashed": True}
# Exercise the installed guard without touching the actual app.
import os, shutil, subprocess
args = job["ProgramArguments"]
assert args[:2] == ["/bin/sh", "-c"] and args[-1].endswith("/SwiftBar")
probe = "sbtest" + str(os.getpid())
exe = os.path.join(os.path.dirname(sys.argv[1]), probe)
shutil.copy("/bin/sleep", exe)
args[2] = args[2].replace("SwiftBar", probe)
args[-1] = exe
# The probe needs a duration argument.
args[2] = args[2].replace('exec "$1"', 'exec "$1" 12')
first = subprocess.Popen([exe, "12"])
try:
    subprocess.run(args, timeout=3, check=True)
    assert first.poll() is None
    print("PASS: guard skipped a duplicate launch")
finally:
    first.terminate()
    first.wait()
args[-1] = "/bin/sleep"  # launchd requires the original signed executable.
job.update(Label=sys.argv[2], ThrottleInterval=3)
with open(sys.argv[1], "wb") as out:
    plistlib.dump(job, out)
PY
pid() { launchctl print "$domain/$label" | awk '$1=="pid" {print $3; exit}'; }
launchctl bootstrap "$domain" "$plist"
sleep 1
first=$(pid)
test -n "$first"
launchctl kill SIGSEGV "$domain/$label"
for i in {1..10}; do
  sleep 1
  second=$(pid)
  if [[ -n "$second" && "$second" != "$first" ]]; then break; fi
done
[[ -n "$second" && "$second" != "$first" ]]
echo "PASS: launchd restarted the test process after SIGSEGV"
sleep 16
test -z "$(pid)"
launchctl print "$domain/$label" | grep -Eq 'runs = 2$'
echo "PASS: normal exit stayed stopped"
