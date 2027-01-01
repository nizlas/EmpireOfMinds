# Empire of Minds — Cloud API v0 (Cloud 0.1)

HTTP contract for the **local authority** prototype under `server/`. This is a **wire + persistence** slice, not a steering or gameplay-spec document.

**Authority pivot:** Python/FastAPI under `server/` is the **canonical gameplay authority target**; this document’s **`/v1`** match + snapshot + revision + `state_hash` + events shape is the **spine** that will gain **additional `action_type` values** and **richer snapshots** as slices **B–D** land—without changing rejection/HTTP semantics. **Full charter:** [AUTHORITY_PIVOT.md](AUTHORITY_PIVOT.md).

**Direction:** [CLOUD_PLAY_DIRECTION.md](CLOUD_PLAY_DIRECTION.md). **Strategy / BYOS:** [CLOUD_PLAY.md](CLOUD_PLAY.md).

## Principles

- Clients submit **actions** mirroring [ACTIONS.md](ACTIONS.md) / `GameState.try_apply` shape. **Cloud 0.1+ (Authority pivot)** accepts **`end_turn`**, **`move_unit`**, **`found_city`**, **`set_city_production`**, and **`attack_unit`** on **`POST /v1/matches/{id}/actions`**; other `action_type` values return **`unknown_action_type`** until their slices land.
- **Rejected** actions are **not** logged; responses use **HTTP 200** with `accepted: false` to mirror GDScript `try_apply` (not REST error semantics).
- **`state_hash`** is **never** stored inside `snapshot`; it is derived with `sha256(canonical_json(snapshot))` and returned by the API.

## `canonical_json`

- UTF-8 bytes of `json.dumps(snapshot, sort_keys=True, separators=(",", ":"), ensure_ascii=False)`.
- **`state_hash`**: lowercase hex SHA-256 digest of those bytes.

## Endpoints

| Method | Path | Notes |
|--------|------|--------|
| `GET` | `/v1/healthz` | `{ "ok": true }` |
| `POST` | `/v1/matches` | Optional body: `{ "player_ids": [0, 1], "scenario_id": "prototype_play" }`. Default players `[0, 1]`; default **`scenario_id`** **`"prototype_play"`**. Allowed: **`"prototype_play"`**, **`"tiny_test"`** (smaller map for tests). Unknown `scenario_id` → **HTTP 400**. |
| `GET` | `/v1/matches/{match_id}` | Latest snapshot; **404** if missing. |
| `POST` | `/v1/matches/{match_id}/actions` | Action body below; **404** if match missing. |
| `GET` | `/v1/matches/{match_id}/events` | All events. A running world match: only those the asking player may know, and only with a credential (below). |
| `GET` | `/v1/matches/{match_id}/events?since=<index>` | Events with **`index > since`**. |
| `GET` | `/v1/matches/{match_id}/legal-actions` | **Slice C7 — read-only:** legal **submit-ready** action payloads for **`actor_id`**; optional **`selected_unit_id`**, **`selected_city_id`**. Does **not** mutate snapshot, revision, events, or **`state_hash`**. **404** if match missing. |

## Legal actions query (Slice C7)

**Path:** `GET /v1/matches/{match_id}/legal-actions`

**Query parameters (required / optional):**

| Param | Required | Meaning |
|--------|----------|---------|
| `actor_id` | **yes** | Same role as action **`actor_id`** (usually UI’s “acting” seat). |
| `selected_unit_id` | no | If set, **`actions`** contain only **this unit’s** legal **`attack_unit`**, optional **`found_city`**, and **`move_unit`** rows (if any), in that order. |
| `selected_city_id` | no | If set and the city is known and owned by **`actor_id`**, the selection is valid and **`actions`** contain that city’s submit-ready **`set_city_production`** rows (**N8b**; legacy order: `none` when clearing is legal, then sorted project ids). May be combined with **`selected_unit_id`** when both are valid. |

**Traffic:** Intended for **selection change** and **after accepted actions**, not per-frame polling. Actor summary mode (no selection params) returns **`end_turn`** plus compact **`unit_summaries`** / **`city_summaries`** counts only — not every possible move.

**Current player:** If **`actor_id`** is **not** the snapshot’s current player, the response has **`is_current_player`: `false`** and **`actions`: `[]`** (HTTP **200**, not 400).

**Selection errors:** If a **`selected_unit_id`** or **`selected_city_id`** is invalid or not owned by **`actor_id`**, **`actions`** is empty and **`selection_error`** is one of: **`unknown_unit`**, **`selection_not_owned`**, **`unknown_city`**, **`selection_not_owned_city`**.

**Response shape (illustrative):**

```json
{
  "match_id": "...",
  "revision": 0,
  "schema_version": 1,
  "actor_id": 0,
  "is_current_player": true,
  "selected_unit_id": null,
  "selected_city_id": null,
  "selection_error": null,
  "actions": [
    { "schema_version": 1, "action_type": "end_turn", "actor_id": 0 }
  ],
  "unit_summaries": [{ "unit_id": 1, "legal_action_count": 4 }],
  "city_summaries": []
}
```

**Supported action types in C7–C10:** **`end_turn`** (summary mode only), **`move_unit`**, **`found_city`**, **`set_city_production`**, **`attack_unit`**. Payloads match **`POST /v1/matches/{id}/actions`** field names and schema versions ( **`1`** vs **`2`** for production) so clients can submit them directly after filling **`actor_id`** where needed.

## Create match

**Response** includes `match_id`, `snapshot`, `revision`, `state_hash`.

**Match kind (N6, implemented):** `POST /v1/matches` accepts an optional **`match_kind`** body field. **Absent** = the unchanged legacy path (snapshot v2, `scenario_id` validated as before). **`"world_map"`** creates a `WorldMap` match: optional **`map_id`** selects the canonical map (default `handdrawn_test_map_full_01`); an unknown/invalid `map_id` or any other `match_kind` value is **400**. The world create body carries no `scenario_id`. The response shape is identical (`match_id`, `display_name`, `snapshot`, `revision`, `state_hash`, `seats`, `host_token`); the kind rides inside the snapshot.

