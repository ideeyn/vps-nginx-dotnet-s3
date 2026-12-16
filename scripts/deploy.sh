#!/usr/bin/env bash
#
# deploy.sh -- Conceptual mock of the standardized pull-based deploy script
#
set -Eeuo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$APP_DIR"

# Load local .env (gitignored, server-specific)
test -f .env         || { echo "[FAIL] missing .env"; exit 1; }
test -f .env.secrets || { echo "[FAIL] missing .env.secrets"; exit 1; }
source "$APP_DIR/.env"

# Dump recent logs immediately if any step below fails
trap 'echo "[FAIL] dumping last 40 log lines"; docker compose logs --tail=40 app_api || true' ERR

# 1. Pull latest branch changes
git checkout "$GIT_BRANCH"
git pull origin "$GIT_BRANCH"

# 2. Build new image while the running container stays up
docker compose build --pull

# 3. Swap container (~1-5s port rebind downtime) and verify /health
docker compose up -d --force-recreate
sleep 2
curl -fsS "http://${VLAN_IP}:${PORT_HOST}/health"
echo "[ok] deploy complete"
