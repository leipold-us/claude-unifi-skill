# UniFi Gateway skill for Claude Code

A [Claude Code](https://claude.com/claude-code) skill that lets you ask Claude to check on your **UniFi gateway** — Dream Machine Pro (UDM Pro), UDM, UDR, UXG, or similar — over SSH. Ask things like *"how's the gateway?"*, *"who are my top bandwidth users?"*, *"has my public IP changed?"*, *"any threats blocked today?"*, or *"list my access points and their firmware."*

Everything is **read-only by default** — the skill never reboots, updates, or changes config without you explicitly confirming.

## What it covers

- **Connecting** — first-time SSH key setup so Claude can reach the gateway passwordless
- **Health** — CPU/load, memory, temperature, disk, top processes
- **Clients** — connected devices (IP / hostname / MAC)
- **WAN / internet** — public IP, speed-test history, and **how long your IP has held** (from the device's own DHCP log, often months)
- **Security** — IDS/IPS threats: top attackers, most-targeted hosts, categories
- **Infrastructure** — every adopted AP and switch with model + firmware (via the controller's MongoDB)
- **VPN / port forwards / firewall** — WireGuard/IPsec tunnels, NAT forwards with labels, firewall summary
- **Logs** — a full catalog of every log on the device and how to read it

## Requirements

- Claude Code installed
- A UniFi gateway you administer, with **SSH enabled** (UniFi console → *Settings → System → Console/Advanced → SSH*)
- `ssh` / `ssh-keygen` / `ssh-copy-id` on your machine

The gateway already ships with `jq`, `mca-dump`, and `mongo`, which the skill's commands use.

## Install

```bash
git clone https://github.com/leipold-us/claude-unifi-skill.git
cd claude-unifi-skill
./install.sh
```

`install.sh` copies the `unifi/` skill into `~/.claude/skills/unifi/`. Restart Claude Code (or start a new session) and the skill is discoverable.

## First-time connection

The skill's `SKILL.md` walks Claude (and you) through it, but in short:

1. Enable SSH + set a password in the UniFi console.
2. Generate a key: `ssh-keygen -t ed25519 -f ~/.ssh/udm-pro -N "" -C "claude-$(hostname -s)"`
3. Install it (prompts for the SSH password once): `ssh-copy-id -i ~/.ssh/udm-pro.pub root@<GATEWAY_IP>`
4. Add an SSH alias named `udm` (snippet in `SKILL.md`).
5. Verify: `ssh udm 'uname -a'`

> **Note:** the key is stored in `/root/.ssh/authorized_keys` on the gateway, which a firmware update or full reboot can wipe. If passwordless access stops working, just re-run step 3.

## Portability

Written and verified against a **Dream Machine Pro on UniFi OS 5.1.x**. Other UniFi gateways are similar; the skill **discovers** model, firmware, WAN interface, and LAN bridges at runtime rather than hardcoding them, so it adapts. A few paths may still differ on older/newer firmware — PRs welcome.

## Safety

Read-only by design. Any command that would reboot, update firmware, change configuration, or kill a process requires your explicit confirmation. The skill contains no credentials and no network-specific data — it discovers everything live from your own gateway.

## License

MIT — see [LICENSE](LICENSE).
