#!/bin/bash
set -euo pipefail

# ─────────────────────────────────────────────────────────────────────────────
# much-to-do — MongoDB Setup Script
# Generates mongodb.key and starts MongoDB + full stack via Docker Compose
# Run this after backend_setup.sh
# Target: Ubuntu 20.04 / 22.04 / 24.04
# ─────────────────────────────────────────────────────────────────────────────

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

log()   { echo -e "${CYAN}[INFO]${NC}  $1"; }
ok()    { echo -e "${GREEN}[OK]${NC}    $1"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }

# ─── Must run as root ─────────────────────────────────────────────────────────
if [[ $EUID -ne 0 ]]; then
  error "Run this script as root: sudo bash mongodb_setup.sh"
fi

SUDO_USER="${SUDO_USER:-ubuntu}"
USER_HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6)
REPO_ROOT="${REPO_ROOT:-$USER_HOME/much-to-do}"
PROJECT_DIR="$REPO_ROOT/Server/MuchToDo"

# ─── Verify backend_setup.sh has been run ────────────────────────────────────
[ -d "$PROJECT_DIR" ]        || error "Project directory not found at $PROJECT_DIR. Run backend_setup.sh first."
[ -f "$PROJECT_DIR/Dockerfile" ]        || error "Dockerfile not found. Run backend_setup.sh first."
[ -f "$PROJECT_DIR/docker-compose.yml" ] || error "docker-compose.yml not found. Run backend_setup.sh first."
command -v docker &>/dev/null           || error "Docker not found. Run backend_setup.sh first."

cd "$PROJECT_DIR"

# ─────────────────────────────────────────────────────────────────────────────
# 1. Generate mongodb.key if missing
# ─────────────────────────────────────────────────────────────────────────────
if [ ! -f "mongodb.key" ]; then
  log "Generating mongodb.key..."
  openssl rand -base64 756 > mongodb.key
  chmod 400 mongodb.key
  chown "$SUDO_USER":"$SUDO_USER" mongodb.key
  ok "mongodb.key generated."
else
  ok "mongodb.key already exists — leaving it untouched."
fi

# ─────────────────────────────────────────────────────────────────────────────
# 2. Verify .env exists
# ─────────────────────────────────────────────────────────────────────────────
if [ ! -f ".env" ]; then
  error ".env file not found. Run backend_setup.sh first, then populate .env before continuing."
fi

# Warn if JWT secret is still the default placeholder
if grep -q "your-super-secret-key-that-is-long-and-random" .env; then
  warn "JWT_SECRET_KEY is still set to the default placeholder. Update .env before going to production."
fi

ok ".env found."

# ─────────────────────────────────────────────────────────────────────────────
# 3. Pull latest images
# ─────────────────────────────────────────────────────────────────────────────
log "Pulling latest Docker images..."
sudo -u "$SUDO_USER" docker compose pull --ignore-buildable
ok "Images pulled."

# ─────────────────────────────────────────────────────────────────────────────
# 4. Build and start all containers
# ─────────────────────────────────────────────────────────────────────────────
log "Building and starting containers..."
sudo -u "$SUDO_USER" docker compose up --build -d
ok "Containers started."

# ─────────────────────────────────────────────────────────────────────────────
# 5. Wait for MongoDB to be healthy
# ─────────────────────────────────────────────────────────────────────────────
log "Waiting for MongoDB to be healthy..."
RETRIES=30
COUNT=0
until sudo -u "$SUDO_USER" docker inspect --format='{{.State.Health.Status}}' mongodb 2>/dev/null | grep -q "healthy"; do
  COUNT=$((COUNT + 1))
  if [ "$COUNT" -ge "$RETRIES" ]; then
    error "MongoDB did not become healthy in time. Check logs: docker logs mongodb"
  fi
  echo -n "."
  sleep 5
done
echo ""
ok "MongoDB is healthy."

# ─────────────────────────────────────────────────────────────────────────────
# 6. Show running containers
# ─────────────────────────────────────────────────────────────────────────────
echo ""
log "Running containers:"
sudo -u "$SUDO_USER" docker compose ps

# ─────────────────────────────────────────────────────────────────────────────
# Done
# ─────────────────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${GREEN}  MongoDB setup complete — stack is running!${NC}"
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
echo -e "  API          : ${CYAN}http://<your-server-ip>:8080${NC}"
echo -e "  Mongo Express: ${CYAN}http://<your-server-ip>:8081${NC}"
echo -e "  Redis Cmdr   : ${CYAN}http://<your-server-ip>:8082${NC}"
echo ""
echo -e "  Useful commands:"
echo -e "    ${CYAN}docker compose logs -f api${NC}      — tail API logs"
echo -e "    ${CYAN}docker compose logs -f mongodb${NC}  — tail MongoDB logs"
echo -e "    ${CYAN}docker compose down${NC}             — stop all containers"
echo -e "    ${CYAN}docker compose up -d${NC}            — start without rebuilding"
echo ""