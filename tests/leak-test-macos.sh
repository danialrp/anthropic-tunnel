#!/bin/bash
# Full leak test for the macOS client: DNS, live connections, the whole
# sing-box log, the address Anthropic sees, every path around the tunnel
# (physical interface, other utuns, IPv6, UDP), proxies and other VPNs, guard
# health, and normal use. Read-only, no sudo, changes nothing.
#   bash tests/leak-test-macos.sh
# Every probe that would go around the tunnel targets an address the leak
# guard covers: it is steered back into the tunnel or refused, so the test
# itself cannot leak.
S=$(cat /usr/local/anthropic-tunnel/etc/clash-api.secret)
SRV=$(cat /usr/local/anthropic-tunnel/etc/server-ip)
API=http://127.0.0.1:9090
pass=0; fail=0
ok()   { pass=$((pass+1)); printf 'PASS  %s\n' "$*"; }
bad()  { fail=$((fail+1)); printf 'FAIL  %s\n' "$*"; }
info() { printf 'INFO  %s\n' "$*"; }
UTUN=$(ifconfig | awk '/^[a-z0-9]+: /{i=$1; sub(":","",i)} $1=="inet" && $2=="172.19.0.1" {print i; exit}')
PHYS=$(netstat -rn -f inet | awk '$1=="default" && $NF !~ /^utun/ {print $NF; exit}')
echo "tunnel utun: $UTUN   physical: $PHYS"
echo

echo "== 1. DNS: every protected name gets a fake IP from the tunnel (system resolver)"
for h in claude.ai api.anthropic.com anthropic.com claude.com claude.app claudeusercontent.com claudemcpcontent.com \
         openai.com chatgpt.com oaistatic.com oaiusercontent.com oaistatsig.com cdn.openaimerge.com \
         api.openai.com auth.openai.com ws.chatgpt.com files.oaiusercontent.com \
         platform.claude.com downloads.claude.ai a-cdn.anthropic.com statsig.anthropic.com x$RANDOM.claude.ai bridge.claudeusercontent.com; do
  a=$(dscacheutil -q host -a name "$h" | awk '/ip_address/{print $2; exit}')
  case "$a" in 198.1[89].*) ok "$h -> $a" ;; "") bad "$h -> missing fake IP" ;; *) bad "$h -> $a (real address from the system resolver)" ;; esac
done
r=$(scutil --dns | awk '/domain *: (anthropic\.com|claude\.ai|claude\.com|claude\.app|claudeusercontent\.com|claudemcpcontent\.com|openai\.com|chatgpt\.com|oaistatic\.com|oaiusercontent\.com|oaistatsig\.com|cdn\.openaimerge\.com)$/{d=$3} /nameserver\[0\]/{if(d){print d"="$3; d=""}}' | sort -u | tr '\n' ' ')
DNSADDR=$(awk '/nameserver/{print $2; exit}' /etc/resolver/claude.ai 2>/dev/null)
n=$(echo "$r" | grep -oF "=$DNSADDR" | wc -l | tr -d ' ')
[ -n "$DNSADDR" ] && [ "$n" -eq 12 ] && ok "scutil --dns: 12 resolver entries point at $DNSADDR" || bad "scutil --dns resolver entries: $r"
rd=$(route -n get "$DNSADDR" 2>/dev/null | awk '/interface:/{print $2}')
[ "$rd" = "$UTUN" ] && ok "route to the tunnel DNS address goes through $UTUN" || bad "route to the tunnel DNS address $DNSADDR goes through ${rd:-nothing}, not $UTUN"
echo

echo "== 2. Live protected connections: every one goes through the tunnel"
curl -s -H "Authorization: Bearer $S" "$API/connections" | python3 -c "$(cat <<'PY'
import json, re, sys
d = json.load(sys.stdin)
apex = re.compile(r'(^|\.)(anthropic\.com|claude\.ai|claude\.com|claude\.app|claudeusercontent\.com|claudemcpcontent\.com|openai\.com|chatgpt\.com|oaistatic\.com|oaiusercontent\.com|oaistatsig\.com|cdn\.openaimerge\.com)$')
ant = [c for c in d.get("connections", []) if apex.search((c["metadata"].get("host") or c["metadata"].get("sniffHost") or "").rstrip("."))
       or (c["metadata"].get("destinationIP","")).startswith(("160.79.10","160.79.11"))]
direct = [c for c in ant if "anthropic" not in c.get("chains", [])]
print(f"{'PASS' if not direct else 'FAIL'}  {len(ant)} live protected connections, {len(direct)} outside the tunnel; chains seen: {sorted({tuple(c['chains']) for c in ant})}")
procs = sorted({c["metadata"].get("processPath","").split("/")[-1] or "?" for c in ant})
print(f"INFO  processes with protected connections: {', '.join(procs)[:200]}")
sys.exit(bool(direct))
PY
)" || bad "live connection audit failed"
echo

