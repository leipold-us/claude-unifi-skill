# UniFi Gateway — Detailed Reports

Deeper checks beyond the everyday ones in SKILL.md. All read-only, over `ssh udm`. Verified on a UDM Pro (UniFi OS 5.1.x); adjust the discovered WAN interface as needed.

## Top talkers (bandwidth by client)

Per-client byte counters come from `mca-dump` (`rx_bytes`/`tx_bytes`, cumulative since the client's session). Top 10 by total:
```bash
ssh udm "mca-dump | jq -r '[.. | objects | select(.hostname? and .ip? and (.rx_bytes? or .tx_bytes?)) | {ip,h:(.hostname//\"?\"),rx:(.rx_bytes//0),tx:(.tx_bytes//0),tot:((.rx_bytes//0)+(.tx_bytes//0))}] | unique_by(.ip) | sort_by(-.tot)[:10][] | \"\(.tot/1e9*10|floor/10)G total  rx=\(.rx/1e9|floor)G tx=\(.tx/1e9|floor)G  \(.ip)  \(.h)\"'"
```
For live throughput (not cumulative) and application breakdown, the UniFi console's Traffic/DPI view is richer — the gateway's `dpi_stats` in `mca-dump` carries per-category counters if you need them programmatically.

## Threat / IDS detail report

The IDS log (`/var/log/ulog/threat.log`) is JSON-per-line with full context at the **root**: `src_ip`, `dest_ip`, `src_port`, `dest_port`, `proto`, and `alert.{action,category,signature,severity}`. Strip the syslog prefix with `sed 's/.*ubnt-idsips-daemon[^ ]* //'` first.

Recent threats, one line each (attacker → target:port — signature):
```bash
ssh udm "tail -40 /var/log/ulog/threat.log | sed 's/.*ubnt-idsips-daemon[^ ]* //' | jq -r '\"\(.alert.action)  \(.src_ip) -> \(.dest_ip):\(.dest_port)  [\(.alert.category)] \(.alert.signature)\"'"
```
Top attacking source IPs (last 500):
```bash
ssh udm "tail -500 /var/log/ulog/threat.log | sed 's/.*ubnt-idsips-daemon[^ ]* //' | jq -r '.src_ip // empty' | sort | uniq -c | sort -rn | head -10"
```
Most-targeted internal hosts (what they're going after):
```bash
ssh udm "tail -500 /var/log/ulog/threat.log | sed 's/.*ubnt-idsips-daemon[^ ]* //' | jq -r '.dest_ip // empty | select(startswith(\"192.168.\") or startswith(\"10.\") or startswith(\"172.\"))' | sort | uniq -c | sort -rn | head"
```
By category: `... | grep -oE '\"category\":\"[^\"]+\"' | sort | uniq -c | sort -rn`. Look up an attacker IP's reputation with any threat-intel service before acting. `action:"blocked"` means the IPS already dropped it.

## Infrastructure inventory (APs, switches, all adopted devices)

A UDM Pro has **no radios** — APs/switches are separate adopted devices. Their inventory lives in the UniFi Network controller's MongoDB on `127.0.0.1:27117`, database `ace`, collection `device`. List everything with model, firmware, IP, name:
```bash
ssh udm "mongo --quiet --port 27117 ace --eval 'db.device.find({},{name:1,model:1,type:1,version:1,ip:1,_id:0}).forEach(function(d){print([d.type,d.model,(\"v\"+(d.version||\"?\")),(d.ip||\"-\"),(d.name||\"?\")].join(\"\t\"))})' | sort"
```
`type` is `uap` (access point), `usw` (switch), `udm` (the gateway itself). The `device` collection holds **config/inventory** (reliable for model/firmware/IP) — live fields like client count and up/down state are not dependable here. For liveness, ping each device IP or check the gateway's client table; for full live stats use the console. Mixed firmware versions across same-model devices are a cue that some need updating (confirm in console before updating anything).

> **Always report the `type` and the *full* device name.** Names collide — e.g. a switch named "Studio" and an access point named "AP - Studio" are different devices. Shortening either to "Studio" will mislead about which one is up or down. Keep `ap`/`sw` + the exact name.

### WiFi health — is any AP down?

Combine the controller's `last_seen` with a live ping (a device is "down" only if it's actually unreachable, not just stale in the UI):
```bash
ssh udm 'now=$(date +%s); mongo --quiet --port 27117 ace --eval "db.device.find({type:\"uap\"},{name:1,model:1,version:1,ip:1,last_seen:1,_id:0}).forEach(function(d){print([(d.ip||\"-\"),(d.name||\"?\"),d.model,(\"v\"+(d.version||\"?\")),(d.last_seen||0)].join(\"|\"))})" | while IFS="|" read ip name model ver ls; do ping -c1 -W1 "$ip" >/dev/null 2>&1 && st="UP  " || st="DOWN"; if [ "${ls:-0}" -gt 0 ] 2>/dev/null; then age=$(( (now-ls)/3600 )); seen="${age}h"; else seen="never"; fi; printf "%s  %-15s %-22s %-8s seen=%s ago\n" "$st" "$ip" "$name" "$ver" "$seen"; done'
```
A DOWN one that was healthy until recently is the actionable case. If it's down but its switch port shows PoE on and a link (see **devices.md** → PoE diagnostics), it's hung/mid-boot rather than unpowered. Recovery flow is in **devices.md**.

## VPN / Port forwards / Firewall

**VPN tunnels:**
```bash
ssh udm 'echo "WireGuard:"; wg show 2>/dev/null || echo "  (none/not configured)"; echo "IPsec:"; ipsec status 2>/dev/null | head -5'
```
`wg show` lists peers + last-handshake + transfer for WireGuard (Teleport/Site-Magic/manual). `ipsec status` shows IPsec SAs (`N up`). OpenVPN, if used, appears as a process/log.

**Port forwards** (parsed from the NAT table, with their console labels where present):
```bash
ssh udm "iptables -t nat -S 2>/dev/null | awk '
/PREROUTING-DNAT/ && /DESCR=/ { for(i=1;i<=NF;i++) if(\$i==\"--dport\") p=\$(i+1); s=index(\$0,\"DNAT [\"); if(s){rest=substr(\$0,s+6); e=index(rest,\"]\"); if(e>0) nm[p]=substr(rest,1,e-1)} }
/--to-destination/ { d=\"\"; p=\"\"; for(i=1;i<=NF;i++){ if(\$i==\"--dport\")p=\$(i+1); if(\$i==\"--to-destination\")d=\$(i+1) } if(p&&d) print \"  \"p\" -> \"d\"   [\"nm[p]\"]\" }' | grep -v MINIUPNPD | sort -u"
```
Lines via `MINIUPNPD` are dynamic UPnP mappings (apps/consoles open them automatically) — filtered out above; drop the `grep -v` to see them.

**Firewall summary** — UniFi uses iptables with `UBIOS_*` chains (not nftables). Count user-defined rules and see chain policies:
```bash
ssh udm "iptables -S | grep -cE 'UBIOS_.*_USER'; echo '--- policies ---'; iptables -S | grep -E '^-P'"
```
Detailed rule editing belongs in the console; from CLI this is for inspection/auditing.
