#!/usr/bin/env bash
# ──────────────────────────────────────────────────────────────────────────────
# OpenClaw — Beelink / Home Server Quick Setup
#
# One-command setup for running OpenClaw on a Beelink mini PC (or any
# always-on Linux box). Installs Docker if needed, builds the image, runs
# onboarding, and installs a systemd service so OpenClaw starts on boot.
#
# Usage:
#   ./beelink-setup.sh              # interactive setup
#   ./beelink-setup.sh --no-browser # skip Chromium install (saves ~300MB)
#   ./beelink-setup.sh --with-browser # bake Chromium into the image
#
# After setup, OpenClaw is accessible from any device on your LAN at:
#   http://<beelink-ip>:18789
# ──────────────────────────────────────────────────────────────────────────────
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_BROWSER=""
SKIP_DOCKER_INSTALL=""

for arg in "$@"; do
  case "$arg" in
    --with-browser) INSTALL_BROWSER=1 ;;
    --no-browser) INSTALL_BROWSER="" ;;
    --skip-docker-install) SKIP_DOCKER_INSTALL=1 ;;
    --help|-h)
      echo "Usage: $0 [--with-browser] [--no-browser] [--skip-docker-install]"
      echo ""
      echo "Options:"
      echo "  --with-browser        Bake Chromium into the Docker image (~300MB extra)"
      echo "  --no-browser          Skip Chromium (default, saves space)"
      echo "  --skip-docker-install Skip Docker installation check"
      echo ""
      echo "Environment variables:"
      echo "  OPENCLAW_GATEWAY_PORT    Gateway port (default: 18789)"
      echo "  OPENCLAW_BRIDGE_PORT     Bridge port (default: 18790)"
      echo "  OPENCLAW_CONFIG_DIR      Config directory (default: ~/.openclaw)"
      echo "  OPENCLAW_WORKSPACE_DIR   Workspace directory (default: ~/.openclaw/workspace)"
      exit 0
      ;;
  esac
done

# ── Colors ──────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

info()  { echo -e "${CYAN}[openclaw]${NC} $*"; }
ok()    { echo -e "${GREEN}[  ok  ]${NC} $*"; }
warn()  { echo -e "${YELLOW}[ warn ]${NC} $*"; }
err()   { echo -e "${RED}[error ]${NC} $*" >&2; }

# ── Step 1: Check / install Docker ─────────────────────────────────────────
install_docker() {
  if command -v docker >/dev/null 2>&1; then
    ok "Docker is already installed: $(docker --version)"
  elif [[ -n "$SKIP_DOCKER_INSTALL" ]]; then
    err "Docker not found and --skip-docker-install was set."
    exit 1
  else
    info "Docker not found. Installing Docker Engine..."
    if [[ -f /etc/os-release ]]; then
      . /etc/os-release
      case "$ID" in
        ubuntu|debian)
          sudo apt-get update -qq
          sudo apt-get install -y -qq ca-certificates curl gnupg
          sudo install -m 0755 -d /etc/apt/keyrings
          curl -fsSL "https://download.docker.com/linux/$ID/gpg" | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
          sudo chmod a+r /etc/apt/keyrings/docker.gpg
          echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/$ID $(lsb_release -cs) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
          sudo apt-get update -qq
          sudo apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-compose-plugin
          ;;
        *)
          info "Attempting Docker install via convenience script..."
          curl -fsSL https://get.docker.com | sudo sh
          ;;
      esac
    else
      info "Attempting Docker install via convenience script..."
      curl -fsSL https://get.docker.com | sudo sh
    fi

    # Add current user to docker group (avoids needing sudo for docker commands)
    if ! groups "$USER" | grep -q docker; then
      sudo usermod -aG docker "$USER"
      warn "Added $USER to docker group. You may need to log out and back in."
      warn "Continuing with sudo for now..."
    fi

    sudo systemctl enable docker
    sudo systemctl start docker
    ok "Docker installed: $(docker --version)"
  fi

  # Verify Docker Compose v2
  if ! docker compose version >/dev/null 2>&1; then
    err "Docker Compose v2 not available. Install it: https://docs.docker.com/compose/install/"
    exit 1
  fi
  ok "Docker Compose: $(docker compose version --short)"
}

install_docker

# ── Step 2: Set up directories and config ──────────────────────────────────
export OPENCLAW_CONFIG_DIR="${OPENCLAW_CONFIG_DIR:-$HOME/.openclaw}"
export OPENCLAW_WORKSPACE_DIR="${OPENCLAW_WORKSPACE_DIR:-$HOME/.openclaw/workspace}"
export OPENCLAW_GATEWAY_PORT="${OPENCLAW_GATEWAY_PORT:-18789}"
export OPENCLAW_BRIDGE_PORT="${OPENCLAW_BRIDGE_PORT:-18790}"
export OPENCLAW_GATEWAY_BIND="${OPENCLAW_GATEWAY_BIND:-lan}"
export OPENCLAW_IMAGE="${OPENCLAW_IMAGE:-openclaw:local}"
export OPENCLAW_HOME_VOLUME="${OPENCLAW_HOME_VOLUME:-openclaw_home}"

mkdir -p "$OPENCLAW_CONFIG_DIR"
mkdir -p "$OPENCLAW_WORKSPACE_DIR"

info "Config dir:    $OPENCLAW_CONFIG_DIR"
info "Workspace dir: $OPENCLAW_WORKSPACE_DIR"

# ── Step 3: Generate gateway token ─────────────────────────────────────────
if [[ -z "${OPENCLAW_GATEWAY_TOKEN:-}" ]]; then
  if command -v openssl >/dev/null 2>&1; then
    OPENCLAW_GATEWAY_TOKEN="$(openssl rand -hex 32)"
  else
    OPENCLAW_GATEWAY_TOKEN="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
  fi