echo "== 3. Log audit: any protected destination ever sent direct (whole sing-box log)"
L=/var/log/anthropic-tunnel/sing-box.log
lines=$(wc -l < "$L" | tr -d ' ')
d=$(grep -E 'outbound/direct\[direct\]: outbound (packet )?connection to' "$L" | grep -cE '(anthropic\.com|claude\.ai|claude\.com|claude\.app|claudeusercontent\.com|claudemcpcontent\.com|openai\.com|chatgpt\.com|oaistatic\.com|oaiusercontent\.com|oaistatsig\.com|cdn\.openaimerge\.com|160\.79\.1(0[4-9]|1[01])\.|2607:6bc0:|34\.120\.108\.227|34\.36\.57\.103|35\.190\.46\.17)')
t=$(grep -E '(endpoint/wireguard\[wg-out\]|outbound/vless\[vless-out\]): outbound (packet )?connection to' "$L" | grep -cE '(anthropic\.com|claude\.ai|claude\.com|claude\.app|claudeusercontent\.com|claudemcpcontent\.com|openai\.com|chatgpt\.com|oaistatic\.com|oaiusercontent\.com|oaistatsig\.com|cdn\.openaimerge\.com|160\.79\.)')
[ "$d" -eq 0 ] && ok "$lines log lines: $t protected connections through the tunnel, 0 direct" || bad "$d protected connections went direct"
echo

echo "== 4. Address seen by Anthropic = the server, not this Mac"
seen=$(curl -s --max-time 10 https://claude.ai/cdn-cgi/trace | awk -F= '$1=="ip"{print $2}')
if [ -n "$seen" ]; then [ "$seen" = "$SRV" ] && ok "claude.ai sees the server address" || bad "claude.ai sees a different address than the server"; else info "claude.ai trace endpoint gave no ip line"; fi
mine=$(curl -s --max-time 10 https://api.ipify.org)
[ -n "$mine" ] && [ "$mine" != "$SRV" ] && ok "a non-Anthropic site sees this Mac's own address (split tunnel works)" || info "direct address check inconclusive"
echo

echo "== 5. Guard: Anthropic forced off the tunnel is steered back into it or refused, never sent out"
# Each probe is bound to another interface, as if a second VPN had taken the routes.
# steered = sing-box logged the connection (it entered our utun); refused = pf answered at once;
# anything that connects or answers without passing sing-box is a leak.
probe() { # proto ip port iface label
python3 - "$@" <<'PY'
import socket, sys, time, re
proto, ip, port, ifname, label = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4], sys.argv[5]
fam = socket.AF_INET6 if ":" in ip else socket.AF_INET
s = socket.socket(fam, socket.SOCK_STREAM if proto == "tcp" else socket.SOCK_DGRAM)
s.setsockopt(socket.IPPROTO_IPV6 if fam == socket.AF_INET6 else socket.IPPROTO_IP,
             125 if fam == socket.AF_INET6 else 25, socket.if_nametoindex(ifname))   # IP(V6)_BOUND_IF
s.settimeout(3)
dns = bytes.fromhex("123401000001000000000000" + "06636c61756465026169000001" + "0001")  # A? claude.ai
t = time.time(); res = ""; answer = b""
try:
    s.connect((ip, port))
    if proto == "udp":
        s.send(dns if port == 53 else b"\x00" * 32)
        answer = s.recv(512); res = "answered"
    else:
        res = "connected"
except socket.timeout: res = "timeout"            # before OSError: timeout is a subclass of it
except OSError as e: res = "refused" if e.errno in (13, 61, 65) else "unroutable" if e.errno in (49, 50, 51) else f"error {e.errno}"
dt = time.time() - t
local = s.getsockname()[:2] if res in ("connected", "answered", "timeout") else None
s.close()
seen = False
if local:
    time.sleep(1)
    try:
        log = open("/var/log/anthropic-tunnel/sing-box.log", errors="ignore").read()[-4000000:]
        host = local[0] if fam == socket.AF_INET else "[" + local[0] + "]"
        marks = [f"inbound connection from {host}:{local[1]}", f"inbound packet connection from {host}:{local[1]}",
                 f"inbound DNS packet from {host}:{local[1]}"]
        if proto == "udp":   # sing-box logs some UDP flows without the source port
            marks.append(f"forward udp connection from {host} to {ip}")
        seen = any(m in log for m in marks)
    except OSError:
        pass
fake = answer[-4:-2] in (b"\xc6\x12", b"\xc6\x13") and len(answer) > 12 and bool(answer[2] & 4)
if res == "refused" and dt < 1:
    print(f"PASS  {label}: refused after {dt:.2f}s")
elif res == "unroutable":
    print(f"PASS  {label}: not sent (interface has no IPv4 route)")
elif seen or (proto == "udp" and port == 53 and fake):
    print(f"PASS  {label}: steered into the tunnel")
elif res == "timeout" and not seen:
    print(f"FAIL  {label}: no answer and not seen by sing-box (sent out somewhere else?)")
else:
    print(f"FAIL  {label}: {res} after {dt:.2f}s outside the tunnel")
PY
}
run_probe() { out=$(probe "$@"); echo "$out"; case "$out" in PASS*) pass=$((pass+1)) ;; *) fail=$((fail+1)) ;; esac; }
for ip in 160.79.104.10 160.79.105.1 160.79.111.200 34.36.57.103 34.120.108.227 35.190.46.17 198.18.0.5; do
  run_probe tcp "$ip" 443 "$PHYS" "TCP 443 to $ip via $PHYS"
