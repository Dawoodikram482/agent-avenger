#!/usr/bin/env bash
# Pull-based deploy, run every 5 minutes by pitwall-deploy.timer on the VM.
#
# Fetches main; when it moved since the last deploy, pulls the pinned images and brings the
# stack to what compose.yaml says (and restarts n8n when its workflows changed, so new
# webhooks register). Otherwise it only starts anything that stopped. Pings HC_DEPLOY_URL
# every run, so healthchecks.io notices a dead VM. Run it by hand the same way:
#   sudo bash /opt/agent-avenger/deploy/bin/deploy.sh
set -Eeuo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

main() {
  local hc before deployed after
  hc="$(env_get HC_DEPLOY_URL)"
  trap 'ping_hc "$hc" /fail' ERR

  cd "$REPO_DIR"
  before="$(git rev-parse HEAD)"
  git fetch --quiet origin main
  # Refuses when someone changed files on the VM: the repo is the only source of truth.
  git merge --ff-only --quiet origin/main
  after="$(git rev-parse HEAD)"
  [ "$before" = "$after" ] || log "updated $before -> $after"

  if [ ! -f "$DEPLOY_DIR/.env" ]; then
    log "no $DEPLOY_DIR/.env yet: nothing to start (README.md, 'First start on the VM')"
    return 0
  fi

  mkdir -p "$STATE_DIR"
  deployed="$(cat "$STATE_DIR/deployed" 2>/dev/null || true)"
  if [ "$after" != "$deployed" ]; then
    log "deploying $after"
    bash "$DEPLOY_DIR/bin/install.sh" --units
    dc pull --quiet
    dc up -d --remove-orphans
    if [ -z "$deployed" ] || ! git diff --quiet "$deployed" "$after" -- deploy/n8n/workflows 2>/dev/null; then
      log "n8n workflows changed: restarting n8n so it imports them before serving"
      dc restart n8n
    fi
    printf '%s\n' "$after" > "$STATE_DIR/deployed"
    log "deployed $after"
  else
    dc up -d --quiet-pull
  fi
  ping_hc "$hc"
}

main "$@"
