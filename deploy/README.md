# deploy: Pit Wall's stack (PW-28)

The whole Pit Wall stack in one compose project: Postgres, the ingest service, n8n, the MCP
server, the agent, ask_sql's text-to-SQL service and its fine-tuned model, and the web UI.
The same files run on your PC and on the always-on Oracle VM.

| File | What it is |
|---|---|
| `compose.yaml` | The stack, with every service pinned to a released image. This is what the VM runs. |
| `compose.dev.yaml` | On your PC: builds the services from your clones instead. |
| `.env.example` | Every setting and secret, in one file. Copy to `.env` (git-ignored). |
| `n8n/workflows/` | The post-session loads and race debrief workflows (moved here from pitwall-ingest). |
| `postgres/init/10-reader.sh` | Creates the read-only `pitwall_reader` login on the first start. |
| `bin/` | The VM's jobs: `deploy.sh`, `backup.sh`, `neon-sync.sh`, the one-time `restore-from-neon.sh`, and `install.sh`. |
| `systemd/` | The timers that run them: deploy every 5 minutes, backup at 02:30 UTC, Neon copy at 03:15 UTC. |

```
  GitHub (main) ---- every 5 min, the VM pulls ----> Oracle VM (arm64, Amsterdam)
  GHCR images  ----- pinned in compose.yaml -------> docker compose: the whole stack
                                                      |  nothing open to the internet
  your laptop / phone <---- Tailscale only ----------+  UI :443, n8n :8443, MCP :10000
  OCI bucket  <---- nightly pg_dump, 30 days --------+
  Neon  <---------- nightly copy --------------------+
    +--> public demo on Cloud Run (reads Neon, read-only)
```

**Deploying is merging.** The VM checks `main` every 5 minutes. When it moved, the VM pulls
the pinned images and brings the stack to what `compose.yaml` says. To release a service:
merge its PR (its release pushes the image), then bump its tag here, or merge Dependabot's
weekly bump.

## On your PC

```powershell
cd "C:\Agent Avengers\agent-avenger\deploy"
copy .env.example .env        # then fill it in
docker compose -f compose.yaml -f compose.dev.yaml up -d --build
```

This builds from the clones next to the hub (`C:\Agent Avengers\pitwall-ingest` and so on).
To skip the `-f` flags, add `COMPOSE_FILE=compose.yaml;compose.dev.yaml` to your PC's
`.env` (never to the VM's). After you pull new n8n workflows, run `docker compose restart n8n`:
n8n imports them when it starts.

### Moving from the old stack in pitwall-ingest

The project is still called `pitwall`, so the new stack uses the same volumes, and your
database, n8n history and downloaded model are kept:

1. In `pitwall-ingest`: `docker compose down` (this stops the old containers and keeps the volumes).
2. In the new `.env`, set `POSTGRES_PASSWORD=pitwall` (the old stack's password), and set a
   new `PITWALL_READER_PASSWORD`.
3. `docker compose -f compose.yaml -f compose.dev.yaml up -d --build`
4. Once: `docker compose exec db sh /docker-entrypoint-initdb.d/10-reader.sh` (Postgres runs
   it by itself only for an empty volume).

## First start on the VM

The infrastructure guide (the PW-28 Word doc) walks you through every click. In short:

1. Apply `infra/oci` in OCI Resource Manager. cloud-init installs Docker and Tailscale,
   clones this repo to `/opt/agent-avenger` and turns the timers on. The VM joins your
   tailnet as `pitwall`.
2. From your laptop, over Tailscale: `ssh ubuntu@pitwall`
3. The settings:
   ```bash
   cd /opt/agent-avenger/deploy
   sudo cp .env.example .env && sudo chmod 600 .env && sudo nano .env
   ```
   Fill in everything for the VM, including `NEON_OWNER_URL` and the healthchecks.io URLs.
   Set `LLM_THREADS=2`.
4. Start it now rather than waiting up to 5 minutes: `sudo bash bin/deploy.sh`. The first start
   pulls the images and the model (about 1 GB), which takes a few minutes.
5. **Once:** move the data from Neon to the VM: `sudo bash bin/restore-from-neon.sh`
   It asks for `yes`, then replaces the VM's (empty) tables with Neon's and prints the row
   counts. Only after this does the nightly copy back to Neon run. Before the move, a copy
   would wipe the demo's data, so it is held back.
6. Check: `sudo docker compose ps`, and open `https://pitwall.<your-tailnet>.ts.net`.

## Tailscale

The VM has no open ports, not even SSH. You reach it through Tailscale, from your own
devices only:

- In the Tailscale admin console, under DNS, turn on **MagicDNS** and **HTTPS Certificates**. Serve needs them.
- UI: `https://pitwall.<tailnet>.ts.net`. n8n: `https://pitwall.<tailnet>.ts.net:8443`.
  MCP server (for Claude Desktop): `https://pitwall.<tailnet>.ts.net:10000/mcp`.
- SSH: `ssh ubuntu@pitwall` (Tailscale SSH; there are no keys to manage).
- If Serve was skipped because Tailscale wasn't up yet: `sudo bash /opt/agent-avenger/deploy/bin/install.sh`

## Day to day (on the VM, in /opt/agent-avenger/deploy)

| Task | Command |
|---|---|
| What the last deploys did | `journalctl -u pitwall-deploy -n 50` |
| Timers and when they run next | `systemctl list-timers 'pitwall-*'` |
| A service's logs | `sudo docker compose logs -f --tail 100 agent` |
| Request debriefs (PW-30) | `sudo docker compose exec ingest pitwall-ingest debrief request --year 2027` |
| Back up now | `sudo bash bin/backup.sh` |
| Copy to Neon now | `sudo bash bin/neon-sync.sh` |

**healthchecks.io** (free): make three checks, then put their ping URLs in `.env`:
- `pitwall-deploy`: period 5 minutes, grace 15 minutes. This one also tells you the VM is down.
- `pitwall-backup` and `pitwall-neon`: period 1 day, grace 2 hours.

Each job pings when it starts, when it succeeds and when it fails, so you get an email
when a night is missed or a job breaks.

**If a deploy stops with "Not possible to fast-forward":** someone changed files in
`/opt/agent-avenger` on the VM. The repo is the only source of truth, so put any change you
want into a PR, then run `cd /opt/agent-avenger && sudo git reset --hard origin/main`.

## Restore a backup

Backups are in the OCI bucket `pitwall-backups` (Console > Storage > Buckets), one
`pitwall-<date>.dump` per night, kept for 30 days. The VM can upload to the bucket but can't
read from it, so:

1. Download the dump in the console, then copy it to the VM: `tailscale file cp pitwall-....dump pitwall:`
   On the VM: `sudo tailscale file get /tmp`
2. `cd /opt/agent-avenger/deploy && sudo docker compose stop n8n ingest`
3. `sudo docker compose exec -T db pg_restore -U pitwall -d pitwall --clean --if-exists --single-transaction < /tmp/pitwall-....dump`
4. `sudo docker compose start ingest n8n`

Neon keeps its own short history too (point-in-time restore), in case a nightly copy ever
carries bad data to the demo.
