# UniFi Dream Machine Pro — Log Catalog

Reference for logs on a UDM Pro (UniFi OS, Debian base). Paths and contents verified on UniFi OS 5.1.x; other UniFi gateways (UDR, UXG, UDM base) are broadly similar but some paths differ. Read logs over SSH (`ssh udm`, see SKILL.md). Most rotate with `.1`, `.2.gz`, etc. — use `zgrep`/`zcat` to include the compressed history.

Quick tips:
- `journalctl` is the unified systemd journal — best for "what happened around time X" across all services. Resets on reboot unless persistent; here it holds ~recent history (last boot).
- Rotated history (`/var/log/*.log.N[.gz]`) often goes back **months** — far longer than the journal. The WAN DHCP log here reaches back ~5 months.
- Many newer logs are **JSON lines** — pipe through `jq` (installed on device).

## Connectivity / WAN / Internet

| Path | Contents | Try |
|---|---|---|
| `/var/log/wan-diag-dhcp.log*` | **WAN IPv4 DHCP** — every `udhcpc` ACK with the leased public IP, gateway, lease time. The authoritative record of your public IP over time. | `zgrep "lease of" /var/log/wan-diag-dhcp.log*` |
| `/var/log/wan-diag-dhcpv6.log*` | WAN IPv6 / DHCPv6 (`odhcp6c`) prefix delegation events. | `tail /var/log/wan-diag-dhcpv6.log` |
| `/var/log/wan-diag-ipv6-intf-events.log*` | IPv6 interface up/down/address events. | |
| `/var/log/wan-diag-port.log*` | Physical WAN/port **carrier (link) up/down** events from systemd-networkd. Use to spot internet drops / cable issues. | `grep -iE "carrier\|lost\|gained" /var/log/wan-diag-port.log` |
| `/var/log/ui-speed.log` | **Speed-test history** as JSON lines: `down`, `up` (bps), `latency`, `jitter`, plus ISP name and public IP. | `tail /var/log/ui-speed.log \| jq -c '{down,up,latency,jitter}'` |

## Security / IDS / IPS

| Path | Contents | Try |
|---|---|---|
| `/var/log/ulog/threat.log*` | **IDS/IPS threat alerts** (`ubnt-idsips-daemon`), JSON per line: `action` (e.g. blocked), `category`, signature, src/dest. The real threat feed. | `tail /var/log/ulog/threat.log \| sed 's/.*ubnt-idsips-daemon[^ ]* //' \| jq -c '.alert\|{action,category,signature}'` |
| `/var/log/suricata/suricata.log` | Suricata **engine** log (startup, rule loading, warnings/errors) — NOT the alerts; for alerts use threat.log. | `grep -iE "error\|warn" /var/log/suricata/suricata.log` |
| `/var/log/auth.log*` | **Authentication** — SSH logins/failures, sudo. Security-relevant; large/noisy. | `grep -iE "accepted\|failed\|sshd" /var/log/auth.log \| tail` |

## DNS

| Path | Contents |
|---|---|
| `/var/log/coredns/coredns.log` | CoreDNS query log (large — 14 MB; every DNS lookup). |
| `/var/log/coredns/corednssc.log` | CoreDNS secondary/service-control log. |
| `/var/log/dns-cache-db.log` | DNS cache database state (JSON). |
| journal unit `dnsmasq` / `dnsmasq-dhcp` | LAN DHCP leases & DNS via dnsmasq — busiest units. `journalctl -u … ` or grep messages. |

## System / Boot / Kernel

| Path | Contents |
|---|---|
| `/var/log/messages*` | General syslog — services, mDNS, DPI, config changes. First stop for "what's the device doing." |
| `/var/log/daemon.log*` | Daemon/service messages (overlaps messages). |
| `/var/log/kern.log*` | Kernel ring buffer — link up/down, hardware, OOM. |
| `/var/log/dmesg_boot.log` | Kernel boot messages captured at startup. |
| `/var/log/network-init.log` | Boot-time network interface initialization. |
| `/var/log/reboot-time.log` | **Reboot/upgrade history** — every reboot with type (normal / upgrade / improper shutdown), firmware version transition, and how long it took. Great for "when did it last reboot/update." |
| `/var/log/cron.log*` | Scheduled job runs. |
| `/var/log/bash_history.log` | Logged shell history. |

## Updates / Packages / Firmware

| Path | Contents |
|---|---|
| `/var/log/updater.log` | Firmware updater activity & results. |
| `/var/log/unifi_package.log`, `/var/log/unifi_package-identity-update/*` | UniFi package/identity update process (`all.log`, `warning.log`, `std.err.log`). |
| `/var/log/dpkg.log`, `/var/log/apt/history.log`, `/var/log/apt/term.log` | Debian package install/upgrade history. |
| `/var/log/ubnt_report.log`, `/var/log/analytic_report.log` | Ubiquiti internal telemetry/analytics reports (JSON). Rarely user-relevant. |

## UniFi App / Service Internals

| Path | Contents |
|---|---|
| `/data/unifi-core/logs/*` | Per-app logs for the UniFi Core stack: `app.log`, `apps.log`, `auth.log`, `backup.*.log`, `cloud.access.log`, etc. (~99 MB dir). |
| `/var/log/rabbitmq/*` | RabbitMQ message broker (inter-service). Look here only for service-comms issues. |
| `/var/log/postgresql/postgresql-14-protect.log` | Postgres for UniFi Protect (if cameras in use). |
| `/var/log/nginx/error.log` | Web UI / reverse proxy errors. |
| `/var/log/ubios-udapi-server-{zebra,ospfd,redirector}.log` | Routing daemons (FRR zebra/ospfd) — only relevant with dynamic routing. |
| `/var/log/ulcmd.log`, `/var/log/ulog/` | UniFi command/util logging. |

## Notable journal units (by volume)

From `journalctl | grep -oE 'host <unit>\['` — the chattiest services, useful to know what's normal:
`dnsmasq-dhcp`, `dnsmasq` (LAN DHCP/DNS), `ubios-udapi-server` (core config/device API), `earlyoom` (out-of-memory killer — fires because RAM runs tight), `ubntmdnsd` (mDNS/Bonjour relay), `dpi-flow-stats` (deep packet inspection), `ubnt_ai_daemon`, `minissdpd` (UPnP), `odhcp6c` (IPv6 WAN), `charon` (IPsec VPN), `ubnt-idsips-daemon` (IDS/IPS).
