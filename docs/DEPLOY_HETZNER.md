# Empire of Minds — Hetzner Cloud Alpha deploy (C12a)

Production-shaped deploy foundation for the FastAPI authority server on **empire-cloud-01** (Hetzner). **No** gameplay, auth, Postgres, or polling changes in this slice.

## Architecture

```text
Godot client (EOM_CLOUD_BASE_URL=https://cloud.thewizardsapprentice.org)
  -> HTTPS :443 (and :80 for ACME)
  -> Caddy container (caddy:2)
  -> reverse_proxy empire-server:8000 (Docker internal network only)
  -> FastAPI container (empire-server)
  -> named volume empire_match_store -> /app/data/matches/<match_id>/
```

- **Public URL:** `https://cloud.thewizardsapprentice.org`
- **Server IPv4:** `62.238.44.6`
- **FastAPI port 8000** is **not** published on the host; only Caddy exposes **80** and **443**.

## DNS (required)

| Host | Type | Value | Notes |
|------|------|-------|-------|
| `cloud.thewizardsapprentice.org` | A | `62.238.44.6` | Points to Hetzner; Caddy obtains TLS here |

**Do not** point `thewizardsapprentice.org` or `www.thewizardsapprentice.org` at Hetzner. WordPress stays on SiteGround with existing DNS.

Verify propagation:

```bash
dig +short cloud.thewizardsapprentice.org
# expect: 62.238.44.6
```

## Prerequisites on the server

- Docker and Docker Compose (v2 plugin) installed and working.
- Firewall: **TCP 22** (SSH, your IP), **TCP 80** and **TCP 443** from anywhere; **no** public **8000**.
- Full **git clone** of this repository (not only `deploy/hetzner`), because `docker-compose.yml` builds from `../../server`.

## One-time setup

```bash
git clone <your-repo-url> EmpireOfMinds
cd EmpireOfMinds/deploy/hetzner
```

## Deploy

```bash
cd deploy/hetzner
docker compose up --build -d
```

## Status and logs

```bash
docker compose ps
docker compose logs -f caddy
docker compose logs -f empire-server
```

## Update (new code)

The repository lives at `/opt/EmpireOfMinds` on `empire-cloud-01`; log in as `root` with the existing passphrase-protected key. Before updating, check `GET /v1/matches` and open connections, and do not interrupt players without asking.

1. **Back up** match data and configuration to a root-only directory, and keep the running image under a rollback tag:

   ```bash
   umask 077; B=/root/eom-backup-$(date +%Y%m%d); mkdir "$B"
   V=/var/lib/docker/volumes
   tar -C $V/empire-cloud-alpha_empire_match_store -czf "$B/match_store.tgz" _data
   tar -C $V/empire-cloud-alpha_caddy_data -czf "$B/caddy_data.tgz" _data
   cp -a /opt/EmpireOfMinds/deploy/hetzner/{docker-compose.yml,Caddyfile} "$B/"
   git -C /opt/EmpireOfMinds rev-parse HEAD > "$B/previous_revision.txt"
   docker tag empire-cloud-alpha-empire-server:latest empire-cloud-alpha-empire-server:rollback-$(date +%Y%m%d)
   ```

   The backup contains seat tokens and the TLS key: keep it on the server.

2. **Update** (stop if the pull is not a fast-forward):

   ```bash
   cd /opt/EmpireOfMinds
   git pull --ff-only
   cd deploy/hetzner
   docker compose up --build -d
   docker compose ps
   ```

3. **Verify** `https://cloud.thewizardsapprentice.org/v1/healthz`. The repository HEAD does not prove what the container runs; compare the files under `/app/app` and `/app/content` in the container with `server/app` and `server/content`.

**Roll back the server code** (volumes stay as they are):

```bash
docker tag empire-cloud-alpha-empire-server:rollback-<date> empire-cloud-alpha-empire-server:latest
cd /opt/EmpireOfMinds/deploy/hetzner
docker compose up -d --no-build empire-server
```

An older image may not be able to read `world_map` matches created after the update. Restore `match_store.tgz` only if the data itself is damaged, since that discards newer matches.

