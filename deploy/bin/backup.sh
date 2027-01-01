#!/usr/bin/env bash
# Nightly backup (pitwall-backup.timer): a pg_dump of the database, uploaded to the OCI
# bucket through the write-only link Terraform made (BACKUP_PAR_URL in infra.env). The
# bucket deletes backups after 30 days. Restoring one: README.md, "Restore a backup".
set -Eeuo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

main() {
  local hc par file
  hc="$(env_get HC_BACKUP_URL)"
  par="$(env_get BACKUP_PAR_URL "$INFRA_ENV")"
  trap 'ping_hc "$hc" /fail; rm -f "${file:-}"' ERR
  if [ -z "$par" ]; then log "no BACKUP_PAR_URL in $INFRA_ENV: skipped"; return 0; fi
  ping_hc "$hc" /start

  file="$(mktemp --tmpdir "pitwall-$(date -u +%Y%m%dT%H%MZ)-XXXX.dump")"
  dc exec -T db pg_dump -U pitwall -d pitwall --format=custom > "$file"
  [ -s "$file" ] || { log "the dump is empty"; false; }
  curl -fsS --retry 3 -m 600 -o /dev/null --upload-file "$file" "${par%/}/$(basename "$file")"
  log "uploaded $(basename "$file") ($(du -h "$file" | cut -f1))"
  rm -f "$file"
  ping_hc "$hc"
}

main "$@"
