#!/bin/bash
set -euo pipefail

# ─────────────────────────────────────────────────────────────────────────────
# backend_setup.sh — Install Docker and Docker Compose
# Runs as EC2 user data on the Backend server (Amazon Linux 2)
# ─────────────────────────────────────────────────────────────────────────────

log()  { echo "[INFO]  $1"; }
ok()   { echo "[OK]    $1"; }
warn() { echo "[WARN]  $1"; }

log "Starting backend setup..."

# ─────────────────────────────────────────────────────────────────────────────
# 1. System update
# ─────────────────────────────────────────────────────────────────────────────
log "Updating system packages..."
yum update -y
ok "System updated."

# ─────────────────────────────────────────────────────────────────────────────
# 2. Install Docker
# ─────────────────────────────────────────────────────────────────────────────
if command -v docker &>/dev/null; then
  ok "Docker already installed: $(docker --version)"
else
  log "Installing Docker..."
  amazon-linux-extras install docker -y
  systemctl enable docker
  systemctl start docker
  ok "Docker installed: $(docker --version)"
fi

# ─────────────────────────────────────────────────────────────────────────────
# 3. Install Docker Compose plugin
# ─────────────────────────────────────────────────────────────────────────────
if docker compose version &>/dev/null; then
  ok "Docker Compose already available: $(docker compose version)"
else
  log "Installing Docker Compose plugin..."
  DOCKER_COMPOSE_VERSION="v2.27.1"
  mkdir -p /usr/local/lib/docker/cli-plugins
  curl -SL "https://github.com/docker/compose/releases/download/${DOCKER_COMPOSE_VERSION}/docker-compose-linux-x86_64" \
    -o /usr/local/lib/docker/cli-plugins/docker-compose
  chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
  ok "Docker Compose installed: $(docker compose version)"
fi

# ─────────────────────────────────────────────────────────────────────────────
# 4. Add ec2-user to docker group
# ─────────────────────────────────────────────────────────────────────────────
if ! id -nG ec2-user | grep -qw docker; then
  usermod -aG docker ec2-user
  ok "ec2-user added to docker group."
else
  ok "ec2-user already in docker group."
fi

# ─────────────────────────────────────────────────────────────────────────────
# 5. Install Git and OpenSSL
# ─────────────────────────────────────────────────────────────────────────────
log "Installing git and openssl..."
yum install -y git openssl
ok "git and openssl installed."

log "Backend setup complete. Docker and Docker Compose are ready."
