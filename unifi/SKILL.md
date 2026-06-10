---
name: unifi
description: Use when the user asks to check, inspect, monitor, or report on their UniFi gateway — a Dream Machine Pro (UDM Pro), UDM, UDR, UXG, or similar — over SSH. Covers first-time SSH key setup/connection, device health (CPU/memory/temp/uptime), connected clients, WAN/internet status, the public IP and how long it has held, IDS/IPS/Suricata security threats, reboot/firmware history, and reading any of the device's logs.
---

# UniFi Gateway Checks (Dream Machine Pro & family)

## Overview

UniFi gateways run a Debian-based OS you can SSH into as `root`. This skill connects over SSH and reads device state and logs to answer health, network, WAN, security, and update questions. It's **read-only by default** — never reboot, update, or change config without explicit confirmation.

Written/verified against a **Dream Machine Pro on UniFi OS 5.1.x**. Other models (UDM, UDR, UXG) are similar but interface names and a few paths differ — so commands here **discover** specifics rather than hardcode them.

## Connecting (first-time setup)

UniFi gateways only accept SSH after you enable it, and most UniFi OS versions expose **only a password** in the console (no key-paste field). So: enable SSH, then install a key so future access is passwordless.

1. **Enable SSH + set a password** in the UniFi console: *Settings → System → Console / Advanced → SSH* (label varies by version). The user must do this; note the IP (gateways default to the LAN gateway address, e.g. `192.168.1.1`).
2. **Generate a dedicated key** (on the user's machine):
   ```bash
   ssh-keygen -t ed25519 -f ~/.ssh/udm-pro -N "" -C "claude-code-$(hostname -s)"
   ```
3. **Install it** — the user runs this (it prompts for the SSH password once):
   ```bash
   ssh-copy-id -i ~/.ssh/udm-pro.pub root@<GATEWAY_IP>
   ```
4. **Add an SSH alias** so connecting is just `ssh udm`:
   ```
   Host udm udm-pro
       HostName <GATEWAY_IP>
       User root
       IdentityFile ~/.ssh/udm-pro
       IdentitiesOnly yes
   ```
5. **Verify:** `ssh udm 'uname -a; ubnt-device-info firmware'`

**Persistence caveat:** the key lands in `/root/.ssh/authorized_keys`, which a **firmware update or full reboot can wipe**. If `ssh udm` later fails with `Permission denied (publickey)`, re-run step 3 (needs the device SSH password again).

### Reaching the switches and APs too

The gateway is just one device. To SSH into adopted **switches and access points**, don't copy keys to each — use the console's key push: **Settings → System → Advanced → Device Authentication** lets you add an SSH public key that propagates to `/etc/dropbear/authorized_keys` on every adopted device (and survives their reboots). The login user there is the **configured username (not `root`)**. Full setup, reusable per-device SSH aliases, PoE/link diagnostics, and a safe down-AP recovery flow are in **devices.md**.

## Discover device specifics (run once per gateway)

```bash
ssh udm 'bash -s' <<'EOF'
echo "model:    $(ubnt-device-info model 2>/dev/null)"
echo "firmware: $(ubnt-device-info firmware 2>/dev/null)"
echo "WAN iface:"; ip route show table all 2>/dev/null | awk '/^default /{for(i=1;i<=NF;i++)if($i=="dev")print "  "$(i+1); exit}'
echo "LAN bridges:"; ip -4 -o addr show | awk '/br[0-9]/{print "  "$2" "$4}'
EOF
```
On a UDM Pro the WAN is the SFP+ port `eth8`; LAN is `br0` (192.168.1.1/24). Don't assume — read it.

## Quick Reference

| User asks… | Section |
|---|---|
| "how's the gateway / is it healthy" | Health |
| connected clients / devices | Clients |
| WAN / internet / public IP | WAN |
| has my IP changed / how long held | WAN IP history |
| security / threats / IDS / IPS (quick) | Security |
| when did it reboot / update / firmware | Reboots & firmware |
| top talkers / bandwidth hogs | **reports.md** → Top talkers |
| detailed threat report (attackers, targets) | **reports.md** → Threat detail |
| list my APs / switches / firmware versions | **reports.md** → Infrastructure inventory |
| WiFi health / is an AP down / recover an AP | **devices.md** (PoE diagnostics, reboot, recovery) |
| SSH into a switch/AP / reboot a device | **devices.md** |
| VPN tunnels / port forwards / firewall | **reports.md** → VPN/Port forwards/Firewall |
| anything log-related, "check the logs", a service/time window | **logs.md** (full catalog) |

## Health / System

```bash
ssh udm 'bash -s' <<'EOF'
echo "uptime/load:"; uptime
echo "memory:";      free -h | head -2
echo "temp:";        awk '{printf "%.0fC\n",$1/1000}' /sys/class/thermal/thermal_zone0/temp 2>/dev/null
echo "disk:";        df -h /data 2>/dev/null | tail -1
echo "top procs:";   ps -eo pcpu,comm --sort=-pcpu | head -6
EOF
```
Judge memory by **`available`**, not `free` — UniFi gateways always run RAM near full (the `earlyoom` daemon manages it). Temp ~50-55°C and load 2-3 are normal on a busy UDM Pro.

## Clients / Network

Active clients (IP, hostname, MAC), deduped, sorted by IP:
```bash
ssh udm "mca-dump | jq -r '[.. | objects | select(.hostname? and .ip?) | {hostname,ip,mac}] | unique_by(.mac) | sort_by(.ip)[] | \"\(.ip)\t\(.hostname)\t\(.mac)\"'"
```
Count: end the filter with `| unique_by(.mac) | length`.

## WAN / Internet

Current public IP + lease remaining (substitute the discovered WAN iface for `eth8`):
```bash
ssh udm "ip -4 -o addr show eth8"
```
`valid_lft` is DHCP time **remaining**, not how long the IP has been held — ISPs renew the same IP repeatedly.

Latest speed test (down/up in bps, latency, ISP):
```bash
ssh udm "tail -1 /var/log/ui-speed.log | jq '{down,up,latency,jitter,isp:.ipStats.isp,ip:.ipStats.ip}'"
```

### WAN IP history — "has my public IP changed?"

The device's own DHCP log is authoritative and often goes back **months**:
```bash
ssh udm "zgrep -hoE 'lease of [0-9.]+' /var/log/wan-diag-dhcp.log* | awk '{print \$3}' | sort -u"
```
One IP returned ⇒ it never changed in the retained history. To get the date range it's held:
```bash
ssh udm "zgrep 'lease of' /var/log/wan-diag-dhcp.log* | sort | sed -n '1p;\$p'"
```
For ongoing tracking beyond the log horizon, also maintain a local change-log (`~/.claude/state/<host>-wan-ip.tsv`): append a timestamped row only when the current IP differs from the last recorded.

## Security / IDS / IPS

Recent blocked/flagged threats (JSON alerts from the IDS/IPS engine):
```bash
ssh udm "tail -30 /var/log/ulog/threat.log | sed 's/.*ubnt-idsips-daemon[^ ]* //' | jq -c '.alert | {action,category,signature:.signature}'" 2>/dev/null
```
Summary by category:
```bash
ssh udm "tail -500 /var/log/ulog/threat.log | grep -oE '\"category\":\"[^\"]+\"' | sort | uniq -c | sort -rn"
```
Engine health (not alerts): `/var/log/suricata/suricata.log`. SSH logins/failures: `/var/log/auth.log`. Detailed dashboards live in the UniFi console (Security / Threat Management).

## Reboots & firmware

```bash
ssh udm "tail -8 /var/log/reboot-time.log; echo '---'; ubnt-device-info firmware"
```
`reboot-time.log` records every reboot — type (normal / **upgrade** with the version transition / **improper shutdown**) and duration. Don't trigger updates or reboots without explicit user confirmation.

## Detailed reports

Richer analyses — **top talkers / bandwidth**, **full IDS threat report** (top attackers, most-targeted hosts), **infrastructure inventory** (all APs/switches with model + firmware via the controller's MongoDB), and **VPN / port-forwards / firewall** — are in **reports.md**.

## Logs

Every other log (DNS, kernel, WAN carrier events, packages, per-app UniFi logs, journal units) is cataloged in **logs.md** with paths, contents, and example commands. For "what happened around time X," `journalctl` is the unified view; for history older than the last boot, use the rotated `/var/log/*.log.N[.gz]` files with `zgrep`/`zcat`.

## Common Mistakes / Quirks

- **Memory looks "full" but isn't** — judge by `available`; `earlyoom` keeps it safe.
- **`valid_lft` ≠ IP age** — it's a renewing DHCP lease timer.
- **Main routing table has no default route** — UniFi uses per-WAN policy tables (`table all` reveals the real default + WAN iface).
- **Don't hardcode `eth8`** — discover the WAN interface; it differs across models.
- **Read-only by default** — confirm before any reboot/update/config change/process kill.
- **Key wiped after a firmware update** → re-run `ssh-copy-id` (see Connecting).
