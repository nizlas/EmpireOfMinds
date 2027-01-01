# Empire of Minds — Movement rules (Phase 1.5 + **5.2.5** MP v0; **N7 world movement v1**)

## World movement v1 (N7a — `world_map` matches, server-authoritative)

World movement is implemented server-side in `server/app/domain/world_actions.py` and is **entirely separate** from the legacy `MovementRules` below (no `HexMap`, no `Scenario`, no adapter). Legality comes **exclusively** from the authoritative Python `WorldMap` loaded from canonical content ([MAP_MODEL.md](MAP_MODEL.md), [MAP_CONTENT.md](MAP_CONTENT.md)):

1. The destination tile must **exist** on the `WorldMap`.
2. The destination must be **adjacent** via the canonical axial neighbor deltas (`DIRECTIONS` in `server/app/domain/hex_coord.py`, parity with `hex_coord.gd`).
3. The derived edge between the tiles decides traversal: a **smooth** edge permits movement; a **cliff** edge blocks it (`destination_cliff_blocked`). A **missing edge record** between existing adjacent tiles rejects **fail-closed** (`destination_edge_missing`) — it is never treated as passable.
4. The destination must have **room** for the unit, and for its escort partner (`destination_occupied`): see "Two units on a tile" below.
5. The destination must not be an **enemy city** (`destination_enemy_city`); its tile is entered only by capturing it ([CITIES.md](CITIES.md)).

**Movement points (owner, 2026-12-31; `server/app/domain/movement_points.py`):**

- A unit's budget is its type's `max_movement`, today **2** for Warrior, Settler and Bronze-Armed Warrior. A step costs **1** onto open ground and **2** into forest (owner, 2027-01-01; the default for every unit type). Without points left a step rejects `movement_exhausted`; with too few for that tile, `not_enough_movement`.
- Only the entered tile counts: leaving forest costs what the next tile costs. A city's own tile costs 1 even where the map has forest, as no trees stand there.
- The budget is filled when the owner's own turn begins, never during the opponent's turn. A newly produced unit starts full.
- An attack needs at least **1** point and uses up all that is left, in forest too. One attack per own turn, and no movement after it. Moving onto a defeated defender's tile is part of the attack, not a step.
- Founding a city needs no point.
- The points left are stored in the match (`remaining_movement`), so reopening a match gives none back. A unit saved before this reads as full, or as spent if it has attacked this turn.
- **Reach (owner, 2027-01-01):** for a selected unit the server tells how far its movement points last this turn (`reachable_tiles`). Only terrain, cliffs and points count, not who stands there: other units and enemy cities are left out. The client draws one line around these tiles and works out nothing itself. Where the unit can actually go is decided by the step rules, so a taken tile inside the line cannot be entered.
- **A whole way in one action (owner, 2027-01-01):** a move may hold the tiles it passes (`path`). Each step is judged and paid by the rules above. The server serves one way for every tile the unit can get to this turn: the one that leaves most points, then the one with fewest steps. What the player knows decides whether the way can be ordered. If something unseen stands in it, the unit stops before that tile and the steps taken stand. What is seen from each tile passed is remembered.
- **Moving in the client:** press and hold on a tile within reach, or on the unit's own, and the way is shown as a dashed line with a ring at its end. Releasing within reach goes there. Releasing outside the reach or on the unit's own tile, or a right click, calls it off and costs nothing. Moves over several turns are not built.

**Two units on a tile (owner, 2026-12-31; `server/app/domain/tile_occupancy.py`):**

- A tile holds at most one military unit and one civilian or support unit, both of the same player. Two of the same kind never share a tile. Each type's slot is `tile_slot` in the server's unit definitions, the client's `category`.
- The same rule decides steps, where a finished unit is delivered, and taking a tile in combat. A settler in a city therefore does not block the delivery of a warrior there.

**Escort (owner, 2026-12-31):**

