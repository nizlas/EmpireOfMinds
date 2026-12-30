# Empire of Minds — Cloud Play Strategy

**Long-term direction (authority model, async/live-feel, action vocabulary, roadmap labels, AI parity):** [CLOUD_PLAY_DIRECTION.md](CLOUD_PLAY_DIRECTION.md). This page stays focused on **product/strategy** (modes, BYOS); the direction doc is the **canonical architecture checkpoint** for cloud/multiplayer/AI without implementation detail.

**Authority pivot:** The project is **migrating** canonical gameplay authority to **Python/FastAPI** under `server/` while preserving a **legacy** Godot-domain path until cutover is proven. **Slices, rollback, and “local = localhost authority”** are defined in [AUTHORITY_PIVOT.md](AUTHORITY_PIVOT.md). Local hotseat and future cloud play share the **same** server rules; they differ only by **base URL / transport**.

## C14d cloud-alpha milestone (external test passed — C14d-final)

**Checkpoint date:** 2026-06-03. **First meaningful external validation:** two-player cloud flow with a second tester (**Niklas**) on **Windows** from **another home network**, using an exported client zip + **`Start Empire Cloud Alpha.bat`** against **`https://cloud.thewizardsapprentice.org`** (Hetzner FastAPI + Caddy). Distribution and tester notes: **[CLOUD_ALPHA_RELEASE.md](CLOUD_ALPHA_RELEASE.md)**. Manual checklist: **[VALIDATION_CHECKLIST.md](VALIDATION_CHECKLIST.md)** (Slice C14d-final).

### What works in this alpha

| Area | Behavior |
|------|----------|
| **Infrastructure** | Hetzner-hosted FastAPI; HTTPS via Caddy; remote URL above. |
| **Client** | Exported **Windows** Godot build connects to production URL via `.bat` **`EOM_CLOUD_BASE_URL`**. |
| **Lobby** | Front door lists **server-owned** matches; **~2s polling** shows newly created matches without manual refresh. |
| **Create / join** | Host sets **display name**; other player **joins open staging** from another machine. |
| **Staging** | Two seats; **claim** separate seats; choose civs (**Malmöfubikkarna**, **Västerviksjävlarna**, **Pajasarna från Paris**); **duplicate civ blocked**; **Ready/Unready**; **all-ready auto-start** (no host Start). |
| **Start & identity** | Server picks **first player** deterministically; staging **`faction_id`** → ongoing **display names**; **`actor_id`** = seat identity for turn order, fog, tokens, actions; civ id/name **separate** from **`actor_id`**. |
| **Ongoing UX** | Each client sees **own fog** (local seat perspective); **only current actor** acts; waiting clients: small **“Other player’s turn”**, map stays visible; **~2s waiting poll** until their turn; **“Your turn …”** banner only on the seat whose turn it is. |
| **Credentials** | **`ht_` host token** = owner/admin only; **`st_` seat token** = gameplay identity. |
| **Reconnect** | **Resume** restores seat **`actor_id`**, fog perspective, waiting/active state, and banner gating (C14d reconnect parity). |
| **Local hotseat** | Unchanged in the same codebase; not the cloud-alpha path. |

### Alpha distribution (summary)

- **Zip**, not installer; **unsigned** exe (code signing/installer deferred).
- Package: **`EmpireOfMinds.exe`** (+ **`.pck`** if split), **`Start Empire Cloud Alpha.bat`** setting **`EOM_CLOUD_BASE_URL=https://cloud.thewizardsapprentice.org`**.
- Optional **`EOM_CLOUD_PROFILE`** per tester or per same-PC instance — **local credential file only**, not sent to server.
- Normal testers: **do not** set **`EOM_CLOUD_MATCH_ID`** or **`EOM_CLOUD_SEAT_TOKEN`**.

### External Windows setup issue (Smart App Control)

First external test: Windows **blocked** the export because **Smart App Control** was enabled — **not** a server/client defect. **`Unblock-File`** did not fix it. Testers may need a machine/policy where unknown apps are allowed, or SAC disabled for the session. Distinct from SmartScreen “Run anyway.” Details: **[CLOUD_ALPHA_RELEASE.md](CLOUD_ALPHA_RELEASE.md)**.

### Still out of scope for this milestone

Accounts, invite/private matches, host delete/abandon UI, encryption for local credentials, realtime push, AI cloud turns, installer, code signing, and gameplay-rule changes.

## Vision

Empire of Minds should support asynchronous play-by-cloud.

Players should be able to participate in a long-running turn-based game without being online at the same time.

## Initial Cloud Principle

Do not start by hosting all player games officially.

The project should support Bring Your Own Server / Private Cloud first.

## Supported Modes Over Time

### Local / Hotseat

Single machine. Useful for Phase 1 and early testing.

### Current state as of Phase 5.2.0