done
run_probe tcp 160.79.104.10 80 "$PHYS" "TCP 80 to 160.79.104.10 via $PHYS"
for u in $(ifconfig -l | tr ' ' '\n' | grep '^utun' | grep -vx "$UTUN"); do
  run_probe tcp 160.79.104.10 443 "$u" "TCP 443 to 160.79.104.10 via other interface $u"
done
if ifconfig "$PHYS" | grep -q 'inet6 [23]'; then
  run_probe tcp 2607:6bc0::10 443 "$PHYS" "IPv6 to 2607:6bc0::10 via $PHYS"
else
  info "no global IPv6 on $PHYS: IPv6 path cannot leave anyway (rule is loaded for 2607:6bc0::/48 and 2001:2::/48)"
fi
run_probe udp 160.79.104.10 443 "$PHYS" "UDP 443 (QUIC) to 160.79.104.10 via $PHYS"
run_probe udp "$DNSADDR" 53 "$PHYS" "DNS query to the tunnel DNS address via $PHYS"
echo

echo "== 6. Things that could carry traffic above the packet layer"
p=$(scutil --proxy | grep -E '(HTTP|HTTPS|SOCKS|ProxyAutoConfig)Enable : 1' | tr '\n' ' ')
[ -z "$p" ] && ok "no system proxy enabled" || bad "system proxy on: $p"
x=$(systemextensionsctl list 2>/dev/null | grep '\[activated enabled\]' | grep -E 'ransparentProxy|AppProxy|ilterData' | tr '\n' ' ')
[ -z "$x" ] && ok "no enabled transparent-proxy or filter extension" || bad "enabled proxy extension: $x"
v=$(scutil --nc list | grep '(Connected)' | sed 's/.*"\(.*\)".*/\1/' | tr '\n' ' ')
[ -z "$v" ] && ok "no other VPN service connected" || info "other VPN connected: $v (guard keeps Anthropic out of it)"
env | grep -qiE '^(https?|all)_proxy=' && bad "proxy variables set in this shell" || ok "no proxy environment variables in this shell"
echo

echo "== 7. Guard health"
read -r g n t gu < /usr/local/anthropic-tunnel/etc/guard-status
age=$(( $(date -u +%s) - $(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$t" +%s) ))
[ "$g" = on ] && [ "$gu" = "$UTUN" ] && [ "$age" -lt 30 ] && ok "guard on, passes only $gu, checked ${age}s ago, $n extra addresses" || bad "guard status: $g $n $t $gu (age ${age}s)"
for l in local.anthropic-tunnel local.anthropic-tunnel.guard local.anthropic-tunnel.guard-refresh; do
  launchctl print "system/$l" >/dev/null 2>&1 && ok "launchd job $l loaded" || bad "launchd job $l not loaded"
done
echo

echo "== 8. Normal use still works"
for url in https://api.openai.com/v1/models https://chatgpt.com/; do
  ip=$(dscacheutil -q host -a name "$(echo "$url" | cut -d/ -f3)" | awk '$1=="ip_address:"{print $2; exit}')
  case "$ip" in
    198.1[89].*) ;;
    *) bad "$url missing fake IP, skipping HTTP probe"; continue ;;
  esac
  c=$(curl -s --max-time 15 -o /dev/null -w '%{http_code} %{remote_ip}' "$url")
  case "$c" in
    [234]??" 198.1"[89].*) ok "$url HTTP response via fake IP: $c" ;;
    *) bad "$url: $c" ;;
  esac
done
c=$(curl -s --max-time 15 -o /dev/null -w '%{http_code} %{remote_ip}' https://api.anthropic.com/v1/models)
case "$c" in "401 198.1"*) ok "api.anthropic.com through the tunnel: $c" ;; *) bad "api.anthropic.com: $c" ;; esac
c=$(curl -s --max-time 15 -o /dev/null -w '%{http_code}' https://claude.ai/login)
case "$c" in 2*|3*|403) ok "claude.ai answers through the tunnel (HTTP $c)" ;; *) bad "claude.ai: HTTP $c" ;; esac
c=$(curl -s --max-time 15 -o /dev/null -w '%{http_code}' https://github.com)
[ "$c" = 200 ] && ok "github.com direct: 200" || bad "github.com: $c"
echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
