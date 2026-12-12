"""Verify the running SwiftBar stream sees real tunnel traffic. No API key needed."""
import http.client
import ipaddress
import json
from pathlib import Path
import socket
import os
import subprocess
import time

folder = subprocess.check_output(
    ["defaults", "read", "com.ameba.SwiftBar", "PluginDirectory"], text=True
).rstrip("\n")
source = Path(__file__).resolve().parents[1] / "menubar/anthropic-tunnel.5s.py"
installed = Path(folder) / source.name
if not installed.is_file() or not os.access(installed, os.X_OK):
    raise SystemExit("FAIL: missing or non-executable SwiftBar plugin")
header, _, body = installed.read_bytes().partition(b"\n")
if body != source.read_bytes().partition(b"\n")[2]:
    raise SystemExit("FAIL: installed SwiftBar plugin differs from source. Run bash menubar/install.sh")
if not header.startswith(b"#!/") or not os.access(header[2:], os.X_OK):
    raise SystemExit("FAIL: installed plugin interpreter unavailable")
print("PASS: SwiftBar plugin matches source and interpreter is executable")

state = Path.home() / "Library/Application Support/anthropic-tunnel-menubar/state.json"
fake = ipaddress.ip_network("198.18.0.0/15")

def snapshot():
    try:
        return json.loads(state.read_text())
    except (OSError, ValueError):
        return {}

def wait_for(check, reason):
    for _ in range(60):
        if check(snapshot()):
            return
        time.sleep(0.5)
    raise SystemExit(reason)

for host in ("chatgpt.com", "api.openai.com", "api.anthropic.com"):
    if not (Path("/etc/resolver") / host.removeprefix("api.")).is_file():
        raise SystemExit(f"FAIL: missing resolver for {host}. Install the updated client first.")
    try:
        addresses = socket.getaddrinfo(host, 443, socket.AF_INET, socket.SOCK_STREAM)
    except socket.gaierror as exc:
        raise SystemExit(f"FAIL: DNS lookup for {host}: {exc}")
    if not addresses or any(ipaddress.ip_address(a[4][0]) not in fake for a in addresses):
        raise SystemExit(f"FAIL: {host} missing fake IP, stopping before HTTP")
    print("PASS: fake IP for", host)

start = time.time()
wait_for(lambda s: s.get("t", 0) >= start and "provider_bytes" in s,
         "FAIL: updated SwiftBar stream did not start")
def fresh_pings(s):
    return s.get("t", 0) >= start and all(
        (s.get("provider_pings", {}).get(name) or 0) > 0 for name in ("Anthropic", "OpenAI")
    )

wait_for(fresh_pings, "FAIL: missing fresh Anthropic or OpenAI delay")
print("PASS: provider pings (ms)", snapshot().get("provider_pings"))
for name, host in (("OpenAI", "api.openai.com"), ("Anthropic", "api.anthropic.com")):
    before = snapshot()["provider_bytes"].get(name, [0, 0])
    conn = http.client.HTTPSConnection(host, timeout=12)
    try:
        conn.connect()
        if ipaddress.ip_address(conn.sock.getpeername()[0]) not in fake:
            raise SystemExit("FAIL: unexpected peer")
        # Sample the TLS handshake before the server can close a short 401 response.
        def increased(s):
            current = s.get("provider_bytes", {}).get(name, [0, 0])
            return all(a > b for a, b in zip(current, before))
        wait_for(increased, f"FAIL: no bidirectional SwiftBar sample for {name}")
        conn.request("GET", "/v1/models")
        response = conn.getresponse()
        response.read()
        if response.status != 401:
            raise SystemExit(f"FAIL: {host} HTTP {response.status}, expected 401")
        print(f"PASS: {host} HTTP 401 and SwiftBar upload/download increased")
    finally:
        conn.close()
