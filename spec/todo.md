# Open tasks

Kept current with every change. Done items move to `history.md`.

| # | Task | Priority | Owner | Notes |
|---|---|---|---|---|
| 3 | Log review after one week: find any Anthropic-related host that went `direct` and add it to spec/02 | optional | agent | `grep outbound/direct /var/log/anthropic-tunnel/sing-box.log` filtered by anthropic/claude |
| 4 | T8 real run of `uninstall.sh` (cuts the agent's line; the operator runs it when they want) | low | the operator | dry-reviewed 2026-10-28 |
| 6 | Complete real Ubuntu acceptance tests: daemon failure/recovery, fail-closed DNS, NetworkManager persistence, reboot, and WireGuard (peer deployed 2026-10-29) | high | the operator + agent | container tests passed; real installation, TUN/DNS 6/6, fake-IP lookup and VLESS API HTTP 401 passed on 2026-10-29 after the competing VPN TUN was disabled; remaining checks in spec/08 |
| 7 | Verify GTK/AppIndicator startup at the next desktop login and exercise menu controls | medium | user + agent | installed and live on Wayland; GNOME registration/menu, single-instance and quit/relaunch checks passed; autostart configured |
| 8 | Evaluate sing-box `auto_redirect` on Linux after the real-machine run (sing-box recommends it; adds nftables rules, redirects port 53 itself) | optional | agent | spec/08 open points |
| 9 | Test imported profile switching and XHTTP service reboot behaviour on the real host | high | user + agent | all six profiles visible in live API; helper installed and active; isolated API/DNS probes passed |
| 10 | macOS leak guard: installed and T11/T12-stand-in/T5 passed 2026-10-29; still to run: a real second VPN connected (T12) and a system proxy switched on (T13), then a reboot | medium | the operator + agent | spec/06 |
| 12 | WireGuard "message too long" on the server toward the client (46 in 24 h on 2026-10-29): measure path MTU on the affected networks, consider MTU below 1280 | medium | agent | VLESS unaffected |
| 11 | Linux leak guard on a real machine (optional; macOS is the focus): `sudo apt install nftables` if missing, `sudo bash client-linux/scripts/install.sh`, then the route-bypass and dead-daemon checks from tests/linux-container/run.sh | low | Linux operator | container test passed 2026-10-29 |
| 13 | Checked transport switch on Linux: add `hold` to the Linux template and keep it in `client-linux/render.sh` (it rewrites the selector members); the GTK tray (`anthropic-tunnel-tray.py`) still switches without checks | medium | agent | macOS done 2026-11-08 |
| 14 | Verify OpenAI and ChatGPT after client upgrades on both OSes, including DNS failure, WebSockets and guard coverage. Review the separate Voice IP feed. | high | operator + agent | macOS verified 2026-12-12 (fake DNS, 401, SwiftBar counters, provider pings); Linux and the Voice IP feed pending |
| 15 | Confirm SwiftBar receive-rate bars on macOS | high | operator + agent | Reinstalled and live-verified 2026-12-12 (title, provider rows, independent pings, counters); the visual look of the bars still needs the operator's eye |
| 16 | Confirm one supervised SwiftBar instance at the next macOS login | low | operator + agent | 2026-12-17: competing login item removed. Verify one agent-owned PID and one stream per plugin after a fresh login. |