**Last deploy: 2026-12-29**, `10740a2` -> `399a66a` (PR 18-21). Backup `/root/eom-backup-20261229`, rollback tag `rollback-20260613`. No data migration was needed; all 12 stored matches were readable and unchanged.

## Stop without deleting match data

```bash
cd deploy/hetzner
docker compose down
```

Named volumes (`empire_match_store`, `caddy_data`, `caddy_config`) are **retained**.

## Warning — data loss

```bash
docker compose down -v
```

**Deletes named volumes**, including **`empire_match_store`**. All persisted match snapshots and event logs on that host are destroyed.

## HTTPS validation

From any machine with DNS resolved:

```bash
curl -fsS https://cloud.thewizardsapprentice.org/v1/healthz
```

Expected body: `{"ok":true}`

## Confirm port 8000 is not public

From outside the Hetzner host (should **fail** — connection refused or timeout):

```bash
curl -fsS http://62.238.44.6:8000/v1/healthz
```

Only `https://cloud.thewizardsapprentice.org/...` should reach the API.

## Match-store persistence validation

1. Create a match (Godot cloud client or API):

   ```bash
   curl -fsS -X POST https://cloud.thewizardsapprentice.org/v1/matches \
     -H "Content-Type: application/json" -d "{}"
   ```

   Note `match_id` from the response.

2. Confirm GET works:

   ```bash
   curl -fsS "https://cloud.thewizardsapprentice.org/v1/matches/<match_id>"
   ```

3. Restart only the API container:

   ```bash
   cd deploy/hetzner
   docker compose restart empire-server
   ```

4. Repeat GET — same `match_id`, snapshot, and revision should still be present.

Match files live in the **`empire_match_store`** volume at `/app/data/matches/<match_id>/` inside the container (`EMPIRE_SERVER_DATA_DIR=/app/data`).

## Caddy / ACME troubleshooting

