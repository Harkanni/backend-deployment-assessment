#!/bin/bash
set -euo pipefail

# ─────────────────────────────────────────────────────────────────────────────
# much-to-do — Backend Setup Script
# Installs Docker, clones repo, patches config, writes Dockerfile & compose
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
  error "Run this script as root: sudo bash backend_setup.sh"
fi

# ─── Detect Ubuntu ────────────────────────────────────────────────────────────
if [ -f /etc/os-release ]; then
  . /etc/os-release
  [[ "$ID" != "ubuntu" ]] && error "This script targets Ubuntu. Detected: $ID"
  log "Detected Ubuntu $VERSION_ID"
else
  error "Cannot detect OS. Is this Ubuntu?"
fi

SUDO_USER="${SUDO_USER:-ubuntu}"
USER_HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6)

# ─────────────────────────────────────────────────────────────────────────────
# 1. System update
# ─────────────────────────────────────────────────────────────────────────────
log "Updating package index..."
apt-get update -y
ok "Package index updated."

# ─────────────────────────────────────────────────────────────────────────────
# 2. Install prerequisites if missing
# ─────────────────────────────────────────────────────────────────────────────
MISSING_PKGS=()
for pkg in ca-certificates curl gnupg lsb-release git openssl; do
  dpkg -s "$pkg" &>/dev/null || MISSING_PKGS+=("$pkg")
done