The **shipping playable embryo** today is a **local hotseat prototype**: **one** client process, **no** network multiplayer, **no** lobby, **no** accounts, and **no** **remote-seat** concept in code. **All** gameplay changes still go through **`GameState.try_apply`** with the usual **`actor_id == current_player_id()`** gate **until** the **Authority pivot** cutover ([AUTHORITY_PIVOT.md](AUTHORITY_PIVOT.md)); after cutover, the same actions go through **`POST /v1/matches/.../actions`** on the **localhost** or **remote** authority. **Slice C8 (opt-in)** adds a **Godot cloud-client prototype**: **`Main.use_cloud_server`** or **`EOM_CLOUD_CLIENT=1`** boots **`POST /v1/matches`**, **`GET .../legal-actions`**, and **`POST .../actions`** for **`end_turn` / `move_unit` / `found_city` / `set_city_production`**, then replaces presentation from the **response snapshot** — **no** auth, **no** websocket/SSE, **no** AI driving server turns. **Slice C9** adds **reconnect** via **`EOM_CLOUD_MATCH_ID`** / **`cloud_match_id`** and **`GET /v1/matches/{id}`**. **Slice C10** adds server-authoritative **`attack_unit`** (Local Combat 0.1 parity): cloud client posts **`attacker_id` / `defender_id`** only, highlights adjacent enemy warriors from **`GET .../legal-actions`**, and applies the returned snapshot — **no** clash animation (C11), **no** city/ranged combat, **no** event replay or polling. When create succeeds, the console logs the **`match_id`** with a reconnect hint. By default, **`Main.cloud_base_url`** is **`http://127.0.0.1:8000`** (not **`http://localhost:8000`**) so Windows Godot builds are less likely to stall on IPv6 **`::1`** before falling back to IPv4; **`EOM_CLOUD_BASE_URL`** and the inspector export still override. Until the first snapshot is applied, the client shows a **loading overlay** and **does not** treat local prototype state as playable; **`create-match`** or **reconnect GET** failure surfaces an **error** instead of silently reverting to hotseat. Default editor play remains **local try_apply**. A **FastAPI** authority prototype (`server/`, [CLOUD_API_V0.md](CLOUD_API_V0.md)) exists today with a **minimal** snapshot (`end_turn` only in the shipped v0 wire); it will grow to hold the full loop. UI copy such as **“Waiting for remote Player N”** belongs to a **future** slice, **not** to the current **local hotseat prototype** (the HUD uses **`Player N's turn`** instead).

### Reconnect to an existing match (Slice C9)

1. Start the server (see [VALIDATION_CHECKLIST.md](VALIDATION_CHECKLIST.md) Slice C8).
2. Enable cloud (**`EOM_CLOUD_CLIENT=1`** or **`Main.use_cloud_server`**).
3. **Create path (default):** leave **`cloud_match_id`** empty and **`EOM_CLOUD_MATCH_ID`** unset → **`POST /v1/matches`** runs once. Copy the logged **`match_id`** from the Godot console (`Slice C9 cloud: created match_id=…`).
4. **Reconnect path:** set **`EOM_CLOUD_MATCH_ID=<match_id>`** (or **`Main.cloud_match_id`** in the inspector) and relaunch → **`GET /v1/matches/{id}`** loads the saved snapshot; **no** new match is created.
5. **Failure:** bad or missing match id → full-screen **error overlay**; client does **not** fall back to local hotseat.
6. After reconnect, **`GET .../legal-actions`**, **`POST .../actions`**, and turn-banner gating behave the same as after create.

**Out of scope for C9:** event replay, polling, websocket/SSE, state-hash/desync recovery beyond the GET snapshot, new server endpoints.

### Server-authoritative combat (Slice C10)

1. Same cloud bootstrap as C8/C9.
2. Select a **Warrior** with movement → **`GET .../legal-actions?selected_unit_id=...`** includes **`attack_unit`** rows for adjacent enemy **Warriors**.
3. Click highlighted enemy hex → client posts **`attack_unit`**; server resolves combat; snapshot shows updated HP / removed units.
4. Reconnect preserves post-combat state (C9 + C10).
5. Local hotseat (cloud off) still uses **`GameState.try_apply`** and existing combat UX.

**Out of scope for C10:** clash animation (landed in **C11**), AI combat, city/ranged combat, event replay, polling, schema v3, endpoints beyond **`/actions`** and **`/legal-actions`**.

### Cloud combat presentation (Slice C11)

1. Same cloud bootstrap as C8/C9/C10.
2. Accepted **`attack_unit`** POST response includes additive **`event`** (same row as **`GET .../events`**).
3. Godot fires **`CombatClashBurstView`** at **`event.attacker_position`** / **`defender_position`** **before** applying the authoritative snapshot (~0.6s); map input blocked via **`cloud_session_blocks_map_input()`** during the burst.
4. If **`event`** is missing or invalid, snapshot applies immediately (no animation).
5. Other accepted actions (**`move_unit`**, etc.) still apply snapshot immediately; only cloud **`attack_unit`** uses the animation path.
6. **No** client-side damage math, death fade, sound, or replay-after-reconnect. Local hotseat unchanged.

**Out of scope for C11:** damage popups, sprite hit flash, death fade, sound, event polling, combat replay on reconnect.

### Cloud front door / lobby UI (Slice C14c)

