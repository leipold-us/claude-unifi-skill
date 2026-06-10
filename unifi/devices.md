# Managing & Diagnosing Adopted Devices (switches / APs)

A UniFi gateway (UDM Pro etc.) is one device; your **switches and access points are separate adopted devices** with their own SSH. Accessing and diagnosing them differs from the gateway — this file covers that. Verified against UniFi switches/APs adopted to a UDM Pro.

## Access — the right way (key push to all devices)

Don't `ssh-copy-id` to each device. Instead, in the UniFi console:

**Settings → System → Advanced → Device Authentication**
- Set a **username** and password (this pair is pushed to every adopted device).
- Add one or more **SSH public keys** (a *Name* field + the *Key* field — paste the one-line `ssh-ed25519 AAAA… comment`).

After a short wait the controller pushes the key to **`/etc/dropbear/authorized_keys`** on every adopted switch/AP. Then pubkey auth works to all of them, and **it survives device reboots**.

Key facts (each one bit us in testing):
- **Username is the configured one** (often a random default — you can override it, e.g. to `admin`). It is **NOT `root`** — `root` only works on the gateway itself.
- **Device host keys change on every reboot.** A persisted `known_hosts` entry then triggers a MITM warning. Fix: `ssh-keygen -R <device-ip>`, or for managed LAN gear just don't persist them (see the SSH alias block below).
- Devices run **BusyBox `ash`**, not bash — invoke binaries directly (`swctrl …`), no `bash -lc`.
- **Flex switches** listen on port 22 but **don't actually allow SSH** — don't count on CLI access to them.

## Reusable SSH aliases for every device

Generate named aliases (`ssh ap-living-room`, `ssh sw-office`, …) from the controller's own inventory. macOS/bash-3.2-safe; note `ssh -n` so the inner SSH doesn't eat the script's stdin:

```bash
/bin/bash <<'SCRIPT'
INV=$(ssh -n udm "mongo --quiet --port 27117 ace --eval 'db.device.find({},{name:1,type:1,ip:1,model:1,_id:0}).forEach(function(d){print([d.type,(d.name||d.model||\"dev\"),(d.ip||\"\")].join(\"|\"))})'")
slug(){ echo "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+|-+$//g; s/-+/-/g'; }
B="# >>> unifi devices (generated) >>>\n"; seen=" "
while IFS='|' read -r t n ip; do
  [ -z "$ip" ] && continue; [ "$t" = udm ] && continue
  case "$t" in uap) p=ap;; usw) p=sw;; *) p=dev;; esac
  s=$(slug "$n" | sed -E 's/^(ap|switch|sw)-//'); a="$p-$s"
  case "$seen" in *" $a "*) a="$a-${ip##*.}";; esac; seen="$seen$a "
  B="${B}Host $a\n    HostName $ip\n    User admin\n    IdentityFile ~/.ssh/udm-pro\n    IdentitiesOnly yes\n    StrictHostKeyChecking no\n    UserKnownHostsFile /dev/null\n    LogLevel ERROR\n"
done <<< "$INV"
B="${B}# <<< unifi devices (generated) <<<"
sed -i '' '/# >>> unifi devices (generated) >>>/,/# <<< unifi devices (generated) <<</d' ~/.ssh/config 2>/dev/null
printf "\n%b\n" "$B" >> ~/.ssh/config; chmod 600 ~/.ssh/config
grep '^Host ' ~/.ssh/config
SCRIPT
```
Set `User admin` to whatever your Device-Authentication username is. `StrictHostKeyChecking no` + `UserKnownHostsFile /dev/null` makes reboots painless (no stale-host-key warnings) — an acceptable tradeoff for local managed infrastructure, not for untrusted hosts. Re-run anytime to refresh after adopting/renaming devices (it replaces the generated block in place).

## PoE & link diagnostics (why is an AP down?)

On a switch, `swctrl` reports PoE and link per port:
```bash
ssh sw-<name> 'swctrl poe show'    # OpMode, Class, PoEPwr, PwrGood, Power(W), Voltage, Current
ssh sw-<name> 'swctrl port show'   # Link (U/U=up, U/D=down), Rate, RX/TX, state (forwarding/disabled)
```
Reading it for a suspected-dead AP on a known port:

| PoE | Link | Meaning |
|---|---|---|
| `On` / `PwrGood=Good`, ~Class 4, several W | `U/U` forwarding | **Healthy** — powered and passing traffic. If still unreachable by IP, it's mid-boot or changed IP (check by MAC). |
| `On` / `Good`, drawing power | `U/D` (no link) | Powered but no link — AP firmware hung, or cable fault. Power-cycle the port. |
| `Off` / `PwrGood=Bad`, 0 W | `U/D` | No power delivered / nothing plugged / dead port. Check cable, the port's PoE mode, switch power budget. |

## Recovering a down AP — order of operations

1. **Confirm it's really down:** controller `last_seen` (mongo), then ping its IP, then look up its **MAC** in the gateway's neighbor table (`ssh udm "ip neigh show | grep -i <mac>"`) — it may simply have a new IP.
2. **Targeted fix (preferred):** power-cycle just the AP's PoE port. In the console: Device → Ports → that port → **Power Cycle**. Via CLI the syntax is firmware-specific — check `swctrl poe` help before using; it only affects that one port.
3. **Heavier fix:** reboot the whole switch (`ssh sw-<name> reboot`). **Drops every port on that switch** for ~1–2 min — confirm with the user first.
4. **Wait:** the switch returns in ~75s; an **AP takes 2–4 min** more to boot and rejoin (and may pull a pending firmware update on the way up). "Powered + linked but not yet pingable" right after a reboot is normal — give it time before concluding it failed.

## Safety

Rebooting a switch is disruptive (all its ports). Power-cycling a single PoE port is the surgical equivalent for one AP. Either way: **confirm with the user before issuing**, and never reboot the gateway/switches casually. All `swctrl … show` reads are safe and read-only.