fi
export OPENCLAW_GATEWAY_TOKEN

# ── Step 4: Build Docker image ─────────────────────────────────────────────
info "Building OpenClaw Docker image (this may take a few minutes on first run)..."
BUILD_ARGS=()
if [[ -n "$INSTALL_BROWSER" ]]; then
  BUILD_ARGS+=(--build-arg "OPENCLAW_INSTALL_BROWSER=1")
  info "Including Chromium for browser automation"
fi

docker build \
  "${BUILD_ARGS[@]}" \
  -t "$OPENCLAW_IMAGE" \
  -f "$ROOT_DIR/Dockerfile" \
  "$ROOT_DIR"

ok "Docker image built: $OPENCLAW_IMAGE"

# ── Step 5: Run onboarding ─────────────────────────────────────────────────
info "Running onboarding wizard..."
echo ""
echo "  When prompted:"
echo "    Gateway bind: lan"
echo "    Gateway auth: token"
echo "    Gateway token: $OPENCLAW_GATEWAY_TOKEN"
echo "    Tailscale exposure: Off"
echo "    Install Gateway daemon: No (systemd service will be set up next)"
echo ""

docker compose -f "$ROOT_DIR/docker-compose.yml" run --rm \
  -e HOME=/home/node \
  -e OPENCLAW_GATEWAY_TOKEN="$OPENCLAW_GATEWAY_TOKEN" \
  openclaw-cli onboard --no-install-daemon

ok "Onboarding complete"

# ── Step 6: Write .env file ────────────────────────────────────────────────
ENV_FILE="$ROOT_DIR/.env"
cat > "$ENV_FILE" <<EOF
# OpenClaw Beelink Setup — generated $(date -Iseconds)
OPENCLAW_CONFIG_DIR=$OPENCLAW_CONFIG_DIR
OPENCLAW_WORKSPACE_DIR=$OPENCLAW_WORKSPACE_DIR
OPENCLAW_GATEWAY_PORT=$OPENCLAW_GATEWAY_PORT
OPENCLAW_BRIDGE_PORT=$OPENCLAW_BRIDGE_PORT
OPENCLAW_GATEWAY_BIND=$OPENCLAW_GATEWAY_BIND
OPENCLAW_GATEWAY_TOKEN=$OPENCLAW_GATEWAY_TOKEN
OPENCLAW_IMAGE=$OPENCLAW_IMAGE
OPENCLAW_HOME_VOLUME=$OPENCLAW_HOME_VOLUME
EOF

ok "Environment written to $ENV_FILE"

# ── Step 7: Install systemd service ────────────────────────────────────────
install_systemd_service() {
  local service_name="openclaw"
  local service_file="/etc/systemd/system/${service_name}.service"
  local compose_dir="$ROOT_DIR"

  info "Installing systemd service for auto-start on boot..."

  sudo tee "$service_file" > /dev/null <<UNIT
[Unit]
Description=OpenClaw Personal AI Assistant
Documentation=https://docs.openclaw.ai
After=network-online.target docker.service
Wants=network-online.target
Requires=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=${compose_dir}
EnvironmentFile=${ENV_FILE}
ExecStart=/usr/bin/docker compose -f ${compose_dir}/docker-compose.yml up -d openclaw-gateway
ExecStop=/usr/bin/docker compose -f ${compose_dir}/docker-compose.yml down
ExecReload=/usr/bin/docker compose -f ${compose_dir}/docker-compose.yml restart openclaw-gateway
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIT

  sudo systemctl daemon-reload
  sudo systemctl enable "$service_name"
  sudo systemctl start "$service_name"

  ok "Systemd service installed and enabled: $service_name"
  info "  sudo systemctl status openclaw    # check status"
  info "  sudo systemctl restart openclaw   # restart"
  info "  sudo journalctl -u openclaw -f    # view logs"
}

# Ask before installing systemd service
echo ""
read -r -p "Install systemd service to auto-start OpenClaw on boot? [Y/n] " INSTALL_SYSTEMD
INSTALL_SYSTEMD="${INSTALL_SYSTEMD:-Y}"
if [[ "$INSTALL_SYSTEMD" =~ ^[Yy]$ ]]; then
  install_systemd_service
else
  info "Skipping systemd service. Start manually with:"
  info "  cd $ROOT_DIR && docker compose up -d openclaw-gateway"
fi

# ── Step 8: Print summary ─────────────────────────────────────────────────
LOCAL_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || echo "your-beelink-ip")

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo -e "  ${GREEN}OpenClaw is running!${NC}"
echo ""
echo "  Control UI:  http://${LOCAL_IP}:${OPENCLAW_GATEWAY_PORT}/"
echo "  Gateway:     ws://${LOCAL_IP}:${OPENCLAW_GATEWAY_PORT}"
echo "  Token:       ${OPENCLAW_GATEWAY_TOKEN}"
echo ""
echo "  Config:      ${OPENCLAW_CONFIG_DIR}"
echo "  Workspace:   ${OPENCLAW_WORKSPACE_DIR}"
echo ""
echo "  Quick commands:"
echo "    docker compose logs -f openclaw-gateway          # live logs"
echo "    docker compose exec openclaw-gateway \\"
echo "      node dist/index.js health --token \"\$OPENCLAW_GATEWAY_TOKEN\"  # health check"
echo ""
echo "  Channel setup:"
echo "    docker compose run --rm openclaw-cli channels login                     # WhatsApp (QR)"
echo "    docker compose run --rm openclaw-cli channels add --channel telegram --token <token>"
echo "    docker compose run --rm openclaw-cli channels add --channel discord --token <token>"
echo ""
echo "  Docs: https://docs.openclaw.ai/install/docker"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
