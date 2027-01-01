#!/usr/bin/env bash
# ONE-TIME move of the data from Neon to the VM (PW-28): replaces the VM's tables with
# Neon's. Run it once after the first start, before the nightly copy to Neon is on:
#   sudo bash /opt/agent-avenger/deploy/bin/restore-from-neon.sh
# Reads NEON_OWNER_URL from .env. Stops ingest and n8n meanwhile, so nothing writes. When
# it succeeds it turns the nightly copy to Neon on (neon-sync.sh).
set -Eeuo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

main() {
  local image version answer
  NEON_URL="$(env_get NEON_OWNER_URL)"
  NEON_URL="${NEON_URL/postgresql+psycopg:/postgresql:}"   # pg_dump and psql take libpq URLs
  PGPASSWORD="$(env_get POSTGRES_PASSWORD)"
  export NEON_URL PGPASSWORD
  [ -n "$NEON_URL" ] || { echo "Set NEON_OWNER_URL in $DEPLOY_DIR/.env first." >&2; exit 1; }
  image="$(pg_image)"

  version="$(docker run --rm -e NEON_URL "$image" sh -c 'psql "$NEON_URL" -tAc "SHOW server_version_num"')"
  if [ "${version:0:2}" != "$(docker run --rm "$image" sh -c 'pg_dump --version' | grep -oE '[0-9]+' | head -1)" ]; then
    echo "Neon runs Postgres ${version:0:2}, the stack a different major version: dumps do not" >&2
    echo "cross major versions down. Match db's image in compose.yaml to Neon first." >&2
    exit 1
  fi

  read -rp "This REPLACES the VM database with Neon's. Type yes to go on: " answer
  [ "$answer" = yes ] || { echo "Nothing changed."; exit 0; }

  dc stop n8n ingest
  docker run --rm --network pitwall_default -e NEON_URL -e PGPASSWORD "$image" sh -ec '
    pg_dump "$NEON_URL" --format=custom --no-owner --no-privileges |
      pg_restore -h db -U pitwall -d pitwall --clean --if-exists --no-owner --no-privileges \
        --single-transaction --exit-on-error
  '
  dc exec -T db sh /docker-entrypoint-initdb.d/10-reader.sh   # grants for the new tables
  dc start ingest n8n
  mkdir -p "$STATE_DIR" && touch "$STATE_DIR/neon-sync-on"   # the nightly copy may run now
  log "restored from Neon; row counts:"
  dc exec -T db psql -U pitwall -d pitwall -c \
    "SELECT relname AS table, n_live_tup AS rows FROM pg_stat_user_tables ORDER BY relname"
}

main "$@"
