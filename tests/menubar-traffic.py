"""Simulate two SwiftBar snapshots without accessing the installed client."""
import importlib.util
from pathlib import Path

path = Path(__file__).resolve().parents[1] / "menubar/anthropic-tunnel.5s.py"
spec = importlib.util.spec_from_file_location("plugin", path)
plugin = importlib.util.module_from_spec(spec)
spec.loader.exec_module(plugin)
state = {}
connections = []
plugin.LINUX = False
plugin.load_state = lambda: state
plugin.save_state = lambda s: None
plugin.daemon_loaded = plugin.process_running = lambda: True
plugin.guard_info = lambda: (True, "ok")
plugin.switching = lambda: None
plugin.bypass_risks = plugin.other_vpns = lambda: []
plugin.notify = lambda *args: None
delays = {"https://api.anthropic.com/v1/models": 30, "https://api.openai.com/v1/models": 87}

def fake_api(path, **kwargs):
    if "/delay?" in path:
        assert path.startswith("/proxies/wg-out/delay?")
        url = plugin.urllib.parse.parse_qs(path.split("?")[1])["url"][0]
        if delays[url] is None:
            raise TimeoutError()
        return {"delay": delays[url]}
    return dict(now="wg-out", all=["wg-out"], connections=connections)

plugin.api = fake_api
plugin.time.time = lambda: 100
plugin.frame()

def add(host, up, down, chain="anthropic"):
    connections.append(dict(id=host, chains=[chain], metadata=dict(host=host),
                            upload=up, download=down))

plugin.time.time = lambda: 105
add("api.openai.com", 5120, 10240)
add("WS.ChatGPT.com.", 5120, 5120)
add("api.anthropic.com", 5120, 5120)
add("chatgpt.com", 100000, 100000, "direct")
assert plugin.provider_for("notopenai.com") is None
frame = plugin.frame()
assert frame.startswith("4K/s | image=" + plugin.BARS["slow"][1]), frame[:80]
assert "color=#ff9500" in frame.splitlines()[0]
for speed, title, level in [(0, "0B/s", "poor"), (0.2, "<1B/s", "slow"),
                            (1, "1B/s", "slow"), (10240, "10K/s", "slow"),
                            (10241, ">10K/s", "excellent"), (1048576, "1M/s", "excellent")]:
    for status in ("green", "yellow"):
        assert plugin.signal_title(status, "✓", speed) == (title, plugin.BARS[level])
assert plugin.signal_title("red", "GUARD", 0) == ("GUARD", plugin.BARS["error"])
assert plugin.signal_title("grey", "OFF", 0) == ("OFF", plugin.BARS["idle"])
assert "OpenAI  ↑2 KB/s  ↓3 KB/s" in frame
assert "Anthropic  ↑1 KB/s  ↓1 KB/s" in frame
assert "Anthropic  ↑1 KB/s  ↓1 KB/s  ·  Ping: 30 ms" in frame
assert "OpenAI  ↑2 KB/s  ↓3 KB/s  ·  Ping: 87 ms" in frame
assert "Ping:" not in frame.split("Stats\n")[1]
assert state["provider_pings"] == {"Anthropic": 30, "OpenAI": 87}
delays[plugin.OPENAI_DELAY_URL] = None
connections.clear()
plugin.time.time = lambda: 110
frame = plugin.frame()
assert frame.startswith("0B/s |")
assert "OpenAI session: ↑10 KB ↓15 KB" in frame
assert "OpenAI  ↑0 B/s  ↓0 B/s" in frame
assert "OpenAI  ↑0 B/s  ↓0 B/s  ·  Ping: —" in frame
assert "Ping: 30 ms" in frame
delays[plugin.OPENAI_DELAY_URL] = 87
delays[plugin.DELAY_URL] = None
plugin.time.time = lambda: 115
frame = plugin.frame()
assert "Ping: 87 ms" in frame and "Ping: 30 ms" not in frame
plugin.daemon_loaded = lambda: False
assert plugin.frame().count("Ping: —") == 2
print("PASS: receive colours, independent provider pings, bidirectional menu rates, provider split, direct exclusion and session totals")

# A previous stream may keep its lock briefly after the app crashes.
import fcntl
import tempfile
import threading

with tempfile.TemporaryDirectory() as directory:
    plugin.STATE_DIR = directory
    with open(Path(directory) / "stream.lock", "w") as previous:
        fcntl.flock(previous, fcntl.LOCK_EX)
        release = threading.Timer(0.4, previous.close)
        release.start()
        assert plugin.stream_lock()
        release.join()
        plugin._LOCK.close()
print("PASS: stream acquired the previous writer's lock after release")
