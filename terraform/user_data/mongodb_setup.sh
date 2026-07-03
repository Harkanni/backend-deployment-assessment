#!/bin/bash
set -euo pipefail

# ─────────────────────────────────────────────────────────────────────────────
# mongodb_setup.sh
# Installs MongoDB 8.0 and configures a single-node replica set.
# Intended to run as EC2 User Data on Ubuntu 24.04 (Noble).
# ─────────────────────────────────────────────────────────────────────────────

log() { echo "[INFO]  $1"; }
ok()  { echo "[ OK ]  $1"; }

log "Starting MongoDB setup..."

# Get this EC2 instance's private IP
PRIVATE_IP=$(hostname -I | awk '{print $1}')
log "Detected private IP: ${PRIVATE_IP}"

# ─────────────────────────────────────────────────────────────────────────────
# 1. Update system
# ─────────────────────────────────────────────────────────────────────────────

log "Updating system packages..."

export DEBIAN_FRONTEND=noninteractive

apt-get update -y
apt-get upgrade -y

ok "System updated."

# ─────────────────────────────────────────────────────────────────────────────
# 2. Install prerequisites
# ─────────────────────────────────────────────────────────────────────────────

log "Installing prerequisites..."

apt-get install -y \
    ca-certificates \
    curl \
    gnupg \
    lsb-release

ok "Prerequisites installed."

# ─────────────────────────────────────────────────────────────────────────────
# 3. Add MongoDB 8.0 repository
# ─────────────────────────────────────────────────────────────────────────────

log "Adding MongoDB 8.0 repository..."

mkdir -p /usr/share/keyrings

curl -fsSL https://pgp.mongodb.com/server-8.0.asc \
| gpg --dearmor \
-o /usr/share/keyrings/mongodb-server-8.0.gpg

echo "deb [ arch=amd64 signed-by=/usr/share/keyrings/mongodb-server-8.0.gpg ] https://repo.mongodb.org/apt/ubuntu noble/mongodb-org/8.0 multiverse" \
> /etc/apt/sources.list.d/mongodb-org-8.0.list

apt-get update -y

ok "MongoDB repository added."

# ─────────────────────────────────────────────────────────────────────────────
# 4. Install MongoDB
# ─────────────────────────────────────────────────────────────────────────────

log "Installing MongoDB..."

apt-get install -y mongodb-org

ok "MongoDB installed."

# ─────────────────────────────────────────────────────────────────────────────
# 5. Configure MongoDB
# ─────────────────────────────────────────────────────────────────────────────

log "Configuring MongoDB..."

cat >/etc/mongod.conf <<EOF
storage:
  dbPath: /var/lib/mongodb

systemLog:
  destination: file
  logAppend: true
  path: /var/log/mongodb/mongod.log

processManagement:
  timeZoneInfo: /usr/share/zoneinfo

net:
  port: 27017
  bindIp: 0.0.0.0

replication:
  replSetName: rs0
EOF

ok "MongoDB configured."

# ─────────────────────────────────────────────────────────────────────────────
# 6. Enable and start MongoDB
# ─────────────────────────────────────────────────────────────────────────────

log "Starting MongoDB..."

systemctl enable mongod
systemctl restart mongod

ok "MongoDB started."

# ─────────────────────────────────────────────────────────────────────────────
# 7. Wait until MongoDB is accepting connections
# ─────────────────────────────────────────────────────────────────────────────

log "Waiting for MongoDB..."

until mongosh --quiet --eval "db.adminCommand({ ping: 1 })" >/dev/null 2>&1
do
    sleep 2
done

ok "MongoDB is accepting connections."

# ─────────────────────────────────────────────────────────────────────────────
# 8. Initialize Replica Set (if needed)
# ─────────────────────────────────────────────────────────────────────────────

log "Checking replica set..."

mongosh --quiet <<EOF
try {
    rs.status();
    print("Replica set already initialized.");
} catch (e) {
    print("Initializing replica set...");
    rs.initiate({
        _id: "rs0",
        members: [
            {
                _id: 0,
                host: "${PRIVATE_IP}:27017"
            }
        ]
    });
}
EOF

# ─────────────────────────────────────────────────────────────────────────────
# 9. Wait until PRIMARY
# ─────────────────────────────────────────────────────────────────────────────

log "Waiting for replica set to become PRIMARY..."

until mongosh --quiet --eval \
'quit(rs.status().myState == 1 ? 0 : 1)' >/dev/null 2>&1
do
    sleep 2
done

ok "Replica set is PRIMARY."

# ─────────────────────────────────────────────────────────────────────────────
# 10. Show deployment info
# ─────────────────────────────────────────────────────────────────────────────

echo
echo "=================================================="
echo " MongoDB deployment completed successfully"
echo "--------------------------------------------------"
echo " Version     : $(mongod --version | head -1)"
echo " Replica Set : rs0"
echo " Host        : ${PRIVATE_IP}:27017"
echo " Database    : much_todo_db"
echo "=================================================="

ok "MongoDB setup complete."