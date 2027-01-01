#!/usr/bin/env bash
# Nightly copy of the VM's database to Neon (pitwall-neon-sync.timer), which the public
# demo on Cloud Run reads. The VM is private, so the demo cannot reach it; Neon is the
# public side's read-only copy. It replaces Neon's tables in one transaction: the demo
# sees the old data or the new, never half.
#
# Restored as Neon's owner without owners or grants, so the tables belong to that owner and
# its default privileges (from pitwall-mcp's sql/read_only_role.sql) let pitwall_reader read
# them; the script checks that at the end.
#
# It never runs before the data has moved to the VM: restore-from-neon.sh turns it on when
# it succeeds (the file $STATE_DIR/neon-sync-on), and it also refuses while the VM has no
# laps. Otherwise the first night would copy an empty database over the demo's data.
set -Eeuo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

main() {
  local hc image laps
  hc="$(env_get HC_NEON_URL)"
  trap 'ping_hc "$hc" /fail' ERR
  NEON_URL="$(env_get NEON_OWNER_URL)"
  NEON_URL="${NEON_URL/postgresql+psycopg:/postgresql:}"   # pg_dump and psql take libpq URLs
  PGPASSWORD="$(env_get POSTGRES_PASSWORD)"
  # The quotes are SQL's; the query reaches psql through the environment, unchanged.
  # shellcheck disable=SC2089
  CHECK_SQL="SELECT has_table_privilege('pitwall_reader', 'laps', 'SELECT')"
  # shellcheck disable=SC2090
  export NEON_URL PGPASSWORD CHECK_SQL
  if [ -z "$NEON_URL" ]; then log "no NEON_OWNER_URL in .env: skipped"; return 0; fi
  if [ ! -f "$STATE_DIR/neon-sync-on" ]; then
    log "skipped: run restore-from-neon.sh first (README.md, 'First start on the VM')"
    return 0
  fi
  ping_hc "$hc" /start
  laps="$(dc exec -T db psql -U pitwall -d pitwall -tAc 'SELECT count(*) FROM laps')"
  if [ "${laps:-0}" -eq 0 ]; then
    log "the VM has no laps: refusing to copy an empty database over Neon's"
    false
  fi

  image="$(pg_image)"
  # Values go in through the environment, never on a command line.
  docker run --rm --network pitwall_default -e NEON_URL -e PGPASSWORD -e CHECK_SQL "$image" sh -ec '
    pg_dump -h db -U pitwall -d pitwall --format=custom --no-owner --no-privileges |
      pg_restore --clean --if-exists --no-owner --no-privileges --single-transaction \
        --exit-on-error -d "$NEON_URL"
    readable=$(psql "$NEON_URL" -tAc "$CHECK_SQL")
    [ "$readable" = t ] || { echo "pitwall_reader cannot read laps on Neon" >&2; exit 1; }
  '
  log "copied to Neon"
  ping_hc "$hc"
}

main "$@"