- Own units sharing a tile can be linked with `set_escort`, and the link ended the same way. Sharing a tile is not a link in itself.
- When either linked unit takes a step, both do. Both must have room and the points for the tile, and both pay; otherwise neither moves (`escort_movement_exhausted`). Unlinked units move separately.
- Linking and unlinking are free and give no points or attack back. The link is saved with the match, as `escorted_by` on the civilian unit.
- The link ends when the settler founds a city or when either unit dies or changes owner. Combat with an escort, and capture: [ACTIONS.md](ACTIONS.md), "Escort and capture".

There are no moved flags, water/terrain-category passability, or moves over several turns on the world path. **No mesh, collision, sampled height, or presentation anchor ever decides legality.** The full first-failure rejection order and wire contract live in [CLOUD_API_V0.md](CLOUD_API_V0.md); the action inventory lives in [ACTIONS.md](ACTIONS.md). Clients never compute world legality (N7b, implemented, serves it via `legal-actions`). **N7g.1 (implemented 2026-08-07; contract locked 2026-08-06):** a unit that has attacked this turn can neither move nor attack again until its owner's next turn (per-unit `has_attacked` flag, rejected as `unit_already_attacked`, cleared for all units on every accepted world `end_turn` — see [CLOUD_API_V0.md](CLOUD_API_V0.md)); movement itself stays budget-free, including moving before an attack.

### Sight and memory

Approved by the owner, 2027-01-01, for the 3D match. **Implemented, on the server:** the sight rule and each player's memory (step 1), and that each player is sent only what they know ([CLOUD_API_V0.md](CLOUD_API_V0.md), "What a player is sent") (step 2); in the client, the mist over unseen land and the dimming of remembered land (step 3).

**Sight** (`server/app/domain/world_sight.py`, the one rule; forest and units never block):

- A unit sees two steps. A city sees its own land and one step beyond it. A player sees what any of their units and cities sees.
- Sight is the straight line between tile centres decided for ranged combat ([ACTIONS.md](ACTIONS.md), "Ranged combat", point 6).
- In addition, land on a cliff that rises above the viewer is not seen from below. From above one sees down. A long way up without a cliff hides nothing.

**Memory** (`server/app/domain/player_knowledge.py`, stored in the match):

- What a player has seen is never forgotten.
- **Out of sight, everything changeable is known as the player last saw it:** borders and cities today, and by the same rule later felled or grown forest, improvements and whatever else can change. `tile_facts` is the one list of such things.
- **The edge of the mist (owner, 2027-01-01).** One step beyond what a player sees now, by the same sight rule, lies a tile in half mist. If it has never been seen, what stands there is glimpsed: units, buildings and borders, without name, HP or strength. Nothing glimpsed can be attacked. Units are glimpsed only while someone of the player's is that near. When they leave, the units are gone and the tile stays as last glimpsed, without being updated. Nothing on a cliff above is glimpsed from below, and explored land gives no glimpse of units.
- **Borders go a little further (owner, 2027-01-01):** who has seen or glimpsed part of a foreign realm also knows how its true border runs on: along the land known to the player, and one tile deeper. It tells whose that land is and nothing else of it, and is kept as last seen. Of a realm never seen nothing is told.
- A change out of sight is learned of only by seeing the tile again. Until then nothing tells the player that the memory is old.
- A player's own land is always in sight, so it is always up to date, whoever caused the change.
- Units are never remembered. They are known only while they are seen.
- What a player could see just before or just after an action counts, so a unit that falls still saw the fight.

**What follows from it:** one can attack only what one sees, by any own unit or city, and later shoot by the same rule. The movement area counts with what the player knows, while a step costs what is true. When a match is over both players see all of the map. A match in progress starts its memory with what the players see then.

**How it looks** (`game/presentation/world/world_mist.gd`, drawn by `world_mist_effect.gd`; it only draws what the server tells):