**World player count (N7a):** world creation requires **exactly two distinct `player_ids`** — exact JSON integers, arbitrary values, request order preserved; default `[0, 1]`. Any other count **or duplicate ids** is **400** `world_map supports exactly 2 players in N7`; boolean values are **400** `player_ids must be integers` (booleans are ints in Python and are rejected explicitly). The first `player_ids` entry owns starting units 1–2, the second owns units 3–4 (`server/app/domain/world_scenario.py`, which mirrors the same exact-integer/distinctness invariant defensively). If the server-side spawn table diverges from the canonical map content (missing tile, duplicate position, non-smooth spawn-group edge, or a unit without an unoccupied adjacent smooth destination), creation fails **500** before anything is written — never a partial match. Legacy creation behavior is unchanged.

### Snapshot schema v2 (Authority pivot Slice B — current legacy loop)

Initial snapshots use **`schema_version`: `2`**. Top-level fields include the Cloud 0.1 envelope plus world model data for the **current playable loop** (map, starting units, default progress unlocks). **`action_log` is not embedded**; use **`GET /v1/matches/{id}/events`** for the append-only accepted-action log. Legacy snapshots never contain `match_kind` or `map_id` (keys absent, not null). v2 remains the shape for the legacy loop until its retirement in **N9**.

### Snapshot schema v3 (N6/N7a — `world_map` match kind, implemented)

`world_map` matches use **`schema_version`: `3`** — a minimal envelope with **no embedded tiles, edges, terrain, or geometry**:

```json
{
  "match_id": "m_…",
  "schema_version": 3,
  "match_kind": "world_map",
  "map": { "map_id": "handdrawn_test_map_full_01", "schema_version": 1, "content_hash": "16cc82c3…" },
  "revision": 0,
  "turn_state": { "players": [0, 1], "current_index": 0, "turn_number": 1 },
  "units": [
    { "id": 1, "owner_id": 0, "position": [1, 1], "type_id": "settler",
      "current_hp": 100, "has_attacked": false },
    { "id": 2, "owner_id": 0, "position": [2, 1], "type_id": "warrior",
      "current_hp": 100, "has_attacked": false },
    { "id": 3, "owner_id": 1, "position": [2, 14], "type_id": "settler",
      "current_hp": 100, "has_attacked": false },
    { "id": 4, "owner_id": 1, "position": [2, 13], "type_id": "warrior",
      "current_hp": 100, "has_attacked": false }
  ]
}
```

**`map`** is the canonical **`MapIdentity`** (exact `MapIdentity.to_dict()` parity between `server/app/domain/world_map.py` and `game/domain/world/map_identity.gd`). Clients load the canonical content by `map_id` and verify the schema version and raw-byte `content_hash`; any mismatch or missing content fails explicitly with **no fallback** (`game/cloud/world_snapshot_bootstrap.gd`). Auto-start adds `player_factions` as with v2. Staging endpoints (claim/faction/ready/rename/lobby) work unchanged for both kinds; lobby summaries and meta of `world_map` matches additionally carry **`match_kind`** and **`map_id`** (absent for legacy rows).

**`units` (N7a; combat fields N7g.1):** deterministic, sorted ascending by **`id`**; each row is exactly `{"id", "owner_id", "position": [q, r], "type_id", "current_hp", "has_attacked", "remaining_movement"}` with `type_id` ∈ `settler` | `warrior` | `bronze_armed_warrior`. **`current_hp`** initializes from the server unit registry (`UnitDefinitions.max_hp_for_type`, 100 for both shipped types — never a wire-side literal) and **`has_attacked`** initializes `false` and resets for ALL units on every accepted world `end_turn`. **`remaining_movement`** (2026-12-31) is the unit's movement points left ([MOVEMENT_RULES.md](MOVEMENT_RULES.md)); units saved before it lack the key until their next step, attack or own turn. There is **no** `max_hp`, maximum movement or moved flag. **Additive v3 fields:** `cities` + `next_city_id` (**N8a** — empty `cities` and `next_city_id` `1` at create); city rows are `{"id", "owner_id", "position": [q, r], "name", "current_project"}` sorted by `id` (**N8b** additive `current_project`: `null` or `{"project_id", "progress", "cost"}`; newly founded cities start `null`); **`next_unit_id`** (**N8c** — initialized to `max(starting unit id)+1`, advanced only after a successful production delivery). **Alpha-store policy (locked):** shape-extending slices are not migrated — existing `world_map` matches are recreated after deployment (applies through N8c).

**What a player is sent (2027-01-01; `server/app/domain/player_view.py`):** a running world match is served only as the asking player may know it, in `GET /v1/matches/{id}`, in the answer to an accepted action, and in `/events`. `state_hash` is the hash of what is sent.

- **Credential (HTTP 403 without):** `X-Empire-Seat-Token`, as for world legal-actions, with the optional query `actor_id`. A seat token gets its own player. The host token may ask for either player, and without `actor_id` gets the one whose turn it is.
- **`units`:** the player's own, and others only on tiles in sight now.
- **Glimpses:** a unit on a tile at the edge of the mist, while someone of the player's is in reach, is only `{"id", "owner_id", "type_id", "position", "glimpsed": true}`. A city there is `{"id", "owner_id", "position", "building_ids", "owned_tiles", "glimpsed": true}` as last glimpsed. Neither is a legal target.
- **`cities`:** own cities whole. A foreign city in sight has only `id`, `owner_id`, `name`, `position`, `building_ids`, `current_hp`, and in `owned_tiles` the land the player has seen. Out of sight it is the same row as last seen, with `"remembered": true`. A city never seen is missing; land of it that has been seen, and its border a little beyond, is in `knowledge`.
- **`knowledge`** and **`progress_state`:** only the player's own rows. The `knowledge` row also has `in_sight`, `[[q, r], ...]`: the tiles the player sees now. It is worked out for each answer and not stored. `next_unit_id` and `next_city_id` are left out.
- **Targets out of sight** are refused like ones that do not exist (`unknown_defender`, `unknown_city`, `unknown_attacker`). `reachable_tiles` counts with what the player knows, and `city_combat` has only cities in sight.
- **`/events`:** events of the player's own, and `match_started`, `end_turn`, `give_up`, `match_finished`. Numbers keep their gaps.
- **A finished match** is open: whole, for both players and without a credential.
- Not hidden: the revision, which grows with every action; and in the answer to `POST /v1/matches` the start positions, which are the same in every match.

