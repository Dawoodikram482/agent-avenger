#!/usr/bin/env bash
# Sets the VM up to run the stack from this checkout (run as root; cloud-init runs it on the
# first boot, and deploy.sh runs `install.sh --units` on every deploy):
#   - the systemd units in ../systemd: deploy every 5 minutes, backup and Neon copy nightly;
#   - Tailscale Serve: the UI, n8n and the MCP server on https://<vm>.<tailnet>.ts.net,
#     for your own devices only (skipped with --units).
set -Eeuo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

units() {
  local changed=0 unit
  for unit in "$DEPLOY_DIR"/systemd/*.service "$DEPLOY_DIR"/systemd/*.timer; do
    if ! cmp -s "$unit" "/etc/systemd/system/$(basename "$unit")"; then
      install -m 0644 "$unit" /etc/systemd/system/
      changed=1
    fi
  done
  if [ "$changed" = 1 ]; then
    systemctl daemon-reload
    systemctl enable --now pitwall-deploy.timer pitwall-backup.timer pitwall-neon-sync.timer
    log "systemd units installed"
  fi
  systemctl disable --now pitwall-bootstrap.timer 2>/dev/null || true
}

serve() {
  if ! tailscale status >/dev/null 2>&1; then
    log "Tailscale is not up: skipped Serve (README.md, 'Tailscale')"
    return 0
  fi
  # Without HTTPS certificates on in the tailnet, `tailscale serve` prints a link and waits
  # instead of failing: the timeout keeps the first boot from hanging on it.
  if timeout 30 tailscale serve --bg --https=443 http://127.0.0.1:7860 &&   # the UI
    timeout 30 tailscale serve --bg --https=8443 http://127.0.0.1:5678 &&     # n8n
    timeout 30 tailscale serve --bg --https=10000 http://127.0.0.1:8001; then # MCP (/mcp)
    log "Tailscale Serve: UI :443, n8n :8443, MCP :10000"
  else
    log "Tailscale Serve did not start: turn on HTTPS Certificates in the Tailscale admin (DNS page), then run: sudo bash $DEPLOY_DIR/bin/install.sh"
  fi
}

mkdir -p "$STATE_DIR"
units
[ "${1:-}" = --units ] || serve
