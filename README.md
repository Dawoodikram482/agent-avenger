# agent-avenger
Agent Avenger Project: hub for a multi-agent AI platform. First sub-agent: Pit Wall, an AI race strategist for F1.

The hub keeps the backlog (issues PW-1 onwards) and everything that runs the agents together. Each service lives in its own repo:

| Repo | What it is |
|---|---|
| [pitwall-ingest](https://github.com/Dawoodikram482/pitwall-ingest) | Loads F1 data from OpenF1 into Postgres; post-session automation; debrief drafts |
| [pitwall-mcp](https://github.com/Dawoodikram482/pitwall-mcp) | MCP server: the data and strategy tools (`pitwall-f1-mcp` on PyPI) |
| [pitwall-agent](https://github.com/Dawoodikram482/pitwall-agent) | The LangGraph strategist, grounding verifier, debriefs and eval |
| [pitwall-sql](https://github.com/Dawoodikram482/pitwall-sql) | Fine-tuned text-to-SQL model and the `ask_sql` service |
| [pitwall-ui](https://github.com/Dawoodikram482/pitwall-ui) | Web UI, and the public demo on Cloud Run |

## In this repo

| Folder | What it is |
|---|---|
| [deploy/](deploy) | The whole stack as one compose project: pinned images on the VM, local builds on a PC; the VM's deploy, backup and Neon-copy jobs. Start with [deploy/README.md](deploy/README.md). |
| [infra/oci/](infra/oci) | Terraform for the always-on Oracle Ampere VM (Always Free): a network with no inbound ports, Tailscale, a backup bucket. |
| [infra/gcp/](infra/gcp) | Terraform for the public demo's Google Cloud project: adopts what `gcp-setup.sh` made and adds a budget. |

Why it is built this way: [docs/adr/0001](docs/adr/0001-one-always-on-vm-that-pulls-from-the-hub.md).

Deploying works GitOps-style: merging a change to `deploy/compose.yaml` into `main` is the deploy. The VM pulls `main` every 5 minutes and applies it.