**Gameplay endpoints (N7a/N7b):** `POST /v1/matches/{id}/actions` dispatches to the world action path and `GET /v1/matches/{id}/legal-actions` to the world legal-actions path (both below) — no 409 guards remain. See [MAP_MODEL.md](MAP_MODEL.md) and [MAP_CONTENT.md](MAP_CONTENT.md).

### World actions (N7a — `world_map` matches)

Gate order for world `POST /v1/matches/{id}/actions` is locked: **404 → world-kind branch → credential gate → status gate → dispatch → world validation → apply/persist/event**. Credential and status failures use the legacy HTTP-200 rejection envelope and reasons (`missing_seat_token`, `invalid_seat_token`, `seat_not_allowed`, `malformed_action`, `match_not_ongoing`). Rejected requests write nothing. World credential handling **fails closed when match metadata is unavailable** — there is no metadata-free compatibility mode for `world_map`: with `meta.json` missing, a blank token rejects `missing_seat_token` and any supplied token rejects `invalid_seat_token`, stopping at the credential gate with no map resolution, status/dispatch, or state change. (Legacy snapshots without meta remain permissive exactly as before.)

**`move_unit`**, **`end_turn`**, (since **N7g.1**) **`attack_unit`**, (since **N8a**) **`found_city`**, and (since **N8b**) **`set_city_production`** exist on the world path. `move_unit` / `end_turn` / `attack_unit` / `found_city` keep `schema_version` `1`; **`set_city_production`** uses legacy wire parity **`schema_version` `2`**. Unrecognized types reject with **`unknown_action_type`**. World action fields use **exact JSON integer** semantics: for schema-1 actions `schema_version` must be a non-boolean integer equal to `1` (boolean `true` and `1.0` reject as `unsupported_schema_version`); for **`set_city_production`** it must be non-boolean integer **`2`**; `actor_id`, `unit_id`, `attacker_id`, `defender_id`, and `city_id` must be non-boolean integers (`malformed_action` otherwise); coordinates were already exact-integer pairs. World **`found_city`** locked first-failure order: `wrong_action_type → unsupported_schema_version → malformed_action → not_current_player → unknown_unit → unit_not_owned_by_player → unit_cannot_found_city → unit_not_at_position → tile_already_has_city → tile_already_owned` (no water/elevation/minimum-distance reasons). Every city row in a served world snapshot has **`owned_tiles`** (`[[q, r], …]`, centre first; rules: [CITIES.md](CITIES.md), "Territory in the 3D match"). For a match saved before that field it is derived on read and stored with the next accepted action; `revision` does not change, and `state_hash` is the hash of the snapshot as served. World **`set_city_production`** locked first-failure order: `wrong_action_type → unsupported_schema_version → malformed_action → not_current_player → unknown_city → city_not_owned_by_player → unknown_city_project → project_already_set` — **no** `city_project_not_unlocked` (both `produce_unit:warrior` and `produce_unit:settler` are always selectable; no world `progress_state`). Costs come from `CityProjectDefinitions` (Warrior **2**, Settler **2**). Accepted selection sets `current_project` to `{"project_id", "progress": 0, "cost"}` (or `null` for `none`), resets progress on switch, rejects already-active / already-empty without mutation, bumps revision, persists, and appends a legacy-shaped `set_city_production` event (`project_progress` `0` or `null`). Flat production yield is **1 per city on each accepted owner `end_turn`** (`city_production_rules.FLAT_PRODUCTION_PER_CITY`); selection itself does not tick.

