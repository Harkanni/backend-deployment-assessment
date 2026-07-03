#!/bin/bash
set -euo pipefail

# ─────────────────────────────────────────────────────────────────────────────
# backend_setup.sh — Install Docker and Docker Compose
# Runs as EC2 user data on the Backend server (Ubuntu)
# ─────────────────────────────────────────────────────────────────────────────

log()  { echo "[INFO]  $1"; }
ok()   { echo "[OK]    $1"; }

log "Starting backend setup..."

# ─────────────────────────────────────────────────────────────────────────────
# 1. System update
# ─────────────────────────────────────────────────────────────────────────────
log "Updating system packages..."
apt-get update -y
apt-get upgrade -y
ok "System updated."

# ─────────────────────────────────────────────────────────────────────────────
# 2. Install prerequisites
# ─────────────────────────────────────────────────────────────────────────────
log "Installing prerequisites..."
apt-get install -y ca-certificates curl gnupg lsb-release git openssl
ok "Prerequisites installed."

# ─────────────────────────────────────────────────────────────────────────────
# 3. Install Docker
# ─────────────────────────────────────────────────────────────────────────────
log "Installing Docker..."
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
  | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
chmod a+r /etc/apt/keyrings/docker.gpg

echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
  https://download.docker.com/linux/ubuntu \
  $(lsb_release -cs) stable" \
  > /etc/apt/sources.list.d/docker.list

apt-get update -y
apt-get install -y \
  docker-ce \
  docker-ce-cli \
  containerd.io \
  docker-buildx-plugin \
  docker-compose-plugin

systemctl enable docker
systemctl start docker
ok "Docker installed: $(docker --version)"

# ─────────────────────────────────────────────────────────────────────────────
# 4. Add ubuntu user to docker group
# ─────────────────────────────────────────────────────────────────────────────
usermod -aG docker ubuntu
ok "ubuntu user added to docker group."

log "Backend setup complete. Docker and Docker Compose are ready."