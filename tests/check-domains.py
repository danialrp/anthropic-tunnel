"""Offline cross-check of spec/02, resolver lists, sing-box and guard discovery."""
import json
import re
from pathlib import Path

root = Path(__file__).resolve().parents[1]
spec = (root / "spec/02-domains.md").read_text().split("## B.")[0]
domains = [line.split()[0] for block in spec.split("```")[1::2]
           for line in block.splitlines() if line.strip()]
assert len(domains) == len(set(domains)) == 12

for client in ("client", "client-linux"):
    common = (root / client / "scripts/common.sh").read_text()
    assert re.search(r'^DOMAINS="(.*)"$', common, re.M)[1].split() == domains
    config = json.loads((root / client / "sing-box/config.template.json").read_text())
    fake, reject, tunnel = config["dns"]["rules"]
    assert fake["server"] == "fake" and fake["query_type"] == ["A", "AAAA"]
    assert reject["action"] == "reject" and reject["query_type"] == ["HTTPS", "SVCB"]
    assert tunnel["server"] == "dns-tunnel"
    route, = [r for r in config["route"]["rules"] if "domain_suffix" in r]
    assert all(r["domain_suffix"] == domains for r in (fake, reject, tunnel, route))
    selector = next(o for o in config["outbounds"] if o["tag"] == route["outbound"])
    assert selector["type"] == "selector" and "direct" not in selector["outbounds"]
    assert next(s for s in config["dns"]["servers"] if s["tag"] == "dns-tunnel")["detour"] == selector["tag"]

guard = (root / "shared/guard-ips.sh").read_text()
pattern = re.compile(re.search(r"^APEX='(.*)'$", guard, re.M)[1])
hosts = re.search(r'BASE_HOSTS="([^"]+)"', guard)[1].split()
for domain in domains:
    assert domain in hosts and pattern.search("sub." + domain + ".")
    assert not pattern.search("other" + domain) and not pattern.search(domain + ".example")
print("PASS: both clients and guard agree on all 12 suffixes")
