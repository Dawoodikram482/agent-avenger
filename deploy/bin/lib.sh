# Shared by the scripts in bin/ (sourced, not run).
# shellcheck shell=bash disable=SC2034  # the variables are for the scripts that source this

DEPLOY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_DIR="$(dirname "$DEPLOY_DIR")"
STATE_DIR="${PITWALL_STATE_DIR:-/var/lib/pitwall}"
INFRA_ENV="${PITWALL_INFRA_ENV:-/etc/pitwall/infra.env}"   # written by the VM's cloud-init

log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*"; }

# One value from a KEY=value file (.env syntax: no shell expansion), or empty.
env_get() {
  local key="$1" file="${2:-$DEPLOY_DIR/.env}" value
  [ -r "$file" ] || return 0
  value="$(grep -E "^${key}=" "$file" | tail -n 1 | cut -d= -f2-)" || true
  value="${value%\"}"; value="${value#\"}"; value="${value%\'}"; value="${value#\'}"
  printf '%s' "$value"
}

# docker compose for this stack, from anywhere.
dc() { docker compose --project-directory "$DEPLOY_DIR" "$@"; }

# healthchecks.io: ping_hc URL [/start|/fail]. Never fails the job itself.
ping_hc() {
  local url="$1" suffix="${2:-}"
  [ -n "$url" ] || return 0
  curl -fsS -m 10 --retry 3 -o /dev/null "${url}${suffix}" || log "could not ping healthchecks.io"
}

# The Postgres image the stack runs, for one-off pg_dump/pg_restore containers.
pg_image() { dc config --images | grep -m 1 '^postgres:'; }
