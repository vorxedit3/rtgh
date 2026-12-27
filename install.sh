#!/usr/bin/env bash
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$APP_DIR"

info()  { printf '\033[1;34m[info]\033[0m %s\n' "$*"; }
ok()    { printf '\033[1;32m[ok]\033[0m %s\n' "$*"; }
warn()  { printf '\033[1;33m[warn]\033[0m %s\n' "$*"; }
fail()  { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; exit 1; }

if [[ "${EUID}" -ne 0 ]]; then
  fail "Run this installer as root: sudo bash install.sh"
fi

for file in app.py Dockerfile docker-compose.yml requirements.txt; do
  [[ -f "$file" ]] || fail "Missing $file. Upload the full project to this directory first."
done

if ! command -v curl >/dev/null 2>&1 || ! command -v openssl >/dev/null 2>&1; then
  info "Installing basic dependencies..."
  if command -v apt-get >/dev/null 2>&1; then
    apt-get update -y
    DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl openssl
  else
    fail "Install curl and openssl manually, then rerun this script."
  fi
fi

if ! command -v docker >/dev/null 2>&1; then
  info "Installing Docker..."
  curl -fsSL https://get.docker.com | sh
  systemctl enable --now docker
else
  ok "Docker is already installed."
fi

if docker compose version >/dev/null 2>&1; then
  COMPOSE="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
  COMPOSE="docker-compose"
else
  fail "Docker Compose is not available. Install the Docker Compose plugin and rerun."
fi

if [[ ! -f .env ]]; then
  info "No .env file found. Let's create one."

  read -r -p "Discord Application ID: " DISCORD_CLIENT_ID
  [[ -n "$DISCORD_CLIENT_ID" ]] || fail "Application ID cannot be empty."

  read -r -s -p "Discord Client Secret: " DISCORD_CLIENT_SECRET
  printf '\n'
  [[ -n "$DISCORD_CLIENT_SECRET" ]] || fail "Client Secret cannot be empty."

  read -r -p "Public callback URL (https://your-domain.com/callback): " DISCORD_REDIRECT_URI
  [[ "$DISCORD_REDIRECT_URI" == https://*/callback ]] || fail "Callback URL must start with https:// and end with /callback."

  read -r -p "Bot permissions integer [2048]: " BOT_PERMISSIONS
  BOT_PERMISSIONS="${BOT_PERMISSIONS:-2048}"
  [[ "$BOT_PERMISSIONS" =~ ^[0-9]+$ ]] || fail "Permissions must be a number."

  FLASK_SECRET_KEY="$(openssl rand -hex 32)"

  umask 077
  cat > .env <<EOF
DISCORD_CLIENT_ID=$DISCORD_CLIENT_ID
DISCORD_CLIENT_SECRET=$DISCORD_CLIENT_SECRET
DISCORD_REDIRECT_URI=$DISCORD_REDIRECT_URI
FLASK_SECRET_KEY=$FLASK_SECRET_KEY
BOT_PERMISSIONS=$BOT_PERMISSIONS
DATABASE_PATH=/data/installs.db
COOKIE_SECURE=true
PORT=8000
EOF
  chmod 600 .env
  ok "Created .env with secure permissions."
else
  ok "Using existing .env file."
fi

info "Building and starting the container..."
$COMPOSE up -d --build

info "Waiting for the web app to become healthy..."
for _ in $(seq 1 30); do
  if curl -fsS http://127.0.0.1:8000/healthz >/dev/null 2>&1; then
    ok "The web app is running."
    printf '\nLocal URL: http://127.0.0.1:8000\n'
    printf 'Public callback URL: %s\n' "$(grep '^DISCORD_REDIRECT_URI=' .env | cut -d= -f2-)"
    printf '\nNext step: configure your domain and HTTPS reverse proxy, then open the public URL.\n'
    exit 0
  fi
  sleep 2
done

warn "The container started but the health check did not pass in time."
printf 'Run this to inspect the logs:\n  %s logs -f web\n' "$COMPOSE"
exit 1
