---
summary: "Run OpenClaw on a Beelink mini PC or any always-on Linux box"
read_when:
  - You want to run OpenClaw as a home server
  - You are setting up a Beelink PC
  - You want a single-command Docker setup with auto-start on boot
title: "Beelink / Home Server"
---

# Beelink / Home Server Setup

Run OpenClaw on a Beelink mini PC (or any always-on Linux box) as a persistent, LAN-accessible personal AI assistant. Uses Docker with a systemd service so OpenClaw starts automatically on boot.

## Requirements

- A Beelink PC (or any x86_64/arm64 Linux machine) with 4GB+ RAM
- Ubuntu, Debian, or any Linux distro (the script installs Docker if needed)
- Internet connection for initial setup

## Quick Start

```bash
git clone https://github.com/openclaw/openclaw.git
cd openclaw
./beelink-setup.sh
```

That's it. The script will:

1. Install Docker Engine + Compose if not already present
2. Build the OpenClaw Docker image
3. Run the interactive onboarding wizard
4. Generate a secure gateway token
5. Persist data with a Docker volume
6. Optionally install a systemd service for auto-start on boot

After setup, access the Control UI from any device on your network:

```
http://<beelink-ip>:18789/
```

## Options

```bash
./beelink-setup.sh --with-browser   # bake Chromium into the image (~300MB extra)
./beelink-setup.sh --no-browser     # skip Chromium (default, saves space)
./beelink-setup.sh --help           # show all options
```

### Environment variables

| Variable | Default | Description |
|----------|---------|-------------|
| `OPENCLAW_GATEWAY_PORT` | `18789` | Gateway HTTP/WS port |
| `OPENCLAW_BRIDGE_PORT` | `18790` | Bridge port |
| `OPENCLAW_CONFIG_DIR` | `~/.openclaw` | Config directory on host |
| `OPENCLAW_WORKSPACE_DIR` | `~/.openclaw/workspace` | Workspace directory on host |
| `OPENCLAW_GATEWAY_TOKEN` | (auto-generated) | Gateway auth token |

## Managing the service

```bash
sudo systemctl status openclaw      # check status
sudo systemctl restart openclaw     # restart gateway
sudo systemctl stop openclaw        # stop gateway
sudo journalctl -u openclaw -f      # live logs
```

## Channel setup (after install)

```bash
cd /path/to/openclaw

# WhatsApp (scan QR code)
docker compose run --rm openclaw-cli channels login

# Telegram
docker compose run --rm openclaw-cli channels add --channel telegram --token "<bot-token>"

# Discord
docker compose run --rm openclaw-cli channels add --channel discord --token "<bot-token>"
```

## Health check

```bash
docker compose exec openclaw-gateway \
  node dist/index.js health --token "$OPENCLAW_GATEWAY_TOKEN"
```

## Updating

Pull the latest code and re-run:

```bash
cd /path/to/openclaw
git pull
./beelink-setup.sh
sudo systemctl restart openclaw
```

## Troubleshooting

### Permission errors

The container runs as `node` (uid 1000). Fix host directory ownership:

```bash
sudo chown -R 1000:1000 ~/.openclaw
```

### Docker group

If Docker commands require `sudo`, add your user to the docker group:

```bash
sudo usermod -aG docker $USER
# Log out and back in for this to take effect
```

### Firewall

If the Control UI isn't reachable from other devices, open the gateway port:

```bash
sudo ufw allow 18789/tcp   # Ubuntu/Debian with ufw
```

## Why a Beelink?

Beelink mini PCs are compact, quiet, low-power (~15W idle), and powerful enough to run OpenClaw 24/7. They're ideal as a home server: plug it in, run the setup, and forget about it. The assistant is always available on your LAN via WhatsApp, Telegram, Discord, or the web UI.

See also: [Docker setup](/install/docker), [Hetzner VPS](/install/hetzner)
