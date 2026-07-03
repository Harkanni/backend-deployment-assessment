#!/bin/bash
set -euo pipefail

# ─────────────────────────────────────────────────────────────────────────────
# mongodb_setup.sh — Install and start MongoDB
# Runs as EC2 user data on the MongoDB server (Amazon Linux 2)
# ─────────────────────────────────────────────────────────────────────────────

log()  { echo "[INFO]  $1"; }
ok()   { echo "[OK]    $1"; }
warn() { echo "[WARN]  $1"; }

log "Starting MongoDB setup..."

# ─────────────────────────────────────────────────────────────────────────────
# 1. System update
# ─────────────────────────────────────────────────────────────────────────────
log "Updating system packages..."
yum update -y
ok "System updated."

# ─────────────────────────────────────────────────────────────────────────────
# 2. Add MongoDB 7.0 repository
# ─────────────────────────────────────────────────────────────────────────────
log "Adding MongoDB 7.0 repository..."
cat > /etc/yum.repos.d/mongodb-org-7.0.repo << 'EOF'
[mongodb-org-7.0]
name=MongoDB Repository
baseurl=https://repo.mongodb.org/yum/amazon/2/mongodb-org/7.0/x86_64/
gpgcheck=1
enabled=1
gpgkey=https://www.mongodb.org/static/pgp/server-7.0.asc
EOF
ok "MongoDB repository added."

# ─────────────────────────────────────────────────────────────────────────────
# 3. Install MongoDB
# ─────────────────────────────────────────────────────────────────────────────
if command -v mongod &>/dev/null; then
  ok "MongoDB already installed: $(mongod --version | head -1)"
else
  log "Installing MongoDB..."
  yum install -y mongodb-org
  ok "MongoDB installed: $(mongod --version | head -1)"
fi

# ─────────────────────────────────────────────────────────────────────────────
# 4. Configure MongoDB
#    - Bind to all interfaces so the backend server can connect
#    - Enable replica set for transaction support
# ─────────────────────────────────────────────────────────────────────────────
log "Configuring MongoDB..."
cat > /etc/mongod.conf << 'EOF'
systemLog:
  destination: file
  logAppend: true
  path: /var/log/mongodb/mongod.log

storage:
  dbPath: /var/lib/mongo

processManagement:
  fork: true
  pidFilePath: /var/run/mongodb/mongod.pid
  timeZoneInfo: /usr/share/zoneinfo

net:
  port: 27017
  bindIp: 0.0.0.0

replication:
  replSetName: "rs0"
EOF
ok "MongoDB configured."

# ─────────────────────────────────────────────────────────────────────────────
# 5. Enable and start MongoDB
# ─────────────────────────────────────────────────────────────────────────────
log "Enabling and starting MongoDB..."
systemctl enable mongod
systemctl start mongod
ok "MongoDB started."

# ─────────────────────────────────────────────────────────────────────────────
# 6. Wait for MongoDB to be ready then initialise replica set
# ─────────────────────────────────────────────────────────────────────────────
log "Waiting for MongoDB to be ready..."
sleep 10

log "Initialising replica set rs0..."
mongosh --quiet --eval "
  try {
    rs.status();
    print('Replica set already initialised.');
  } catch (e) {
    rs.initiate({ _id: 'rs0', members: [{ _id: 0, host: 'localhost:27017' }] });
    print('Replica set initialised.');
  }
"
ok "Replica set ready."

log "MongoDB setup complete. mongod is running on port 27017."
