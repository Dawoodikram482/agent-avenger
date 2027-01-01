# 1. One always-on VM that pulls its stack from the hub

Status: accepted (PW-28, January 2027)

## Context

Until PW-28 the Pit Wall stack ran on a laptop: n8n missed race nights when it slept, and the
compose file lived in pitwall-ingest while most of what it ran did not. The portfolio needs
the scheduler, the debriefs and the UI running all the time, for nothing, and set up in a way
that can be rebuilt from the repos alone. The public demo (PW-29) already runs on Cloud Run and
must keep working.

## Decision

- **One Oracle Cloud Always Free Ampere VM** (2 OCPU / 12 GB, arm64, Amsterdam) runs the whole
  stack with docker compose, including Postgres and the fine-tuned text-to-SQL model. Free
  accounts got half the old A1 allowance in June 2026; 12 GB still fits the stack with room.
- **The hub owns the stack** (`deploy/`) and the infrastructure (`infra/`). Each service repo
  releases a versioned multi-arch image to GHCR; `deploy/compose.yaml` pins them.
- **Pull, not push:** a systemd timer on the VM fast-forwards `main` every 5 minutes and applies
  it. Merging is deploying; GitHub needs no key to the VM, and the VM needs none to GitHub.
- **Nothing open to the internet:** the VM's network has no inbound rules. Tailscale gives my own
  devices the UI, n8n, the MCP server and SSH.
- **Postgres on the VM is the database.** Neon becomes the public side's read-only copy, replaced
  every night, because the demo on Cloud Run cannot reach a private VM.
- **Terraform:** OCI through Resource Manager (no API key to keep), GCP through Cloud Shell with
  the state in a bucket, adopting what `gcp-setup.sh` made with import blocks.

## Consequences

- One VM is one point of failure; the nightly backups (OCI bucket, 30 days), healthchecks.io
  pings and a rebuild from Terraform plus a backup are the answer, not a second VM.
- The demo's data is up to a day old. That is fine for finished races.
- Oracle can stop an Always Free VM it considers idle: CPU (95th percentile), network and, on
  A1, memory all under 20% for 7 days. The stack holds roughly 3 to 4 GB of the 12 GB (the
  model server alone about 1.5 GB), which should keep memory above the line; check the
  instance's Memory Utilization metric in the first week. Pay As You Go removes the rule.
- Writing to Neon directly is pointless: the next night's copy replaces it.