- Unseen land lies under mist. At the edge of the mist it begins at the tile's nearest side and thickens across it.
- Land seen before but not in sight now is slightly dimmed, without mist (`in_sight` in the player's `knowledge`).
- When a match is over the whole map is clear. The mist in the ravine around the map is scenery and always stays.

Everything below this section is the **frozen legacy path** (retired in N9).

## Where rules live

- **`MovementRules`** ([game/domain/movement_rules.gd](../game/domain/movement_rules.gd)) is **`RefCounted`** domain code with **static** query methods only — **no** instance state, **no** `Node`, **no** rendering, **no** input.
- Legality is **not** implemented on **`Scenario`** (data bundle) or **`Unit`** (value object) so rule logic does not accumulate on immutable aggregates.
- **`HexMap`** and **`Terrain`** remain **tags only** in the map model; interpreting terrain for movement happens **here**, not inside `HexMap`.

## Phase 1.5 rule: one-step legal destinations

**`MovementRules.legal_destinations(scenario, unit_id) -> Array`** returns a list of **`HexCoord`** cells the unit could move into in **one** step, given:

1. The cell is a **neighbor** of the unit’s current `position` (`HexCoord.neighbors()` order is irrelevant; the result is a set of coords).
2. **`scenario.map.has(coord)`** — destination exists on the map.
3. **`TerrainRuleDefinitions.is_passable_hex_map_value(scenario.map.terrain_at(coord))`** — destination terrain must be **passable** per [terrain_rule_definitions.gd](../game/domain/content/terrain_rule_definitions.gd) (today **`plains`** passable, **`water`** not). Definitions include **`movement_cost`**, which is **metadata only** in **3.2** and does **not** change one-step range.
4. **`scenario.units_at(coord).size() == 0`** — destination is **not occupied** by any unit.
5. **Phase 5.2.5:** the unit’s **`remaining_movement >= 1`**. If exhausted, **`legal_destinations`** is **`[]`** (noMP-aware selection / **`LegalActions`**).

**`FoundCity.validate`** still uses **`tile_is_water`** against **`HexMap.Terrain.WATER`** directly; routing founding through **`TerrainRuleDefinitions`** is **deferred** so city and movement rule modules stay independently testable for now.

**Phase 3.2 (implemented):** passability is **global** (not unit-type-specific); unknown enum values fail **closed** as impassable.

Returns **`[]`** if `scenario` is **`null`**, **`unit_id`** is unknown, or the unit is missing from the scenario.

**Phase 5.2.5 (implemented):** each accepted **`MoveUnit`** deducts **1** from **`remaining_movement`** (flat step cost **regardless of terrain**). **`TerrainRuleDefinitions.movement_cost`** remains **metadata** for future slices — it does **not** affect **`MoveUnit`** spend or **`legal_destinations`** yet. **`max_movement`** comes from **`UnitDefinitions`**; MP is refilled when an owner **becomes** the current player (see **`Scenario.with_refreshed_movement_for_owner`**, **`GameState.try_apply`** after **`end_turn`**).

**No** pathfinding beyond one hex per action, **no** multi-hex paths in one **`MoveUnit`**. **`MoveUnit`** validation **reuses** this destination set for legality; **state change** is **`MoveUnit.apply`** + **`GameState`** (see [ACTIONS.md](ACTIONS.md)).

## Layer boundary

`game/domain/movement_rules.gd` must not reference Godot scenes, `_draw`, input, or assets. See [game/domain/README.md](../game/domain/README.md).

## Explicitly deferred

- Range > 1 **per accepted `MoveUnit`** (still one hex per action), **consuming** **`TerrainRuleDefinitions.movement_cost`** for legality or path budget (today flat **1** only), roads, railways.
- Stacking, zone of control, friendly/enemy blocking beyond “occupied”.
- Pathfinding (A*, etc.).
- Turn ownership (“only current player may query”) — Phase 1.7+.