if [ ${#MISSING_PKGS[@]} -gt 0 ]; then
  log "Installing missing prerequisites: ${MISSING_PKGS[*]}"
  apt-get install -y "${MISSING_PKGS[@]}"
  ok "Prerequisites installed."
else
  ok "All prerequisites already installed."
fi

# ─────────────────────────────────────────────────────────────────────────────
# 3. Install Docker and Docker Compose plugin
# ─────────────────────────────────────────────────────────────────────────────
if command -v docker &>/dev/null; then
  ok "Docker already installed: $(docker --version)"
else
  log "Docker not found. Installing..."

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
fi

if docker compose version &>/dev/null; then
  ok "Docker Compose already available: $(docker compose version)"
else
  error "Docker Compose plugin missing. Re-run the script or install manually."
fi

if ! id -nG "$SUDO_USER" | grep -qw docker; then
  usermod -aG docker "$SUDO_USER"
  warn "Added $SUDO_USER to docker group. Run 'newgrp docker' after this script."
else
  ok "$SUDO_USER is already in the docker group."
fi

# ─────────────────────────────────────────────────────────────────────────────
# 4. Clone or update the repo
# ─────────────────────────────────────────────────────────────────────────────
REPO_ROOT="${REPO_ROOT:-$USER_HOME/much-to-do}"
REPO_URL="https://github.com/Innocent9712/much-to-do.git"
REPO_BRANCH="feature/backend-only"
PROJECT_DIR="$REPO_ROOT/Server/MuchToDo"

if [ -d "$REPO_ROOT/.git" ]; then
  log "Repo already exists at $REPO_ROOT. Pulling latest changes..."
  sudo -u "$SUDO_USER" git -C "$REPO_ROOT" pull origin "$REPO_BRANCH"
  ok "Repo updated."
else
  log "Cloning repo into $REPO_ROOT..."
  sudo -u "$SUDO_USER" git clone -b "$REPO_BRANCH" "$REPO_URL" "$REPO_ROOT"
  ok "Repo cloned."
fi

cd "$PROJECT_DIR"

# ─────────────────────────────────────────────────────────────────────────────
# 5. Patch internal/config/config.go
#    viper.AutomaticEnv() alone does not populate Unmarshal from env vars —
#    explicit BindEnv calls are required when no .env file is present (Docker)
# ─────────────────────────────────────────────────────────────────────────────
log "Patching internal/config/config.go..."
cat > internal/config/config.go <<'EOF'
package config

import (
	"github.com/spf13/viper"
)

// Config stores all configuration of the application.
type Config struct {
	ServerPort         string `mapstructure:"PORT"`
	MongoURI           string `mapstructure:"MONGO_URI"`
	DBName             string `mapstructure:"DB_NAME"`
	JWTSecretKey       string `mapstructure:"JWT_SECRET_KEY"`
	JWTExpirationHours int    `mapstructure:"JWT_EXPIRATION_HOURS"`
	EnableCache        bool   `mapstructure:"ENABLE_CACHE"`
	RedisAddr          string `mapstructure:"REDIS_ADDR"`
	RedisPassword      string `mapstructure:"REDIS_PASSWORD"`
	LogLevel           string `mapstructure:"LOG_LEVEL"`
	LogFormat          string `mapstructure:"LOG_FORMAT"`
}

// LoadConfig reads configuration from file or environment variables.
func LoadConfig(path string) (config Config, err error) {
	viper.AddConfigPath(path)
	viper.SetConfigName(".env")
	viper.SetConfigType("env")
	viper.AutomaticEnv()

	// Explicitly bind every env var so Unmarshal picks them up
	// even when no .env file is present (e.g. inside Docker)
	_ = viper.BindEnv("PORT")
	_ = viper.BindEnv("MONGO_URI")
	_ = viper.BindEnv("DB_NAME")
	_ = viper.BindEnv("JWT_SECRET_KEY")
	_ = viper.BindEnv("JWT_EXPIRATION_HOURS")
	_ = viper.BindEnv("ENABLE_CACHE")
	_ = viper.BindEnv("REDIS_ADDR")
	_ = viper.BindEnv("REDIS_PASSWORD")
	_ = viper.BindEnv("LOG_LEVEL")
	_ = viper.BindEnv("LOG_FORMAT")

	viper.SetDefault("PORT", "8080")
	viper.SetDefault("ENABLE_CACHE", false)
	viper.SetDefault("JWT_EXPIRATION_HOURS", 72)

	err = viper.ReadInConfig()
	if err != nil {
		if _, ok := err.(viper.ConfigFileNotFoundError); !ok {
			return
		}
	}

	err = viper.Unmarshal(&config)
	return
}
EOF
ok "internal/config/config.go patched."

# ─────────────────────────────────────────────────────────────────────────────
# 6. Write Dockerfile
# ─────────────────────────────────────────────────────────────────────────────
log "Writing Dockerfile..."
cat > Dockerfile <<'EOF'
# ── Build stage ───────────────────────────────────────────────────────────────
FROM golang:1.25-alpine AS builder

WORKDIR /app

# Download dependencies first (cached unless go.mod/go.sum change)
COPY go.mod go.sum ./
RUN go mod download

# Copy source and build
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /app/server ./cmd/api/main.go

# ── Run stage ─────────────────────────────────────────────────────────────────
FROM alpine:3.20

WORKDIR /app

# ca-certificates needed for TLS connections
RUN apk --no-cache add ca-certificates tzdata

COPY --from=builder /app/server .

EXPOSE 8080

CMD ["./server"]
EOF
ok "Dockerfile written."

# ─────────────────────────────────────────────────────────────────────────────
# 7. Write docker-compose.yml
# ─────────────────────────────────────────────────────────────────────────────
log "Writing docker-compose.yml..."
cat > docker-compose.yml <<'EOF'
services:
  mongo-init:
    image: mongo:latest
    container_name: mongo-init
    restart: "no"
    entrypoint: bash -c "cp /secret/mongodb.key /keyfile/mongodb.key && chmod 400 /keyfile/mongodb.key && chown 999:999 /keyfile/mongodb.key"
    volumes:
      - ./mongodb.key:/secret/mongodb.key:ro
      - mongo_keyfile:/keyfile

  mongodb:
    image: mongo:latest
    container_name: mongodb
    restart: unless-stopped
    depends_on:
      mongo-init:
        condition: service_completed_successfully
    ports:
      - "${MONGO_PORT:-27017}:27017"
    environment:
      MONGO_INITDB_ROOT_USERNAME: ${MONGO_INITDB_ROOT_USERNAME:-root}
      MONGO_INITDB_ROOT_PASSWORD: ${MONGO_INITDB_ROOT_PASSWORD:-example}
      MONGO_INITDB_DATABASE: ${DB_NAME:-much_todo_db}
    command:
      [
        "--replSet", "rs0",
        "--bind_ip_all",
        "--keyFile", "/keyfile/mongodb.key",
      ]
    volumes:
      - mongo_data:/data/db
      - mongodb_config:/data/configdb
      - mongo_keyfile:/keyfile:ro
    healthcheck:
      test: echo "try { rs.status() } catch (err) { rs.initiate({_id:'rs0',members:[{_id:0,host:'${MONGO_HOST:-mongodb}:27017'}]}) }" | mongosh --port 27017 -u ${MONGO_INITDB_ROOT_USERNAME:-root} -p ${MONGO_INITDB_ROOT_PASSWORD:-example} --authenticationDatabase admin --quiet
      interval: 10s
      timeout: 10s
      retries: 5
      start_period: 40s
    networks:
      - backend
    extra_hosts:
      - "host.docker.internal:host-gateway"

  mongo-express:
    image: mongo-express:1.0.2
    container_name: mongo-express
    restart: unless-stopped
    depends_on:
      - mongodb
    ports:
      - "8081:8081"
    environment:
      ME_CONFIG_MONGODB_URL: mongodb://${MONGO_INITDB_ROOT_USERNAME:-root}:${MONGO_INITDB_ROOT_PASSWORD:-example}@mongodb:27017/?authSource=admin&replicaSet=rs0&directConnection=true
      ME_CONFIG_BASICAUTH_USERNAME: ${ME_CONFIG_BASICAUTH_USERNAME:-admin}
      ME_CONFIG_BASICAUTH_PASSWORD: ${ME_CONFIG_BASICAUTH_PASSWORD:-admin123}
    networks:
      - backend

  redis:
    image: redis:7.2
    container_name: redis
    restart: unless-stopped
    ports:
      - "${REDIS_PORT:-6379}:6379"
    command: ["redis-server", "--appendonly", "yes"]
    volumes:
      - redis_data:/data
    networks:
      - backend

  redis-commander:
    image: rediscommander/redis-commander:latest
    container_name: redis-commander
    restart: unless-stopped
    depends_on:
      - redis
    ports:
      - "8082:8081"
    environment:
      - REDIS_HOSTS=local:${REDIS_HOST:-redis}:${REDIS_PORT:-6379}
    networks:
      - backend

  api:
    build:
      context: .
      dockerfile: Dockerfile
    container_name: much-todo-api
    restart: unless-stopped
    depends_on:
      mongodb:
        condition: service_healthy
      redis:
        condition: service_started
    ports:
      - "${PORT:-8080}:8080"
    env_file:
      - .env
    environment:
      MONGO_URI: mongodb://${MONGO_INITDB_ROOT_USERNAME:-root}:${MONGO_INITDB_ROOT_PASSWORD:-example}@mongodb:27017/?authSource=admin&replicaSet=rs0&directConnection=true
      REDIS_ADDR: redis:6379
    networks:
      - backend

volumes:
  mongo_data:
  mongodb_config:
  mongo_keyfile:
  redis_data:

networks:
  backend:
    driver: bridge
EOF
ok "docker-compose.yml written."

# ─────────────────────────────────────────────────────────────────────────────
# 8. Create .env only if one doesn't exist
# ─────────────────────────────────────────────────────────────────────────────
if [ ! -f ".env" ]; then
  warn ".env not found. Creating template — update secrets before starting containers."
  cat > .env <<'EOF'
# --- Application ---
PORT=8080

# --- Database ---
MONGO_URI=mongodb://root:example@mongodb:27017/?authSource=admin&replicaSet=rs0&directConnection=true
DB_NAME=much_todo_db
MONGO_INITDB_ROOT_USERNAME=root
MONGO_INITDB_ROOT_PASSWORD=example
MONGO_HOST=mongodb
MONGO_PORT=27017

# --- Authentication ---
JWT_SECRET_KEY=your-super-secret-key-that-is-long-and-random
JWT_EXPIRATION_HOURS=72

# --- Caching ---
ENABLE_CACHE=false
REDIS_ADDR=redis:6379

# --- Logging ---
LOG_LEVEL=DEBUG
LOG_FORMAT=json

# --- Mongo Express ---
ME_CONFIG_BASICAUTH_USERNAME=admin
ME_CONFIG_BASICAUTH_PASSWORD=admin123
EOF
  ok ".env template created."
else
  ok ".env already exists — leaving it untouched."
fi

# ─────────────────────────────────────────────────────────────────────────────
# 9. Fix ownership
# ─────────────────────────────────────────────────────────────────────────────
chown -R "$SUDO_USER":"$SUDO_USER" "$REPO_ROOT"
ok "Ownership of $REPO_ROOT set to $SUDO_USER."

# ─────────────────────────────────────────────────────────────────────────────
# Done
# ─────────────────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${GREEN}  Backend setup complete!${NC}"
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
echo -e "  Project directory : ${CYAN}$PROJECT_DIR${NC}"
echo -e "  Next steps:"
echo -e "    1. Review and update ${CYAN}.env${NC} with your real secrets"
echo -e "    2. Run ${CYAN}sudo bash mongodb_setup.sh${NC} to start MongoDB and the app"
echo -e "    3. Re-login or run ${CYAN}newgrp docker${NC} if just added to docker group"
echo ""