- **`move_unit`** first-failure validation order (all literal reasons): `wrong_action_type → unsupported_schema_version → malformed_action → not_current_player → unknown_unit → unit_not_owned_by_player → from_does_not_match_unit_position → unit_already_attacked → movement_exhausted → destination_not_on_map → destination_not_adjacent → destination_edge_missing → destination_cliff_blocked → destination_enemy_city → destination_occupied → not_enough_movement → escort_movement_exhausted`. `not_enough_movement`: points left, but fewer than the tile costs (forest 2, otherwise 1). A linked escort partner moves and pays along; the event then carries `escort_partner_id`. Legality comes exclusively from the authoritative `WorldMap` (see [MOVEMENT_RULES.md](MOVEMENT_RULES.md)); there is **no** `destination_not_passable` on the world path. **N7g.1:** a unit whose `has_attacked` is `true` rejects `unit_already_attacked` (after the from-position check, before map/destination validation), and one without a movement point left rejects `movement_exhausted`. Accepted moves bump `revision`, persist the snapshot, and append an event carrying `unit_id`, `from`, `to` and `path` (no `remaining_movement`). **Optional `path` (2027-01-01):** `[[q, r], ...]`, every tile passed, the last equal to `to`; otherwise `malformed_action`. Without it the move is one step. Each step is validated as above, first against what the player knows; then any reason refuses the whole move. Something unseen in the way stops the unit before it: the move is accepted, and the event's `to` and `path` tell how far it came. One move is one revision and one event.
- **`attack_unit` (N7g.1 — World Combat 0.1, warrior-vs-warrior only, locked):** exact legacy wire shape (`schema_version` `1`, `actor_id`, `attacker_id`, `defender_id` — no `from`/`to`). First-failure validation order (all literal reasons): `wrong_action_type → unsupported_schema_version → malformed_action → not_current_player → unknown_attacker → unknown_defender → actor_not_owner → attacker_not_warrior → defender_not_warrior → cannot_attack_own_unit → attacker_already_attacked → movement_exhausted → escort_movement_exhausted → target_in_city → defender_not_adjacent → attack_edge_missing → attack_cliff_blocked`. An accepted attack sets the attacker's `remaining_movement` to 0. The authoritative `WorldMap` is resolved + identity-verified after the unit/state checks and before the adjacency/edge checks. Melee requires a **traversable (smooth) connecting edge** — the SAME single edge-legality source movement uses: a cliff edge rejects `attack_cliff_blocked` and a missing edge record rejects `attack_edge_missing` fail-closed. Resolution reuses the **shared pure Local Combat 0.1 core** (`combat_rules.resolve_combat`; exact legacy parity: `BASE_DAMAGE` 30, `exp((atk−def)/25)` scaling, damage clamped 1..100, retaliation only if the defender survives, elimination at 0 HP; `*_strength` in the event are the effective strengths used: the server unit registry's, less the deduction for lost HP, [ACTIONS.md](ACTIONS.md) "Wounded units"). **Tile occupation (authoritative, in the resulting snapshot `position` only — locked N7g.3 correction):** a surviving defender leaves the attacker on its original tile; eliminating the defender moves the surviving attacker onto the defender's former tile (capture); an attacker killed by retaliation captures nothing and is removed. Event `attacker_position` / `defender_position` remain the **pre-combat** tiles. An accepted attack sets the **surviving** attacker's `has_attacked` to `true`, bumps `revision` exactly once, persists the snapshot, appends **one legacy-shaped combat event** (positions, strengths, HP before/after, damage taken, `attacker_killed`/`defender_killed`, `retaliated`) returned as the response `event`/`index`, and returns `state_hash` of the persisted result. Since **N7g.2**, legal attacks are also served through world legal-actions (below).
- **`capture_unit`** (2026-12-31): `attack_unit`'s fields, `schema_version` `1`. Takes an unguarded enemy settler without combat ([ACTIONS.md](ACTIONS.md), "Escort and capture"). Validation order as `attack_unit`, with `target_cannot_be_captured` in place of `defender_not_warrior` and `target_is_protected` after `cannot_attack_own_unit`. The event carries `attacker_id`, `defender_id`, both positions before the action and `captured_unit_ids`. An `attack_unit` event has `captured_unit_ids` only when the attack also captured.
- **`attack_city`** (2026-12-31): `schema_version` `1`, `actor_id`, `attacker_id`, `city_id`. Rules: [CITIES.md](CITIES.md), "City combat in the 3D match". Order: `wrong_action_type → unsupported_schema_version → malformed_action → not_current_player → unknown_attacker → unknown_city → actor_not_owner → attacker_cannot_capture_city → cannot_attack_own_city → attacker_already_attacked → movement_exhausted → escort_movement_exhausted → defender_not_adjacent → attack_edge_missing → attack_cliff_blocked`. The event carries both strengths, HP lost and left on both sides, `attacker_killed`, `retaliated`, `city_captured`, and on capture `captured_unit_ids` and `destroyed_unit_ids`.
- **End by elimination** (2026-12-31): `attack_unit`, `capture_unit` and `attack_city` can finish the match. A `match_finished` event follows the action's event, and `match_result.reason` is `last_player_standing`. The other reason is the victory tech's id.
- **City row** (2026-12-31): `current_hp`; `attacked_since_owner_turn` (`true` until the owner's next turn start) and `captured_in_turn` (turn number of the last capture) only when set.
- **`set_escort`** (2026-12-31): `schema_version` `1`, `actor_id`, `unit_id` (either of the two), `active` (boolean). Order: `wrong_action_type → unsupported_schema_version → malformed_action → not_current_player → unknown_unit → unit_not_owned_by_player → no_unit_to_escort → escort_already_set`.
- **Optional unit fields** (2026-12-31): `escorted_by` (id of the military unit, on the civilian row while linked) and `just_captured` (`true` until the owner's next turn; `found_city` rejects `unit_just_captured`, after `unit_cannot_found_city`). Absent otherwise, also in older matches.
- **`end_turn` (N8c):** validation order `wrong_action_type → unsupported_schema_version → malformed_action → not_current_player`. On accept, in one apply: **(1)** production tick for the ending player's eligible cities via the canonical `city_production_rules` loop, then food and growth (below); **(2)** `turn_state` advance and **clear `has_attacked` for all units**, with full `remaining_movement` for the units of the player who becomes current; **(3)** delivery for the player who has just become current (deterministic WorldMap placement / defer; `next_unit_id` advanced only on successful spawn). Event order `production_progress*` → `end_turn` → `unit_produced*`; the POST primary **`event`/`index`** remain the accepted **`end_turn`** row.

- **Research and Hearth (2026-12-30), additive:**
  - **`set_current_research`** (`schema_version` `1`, `actor_id`, `science_id`): `wrong_action_type → unsupported_schema_version → malformed_action → not_current_player → unknown_science → already_completed → prerequisites_not_met → research_already_set`. Every tech in `progress_definitions` can be chosen once all its prerequisites are completed.
  - **`set_city_production`** also takes **`build:hearth`**, **`build:pottery_workshop`**, **`build:storage_hall`** and **`build:archive_hut`**, and its chain ends `… → unknown_city_project → city_project_not_unlocked → project_already_set → building_already_present`. `produce_unit:warrior` and `produce_unit:settler` are unlocked from the start.
  - **`end_turn`** adds one research contribution for the ending player after the production tick, and delivers finished buildings before units. Event order: `production_progress`* → `science_progress` / `science_completed` → `end_turn` → `building_completed`* → `unit_produced`*.
  - **Snapshot, what the players have seen (2027-01-01):** top-level **`knowledge`**, one row per player: `{"player_id", "seen": [[q, r], ...], "last_seen": [{"tile": [q, r], "owner_id", "city_id", "city"?}, ...]}`, sorted by tile. `last_seen` has only seen tiles with something changeable on them, as last seen; `city` (`name`, `building_ids`, `current_hp`) stands on the centre tile. `glimpsed` lists the tiles at the edge of the mist; of a city there `last_seen` has only `building_ids`. `border_beyond` is `[{"tile": [q, r], "owner_id"}, ...]` for other unseen tiles on both sides of the border of a realm the player has seen part of; `owner_id` is `null` where the land is not that realm's. Updated with every accepted action, for both players. A match saved before it gets it derived when read, stored with its next accepted action. A player is sent only their own row. Rules: [MOVEMENT_RULES.md](MOVEMENT_RULES.md), "Sight and memory".
  - **Snapshot:** top-level **`progress_state`** (`by_owner` rows, the same shape as snapshot v2) and **`building_ids`** on each city (`["palace"]` for a player's first city).
  - **Summary legal-actions** carry **`research_actions`**: submit-ready `set_current_research` rows, and **`research_per_turn`**: the actor's research income at the end of its present turn (a city captured this turn gives none), and **`city_combat`**: HP, strength, base and garrison bonus of every city. `actions` is unchanged.
  - **Match result:** when `end_turn` completes `exoplanet_expedition`, the same snapshot gets **`match_result`** (`{"winner_id", "reason": "exoplanet_expedition", "revision"}`) and a last event **`match_finished`** follows. The key is absent while the match is running and in older matches.
  - **After that** every world action rejects **`match_finished`** (after the status gate, before dispatch), legal-actions serve no `actions` or `research_actions`, and the lobby lists the match with `status` **`finished`**, derived from the snapshot and never stored in `meta.json`, together with the same `match_result`. `GET` works as before.
  - **Older matches** without these fields keep working and are not rewritten by reads. They read as the start defaults, with the palace in each player's first city, and get the fields with the next accepted research choice or `end_turn`.

- **City economy (2026-12-30), additive** (rules: [CITIES.md](CITIES.md), "City economy in the 3D match"):
  - **Snapshot:** each city row has **`population`**, **`food_stored`** and **`locked_tiles`** (`[[q, r], ...]`).
  - **`set_city_locked_tiles`** (`schema_version` `1`, `actor_id`, `city_id`, `tiles`: the complete new list; `[]` unlocks all): `wrong_action_type → unsupported_schema_version → malformed_action → not_current_player → unknown_city → city_not_owned_by_player → duplicate_tile → tile_is_center → tile_not_owned → too_many_tiles → assignment_unchanged`.
  - **Legal-actions for a selected own city** carry **`city_economy`**: population, `unemployed`, food (`food_income`, `food_consumption`, `food_net`, `food_stored`, `growth_threshold`), production (`production` and its parts `_center`, `_tiles`, `_buildings`) and `tiles`, one row per workable tile with `ground_cover`, `food`, `production`, `worked`, `locked` and **`pick`**, the submit-ready action for picking that tile. `actions` is unchanged.
  - **`end_turn`** adds `food_growth_progress` when a city's store or population changes, and `city_grew` when it grows, after `production_progress` and before `science_progress`.

**Map-identity verification (fail closed):** before mutating anything, every supported world action reloads the canonical content by `map_id` (no caching; raw-byte hash recomputed) and requires exact equality with the snapshot's `MapIdentity` — for `move_unit` after unit/from/has_attacked validation and before destination validation, for `attack_unit` after the unit/state checks and before the adjacency/edge checks, for `found_city` / `set_city_production` after envelope validation and before apply, for `end_turn` after `not_current_player` and before the turn change. Missing or drifted content is **HTTP 500** `world map content unavailable or mismatched for map_id <id>` with **no** snapshot, event, or other state change (`world_match.resolve_world_map_for_snapshot`).

### World legal-actions (N7b — `world_map` matches)

`GET /v1/matches/{id}/legal-actions` serves world matches with the **same wire envelope** as the legacy endpoint (`server/app/domain/world_legal_actions.py`). Locked order: **404 → world-kind branch → world credential gate → resolve and verify `WorldMap` identity → compute response**. The endpoint is strictly **read-only** — no snapshot, revision, hash, or event changes.

- **Credentials (world only; HTTP 403):** the request must carry `X-Empire-Seat-Token`. The **host token** may query any **player `actor_id` in that match** (not arbitrary integers); a **seat token** only its own actor. Failures: `missing_seat_token`, `invalid_seat_token`, `seat_not_allowed`. Credential handling **fails closed when match metadata is unavailable**: with `meta.json` missing, a blank token is `missing_seat_token` and any supplied token is `invalid_seat_token` — the request stops at the credential gate. The **legacy** path stays token-free and unchanged. There is **no status gate** and **no current-player rejection**: an authenticated out-of-turn actor gets HTTP 200 with `is_current_player: false` and empty `actions` (summaries absent, as in the legacy envelope).
- **Map identity:** resolution reuses the N7a semantics exactly — missing or drifted canonical content is **HTTP 500** `world map content unavailable or mismatched for map_id <id>`.
- **Summary mode** (no selection): `actions` is exactly the submit-ready `end_turn`; `unit_summaries` lists the actor's units sorted by `unit_id` with `legal_action_count` equal to that unit's number of legal **attacks + found_city + moves** (N7g.2/N8a) — exactly the selected-unit row count; a unit whose `has_attacked` is `true` counts **0** attacks and moves (found_city still enumerated when legal); `city_summaries` lists the actor's cities with `legal_action_count` equal to that city's number of legal **`set_city_production`** rows (N8b).
- **Selected owned unit:** `actions` contains submit-ready **`attack_unit`** rows FIRST (N7g.2), then the optional **`found_city`** row when legal (N8a), then one **`set_escort`** row when another own unit is on the tile, then **`move_unit`** rows — attacks and moves in the exact POST shapes and in canonical `DIRECTIONS` order (E, NE, NW, W, SW, SE) of the defender/destination tile, derived by filtering through the **same world validators the POST path uses** (N7g.1 attack validators; N7a move validators; N8a found_city validator) against the resolved authoritative `WorldMap` / snapshot. Attack rows are exactly `{"schema_version": 1, "action_type": "attack_unit", "actor_id", "attacker_id", "defender_id"}` for adjacent enemy **warriors** connected by a **smooth** edge; an unguarded enemy settler gives a **`capture_unit`** row of the same shape instead, and an adjacent enemy city an **`attack_city`** row; friendly units, own settlers, non-adjacent enemies, cliff edges, and missing edge records are excluded, and an attacker with `has_attacked` `true` advertises neither attacks nor moves — all by the same code that judges submitted actions, never a second legality implementation. The found_city row is the exact N8a POST shape when the selected unit can found. Moves keep the N7a exclusions (cliffs, occupied tiles, missing edges, non-adjacent and off-map destinations). After the single steps comes one `move_unit` row with its `path` for every tile further off that the unit can reach this turn, sorted by tile. Every advertised action is submit-ready by construction.
- **Selected owned unit, strength:** the response also carries **`unit_combat`** for display: `{"unit_id", "current_hp", "strength", "base", "wounded"}`, or `null` for a unit that cannot fight.
- **Selected owned unit, reach (2027-01-01):** **`reachable_tiles`** is `[[q, r], ...]`, sorted, for display: how far the unit's movement points last this turn, without its own tile; empty when it cannot move. Other units and enemy cities do not count, so a tile here can be taken: the `move_unit` rows tell where it can go.
- **Selected owned unit, attack strengths (2027-01-01):** **`attack_strengths`** has one row per served `attack_unit` and `attack_city` target, for display: `{"target": [q, r], "attack", "base", "height", "wounded", "defence"}`. `attack` is the strength of the blow, `defence` the attacker's against the blow in return. `actions` is unchanged. World `attack_unit` and `attack_city` events carry the same two as `attacker_strength` and `attacker_defence` ([ACTIONS.md](ACTIONS.md), "High ground").
- **Selected owned city (N8b):** a known city owned by `actor_id` is a valid selection and returns submit-ready **`set_city_production`** rows filtered through the **same world validators the POST path uses** — deterministic legacy order (`none` first when clearing is legal, then lexicographically sorted registry ids). Both `produce_unit:warrior` and `produce_unit:settler` are unlocked from the start, each building project once its owner has its tech (`build:hearth`: Controlled Fire, `build:pottery_workshop`: Pottery Craft, `build:storage_hall`: Seasonal Calendars) and until the city has the building; the already-active project and clearing an empty project are excluded by `project_already_set`.
- **Selection errors** (mirroring legacy precedence): `unknown_unit`, `selection_not_owned`, `unknown_city`, `selection_not_owned_city`. Unknown cities return `unknown_city`; cities owned by another player return `selection_not_owned_city`.

**Hex / coordinates in JSON**

- Unit/city **positions** and similar fields use **`[q, r]`** integer arrays (axial), not objects with string keys.
- Map **`cells`** are a sorted array of objects: `{ "q", "r", "terrain", "landform", "woods" }` with **`terrain`** ∈ `plains` | `water` | `grassland`, **`landform`** ∈ `flat` | `hills`, **`woods`** boolean.
- **`cells`** are sorted by **`(q, r)`**; **`units`** and **`cities`** by **`id`**; **`progress_state.by_owner`** by **`owner_id`**.

**Illustrative `snapshot` (trimmed; full map elided):**

```json
{
  "match_id": "...",
  "schema_version": 2,
  "revision": 0,
  "ruleset": { "id": "stub_v0", "content_hash": "stub", "schema_version": 0 },
  "scenario_id": "prototype_play",
  "scenario": {
    "next_unit_id": 4,
    "next_city_id": 1,
    "lightning_tree_hex": [3, 0],
    "map": { "cells": [{ "q": -6, "r": 0, "terrain": "plains", "landform": "flat", "woods": false }] },
    "units": [
      { "id": 1, "owner_id": 0, "position": [0, 0], "type_id": "settler", "remaining_movement": 2, "current_hp": 100 }
    ],
    "cities": []
  },
  "turn_state": { "players": [0, 1], "current_index": 0, "turn_number": 1 },
  "progress_state": {
    "by_owner": [
      {
        "owner_id": 0,
        "unlocked_targets": [
          { "target_type": "city_project", "target_id": "produce_unit:settler" },
          { "target_type": "city_project", "target_id": "produce_unit:warrior" }
        ],
        "completed_progress_ids": [],
        "science_progress": {},
        "science_observation_flags": {},
        "current_research_id": ""
      }
    ]
  }
}
```

**`next_city_id`:** matches Godot **`Scenario`** with no cities: **`peek_next_city_id()`** is **`_max_city_id([]) + 1` → `1`**.

**Slice C6 — `end_turn` production, food, **ScienceTick**, delivery, movement:** On an accepted **`end_turn`**, order matches Godot **`GameState.try_apply(end_turn)`** through **`ScienceTick`** ( **`ScienceTick.add_observation_bonus_if_eligible`** is **not** implemented on Cloud — lightning / move_unit log coupling only in Godot): (1) **`ProductionTick`**; (2) **`FoodGrowthTick`**; (3) **`ScienceTick`**: resolve target via **`current_research_id`** if set and **ScienceAvailability** says available, else first **`ScienceAvailability.available_for`** (lexicographic); if none, emit **`science_no_target`**; **`delta`** = sum of **`CityYields.city_total_yield` → `science`** over the ending player’s cities; if **`delta == 0`**, no science rows; else emit **`science_progress`** and maybe **`science_completed`** with **`unlocked_targets`** per **`ProgressUnlockResolver.complete_progress`** ( **`progress_definitions`** concrete_unlocks + systemic_effects only); (4) **`turn_state`** advance; (5) **`end_turn`** row (response **`index`**); (6) **`ProductionDelivery`**; (7) movement refresh. **`progress_state`** updates **only** in step (3). No combat, **`attack_unit`**, AI, roads, terrain move costs, or city automation.

**`found_city` (Slice C2):** matches Godot **`FoundCity`**: founding **`position`** must match the settler’s tile; **water** and **already-owned** tiles (any city’s **`owned_tiles`**) and tiles that **already have a city center** are rejected; the **founding unit is removed**; **`next_city_id`** increments; initial **`owned_tiles`** are **center-first** plus passable neighbors on the map not already owned (see `game/domain/actions/found_city.gd`). **`progress_state`** is unchanged; **no** production / food / science tick.

**`set_city_production` (Slice C3):** matches **[ACTIONS.md](ACTIONS.md)** — action **`schema_version` must be `2`**; **`project_id`** is **`"produce_unit:warrior"`**, **`"produce_unit:settler"`**, or **`"none"`** to clear. Non-**`none`** **`project_id`** values require **`progress_state`** unlock (**`city_project`** / **`project_id`**) like Godot **`GameState.try_apply`**. **`apply`** writes **`current_project`** with **`progress: 0`** and **`cost`** from **`CityProjectDefinitions`**; **no** production, food, science, or delivery **on that action** (**Slice C6** runs those ticks on **`end_turn`** only).

### Snapshot schema v1 (historical)

Early Cloud 0.1 prototypes used **`schema_version`: `1`** with only **`turn_state`** and a stub **`ruleset`**:

```json
{
  "match_id": "...",
  "schema_version": 1,
  "revision": 0,
  "ruleset": {
    "id": "stub_v0",
    "content_hash": "stub",
    "schema_version": 0
  },
  "turn_state": {
    "players": [0, 1],
    "current_index": 0,
    "turn_number": 1
  }
}
```

## Submit action (`end_turn`, `move_unit`, `found_city`, `set_city_production`, `attack_unit`)

Use the same **`actor_id`** field as Godot actions (not `actor_player_id`).

**`schema_version` per action:** **`1`** for **`end_turn`**, **`move_unit`**, **`found_city`**, and **`attack_unit`**; **`2`** for **`set_city_production`** (see [ACTIONS.md](ACTIONS.md)).

For **`found_city`**, the wire field is **`position`**: **`[q, r]`** (not `at`). Optional client-only names are **not** read by the server; **`city_name`** is **`Capital`** for a player’s first city, then **`Settlement 2`**, …, matching Godot **`FoundCity.default_city_name_for_owner`**.

### `end_turn`

Snapshots remain **`schema_version`: `2`**; request shape unchanged. **`end_turn`** triggers **Slice C6** side effects (see snapshot section above).

```json
{
  "schema_version": 1,
  "action_type": "end_turn",
  "actor_id": 0
}
```

### `move_unit`

Matches [ACTIONS.md](ACTIONS.md) **MoveUnit** dictionary: **`from`** / **`to`** are **`[q, r]`** and must match the unit’s current tile and a legal adjacent destination.

```json
{
  "schema_version": 1,
  "action_type": "move_unit",
  "actor_id": 0,
  "unit_id": 1,
  "from": [0, 0],
  "to": [1, 0]
}
```

### `found_city`

Same shape as [ACTIONS.md](ACTIONS.md) / **`FoundCity.make`**: **`position`** only (no **`name`** / **`at`** in the authoritative schema).

```json
{
  "schema_version": 1,
  "action_type": "found_city",
  "actor_id": 0,
  "unit_id": 1,
  "position": [0, 0]
}
```

### `set_city_production`

**`schema_version` `2`** only.

```json
{
  "schema_version": 2,
  "action_type": "set_city_production",
  "actor_id": 0,
  "city_id": 1,
  "project_id": "produce_unit:warrior"
}
```

### `attack_unit` (Slice C10)

Matches [ACTIONS.md](ACTIONS.md) **AttackUnit** dictionary: **`attacker_id`** and **`defender_id`** only — **no** **`from`** / **`to`**. Server resolves combat via **`CombatRules.resolve_attack`** (Local Combat 0.1 parity: adjacent **Warrior** vs **Warrior**, deterministic damage, retaliation if defender survives, attacker **`remaining_movement`** set to **`0`**).

```json
{
  "schema_version": 1,
  "action_type": "attack_unit",
  "actor_id": 0,
  "attacker_id": 2,
  "defender_id": 3
}
```

**Accepted** (Slice **C11** adds additive **`event`** — the accepted log row, identical to **`GET .../events`** at **`index`**):

```json
{
  "accepted": true,
  "reason": "",
  "index": 0,
  "revision": 1,
  "snapshot": { "...": "..." },
  "state_hash": "...",
  "event": { "...": "accepted action or end_turn row ..." }
}
```

Rejected responses omit **`event`**, **`snapshot`**, and **`state_hash`**.

**Rejected** (HTTP **200**; **`index`** is **`-1`**; **no** snapshot or event updates). The reasons below are the **legacy (v2) path**; world (`world_map`) rejection reasons are listed in the *World actions (N7a)* section above.

- Common / routing: **`not_current_player`**, **`unknown_action_type`**, **`malformed_action`**, **`unsupported_schema_version`**.
- **`move_unit`**: **`unknown_unit`**, **`unit_not_owned_by_player`**, **`from_does_not_match_unit_position`**, **`movement_exhausted`**, **`destination_not_on_map`**, **`destination_not_adjacent`**, **`destination_not_passable`**, **`destination_occupied`**.
- **`found_city`**: **`unknown_unit`**, **`unit_not_owned_by_player`** (Godot: **`actor_not_owner`**), **`unit_cannot_found_city`** (Godot: **`unit_type_cannot_found`**), **`unit_not_at_position`**, **`tile_not_on_map`**, **`tile_is_water`**, **`tile_already_has_city`**, **`tile_already_owned`**.
- **`set_city_production`**: **`unknown_city`**, **`city_not_owned_by_player`** (Godot: **`actor_not_owner`**), **`unknown_city_project`** (Godot: **`unsupported_project_id`**), **`city_project_not_unlocked`** (Godot **`GameState`**: **`project_not_unlocked`**), **`project_already_set`**.
- **`attack_unit`**: **`unknown_attacker`**, **`unknown_defender`**, **`actor_not_owner`**, **`attacker_not_warrior`**, **`defender_not_warrior`**, **`cannot_attack_own_unit`**, **`defender_not_adjacent`**, **`movement_exhausted`**.

**`end_turn`** structural rejections remain **`malformed_action`** / **`unsupported_schema_version`** / **`unknown_action_type`** as implemented in `server/app/domain/actions/end_turn.py`.

## Event log (JSONL line shape)

Append one JSON object per **accepted player action** and per **engine-generated `end_turn` follow-up** (`production_progress`, `food_growth_progress`, `city_grew`, `science_no_target`, `science_progress`, `science_completed`, `unit_produced`) to `events.jsonl`.

Example — **`food_growth_progress`** (engine):

```json
{
  "index": 1,
  "revision": 2,
  "schema_version": 1,
  "action_type": "food_growth_progress",
  "actor_id": 0,
  "city_id": 1,
  "food_stored_before": 0,
  "food_stored_after": 1,
  "population_before": 1,
  "population_after": 1,
  "total_food": 3,
  "consumption": 2,
  "surplus": 1,
  "growth_threshold": 15,
  "source": "engine",
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:03Z"
}
```

Example — **`city_grew`** (engine):

```json
{
  "index": 2,
  "revision": 2,
  "schema_version": 1,
  "action_type": "city_grew",
  "actor_id": 0,
  "city_id": 1,
  "population_before": 1,
  "population_after": 2,
  "food_stored_after": 0,
  "source": "engine",
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:04Z"
}
```

Example — **`science_no_target`** (engine; no eligible science left for auto-routing):

```json
{
  "index": 1,
  "revision": 2,
  "schema_version": 1,
  "action_type": "science_no_target",
  "actor_id": 0,
  "source": "engine",
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:04Z"
}
```

Example — **`science_progress`** (engine):

```json
{
  "index": 2,
  "revision": 2,
  "schema_version": 1,
  "action_type": "science_progress",
  "actor_id": 0,
  "progress_id": "controlled_fire",
  "delta": 1,
  "total": 3,
  "cost": 6,
  "source": "engine",
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:04Z"
}
```

Example — **`science_completed`** (engine):

```json
{
  "index": 3,
  "revision": 2,
  "schema_version": 1,
  "action_type": "science_completed",
  "actor_id": 0,
  "progress_id": "controlled_fire",
  "unlocked_targets": [
    { "target_type": "building", "target_id": "hearth" }
  ],
  "total": 6,
  "cost": 6,
  "source": "engine",
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:04Z"
}
```

Example — **`production_progress`** (engine, **`schema_version` `1`**; optional **`project_id`** when present on the city project):

```json
{
  "index": 0,
  "revision": 2,
  "schema_version": 1,
  "action_type": "production_progress",
  "actor_id": 0,
  "city_id": 1,
  "project_type": "produce_unit",
  "project_id": "produce_unit:warrior",
  "progress_before": 0,
  "progress_after": 2,
  "cost": 2,
  "source": "engine",
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:05Z"
}
```

Example — **`unit_produced`** (engine; Cloud adds **`project_id`** and **`unit_type_id`** for wire clarity; **`position`** is the city center / spawn hex `[q, r]`):

```json
{
  "index": 2,
  "revision": 3,
  "schema_version": 1,
  "action_type": "unit_produced",
  "actor_id": 0,
  "city_id": 1,
  "unit_id": 4,
  "unit_type_id": "warrior",
  "position": [0, 0],
  "project_type": "produce_unit",
  "project_id": "produce_unit:warrior",
  "source": "engine",
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:10Z"
}
```

Example — **`end_turn`**:

```json
{
  "index": 1,
  "revision": 2,
  "schema_version": 1,
  "action_type": "end_turn",
  "actor_id": 0,
  "turn_number_before": 1,
  "next_player_id": 1,
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:00Z"
}
```

Example — **`move_unit`**:

```json
{
  "index": 1,
  "revision": 2,
  "schema_version": 1,
  "action_type": "move_unit",
  "actor_id": 0,
  "unit_id": 1,
  "from": [0, 0],
  "to": [1, 0],
  "remaining_movement": 1,
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:15Z"
}
```

Example — **`attack_unit`** (Slice C10):

```json
{
  "index": 1,
  "revision": 2,
  "schema_version": 1,
  "action_type": "attack_unit",
  "actor_id": 0,
  "attacker_id": 2,
  "defender_id": 3,
  "attacker_position": [1, 0],
  "defender_position": [0, -1],
  "attacker_strength": 10,
  "defender_strength": 10,
  "attacker_damage_taken": 30,
  "defender_damage_taken": 30,
  "attacker_hp_before": 100,
  "defender_hp_before": 100,
  "attacker_hp_after": 70,
  "defender_hp_after": 70,
  "attacker_killed": false,
  "defender_killed": false,
  "retaliated": true,
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:20Z"
}
```

Example — **`found_city`**:

```json
{
  "index": 2,
  "revision": 3,
  "schema_version": 1,
  "action_type": "found_city",
  "actor_id": 0,
  "unit_id": 1,
  "city_id": 1,
  "city_name": "Capital",
  "at": [0, 0],
  "settler_consumed": true,
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:30Z"
}
```

Example — **`set_city_production`**:

```json
{
  "index": 3,
  "revision": 4,
  "schema_version": 2,
  "action_type": "set_city_production",
  "actor_id": 0,
  "city_id": 1,
  "project_id": "produce_unit:warrior",
  "project_progress": 0,
  "result": "accepted",
  "accepted_at": "2026-05-16T19:00:45Z"
}
```

`accepted_at` is UTC ISO-8601 with `Z`.

## Persistence layout

Under `server/data/matches/<match_id>/` (or `EMPIRE_SERVER_DATA_DIR/matches/...`):

- `snapshot.json` — latest snapshot (overwritten each accept).
- `events.jsonl` — append-only accepted events.

## Out of scope (not yet on server)

Auth, lobby, WebSockets, Godot client harness beyond C10, **`ScienceTick.add_observation_bonus_if_eligible`** (lightning tree / move_unit log coupling), city combat, ranged combat, combat animation (C11), deployment, database.

**Note:** The **Authority pivot** adds capabilities to **`server/`** slice by slice; the **`/v1`** endpoint family and **`try_apply`-mirroring rejection behavior** stay stable as actions are added.
