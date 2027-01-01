# Empire of Minds — Domain map model

**Status (2026-08):** **`WorldMap`** is implemented on both sides — Godot (`game/domain/world/`, slice **N1**) and Python (`server/app/domain/world_map.py`, slice **N5**) — loading packaged canonical content, deriving edges, and exposing projection math. It drives the 3D terrain rendering path (**N3**, `TerrainWorld`), tile anchors and projected UI (**N4**), opt-in **`world_map`** cloud matches with snapshot v3 (**N6**), and server-authoritative world units/movement legality (**N7a**). The **default** entry and runnable legacy loop still use the frozen **`HexMap`** categorical model documented in [Legacy HexMap (frozen)](#legacy-hexmap-frozen) below, until the N9 cutover.

Coordinate contract: [WORLD_COORDINATES.md](WORLD_COORDINATES.md). Map content ownership: [MAP_CONTENT.md](MAP_CONTENT.md). Axial cell identity: [HEX_COORDINATES.md](HEX_COORDINATES.md).

---

## Approved target — `WorldMap` (one canonical authority)

**Decision:** `WorldMap` is the **sole** logical map authority for the 3D world integration phase. There is **no** parallel `HexMap` authority, **no** adapter to keep the deprecated 2D map alive, and **no** deferred unification. Legacy `HexMap` (GDScript and Python) is **frozen** and scheduled for removal in slice **N9**.

Everything that refers to “the map” in gameplay, server state, terrain construction, and presentation must use the same tile and edge identities from `WorldMap`:

- units, cities, improvements, ownership,
- movement and combat legality,
- yields and legal actions,
- scenario setup,
- terrain mesh/collision/overlays (as consumers, never as authority).

### Layered model

| Layer | Owner | Authority | v1 subset | Deferred |
|-------|-------|-----------|-----------|----------|
| 1. Tile identity & coordinates | `WorldMap.tiles` keyed by `(q,r)` | Immutable per map revision | All tiles from source JSON | — |
| 2. Physical tile properties | Tile records on `WorldMap` | Shared world truth | `elevation` (int), `ground_cover` (`open` / `forest`) | soil, moisture, drainage, fertility, rock exposure, geology, other vegetation, accessibility/buildability |
| 3. Edge relations | `WorldMap.edges` | Shared world truth | `smooth` / `cliff` from `\|Δe\| > threshold` + overrides | ravine, river, road/crossing, directional passability |
| 4. Derived terrain metrics | `TerrainMetrics` (planned module) | Deterministic derivation; rule-locked when consumed | — (extension point) | gradient, curvature, ruggedness, prominence |
| 5. Derived classifications | Classifier (planned) | Derived labels for UI/rules/AI | — (extension point) | hill, ridge, valley, plain, rocky slope, wet lowland, fertile plain |
| 6. Mutable match state | Match core (`Scenario` / `GameState` pattern, rewritten) | Authoritative per match | Units, cities, turn state, ownership, id counters, **`MapIdentity`** stamp | World-mutating terraforming rules |
| 7. Capabilities & player knowledge | Progress/science + `KnowledgeState` | Player-scoped where noted | `knowledge` in the match: seen tiles, and what changes on them as last seen (2027-01-01) | Prospecting, discovered geology |
| 8. Improvements & exploitation | Match-state entities on tile/edge ids | Authoritative | — (extension point) | Full improvement catalog |
| 9. Yields & legal actions | Pure functions over layers 1–8 | Derived, authoritative outputs | Movement over edges (N7a, implemented); city yields from `ground_cover` (2026-12-30) | Capability-driven yield content, full balance |
| 10. Presentation | 3D scene: mesh, materials, collision, overlays, UI | Derivative only | TS-08 solver-generated surface (N3); N2 golden for parity | Final materials, full UI catalog |

**Stable identities:**

- **Tile id:** canonical axial `(q, r)` (same as [HEX_COORDINATES.md](HEX_COORDINATES.md)).
- **Edge id (undirected):** a normalized pair of adjacent tile ids. Tile identities are ordered **lexicographically** by `q`, then by `r` when `q` is equal. An undirected edge identity is:

  ```text
  edge_id = (min_lex(tile_a, tile_b), max_lex(tile_a, tile_b))
  ```

  where each tile identity is its canonical axial `(q, r)` coordinate.

  This identity is independent of iteration order, which tile is upper or lower in elevation, smooth/cliff classification, mesh vertices or triangle indices, and presentation or collision geometry. When a rule needs a **directed** edge (e.g. movement from A to B), use the ordered pair `(from_tile, to_tile)` explicitly — do not substitute a sequential edge index.

**Scenario setup** belongs beside the match core: a `ScenarioFactory` takes a `MapIdentity`-resolved `WorldMap` plus a scenario spec (starting units, cities, players). Map factories on the map class itself are **not** carried forward.

### Rendered geometry is never gameplay authority

The continuous terrain mesh, cliff-wall collision triangles, shader output, and sampled surface heights are **presentation derivatives**. Rules must never infer passability, cliff blocking, or tile identity from mesh topology or triangle hits alone.

- **Top-surface hits** resolve to a tile via the coordinate inverse ([WORLD_COORDINATES.md](WORLD_COORDINATES.md)).
- **Cliff-face hits** resolve primarily to **`edge_id`** and both adjacent tile identities, with hit classification distinguishing cliff face from top surface.
- There is **no** universal rule that cliff hits always select the lower tile. Operations that require a tile must define their own deterministic policy, ask the player to target a top surface, or explicitly choose between adjacent tiles.
- Gameplay legality uses authoritative **edge data** on `WorldMap`, not visual geometry.

### Yield direction (replacing category tables)

The new model **retires** fixed intrinsic yield tables keyed by categorical `terrain` / `landform` / `woods`. Old descriptions such as “production from hills” remain **design intent** to translate into physical/capability terms — not schema requirements.

- **Base yields (v1):** simple, potentially flat physical base yields computed deterministically from physical properties.
- **Later divergence** through physical properties, adjacency/edges, civilization capabilities, player-scoped knowledge, discovered geology/resources, improvements, exploitation state, and other deterministic modifiers.
- **`Hill` and similar** are normally **derived classifications**, not primitive terrain truth.
- **Cliffs** are **edge relations**, not a boolean terrain type on one tile.

### Mining from the foot of a cliff (owner direction, 2026-12-30)

Direction only. Nothing is implemented and no values are decided.

- The physical variation of the landscape should affect how the land can be worked and used. Hilly ground and exposed rock can be favourable for mining.
- A tile at the **lower side** of a cliff edge can have a particular mining advantage: people can dig horizontally into the mountainside.
- It is a **directed relation** to that edge and its higher neighbour, read from the logical map: the edge is `cliff` and the neighbour's elevation is greater. It is not a general bonus for every tile beside a cliff; the upper tile does not get it from that edge.
- The advantage is about **access and extraction**. It does not guarantee a valuable deposit, and it does not by itself add base production to unworked land.
- **Technology and prospecting** decide what a player can discover and extract. Deposits exist in the world from the start; they are not created when a tech is learned. Hidden deposits stay server-owned ([MAP_CONTENT.md](MAP_CONTENT.md), "Public vs secret map information").
- It does not make the cliff passable, and territory still cannot grow across it ([CITIES.md](CITIES.md), "Territory in the 3D match").

**Open:** the exact bonus, tech requirements, whether the higher tile must be owned, and how several cliff edges on one tile count.

### Ground cover

Owner decision, 2026-12-30. Forest versus open ground is the first difference between tiles. It is **vegetation**, one property of a tile, not a return to terrain categories: open ground need not be flat, and forest can stand on a slope.

- **Data:** the optional tile property `ground_cover`, `open` or `forest`, in the map content; a tile without it is `open`. It is `WorldTile.ground_cover` on both sides.
- **Effect:** only what a worked tile yields ([CITIES.md](CITIES.md), "City economy in the 3D match"), and that a step into it costs 2 movement points instead of 1 ([MOVEMENT_RULES.md](MOVEMENT_RULES.md)). It never affects elevation, edges, combat, sight, founding or the terrain mesh.
- **Placed by hand on the existing map** (55 of 168 tiles), with forest and open ground beside both starting positions. Heights and cliffs are unchanged.
- **Matches created before this cannot be opened**: a match is bound to the hash of its map file, and there is deliberately no compatibility path. Their files are left alone.
- Clearing or planting forest is later. It would be match state on top of the map, never a change to the map file, and out of sight a player keeps the forest as last seen ([MOVEMENT_RULES.md](MOVEMENT_RULES.md), "Sight and memory").

**Landscape around the map in the 3D match (owner, 2027-01-01).** The map lies in a mountain valley: a ravine right outside the tiles shows where the playable land ends, and ground, massifs and hazy ranges go on beyond it. Presentation only: nothing there is a tile, takes a click or reaches the server. Code: `game/presentation/world/world_surroundings.gd`, and `world_rock_walls.gd` for the rock.

- **Any map.** The outline, holes and separate parts are read from the tiles, and distances, mountains, haze and camera limits grow with the map's size. Nothing is placed by hand, and there is no data to keep per map. Tried on one tile, rings with holes, an L, two islands, a 41 by 5 strip and 919 tiles.
- **Edges.** The drawn map edge and the map's own cliffs leave the hex line by at most 8 % of the hex width (0.139 of 1.732), with rounded corners, a rim that bends into the rock and a foot that meets the ground the same way. Less in narrow passages and at cliff ends. Borders, grid and movement area follow the drawn ground.
- **Unchanged.** Terrain geometry, collision, tile centres, edges and rules. So within that distance of an edge a click can name the tile beside the one it seems to hit.
- **Foothills.** Rocky ground begins a few units outside the ravine, at uneven distances and heights and with low passes, and runs on into the massifs. Its distance is counted from the map's outer shape (convex hull), so long and broken maps have it as near as round ones.
- **Camera (owner, 2027-01-01).** The farthest zoom is where the whole map just fits the window, seen from above from the direction that suits it best: 12.4 on today's map. It is the same for every direction and tilt, so the side view is low. The camera backs out at most 42 % of that distance past the map's edge, which shows the nearest tile with some margin. High up the focus stays a little inside the edge. Turning or zooming back gives the chosen focus again. The start view and Home face the best direction. Code: `game/presentation/world/orbit_camera.gd`.
- **Larger maps, provisional.** A map that would need more than 12.5 gets only a quarter of the rest, so 919 tiles are seen from a little higher and not all at once. To be settled when there is a larger map to play.
- **Cost.** Building it takes about 5 s when a match is opened on today's map, and about 16 s on 919 tiles, where the terrain itself takes 20 s. Saving the result is a possible later step.

**Forest in the 3D match.** `game/presentation/world/world_forest_view.gd` shows logical forest with one repeated spruce model ([origin and import](../game/assets/prototype/3d/nature/spruce/README.md)). The trees **show** the forest and never decide it. They stand on the terrain's own surface, keep clear of the tile centre and the hex edge, and have no collision. A tile with a city shows none; its logical data is unchanged.

Trees are drawn as one MultiMesh per forest tile, all sharing one mesh and material. This was chosen (owner, 2026-12-31) for finer local control and a clear structure. It is **not** proven faster on larger maps; on today's map it measured the same as larger groups. The grouping is presentation only (`_group_of` in the view), so it can change without touching the map or the rules.

Each group picks its own level of detail with Godot's automatic LOD: the original model (2,882 triangles) near the camera, then 1,440, 713, 351 and 173 triangles. Godot's own import made only one simpler level (1,494), which was never shown. A small import step for this model, `spruce_import.gd`, replaces it with these four. The forest uses LOD bias 2.0 (`SPRUCE_LOD_BIAS`, provisional): at 1.0 and 1.5 the trees around a city were visibly simplified at normal zoom, at 2.0 they keep full detail while distant forest is still simplified. Known MVP compromises: slight popping when a group changes level, and the simpler levels have stretched textures, look darker and have small gaps in the simplest one. A general LOD pipeline for other assets is later work.

### Edge classification (locked — N3a)

Shared tile edges are classified **`smooth`** vs **`cliff`** deterministically from the canonical height-level grid:

1. Compute `|Δelevation|` for each undirected neighbor pair.
2. Apply the locked rule from envelope `edge_rule` (reference map: cliff when `|Δ| > cliff_threshold`, default threshold **1**).

**`edge_overrides`** in the envelope is **reserved for possible future use**: override behavior is **not implemented**, and the field must be an **empty array (or absent)** in schema v1 — loaders reject a non-empty list as unsupported. All current classifications come from the height grid plus the locked threshold rule.

**Authority boundaries:**

- Edge classification is **derived** from the logical map — not independently authored terrain geometry.
- The resolved classification may be **stored on `WorldMap`** (`WorldEdge.transition`) for consumers (construction, movement, UI).
- It is **not** a separate terrain authority layer; changing cliffs in presentation or mesh must not feed back into gameplay.
- **Underdetermined hex interior height** (partial-hex boundary condition at cliff corners) belongs to the **N3b height solver contract**, not N3a topology construction.

N3a (`Ts08CutLattice`) consumes **`WorldMap` edges** plus the TS-08 cut/merge rules to build Ω_cut topology only — no continuous height solve. The lattice is held **in memory**; any future persisted lattice cache must be a compact, versioned **binary** format (packed arrays, source `WorldMap` hash, format version, integrity checksum) treated as regenerable derived data — see [MAP_CONTENT.md](MAP_CONTENT.md).

N3b (`Ts08HeightSolver`) consumes the **`WorldMap`** plus the N3a lattice to solve the Stage-2 cut-domain thin-plate heights ([TERRAIN_SURFACE_TARGET.md](TERRAIN_SURFACE_TARGET.md)), including the partial-hex/underdetermined-component gauge convention (analytic constant/plane, deflated CG + exact post-projection). Solved heights are **derived data in memory** — never gameplay authority, never persisted map content. Production solver code never loads N2 or pre-solved terrain; N2 parity lives in tests via a test-only binary height golden. The GDScript solver is the verified reference and default; an **explicit opt-in** native `cg_plain` backend (`EomTerrainNative` GDExtension, N3b.1b) accelerates only the global plain-PCG path with bit-identical results, and fails loudly when the locally built extension is unavailable.

N3c.1 (`Ts08SurfaceGeometry`) consumes the `WorldMap`, the N3a lattice, and the N3b solved heights to emit **packed surface geometry**: the accepted top surface (Y-up triangles, smooth normals) plus Stage-3a cliff-wall polygons ported from the accepted Python helper. Walls exist **only along authoritative `WorldMap` cliff edges** and stay separately identifiable face records (cliff pair, segment, oriented node indices, height delta) so future wall materials and collision never infer cliffs from slope. All of it is **derived data in memory** — presentation derivatives, never gameplay authority.

**Derived terrain cache (approved contract — format not designed or implemented yet):**

- **Fixed (authored/reference) maps** may ship with prebuilt derived caches (lattice/heights) so players do not pay solve cost for content that never changes.
- **Future procedural maps** generate terrain at runtime on cache miss; an **exactly identical previously generated map** may reuse its cache.
- **Cache identity** includes the actual `WorldMap` content (content hash), plus generator version, generation parameters, and cache format version — never map name alone.
- **`WorldMap` remains authoritative**: a cache is regenerable derived data (compact, versioned binary with integrity checksum, per the lattice-cache direction above), never canonical content, and never a terrain authority. On identity mismatch the cache is discarded and terrain is re-solved.

See [MAP_CONTENT.md](MAP_CONTENT.md) for yield/knowledge boundaries and [DECISION_LOG.md](DECISION_LOG.md) for the approved direction.

### Snapshot v3 (implemented N6; units added in N7a)

Snapshots of the opt-in **`world_map`** match kind carry **`MapIdentity`** (`map_id`, `schema_version`, `content_hash`) plus **mutable match state** (`revision`, `turn_state`, **`units`** since N7a — deterministic rows sorted by id, `{"id", "owner_id", "position": [q, r], "type_id", "current_hp", "has_attacked", "remaining_movement"}` with the combat fields added by N7g.1; `player_factions` after auto-start). Snapshots do **not** repeat any immutable tile or edge from the canonical map — the client loads the canonical content matching the identity and verifies the raw-byte hash; mismatch or missing content **fails explicitly** with no fallback (`game/cloud/world_snapshot_bootstrap.gd`). The server applies the same fail-closed identity verification before mutating any world match: every supported world action reloads the canonical content and requires exact `MapIdentity` equality, else HTTP 500 with no state change (`world_match.resolve_world_map_for_snapshot`). Legacy matches keep snapshot v2 unchanged until N9. `POST /actions` gained its world path in N7a (`move_unit`, `end_turn`; `attack_unit` since N7g.1 — see [MOVEMENT_RULES.md](MOVEMENT_RULES.md)) and `legal-actions` serves world matches since N7b (seat-token gated, read-only) — no 409 guards remain. Planned **additive** v3 growth ([PHASE_PLAN.md](PHASE_PLAN.md) “Planned N7d–N8d”; unit `current_hp` + the per-turn attacked flag already landed with N7g.1): `cities` + `next_city_id` (N8a), city `current_project` (N8b), `next_unit_id` (N8c) — mutable match state only, never embedded terrain. Details: [MAP_CONTENT.md](MAP_CONTENT.md), [CLOUD_API_V0.md](CLOUD_API_V0.md).

### Planned module ownership (names provisional)

| Module | Responsibility |
|--------|----------------|
| `game/domain/world/world_map.gd` | Sole logical map authority |
| `game/domain/world/hex_world_projection.gd` | [WORLD_COORDINATES.md](WORLD_COORDINATES.md) math |
| `game/domain/world/map_content_loader.gd` | Envelope v1 → `WorldMap` + `MapIdentity` |
| `game/domain/world/ts08_terrain_math.gd` | TS-08 construction math (scalar float64; Python-compatible `pos_key`) |
| `game/domain/world/ts08_cut_lattice.gd` | TS-08 Stage-0 cut-lattice topology from `WorldMap` (N3a) |
| `game/domain/world/ts08_height_solver.gd` | TS-08 Stage-2 cut-domain thin-plate CG height solve (N3b) |
| `game/domain/world/ts08_surface_geometry.gd` | TS-08 surface geometry: top surface + Stage-3a cliff-wall faces as packed data (N3c.1) |
| `server/app/domain/world_map.py` | Python mirror (N5) — **implemented**; loaded via `server/app/domain/map_content_loader.py`; separate from frozen legacy `HexMap`; wired into opt-in `world_map` matches via `server/app/domain/world_match.py` (N6, snapshot v3); movement legality authority for world actions (N7a, `server/app/domain/world_actions.py`; starting units in `server/app/domain/world_scenario.py`) |

Presentation modules under `game/presentation/world3d/` consume `WorldMap`; they do not own map truth.

### Terrain input vs generated surface (locked)

| Role | Authority | Notes |
|------|-----------|-------|
| Canonical 2D map + elevation levels | **Authoritative terrain input** | `content/maps/` → **`WorldMap`** |
| TS-08-equivalent solver | **Production construction path** | Generates continuous surface from input |
| N2 reference dataset | **Derived golden** | Parity testing/audit only; not production source |
| Mesh / collision / sampled Y | **Presentation derivative** | Never gameplay authority |

An optional N3 checkpoint that loads the N2 pre-solved dataset for early visual parity is **temporary only** — not target architecture. Details: [PHASE_PLAN.md](PHASE_PLAN.md), [MAP_CONTENT.md](MAP_CONTENT.md), `content/terrain/reference/README.md`.

---

## Legacy HexMap (frozen)

The following **still exists in the repository today** but is **deprecated, frozen, and scheduled for removal** (slice N9). New work must **not** extend it or build adapters for it.

### What is legacy

| Component | Location | Current behavior |
|-----------|----------|------------------|
| **`HexMap`** | [game/domain/hex_map.gd](../game/domain/hex_map.gd), [server/app/domain/hex_map.py](../server/app/domain/hex_map.py) | Categorical `Terrain` (PLAINS, WATER, GRASSLAND), `Landform` (FLAT, HILLS), optional `_woods`; **no elevation** |
| **Category yield tables** | [game/domain/city_yields.gd](../game/domain/city_yields.gd) | Fixed terrain × landform × woods production |
| **Snapshot v2 cells** | [server/app/domain/snapshot.py](../server/app/domain/snapshot.py) | `{q, r, terrain, landform, woods}` |
| **2D map renderer** | [game/presentation/map_view.gd](../game/presentation/map_view.gd), [HexLayout](../game/presentation/hex_layout.gd), overlays, fake-perspective camera | 2D projected map; polygon picking |
| **Rules coupled to categories** | [MovementRules](../game/domain/movement_rules.gd), [FoundCity](../game/domain/actions/found_city.gd), [TerrainRuleDefinitions](../game/domain/content/terrain_rule_definitions.gd) | WATER impassable; hills are presentation-only tags |

**Breakage during migration is acceptable.** The 2D map path may stop working as `WorldMap` lands; that is intentional.

### Legacy representation (reference only)

- Storage: `Vector2i(q, r)` → terrain enum; parallel `_landforms`, `_woods`.
- Factories: `make_tiny_test_map()` (7 hexes), `make_prototype_play_map()` (~220–750 cells with curated land/water/woods).
- Query API: `has`, `terrain_at`, `landform_at`, `has_woods`, `coords`, `size`.

Full Phase 1.2–5.x presentation notes for the 2D map remain in git history and phase docs ([PHASE_PLAN.md](PHASE_PLAN.md), [RENDERING.md](RENDERING.md)); they describe **historical implemented behavior**, not the target architecture.

### What may be reused from legacy code

Reuse is justified by **suitability**, not backward compatibility:

- **`HexCoord`** axial deltas and distance — orientation-neutral; gains geographic meaning under [WORLD_COORDINATES.md](WORLD_COORDINATES.md).
- **Action-in / state-out pattern** (`GameState.try_apply`, action dicts) — preserved; validators rewritten against `WorldMap`.
- **`PlayerVisibilityState`** explored-set pattern — extended toward player-scoped knowledge.
- **Server transport** (POST action, GET snapshot) — preserved; snapshot shape replaced in N6 (snapshot v3); legacy v2 retired in N9.

---

## Layer boundary

Code under `game/domain/` must not depend on Godot scene nodes, rendering, UI, input, networking, or LLMs; see [game/domain/README.md](../game/domain/README.md).

---

## Related documents

| Topic | Document |
|-------|----------|
| World embedding & elevation | [WORLD_COORDINATES.md](WORLD_COORDINATES.md) |
| Map content & `MapIdentity` | [MAP_CONTENT.md](MAP_CONTENT.md) |
| Terrain construction (TS-08) | [TERRAIN_SURFACE_TARGET.md](TERRAIN_SURFACE_TARGET.md), [TERRAIN_MODEL.md](TERRAIN_MODEL.md) |
| Legacy deprecation policy | [CURRENT_ARCHITECTURE.md](CURRENT_ARCHITECTURE.md) § Legacy map systems |
| Implementation slices | [PHASE_PLAN.md](PHASE_PLAN.md) — 3D Map and World Integration (N0–N9) |