1. **DNS first** — `dig +short cloud.thewizardsapprentice.org` must return `62.238.44.6` before expecting a valid cert.
2. **Firewall** — ports **80** and **443** must reach the host (Let's Encrypt HTTP-01 uses port 80).
3. **Logs** — `docker compose logs -f caddy` for certificate obtain/renew errors.
4. **Single site** — [deploy/hetzner/Caddyfile](../deploy/hetzner/Caddyfile) serves **only** `cloud.thewizardsapprentice.org`; root/www are not configured on this host.
5. **443 accepts connections but resets them, 80 is refused** - check `docker compose ps -a` for a stopped Caddy. On 2026-08-10 the host ran out of memory, Caddy was killed and a leftover `docker-proxy` kept port 443. Confirm that the Caddy container is stopped, stop only that leftover process, then run `docker compose up -d --no-deps --force-recreate caddy`. Caddy obtains a new certificate by itself if the old one has expired.

## Open operational risk: memory

The host has about 4 GB of RAM and no swap. It ran out of memory on 2026-08-10, which stopped Caddy and took the public address down until 2026-12-29. What used up the memory has not been investigated, so it can happen again. This is a separate task; nothing has been changed to prevent it.

## Two clients on one PC against Hetzner

Use a checkout whose content matches the deployed revision (verified 2026-12-29: `EmpireOfMinds-bw-integration` at `399a66a`). The profiles `Hetzner_A` and `Hetzner_B` keep these seats apart from the local `A`/`B` profiles. Run in one terminal, then again in a second terminal with `Hetzner_B`:

```powershell
Remove-Item Env:EOM_CLOUD_CLIENT,Env:EOM_CLOUD_ONE_PC_DEBUG,Env:EOM_CLOUD_MATCH_ID,Env:EOM_CLOUD_SEAT_TOKEN -ErrorAction SilentlyContinue
$env:EOM_CLOUD_PROFILE="Hetzner_A"
$env:EOM_CLOUD_BASE_URL="https://cloud.thewizardsapprentice.org"
$env:EOM_CLOUD_MATCH_KIND="world_map"
$env:EOM_BASIC_WARRIOR_MODELS="A"
& "C:\Users\nicla\tools\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe" --path C:\Users\nicla\development\EmpireOfMinds-bw-integration\game
```

Create, join, claim, Ready and **Resume match** all go through the normal front door. **Manual two-client test against Hetzner:** on 2026-12-29 the owner reported that it works. Individual steps, such as reconnecting to a match, were not separately confirmed.

## Godot remote validation

1. Start the game with cloud enabled:
   - `EOM_CLOUD_CLIENT=1`
   - `EOM_CLOUD_BASE_URL=https://cloud.thewizardsapprentice.org`
   - Optional: `EOM_CLOUD_DEBUG=1` (prints full **`host_token`** on create)
   - **Unset** `EOM_CLOUD_MATCH_ID` for a **new** match.
   - After create, set **`EOM_CLOUD_SEAT_TOKEN=<host_token>`** for reconnect (Slice C13a); Caddy forwards **`X-Empire-Seat-Token`** by default — no proxy change required.
2. Play: create match, **move**, **attack** (C10/C11), **end turn**.
3. Copy `match_id` from console; quit; relaunch with `EOM_CLOUD_MATCH_ID=<id>` — reconnect via GET should restore state.
4. Disable cloud (`EOM_CLOUD_CLIENT` unset) — local hotseat unchanged.

See also [VALIDATION_CHECKLIST.md](VALIDATION_CHECKLIST.md) (Slice C12a) and [CLOUD_PLAY.md](CLOUD_PLAY.md).

## Local Docker smoke (developer machine)

From repo root:

```powershell
docker build -t empire-server ./server
docker run --rm -p 8000:8000 empire-server
```

In another terminal:

```powershell
curl http://127.0.0.1:8000/v1/healthz
```

Compose config check (no running containers required):

```powershell
docker compose -f deploy/hetzner/docker-compose.yml config
```

Local dev without Docker remains: `cd server` then `python -m uvicorn app.main:app --reload --port 8000`.

## Post-build content check (N5 canonical map packaging)

The image ships the canonical map content at `/app/content/maps` (committed derived copy `server/content/maps/**`; see [MAP_CONTENT.md](MAP_CONTENT.md)). After any image build, verify from the built container:

1. Repo-side attribute proof (before/independent of the build; every line must report `text: unset`):

   ```powershell
   git check-attr text -- content/maps/reference/handdrawn_test_map_full_01.json game/content/maps/reference/handdrawn_test_map_full_01.json game/content/maps/manifest.json server/content/maps/reference/handdrawn_test_map_full_01.json server/content/maps/manifest.json
   ```

2. Automated image check (recommended) — builds `server/Dockerfile` and runs both probes below in disposable containers (`docker run --rm`); exits non-zero with a diagnostic on any mismatch or Docker failure:

   ```powershell
   python tools/content/check_server_image_map_content.py
   ```

   Expected: `OK: image 'empire-server' serves 'handdrawn_test_map_full_01' with content_hash 16cc82c3392c66f1e47273e7da94cf8a804ae9885a051fc81c4b0a9a4261d8c6, 168 tiles, 452 edges, 78 cliff edges; unknown map id fails with UnknownMapIdError.`

### Troubleshooting fallback — raw Docker probes

If the automated check fails (or Docker needs manual inspection), run the underlying probes directly:

1. Positive probe — must print the golden hash `16cc82c3392c66f1e47273e7da94cf8a804ae9885a051fc81c4b0a9a4261d8c6` and `168 452 78` (the container has no git; this raw-byte hash probe is its byte-stability check):

   ```powershell
   docker build -t empire-server ./server
   docker run --rm empire-server python -c "from app.domain.map_content_loader import load_world_map; wm = load_world_map('handdrawn_test_map_full_01'); print(wm.identity.content_hash, wm.tile_count(), wm.edge_count(), wm.cliff_edge_count())"
   ```

2. Negative probe — must fail loudly with `UnknownMapIdError`:

   ```powershell
   docker run --rm empire-server python -c "from app.domain.map_content_loader import load_world_map; load_world_map('no_such_map')"
   ```