- **Launch:** `run/main_scene` is **`res://cloud/cloud_front_door.tscn`** — choose **Local Hotseat**, **Create Cloud Match**, refresh **Cloud Matches** (staging list), or **Resume** a saved entry for the current server URL.
- **Join:** select **Join {match_id} as Player N** to **`POST .../claim`**; credential saved; gameplay loads the kind-routed play scene (see N6 routing below) with that seat token.
- **Create (C14d-3+):** host token saved; opens **staging area** (not gameplay until all-ready auto-start on server).
- **Resume:** uses C14a store; reconnect via **`GET /v1/matches/{id}`**.
- **Dev skip:** **`EOM_CLOUD_CLIENT=1`** still jumps straight past the front door with env-based cloud boot (headless tests unchanged); the target scene is kind-routed (N6).
- **Match-kind routing (N6, implemented):** every gameplay entry goes through `BootIntent.play_scene_for_match_kind` — **absent/empty `match_kind`** keeps the untouched legacy **`main.tscn`**; **`world_map`** enters **`res://cloud/world_play/cloud_world_play.tscn`**, which fetches the snapshot v3, loads the canonical map content by `map_id`, verifies the raw-byte `content_hash` against the server `MapIdentity` (explicit visible failure on mismatch/missing content — no fallback), and builds the shared `TerrainWorld` + N4 anchor UI. The kind is preserved across all five transitions: env-created match (`EOM_CLOUD_MATCH_KIND=world_map` opt-in, optional `EOM_CLOUD_MAP_ID`), create response into staging, lobby join, saved-match resume, and staging poll into ongoing gameplay. Creating a `world_map` match from the UI is env-opt-in only (no new front-door UI in N6). Since **N7a/N7b**, the server supports world gameplay end-to-end: `POST /v1/matches/{id}/actions` accepts world `move_unit`/`end_turn`, and `GET .../legal-actions` serves world legality behind a seat-token credential gate ([CLOUD_API_V0.md](CLOUD_API_V0.md)). Since **N7c**, `cloud_world_play` also renders the snapshot's units as the existing 3D settler/warrior characters at the N4 `TerrainWorld.tile_anchors` (`game/presentation/world/world_units_view.gd`: one stable root per unit id reconciled from the held authoritative snapshot — no duplicates on reapply, no origin fallback, no client-invented unit state; `ModelRoot` scale 0.5, locked −Z forward, audited idle clip, the locked matte per-instance material treatment — metallic 0.0 / roughness 0.85 / specular 0.3 with preserved albedo textures — and MSAA 2×/FXAA on the world viewport ([UNITS.md](UNITS.md)); one persistent `CloudSession` drives the whole action loop). **N7d (done 2026-08; manual/visual gate passed by Niclas on 2026-08-06):** `cloud_world_play` adds the client world interaction loop — own-unit selection through the locked N4 pick contract (own-unit tile selects, miss clears, cliff pick leaves selection unchanged, out-of-turn picks inert), **served-legality-only** destination markers (`game/presentation/world/world_destination_markers.gd`, projected at the N4 anchors, one-to-one with the served `move_unit` rows; marker clicks are terrain picks — `TerrainWorld` stays the single pick-input boundary), submission of the **exact served rows** (`move_unit` and the summary-mode `end_turn` behind an End Turn button), the **locked served-legality freshness contract** (`game/cloud/world_play/world_interaction_state.gd`: summary `end_turn` and selection `move_unit` legality are two independent served-state slots bound to the current revision — every own-turn revision refetches summary plus a surviving selection, accepting one never clears the other, newer snapshots clear both, and a selection change refetches only selection legality while a fresh same-revision summary row stays usable, so End Turn re-enables from a newly served row after each accepted move even with the unit still selected; responses bound to request serial + returned revision + actor + requested selection mode with the echoed `selected_unit_id` verified — null for summary, the exact unit for selection; stale or mismatched responses discarded, never rendered; `end_turn` never constructed client-side, nothing retained across revisions, no submission when the served rows' revision differs from the held snapshot; out of turn every pick — including an empty miss — is completely inert), conservative out-of-turn snapshot polling (C14d-4b pattern, `GET /v1/matches/{id}`, applied only when the revision advances; a changed mid-match map identity fails visibly — no fallback), and a minimal turn/status + rejection/error UI (existing display-name helpers; N7d repositioned units instantly — superseded by the N7f locomotion glide described below). **One-PC debug mode (locked dual-entry direction, dev-only):** `EOM_CLOUD_ONE_PC_DEBUG=1` (explicit opt-in; `EOM_CLOUD_DEBUG` stays logging-only) is valid only for `world_map` against a loopback server — with only `EOM_CLOUD_CLIENT=1`, `EOM_CLOUD_MATCH_KIND=world_map`, `EOM_CLOUD_BASE_URL=http://127.0.0.1:8000`, and the flag set, the client creates a fresh match and drives it to ongoing through the **normal staging APIs** (adopt the returned host token, claim both seats with their own returned tokens, assign the first two distinct server-advertised civilizations deterministically, ready both seats — no server bypasses), then **one Godot window controls both players in turn**: the effective actor follows the authoritative snapshot's current player, an accepted End Turn rebinds to the new actor and fetches that actor's fresh summary legality, host-token authority applies only inside this mode, responses stay actor/revision/mode-bound (previous-actor responses never render or submit), and actions remain exact served rows. Normal seat-token/`EOM_CLOUD_PROFILE` multiplayer is unchanged when the flag is absent; `CloudSession` retries **GETs only** once on transport-level keep-alive failures (POSTs are never retried — a lost-response retry could double-apply an action). **The N7d manual/visual gate passed on 2026-08-06 using exactly this mode: one local FastAPI process + one Godot instance; the genuine two-client verification was completed by the N7e checkpoint (closed 2026-08-06: local two-client gate passed, Hetzner gate waived by the project owner).** Walking animation, movement facing, and foot grounding are the presentation-only **N7f**, implemented 2026-08-06 inside `world_units_view.gd` (manual/visual gate PENDING): accepted moves still apply the authoritative snapshot and anchor immediately, while the visual glides one straight segment at `LOCOMOTION_SPEED_UNITS_PER_SEC` (1.6 world units/s) with the semantic Walking clip and deterministic upright yaw-only facing (locked effective −Z forward along the movement direction, retained after arrival — terrain never tilts the body); terrain contact is skeletal foot grounding (`world_unit_leg_grounder.gd`: joint two-leg pelvis solve, rig-derived anatomical knee poles with extension margins, continuous whole-foot sole alignment to each foot's own sampled normal, and bounded uphill-only swing clearance) sampled from the rendered top surface only (`world_surface_sampler.gd` — never cliff walls, never legality; in the one-PC debug mode F12 saves a review screenshot to `user://`). **N7f.1 (implemented 2026-08-07; one-PC/manual gate PENDING): deterministic client arrival gate** — after an accepted `move_unit` with a usable snapshot (and only then), the interaction state gates further LOCAL input, bound to the exact moved unit + accepted revision: the authoritative snapshot and root anchor still apply immediately (gameplay never waits for animation), but every gameplay pick is inert, End Turn is disabled, destination rows are hidden/unsubmittable, and no legality is fetched until the gated unit's REAL visual arrival (`WorldUnitsView.unit_arrived` — exactly once per completed glide at the exact final-anchor pose; never spawn/reapply/idle/removal); the moved-unit selection is preserved and camera + F12 stay usable; arrival triggers exactly one fresh summary (+ still-valid selection) refetch, from which markers/End Turn return; rejections, transport failures, accepted-without-snapshot responses (visible failure), non-move actions, gated-unit removal, turn loss, different-revision snapshots, and degenerate settlements never enter or deadlock the gate, and reconnect/bootstrap never infers one. **Permanent client/server boundary rule:** this arrival gate controls pacing and visibility ONLY — any mandatory future on-entry outcome (e.g. a destination event a unit must resolve when entering a tile) must be resolved **atomically by the server with the movement itself** or represented as **server-owned pending interaction state**; the client gate must never be the sole anti-skip enforcement. **World Combat 0.1 (N7g — N7g.1–N7g.3 implemented 2026-08-07; manual combat gate PENDING):** the server owns `attack_unit` validation/resolution and the snapshot v3 `current_hp`/`has_attacked` fields (N7g.1) and serves submit-ready attack rows through the same validators (N7g.2); the client (N7g.3) renders those served rows as attack markers **visually distinct** from the movement markers (red squares vs. green diamonds, projected at the defender tiles' N4 anchors), submits the exact served row on a marked-defender pick, shows the selected unit's HP and spent-attack state in the status line, and presents an ACCEPTED attack as the character combat sequence in `world_units_view.gd` (melee approach at the stride-synchronized `0.445` translation scale (Walking anim playback 1.0), impact-timed attack with authored non-fatal `Hit_Reaction_1` or fatal `Dead` at impact, combat-support foot grounding + a swing-unit bounded Spine02+Spine01 chain solve of the forward-kinematic club-tip endpoint toward the defender's cached `Head` contact (`Hit_Reaction_1` not retargeted; counterattack victim clears slash/aim), frozen Walking/Idle grounding through arrival Idle crossfade, centralized `0.28` clip/facing blends, continuous corpse support during `Dead`, retaliation, snapshot-authoritative return (restore facing) or occupation (keep travel facing) — see [UNITS.md](UNITS.md)); while the sequence plays, a **combat gate** in the interaction state blocks every gameplay pick and End Turn, invalidates all served legality, and defers the authoritative snapshot apply until the sequence finishes (camera + F12 stay usable), then applies it and refetches exactly one fresh summary + surviving-selection legality — rejected or transport-failed attacks never animate or gate, an accepted response without a usable event falls back to immediate authoritative reconciliation, a superseding snapshot cancels the presentation safely, and reconnect never replays historical combat. Combat outcomes are never computed client-side. **N8a (implemented 2026-08; manual/visual gate PENDING):** world `found_city` + additive snapshot `cities`/`next_city_id`, `WorldCitiesView` at N4 anchors, Found City from served rows only, shared-tile unit↔city selection — no optimistic create/consume. Flat yields v2 + production selection, authoritative production processing, and the two-player loop checkpoint remain **N8b–N8d** (full contracts: [PHASE_PLAN.md](PHASE_PLAN.md) “Planned N7d–N8d”). The legacy `HexMap`/2D gameplay path (`main.tscn`) is deprecated: it receives no new compatibility work and remains scheduled for removal in the N9 cutover slice ([PHASE_PLAN.md](PHASE_PLAN.md)).
- **Lobby list** never displays tokens; only claim/create responses store tokens locally.

### Cloud staging authority & async lifecycle (Slice C14d-0 — decision checkpoint, docs-only)

**Status:** decision-only. **No** runtime code, schema, or endpoint exists for this yet; it locks the intended model **before** the C14d staging/ready/auto-start implementation slices. Cloud alpha is **async-first and loosely coupled**: players do **not** need to be online at the same time, staging state lives on the **server**, and local clients hold **credentials only**.

**1. Host-token vs seat-token (two distinct credentials).**
- **Host-token (`ht_…`)** = match **owner/admin** credential, **not** the normal gameplay identity. It may authorize: rename match, manage staging/settings, delete/abandon match, and future admin/debug actions. **Host-as-all-players** stays **only** as an explicit **dev/debug** convenience (where documented), never as normal player UX.
- **Seat-token (`st_…`)** = **gameplay identity** for **exactly one** seat / `actor_id`. It authorizes: claiming/owning that slot, choosing faction/civ for that slot, setting ready/unready for that slot, and gameplay actions for that `actor_id` once the match is **ongoing**.
- Normal UI must **not** treat the host-token as “play all players.”

**2. Async staging flow (server-persistent).**
1. Host creates a match → stored server-side with **`status=staging`**.
2. Host lands in a **staging area**, **not** directly in gameplay.
3. Host may claim **one** seat and choose faction/civ.
4. Host may close the client; the match **remains in staging** on the server.
5. Another player later opens the cloud lobby, sees the staging match, claims an **open** seat, chooses faction/civ, and readies up.
6. Players are **never required to be co-present**.

**3. Readiness & auto-start (no manual host-start in normal UX).**
- There is **no** “host starts match” button in normal UX.
- Each player: **claims a seat → chooses an available faction/civ → presses Ready**.
- When **all required seats** are **claimed + faction-selected + ready**, the **server** automatically transitions the match to **`ongoing`** and selects the first player. The host does **not** auto-start first.
- **Alpha shape:** exactly **2 seats**; initial civilizations **Malmöfubikkarna** and **Västerviksjävlarna** (**Pajasarna från Paris** available in registry for 3-way staging tests).

**4. Status model (prefer derived `ready_to_start`, not a separate `ready` status).**
- **`status=staging`** — players can claim slots, choose faction/civ, ready/unready; in the **final** lifecycle, gameplay actions are **not** accepted while staging.
- **`ready_to_start` (derived, while staging)** — true when all required seats are claimed, factions selected, and `ready=true`. This is a **computed condition**, not a stored status.
- **`status=ongoing`** — match started; seats/settings **locked**; gameplay actions enabled per turn/seat authorization.
- **`status=finished`** (world matches, 2026-12-30) — the snapshot has a `match_result`; no gameplay actions are accepted, and the match can still be opened. Derived from the snapshot, not stored in `meta.json` ([CLOUD_API_V0.md](CLOUD_API_V0.md)).
- A separate **`status=ready`** is **not** introduced unless a strong repo reason emerges; auto-start moves **staging → ongoing** directly.

**5. First-player selection (server-chosen, deterministic).**
- The **server** chooses the first player at **staging → ongoing**.
- First player is **not** implicitly the host.
- Use **deterministic pseudo-random** selection seeded by match identity so it is random-feeling but reproducible, e.g. principle:
  `first_player_index = deterministic_hash(match_seed_or_match_id + "first_player") % player_count`.
- The **client must not** choose the first player.

**6. Ongoing async UX (manual refresh, no realtime required).**
- Opening an **ongoing** match:
  - **Your turn** → gameplay with actions enabled.
  - **Another player’s turn** → read-only/waiting view of the map/state, e.g. “Malmö’s turn”, “You are playing as Västervik”, “Waiting for Malmö to play”, with **Refresh** / **Back** controls.
- **No** realtime/polling in the first version; **manual Refresh** is acceptable.

**6b. Finished matches (world matches, 2026-12-30).**
- The result panel (Victory, Defeat or the winner's name, with the reason) has **To main menu**. Nothing returns by itself; map and tech tree can be inspected first. Leaving changes neither the match nor the server.
- The start menu lists the player's own finished matches under **Finished matches**, apart from running matches and open staging matches, with the stored result. **View finished match** opens one with the credential already saved for it. No seats or rights are added, and the server accepts no actions there.
- A match opened by start flags (`EOM_CLOUD_CLIENT`) gets its credential saved in the active profile when leaving, and the flags are not used again until the program is restarted.
- **Later, not built:** statistics, and explicit deletion. Deletion must keep two things apart: removing a match from one player's list, and deleting the shared data on the server.

**7. Delete/abandon (host-token, future).**
- Host-token should later authorize **delete/abandon match** (remove or mark deleted/abandoned; clean up broken/unwanted matches).
- **Early finish/concede** is a **separate future** gameplay/lifecycle feature, **not** part of initial staging.

**Out of scope for C14d-0 (decision-only):** any server endpoint/schema, Godot UI, faction-selection model details, accounts/private matches/invite codes, polling/realtime, AI, and the actual auto-start/lock enforcement (those are later C14d implementation slices).

### Staging seat config — faction & ready (Slice C14d-1 — server-only)

- **`meta.json` v2 (additive):** per-seat **`faction_id`** (default **`null`**, internal field name — player-facing term is **civilization/civ**), **`ready`** (default **`false`**), optional **`claimed_at`** / **`ready_at`**; match-level **`match_seed`** at create (for future deterministic first-player in C14d-2). Staging civilization registry (lobby metadata only — **no** gameplay effects): **`malmo`** → **Malmöfubikkarna**, **`vastervik`** → **Västerviksjävlarna**, **`paris`** → **Pajasarna från Paris** (see **`docs/FACTION_IDENTITY.md`**).
- **Lobby summaries** (`GET /v1/matches` and faction/ready POST responses): **`available_factions`**, per-seat **`faction_id`** / **`ready`**, derived **`ready_to_start`** (true while **`status=staging`** when every seat is claimed, has a faction, and **`ready=true`**). Still **no** tokens in summaries.
- **`POST /v1/matches/{id}/seats/{actor_id}/faction`** — body **`{"faction_id":"malmo"}`**; **`POST …/ready`** — body **`{"ready":true}`** or **`false`**. Both require **`X-Empire-Seat-Token`** for **that** seat (**seat token only** — host token → **`invalid_seat_token`**). Return updated token-free lobby summary for that match.
- **Rejects:** **`faction_unknown`**, **`faction_taken`**, **`seat_not_claimed`**, **`faction_required`** (ready without faction), **`match_not_in_staging`**, **`missing_seat_token`** / **`invalid_seat_token`** / **`seat_not_allowed`** (wrong seat token for path `actor_id`).
- **Not in C14d-1:** auto-start, **`status=ongoing`** transition, first-player selection, staging action lock, Godot UI, Docker/Caddy changes.

### Staging lifecycle — auto-start & action gate (Slice C14d-2 — server-only)

- **Auto-start:** When the last required seat sets **`ready=true`** and **`ready_to_start`** would be true, the server transitions **`staging` → `ongoing`** in the same **`POST …/ready`** (no manual host-start, no **`POST /start`**). Sets **`started_at`**, **`first_player_id`**, updates snapshot **`turn_state.current_index`** (revision unchanged). Idempotent if already ongoing.
- **First player:** Deterministic server choice: `first_index = int(sha256((match_seed or match_id) + ":first_player"), 16) % len(players)`; **`first_player_id = players[first_index]`**. Not implicitly the host.
- **`POST …/ready` response:** Token-free lobby summary; when started includes **`status: ongoing`**, **`first_player_id`**, **`ready_to_start: false`**.
- **Action gate:** **`POST /actions`** on v2 **staging** → **`accepted: false`**, **`reason: match_not_ongoing`** (after seat-token gate). **Legacy** (no **`meta.json`**) and **meta v1** remain permissive. Ongoing matches use existing turn/token validation.
- **Event log:** Optional **`match_started`** row in **`events.jsonl`** (`action_type`, **`first_player_id`**, **`started_at`**).
- **Not in C14d-2:** Godot staging UI (C14d-3), gameplay/faction effects, Docker/Caddy, accounts/realtime/delete-abandon.

### Godot staging UI + dual-token store (Slice C14d-3)

- **Create Cloud Match** → **`cloud_staging.tscn`** (not direct gameplay). **Join** open staging match → staging. **Continue setup** (saved staging credential) → staging. **Resume match** (saved + server **`ongoing`** + **seat_token**) → gameplay (kind-routed since N6: legacy → **`main.tscn`**, `world_map` → **`cloud_world_play.tscn`**).
- **Credentials (`user://cloud_matches.json`):** one row per **`(server_url, match_id)`** with **`host_token`** + **`seat_token`** (merge on claim; legacy single-token rows migrated). Rename uses **host**; claim/faction/ready/gameplay use **seat** only.
- **Staging scene:** match title, status, **Refresh**, two seats — claim, civilization picker from server **`available_factions`** (canonical **`display_name`** per id), Ready/Unready. When server returns **`ongoing`**, client enters gameplay if **seat_token** is present. **C14d-4e:** player-facing labels say **civilization/civ** (not faction); internal API fields remain **`faction_id`** / **`available_factions`**.
- **UI:** no match_id, tokens, or server URL in normal labels. **C14d-4a:** front door polls **`GET /v1/matches`** every **2s**; staging polls every **1s** (no overlap; manual Refresh still available). **C14d-4b:** ongoing gameplay uses **seat `actor_id`** vs snapshot **`turn_state.current_index`** — out-of-turn clients stay on the map (pan/zoom) with small **“Other player’s turn”** under top-right player chips; actions blocked; **`R`** refreshes match snapshot. **C14d-4c:** fog/presentation use **local seat `actor_id`** (not current player); waiting clients poll **`GET` match** every **2s** until their turn. No polling while it is your turn. **C14d-4d:** large **“Your turn …”** scroll banner only when **local `actor_id` == new current player** (not on every turn change in every window). Local hotseat unchanged. **C14d-4f:** hide lower-right **TurnStatusPanel** (“{Civ}'s turn” / “Turn N”) in cloud ongoing play; chips + small waiting text remain. **C14d-4g:** ongoing UI names/accent colors follow staging **`faction_id`** per **`actor_id`** via snapshot **`player_factions`** (any 2 of 3 civs). **Reconnect parity (pre–C14d-final code):** resume restores local **`actor_id`**, fog perspective, waiting poll, and banner gating before first presentation bind — externally validated in **C14d-final**.
- **Not in C14d-3:** waiting-on-opponent UX (C14d-4), server changes (requires C14d-1/C14d-2 deployed on target server).

### Local two-client credential profiles (Slice C14d-dev, Godot only)

- **Problem:** two Godot editor instances on one machine share **`user://cloud_matches.json`**, so they do not behave as two cloud players during async staging validation.
- **Dev/test env:** optional **`EOM_CLOUD_PROFILE`** (letters, digits, `_`, `-`; trimmed; other characters become `_`). When unset, behavior is unchanged (**`user://cloud_matches.json`**). When set (e.g. **`A`**, **`B`**), credentials use **`user://cloud_matches_<profile>.json`** (e.g. **`user://cloud_matches_A.json`**).
- **Scope:** front door, staging, and gameplay credential I/O only. Does **not** change **`server_url`**, **`match_id`**, seat/host tokens, server/API, Docker/Caddy, hotseat, or staging rules.
- **Debug:** with **`EOM_CLOUD_DEBUG=1`**, front door and staging log once at startup: **`Cloud credentials profile=A store=user://cloud_matches_A.json`** (no token values).
- **Two-terminal local test** (same remote **`EOM_CLOUD_BASE_URL`**; clear per-terminal boot overrides):

**Terminal A:**

```powershell
Remove-Item Env:EOM_CLOUD_CLIENT -ErrorAction SilentlyContinue
Remove-Item Env:EOM_CLOUD_MATCH_ID -ErrorAction SilentlyContinue
Remove-Item Env:EOM_CLOUD_SEAT_TOKEN -ErrorAction SilentlyContinue
$env:EOM_CLOUD_BASE_URL="https://cloud.thewizardsapprentice.org"
$env:EOM_CLOUD_PROFILE="A"
$env:EOM_CLOUD_DEBUG="1"
& "C:\Users\nicla\tools\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64_console.exe" --editor --path "C:\Users\nicla\development\EmpireOfMinds\game"
```

**Terminal B:**

```powershell
Remove-Item Env:EOM_CLOUD_CLIENT -ErrorAction SilentlyContinue
Remove-Item Env:EOM_CLOUD_MATCH_ID -ErrorAction SilentlyContinue
Remove-Item Env:EOM_CLOUD_SEAT_TOKEN -ErrorAction SilentlyContinue
$env:EOM_CLOUD_BASE_URL="https://cloud.thewizardsapprentice.org"
$env:EOM_CLOUD_PROFILE="B"
$env:EOM_CLOUD_DEBUG="1"
& "C:\Users\nicla\tools\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64_console.exe" --editor --path "C:\Users\nicla\development\EmpireOfMinds\game"
```

- **Manual flow:** A creates match, claims seat 1, faction, Ready; B refreshes lobby, joins same staging match, claims seat 2, different faction, Ready; server auto-starts; B enters gameplay; A resume/continue sees ongoing match. Credentials must not cross profiles.

### Server display names (Slice C14b.1 / C14c.2)

- **`meta.json` v2** includes **`display_name`** (public lobby title). **`POST /v1/matches`** accepts optional **`display_name`**; if missing/empty the server sets **`Match {short_match_id}`** (not client-local **Match N** numbering).
- **`GET /v1/matches`** summaries include **`display_name`**; still token-free.
- **`PATCH /v1/matches/{id}/display-name`** with body **`{"display_name": "…"}`** — requires **`X-Empire-Seat-Token`**; **host token only** in alpha (**`not_host`** / **`invalid_seat_token`** / **`missing_seat_token`** otherwise). Empty/whitespace name becomes the server default. Updates **`meta.json` only** (not snapshot/events/state_hash).
- **Godot front door (C14c server-scoped lobby):** active **`server_url`** (env **`EOM_CLOUD_BASE_URL`** or default) scopes the whole lobby. **`user://cloud_matches.json`** is a keyring only (**`server_url` + `match_id` → seat token**). **Your matches on this server** = **`GET /v1/matches`** filtered to rows whose **`match_id`** has a local credential for that same normalized **`server_url`**; match metadata (**`display_name`**, status, seats, revision) comes from the server; tokens stay local. **Open staging matches** = joinable staging seats from the same server response, excluding matches already in the resume list. If the server is unreachable, show a load error and no playable resume rows (credentials are kept). **Create** / **Rename** / **Claim** behavior unchanged; local **`label`** is cache only.
- **Out of scope:** private/invite-specific titles, accounts, **`display_name` on GET match snapshot** (unchanged).

### Saved match labels (Slice C14c.1, superseded for display by C14c.2)

- Local **`label`** in **`user://cloud_matches.json`** remains a cache; UI prefers server **`display_name`** when known.

### Lobby discovery and seat claim (Slice C14b)

- **Server-only:** new matches write **`meta.json` schema_version 2** with **`status: "staging"`**, **`created_at`**, **`scenario_id`**, and per-seat **`claimed: false`** (tokens remain in meta only).
- **`GET /v1/matches`:** token-free lobby summaries (`match_id`, `status`, `scenario_id`, `created_at`, `player_count`, `seats[{actor_id, claimed, faction_id, ready}]`, `open_seat_count`, `available_factions`, `ready_to_start`, `revision`, `turn_number`). Optional **`?status=staging`**. Matches without **`meta.json`** (C12 legacy) are omitted. C13 **`meta` v1** appears as **`ongoing`** with all seats **`claimed: true`** in summaries; excluded from staging filter.
- **`POST /v1/matches/{id}/seats/{actor_id}/claim`:** marks seat claimed, returns **`seat_token`** and **`display_name`**. Rejects: **`match_not_found`** (404), **`seat_not_found`** (404), **`match_not_in_staging`** (409), **`seat_already_claimed`** (409).
- **Alpha:** staging matches are public to anyone who can reach the server; no invite codes or accounts.
- **C14d-2+:** **`POST /actions`** rejects v2 **staging** matches (**`match_not_ongoing`**). **Not in C14b/C14d-1:** auto-start, first-player selection (C14d-2). No **`POST /start`** in normal UX.
- **Tokens never in:** list summaries, **`GET /v1/matches/{id}`** snapshot body, **`events.jsonl`**, or **`state_hash`**.

### Local cloud credentials (Slice C14a)

- **Client-only:** match credentials are persisted in **`user://cloud_matches.json`** (plaintext JSON for alpha; not encrypted).
- **Fields:** `server_url`, `match_id`, `actor_id`, `seat_token`, `is_host`, `last_seen_revision`, `last_seen_status` ( **`unknown`** until server exposes staging/ongoing in C14b), optional `label`, `updated_at`.
- **After create:** host token and `match_id` are saved automatically; reconnect no longer requires **`EOM_CLOUD_SEAT_TOKEN`** when **`EOM_CLOUD_MATCH_ID`** is set.
- **Resolution (conservative):** env/inspector **`EOM_CLOUD_SEAT_TOKEN`** wins; else if **`EOM_CLOUD_MATCH_ID`** / **`cloud_match_id`** is set but token is empty, load token from the store for that **`server_url` + `match_id`**; else create-new-match when match id is empty. **No** auto-resume of “latest” saved match without an explicit match id (lobby UI in C14c).
- **Dev overrides unchanged:** **`EOM_CLOUD_CLIENT`**, **`EOM_CLOUD_BASE_URL`**, **`EOM_CLOUD_MATCH_ID`**, **`EOM_CLOUD_SEAT_TOKEN`**, **`EOM_CLOUD_DEBUG`**, optional **`EOM_CLOUD_PROFILE`** (C14d-dev — separate credential file per profile; see above).
- **Out of scope:** lobby/front-door UI, server list/claim/start, encryption/keychain.

### Seat tokens / host credential (Slice C13a)

- **Access model:** new matches get **`meta.json`** with per-seat **`st_…`** tokens and a **host **`ht_…`** token** (can act for any seat in that match; dev/single-client full-match flow).
- **`POST /v1/matches/{id}/actions`:** header **`X-Empire-Seat-Token`** required when **`meta.json`** exists; server checks token allows **`action.actor_id`**, then existing rules apply. Reject reasons: **`missing_seat_token`**, **`invalid_seat_token`**, **`seat_not_allowed`**.
- **`GET /v1/matches/{id}`** and **`GET .../legal-actions`:** unchanged in C13a (no token gate).
- **Create response** includes additive **`seats`** + **`host_token`** (not in GET snapshot).
- **Godot:** **`EOM_CLOUD_SEAT_TOKEN`** (or inspector **`cloud_seat_token`**); on create, client uses **`host_token`** if none set. Reconnect: set **`EOM_CLOUD_MATCH_ID`** + **`EOM_CLOUD_SEAT_TOKEN`**. Full tokens print only with **`EOM_CLOUD_DEBUG=1`**.
- **Legacy** matches without **`meta.json`:** permissive (no header required).
- **Out of scope:** accounts/login, Postgres, polling, legal-actions gating, invite UI/email.

### Remote alpha deploy foundation (Slice C12a)

- **Deploy-only:** repo-tracked Docker Compose + Caddy on Hetzner; **no** gameplay or authority semantics change.
- **Remote base URL:** `https://cloud.thewizardsapprentice.org` — set **`EOM_CLOUD_BASE_URL`** (or inspector **`Main.cloud_base_url`**) when testing against the alpha host.
- **Path:** Caddy terminates HTTPS on **80/443** and reverse-proxies to the FastAPI container on the internal Docker network (**port 8000 not published** on the host).
- **Persistence:** match snapshots/events use **`EMPIRE_SERVER_DATA_DIR`** on a named Docker volume (see [DEPLOY_HETZNER.md](DEPLOY_HETZNER.md)).
- **Local hotseat** and default **`http://127.0.0.1:8000`** cloud dev are unchanged when cloud mode is off or when pointing at localhost.

### Connect to Existing Server

Client connects to a backend URL.

### Private Cloud / Self-Hosted

User runs their own backend, likely via Docker Compose.

### Official Cloud

Optional future service if the project becomes commercial or widely used.

## Cloud Architecture Concept

```text
Godot Client
  -> HTTPS API
  -> Backend
  -> PostgreSQL
  -> Worker for AI turns / notifications
```

Alignment with [ARCHITECTURE_PRINCIPLES.md](ARCHITECTURE_PRINCIPLES.md): in cloud mode, the server owns canonical state; clients submit candidate actions; validation and application happen server-side. Phase 1 remains local-only; concrete backend work is deferred to the phase where it is in scope ([PHASE_PLAN.md](PHASE_PLAN.md)).

## RuleSet snapshot stability (Phase 5.0a)

**Concept-only** — no backend schema, protocol, storage format, or wire-format commitment in this subphase.

- **Saved games** and **async / cloud** sessions must **capture or reference** the **RuleSet** identity concepts **[CONTENT_MODEL.md](CONTENT_MODEL.md)**: **RuleSet id**, **content hash**, **`schema_version`**.
- Purpose: an **`ActionLog`** **replays** against the **same** **EffectiveRules**, not ad hoc definition code drift.
- **Server-authoritative** play replays the **validated RuleSet / EffectiveRules** for the session, not raw definition modules alone.
- **Seed** and **generator version** may help reproducibility for generative worlds, but **saved / replayed** games need a **stable content snapshot identity**.
