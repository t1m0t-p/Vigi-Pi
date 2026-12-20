#!/usr/bin/env bash
# Automatically updates AdGuard Home, patch releases only (x.y.Z).
# Minor and major releases are only reported in the journal: update them manually.
set -euo pipefail

COMPOSE_DIR=/srv/apps/adguard
COMPOSE_FILE="$COMPOSE_DIR/docker-compose.yml"
REPO_DIR=/srv/apps
REPO_USER=pablo
BACKUP_DIR=/srv/archives/adguard-updates
IMAGE=adguard/adguardhome
API=https://api.github.com/repos/AdguardTeam/AdGuardHome/releases/latest

dns_ok() {
  for _ in $(seq 1 12); do
    [ -n "$(dig @127.0.0.1 example.com +short +time=2 +tries=1 2>/dev/null)" ] && return 0
    sleep 5
  done
  return 1
}

current=$(grep -oP "image:\s*${IMAGE}:\Kv\d+\.\d+\.\d+" "$COMPOSE_FILE")
latest=$(curl -fsS -m 20 "$API" | grep -oP '"tag_name":\s*"\Kv\d+\.\d+\.\d+')

if [ "$current" = "$latest" ]; then
  echo "Already up to date ($current)."
  exit 0
fi

# Never "update" to an older version
if [ "$(printf '%s\n%s\n' "$current" "$latest" | sort -V | tail -n1)" = "$current" ]; then
  echo "Running version ($current) is newer than the latest release ($latest): nothing to do."
  exit 0
fi

IFS=. read -r cur_maj cur_min _ <<< "${current#v}"
IFS=. read -r new_maj new_min _ <<< "${latest#v}"
if [ "$cur_maj" != "$new_maj" ] || [ "$cur_min" != "$new_min" ]; then
  echo "New minor or major release: $current -> $latest. MANUAL update required (read the release notes)."
  exit 0
fi

echo "Patch release available: $current -> $latest."

# 1. Back up the config: a new version may migrate it on first start
mkdir -p "$BACKUP_DIR"
backup="$BACKUP_DIR/conf-$current-$(date +%Y%m%d-%H%M%S).tar.gz"
tar -czf "$backup" -C "$COMPOSE_DIR" conf
chmod 600 "$backup"

# 2. Pull BEFORE touching the service, so downtime is only a few seconds
docker pull -q "${IMAGE}:${latest}"

# 3. Switch over
cd "$COMPOSE_DIR"
sed -i "s|${IMAGE}:${current}|${IMAGE}:${latest}|" "$COMPOSE_FILE"
docker compose up -d

# 4. Health check, roll back if needed
if dns_ok; then
  echo "OK: AdGuard Home $latest is answering."
  if ! sudo -u "$REPO_USER" git -C "$REPO_DIR" diff --quiet -- adguard/docker-compose.yml; then
    sudo -u "$REPO_USER" git -C "$REPO_DIR" commit -q -m "adguard: auto-update $current -> $latest" -- adguard/docker-compose.yml
    echo "Local commit created (remember to git push)."
  fi
  exit 0
fi

echo "FAILED: $latest is not answering. Rolling back to $current with the backed-up config."
docker compose down
sed -i "s|${IMAGE}:${latest}|${IMAGE}:${current}|" "$COMPOSE_FILE"
rm -rf "$COMPOSE_DIR/conf"
tar -xzf "$backup" -C "$COMPOSE_DIR"
docker compose up -d
if dns_ok; then
  echo "Rollback succeeded: $current is answering again."
else
  echo "ALERT: rollback is not answering either. Manual intervention required."
fi
exit 1
