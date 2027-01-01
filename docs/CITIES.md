# Empire of Minds — Cities (domain, Phase 2.1+)

## World cities (N8a–N8c done — server-authoritative, `world_map` matches)

The opt-in **`world_map`** match path has server-owned world cities. **N8a** (Done; manual/visual gate PASS 2026-08-08): world `found_city`, settler consumed, additive snapshot v3 `cities` + `next_city_id`, city rendering/selection at the N4 anchors. WorldMap city presentation (`WorldCitiesView`) shows every city as the Ancient Era group **main building, house and storage** from `WorldCityVisualCatalog.CITY_GROUP`, one slot each under `LayoutRoot` at the N4 center-pin city root. The group is the city's look for now, **not three gameplay buildings**: it grants nothing and no city data mentions it. Gameplay buildings are the city row's `building_ids` (palace in the capital, and **Hearth**, see [PROGRESSION_MODEL.md](PROGRESSION_MODEL.md) "Research in the 3D match"); they have no map model. All three stand upright, with `MAIN_BUILDING_SCALE` (**0.28** for terrain S=1), hex-aligned deterministic `LayoutRoot` yaw from city id, slot offsets (main **0.40 × hex radius S**) rotating with that yaw, and entrances toward the city center. Height per building comes from `world_city_building_placement.gd`, which samples the ground under that building's own footprint: the floor (top of the authored stone foundation, `floor_height` in the catalog) is never below the highest ground at the walls, and the foundation goes into the ground, deeper on the uphill side. Nothing is flattened or tilted. **Known limit:** where the ground under a building varies more than its foundation is tall (about 0.080 wu main, 0.031 house, 0.048 storage), the base cannot reach the lowest ground and a gap shows on the downhill side; the view logs `FOUNDATION TOO SHORT`. On the reference map, over all tiles and yaws, the foundation reaches in 66 % (main), 44 % (house) and 70 % (storage) of cases. World unit `MODEL_ROOT_SCALE` is **0.30**. Do not reuse the humanoid unit scale 0.5, the deprecated legacy `model_scale_3d = 800`, or the old complete-village marker scale 5.0; the frozen HexMap path still uses `ancient_village` via `warrior_3d_unit_experiment.city_scene_path`. City labels (`game/presentation/world/world_map_labels.gd`, shared with the units) show name and owner colour over every city, and production with progress only over cities owned by the player this client acts as; in one-PC debug that follows the controlled player. This is display only: the snapshot itself still carries every city's `current_project`. Dev-only visual preview: `game/dev/city_asset_preview/city_asset_preview.tscn` (synthetic presentation rows only — never server/map content; the buildings and their placement are the match's own `WorldCitiesView`, with nothing added by the scene). **N8b** (Done; manual/visual gate PASS 2026-08-08; its fixed production and costs were replaced on 2026-12-30, see "City economy in the 3D match"): flat yields v2 constant + world `set_city_production` — locked 2026-08-06: flat production **1 per city on each accepted owner `end_turn`**, reading no tile properties, with **no unlock gating** — both `produce_unit` projects always selectable; yield value and the 2/2 registry costs are explicitly balance placeholders. **N8R** (Done; architectural review PASS at `709810c`): founding/production use one canonical core. **N8c** (Done; manual/two-client runtime gate PENDING): authoritative production processing + deterministic unit delivery on the same canonical tick/delivery loop — **locked 2026-08-06 to legacy-equivalent timing**: the owner's `end_turn` ticks production before the turn advances; completed units are delivered when the owner next becomes current (additive `next_unit_id`; city tile if it has room for the unit ([MOVEMENT_RULES.md](MOVEMENT_RULES.md), "Two units on a tile"), else first smooth-adjacent tile with room in `DIRECTIONS` order, else deferred with retained progress). Full contracts and explicit non-goals of N8 (territory, population, growth and food came later, see below): [PHASE_PLAN.md](PHASE_PLAN.md) “Planned N7d–N8d”. World city naming reuses the canonical rule (`Capital`, then `Settlement 2`, …). Absence of the old deprecated Scenario/HexMap gameplay menus is expected and approved — that obsolete UI must remain disconnected.

### Territory in the 3D match

Server rule: `server/app/domain/city_territory_rules.py`. The city row stores its tiles as `owned_tiles`, centre first.

- A city may own a tile only when **both** hold: its **geometric** hex distance from the centre is within the radius (as the crow flies, obstacles ignored), **and** a chain of the city's **own** tiles joins it to the centre over **continuous** (`smooth`) edges. That chain may be longer than the radius, but every tile on it must also lie within the radius. Edges come from the WorldMap's own classification, never from rendered slope or sampled height.
- **Founding gives radius 1**, searched inside radius 1 only: a neighbour behind a cliff belongs to the city if another owned neighbour connects it, otherwise not.
- **Radius 3 is the limit for later expansion.** The rule helpers take it (`MAX_RADIUS`, `is_valid_territory`), but no expansion exists and no extra tiles are handed out. Example: a tile two steps away over a cliff is possible once the city's territory reaches around the cliff.
- No tile has two owners and a city never takes another city's tile, its own player's cities included. Every city owns its centre, so a city cannot be founded on owned land (`tile_already_owned`). There is no other minimum distance.
- **Matches saved before territory:** the server derives the start territory when the match is read, in city-id order with every city centre and stored territory reserved first. It is stored with the next accepted action. Reading writes nothing, so finished matches and their results stay as they are.
- Territory decides which tiles a city can work (next section). It has no effect on research, movement or combat.

Client: `game/presentation/world/world_ground_overlay.gd`, only from the served `owned_tiles`.

- **Realm border:** the outline of the union of a player's cities, in the owner's colour with a dark rim, both on the owned side. No line between a player's own cities. Where the outline goes from one owned tile to a lower one, the line runs on down the cliff, so it is closed. A foreign realm that the player has seen some of is drawn with its true border, a little on into the unseen land, so that the line runs into the mist instead of stopping ([MOVEMENT_RULES.md](MOVEMENT_RULES.md), "Sight and memory").
- **Selected city:** a pale tint over that city's own tiles, no line of its own.
- **Movement area:** a pale gold line as far as the selected unit's movement points last this turn, whoever stands there ([MOVEMENT_RULES.md](MOVEMENT_RULES.md)), a little inside the outline and closed down cliffs in the same way. It replaced the line along the map's edge (owner, 2027-01-01): the ravine shows that by itself.
- **Selection:** a gold ring on the ground around the selected unit or city, with two fine woven threads inside it and a light that wanders slowly around. It goes out while the unit walks and lights up where it arrives. It replaced the blue diamond (owner, 2027-01-01).
- **Target:** with a unit selected, a red ring of the same kind, with points closing in, around the enemy unit or city the pointer is over, if the unit can attack it now. A click there attacks. It replaced the red squares on all targets (owner, 2027-01-01). Pointing at the figure counts as pointing at its tile.
- **Route:** while a move is held, a dashed line along the tiles the unit would pass and a ring where it would stop, in the same gold. It replaced the green symbols on the tiles beside the unit (owner, 2027-01-01).
- **Hex grid:** button **Grid** or key **G**, off from the start, local display only.
- All of it is drawn on copies of the terrain's own triangles, so it follows height and curvature. The lines down a cliff are drawn on copies of the shown rock. Nothing else crosses the gap.

### City combat in the 3D match

Ordered by the owner, 2026-12-31. **All values are provisional and not balanced.** Server rules: `server/app/domain/city_combat_rules.py`; the exchange is the shared combat formula ([ACTIONS.md](ACTIONS.md)).

| Item | Value |
|---|---|
| City HP | 150; a captured city starts at 50 |
| Base defence | 20, whatever HP the city has left |
| Garrison bonus | `floor(0.5 * base defence strength * HP / max HP)` of the owner's military unit on the tile; no minimum, 0 for units that cannot fight |
| City healing | +10 at every start of the owner's turn, also under attack |
| Healing of the owner's units on the tile | +10 at the same time, only if the city was not attacked since the previous such start |

**Attack.** `attack_city` is melee by a Warrior or Bronze-Armed Warrior under the rules of an ordinary attack: a point and an attack left, no cliff, and an escorted unit that can follow. The city loses HP first. It strikes back if it has HP left. It never attacks by itself. An attacker on a higher tile gets the high ground bonus ([ACTIONS.md](ACTIONS.md)).

**Shield.** Every attack on the tile hits the city. Units there cannot be attacked or captured, and the garrison takes no damage. An enemy city's tile is entered only by capturing it, also when the city stands at 0 HP. A city at 0 HP keeps its owner until such an attack takes it, without a blow in return, and it can heal. With melee only, no city is left at 0; ranged combat would make it possible.

**Capture** happens in the attack that brings the city to 0 HP, as one change:

- The attacker, with its escorted unit, takes the tile and has 0 movement. The garrison is destroyed. A settler there is captured by the rules of [ACTIONS.md](ACTIONS.md), "Escort and capture".
- The city changes owner with its tiles, name and buildings, which work without their techs. Population falls by 1, never below 1. Food store, locked tiles and project are cleared, a finished but undelivered project too. Other units on its land stay with their owner. Techs and research do not move.
- It yields no food, production or research at the end of the turn it was captured in (`captured_in_turn`). A city that was only attacked yields as usual.

**Palace.** Every player with a city has exactly one. It never comes with a captured city. A loser who still has cities gets it, free, in the one with the lowest id. A player whose only city is the captured one gets it there. Recapturing an old capital does not bring it back. A player without cities has no research income, keeps techs, progress and choice, and gets a Palace with the next city.

**Elimination.** After an attack or capture both players are checked. A player without a city, a settler and a Warrior or Bronze-Armed Warrior is out, and the other units are removed. The last player left wins, also when the player's own last unit dies attacking. There is no time limit for a player without cities. Victory by Exoplanet Expedition works as before.

**Older matches.** A city saved without HP reads as 150. Matches where an enemy unit already stands in a city have no special rule and do not suit a test of these rules.

**Known balance risks.** Computed for units that all start at 100 HP, attack once per own turn, strongest first, against a city healing 10 per turn:

| Attackers | Empty city | Warrior garrison, 100 HP |
|---|---|---|
| 2 Warriors | fail (18 HP left) | fail (78 left) |
| 3 Warriors | captured turn 2 | fail (27 left) |
| 4 Warriors | captured turn 2 | captured turn 3, one dead |
| 5 Warriors | captured **turn 1** | captured turn 2 |
| 2 Bronze-Armed Warriors | captured turn 2 | fail (18 left) |
| 3 Bronze-Armed Warriors | captured turn 2 | captured turn 2 |

An empty city can fall in one turn. A healthy garrison keeps its full bonus through the whole siege. A player without cities can avoid the end for a long time, and a player who stops answering stops the match.

### City economy in the 3D match

Approved by the owner for playtesting, 2026-12-30. **All values are provisional.** Server rule: `server/app/domain/city_economy_rules.py`.

| Item | Value |
|---|---|
| Starting population | 1 |
| City centre, always and free | 1 food + 1 production, whatever its ground cover |
| Open tile, worked | 2 food |
| Forest tile, worked | 1 food + 1 production |
| Food eaten | 1 per inhabitant and own turn |
| Food needed for the next inhabitant | the 2D formula: 15, 24, 33, 44, ... |
| Production costs | Warrior, Settler, Hearth, Pottery Workshop and Storage Hall 6; Archive Hut and Bronze-Armed Warrior 12 |
| Hearth | +1 production |
| Pottery Workshop, Storage Hall | +1 food each, +2 with both |
| Archive Hut | +2 research for its owner |

- **Yields come from the server's map data** (`ground_cover`, [MAP_MODEL.md](MAP_MODEL.md), "Ground cover"), never from the terrain mesh, a shader or a tree model.
- **Worked tiles.** An inhabitant works at most one tile of the city's own territory, never the centre. A tile has one owner, so no tile counts for two cities.
- **Who works where.** The player can lock inhabitants to tiles; locked tiles come first. The rest are placed automatically: open ground before forest, equal tiles by lowest `q`, then `r`. Which tiles are worked is derived, not stored.
- **There is no population limit.** Inhabitants without a tile are out of work: they give nothing but still eat.
- **Growth.** Surplus food is stored. When the store reaches the threshold the city grows by one, at most one per turn, and the rest of the food stays.
- **Shortage** empties the store, never below 0. Nobody is lost in this version.
- **Production per turn** = centre + worked tiles + finished buildings. The centre's 1 replaced the earlier fixed 1 per city. A building gives its bonus only in its own city, and each kind is built once per city. Production beyond a project's cost is lost.
- **Not changed:** research rules (income from the capital's palace and Archive Huts), combat, movement and founding. A Settler costs no population. Growth never changes the city's borders.

**Order on the owner's `end_turn`.** What each city yields is worked out **once**, from the state before the turn ends:

1. production is added to the current project;
2. food is stored and the city may grow;
3. research;
4. the turn passes, and the next player's finished buildings and units are delivered.

So a new inhabitant works and eats first at the owner's next `end_turn`, and a new building's bonus also counts from the turn after it stands. Nothing is counted on the opponent's turn. Choosing tiles moves no food or production by itself.

**In the client.** Select a city: the panel shows population and people without work, food income, consumption, net and store, and production split into centre, tiles and buildings. **Manage citizens** brings the camera in on the city and shows on every tile its yields and whether it is worked; a padlock marks a locked one. The camera cannot zoom out past where these icons are readable until **Done** or the mode ends otherwise. Click a tile to lock an inhabitant there, click a locked tile to unlock it. When everyone is already locked, the last one moves to the new tile. All numbers are the server's.

**What it does not do yet:** tiles of the same kind are equal, the land cannot be improved, and more cities are always better. Mining, prospecting, forestry, housing and territorial expansion are later.

Everything below is the **legacy (Godot local + Cloud v2) city model**, frozen until its retirement in N9.

## Representation

**`City`** ([city.gd](../game/domain/city.gd)) is a `RefCounted` value object with:

- **`id`**: `int` — unique among cities **within** a **`Scenario`** (enforced at construction).
- **`owner_id`**: `int` — same convention as **`Unit.owner_id`** (see [UNITS.md](UNITS.md)).
- **`city_name`**: **`String`** — **Phase 5.1.15:** display name for the city. **`FoundCity`** assigns the first founded city per owner **`Capital`**, then **`Settlement 2`**, **`Settlement 3`**, … (counting existing cities **of that owner** before append). Tests and tooling may construct **`City`** with an explicit fifth argument; **`""`** means “unnamed” until set. **`SetCityProduction`**, **`ProductionTick`**, and **`ProductionDelivery`** preserve **`city_name`** when rebuilding **`City`** rows.
- **`is_capital`**: **`bool`** — **Phase 5.1.16c:** **`true`** only for a player’s **first** city created by **`FoundCity`** in a save run (tests may set explicitly). **`ProductionTick`**, **`ProductionDelivery`**, and **`SetCityProduction`** preserve it on rebuilds.
- **`building_ids`**: **`Array[String]`** — **Phase 5.1.16c:** v0 **`FoundCity`** appends **`palace`** to the **capital** only; other cities default **empty**. Same rebuild preservation as **`city_name`**.
- **`population`**: **`int`** — **Phase 5.1.17a:** caps **how many** non-center **`owned_tiles`** may contribute **raw terrain** yield into **`CityYields.city_total_yield`** via **`worked_tiles_for_city`**. **`FoundCity`** sets **`population`** to **`1`**; **`SetCityProduction`**, **`ProductionTick`**, **`ProductionDelivery`**, and **`SetCityWorkedTiles`** preserve **`population`** when rebuilding **`City`** rows ( **`FoodGrowthTick`** may increase it on accepted **`end_turn`** — **Phase 5.1.19b**). **5.1.17a:** in **`worked_tiles_mode` `auto`**, that cap is filled by deterministic auto-work. **5.1.19d / 5.1.19e:** in **`manual`**, only valid **`manual_worked_tiles`** (up to **`population`**) contribute; **no auto-fill** for unfilled slots (idle citizens). **No** specialists, housing, happiness, starvation, or full **city screen** in this slice.
- **`food_stored`**: **`int`** — **Phase 5.1.19b:** food banked toward population growth (**`FoodGrowthTick`**); default **`0`**, clamped **`>= 0`**. **`FoundCity`** seeds **`0`**; same rebuild sites as **`population`** preserve **`food_stored`**. **No** starvation or **settler** population cost in v0. Growth threshold per pop: **`15 + (pop−1)×8 + floor((pop−1)^1.5)`** with **`pop`** at least **`1`** in the formula. Consumption: **`2` food per population** per turn toward surplus (**`city_total_yield.food − population×2`**); only **positive** surplus banks **and** may trigger growth.
- **`manual_worked_tiles`**: **`Array`** (**`HexCoord`**) — **Phase 5.1.18a:** explicit worked-tile picks (up to **`population`** entries; order preserved). Meaning is gated by **`worked_tiles_mode`**: in **`manual`**, **`[]`** means **no** worked tiles (citizens idle on the worked-yield layer until the player assigns again). In **`auto`**, this array is **ignored** for yields (see **`CityYields.worked_tiles_for_city`**). Constructor-normalized (**owned**, non-center, deduped **`q,r`**). Mutated only via **`set_city_worked_tiles`** rebuilds (plus **`FoundCity`** seed **`[]`**).
- **`worked_tiles_mode`**: **`String`** — **`City.WORKED_TILES_MODE_AUTO`** (**default**, **`FoundCity`**) vs **`City.WORKED_TILES_MODE_MANUAL`** (any accepted **`SetCityWorkedTiles`**). **`ProductionTick`**, **`ProductionDelivery`**, **`SetCityProduction`**, **`FoodGrowthTick`** preserve the field.
- **`owned_tiles`**: **`Array[HexCoord]`** — **Phase 5.1.16g:** territory footprint; **center hex first**, then other owned cells. Default construction is **`[position]`** only. **`FoundCity`** assigns **center +** valid **radius-1** map hexes (including **WATER**); no overlap between cities; ring tiles already owned are skipped. **Not** culture/border growth — minimal substrate for **auto-worked** yields (**5.1.17a**). **`Scenario`** construction asserts every city owns its center, owned tiles lie on the map, and no tile is owned twice. **Prototype note (5.1.16g.2):** the **expanded** **g.1-lineage** **`make_prototype_play_map()`** (**island** with **full** outer **water**, **NE tongue**, **variegated** terrain, **smaller** **woods** patches) keeps **spatially separated** land anchors (see **`test_prototype_play_map_distribution.gd`**) so **`tile_already_owned`** / **coastal WATER** claims stay easy to exercise in headless tests.
- **`position`**: **`HexCoord`** — city tile; must be on the map and **not** **`HexMap.Terrain.WATER`**.
- **`current_project`**: **`null`** **or** a **primitive** **`Dictionary`** — **Phase 2.3+** current build / production state. **`null`** means **no** project. For **`produce_unit`**, the shape includes **`progress`**, **`cost`**, and **`ready`** (**`bool`**, **`false`** until **`progress` >= `cost`** on an **accepted** **`end_turn`** tick, **Phase 2.4c**). When a **`Dictionary`** is passed to **`City._init`**, the constructor stores **`duplicate(true)`** so later mutation of the caller’s **`Dictionary`** does **not** affect the **`City`**.

**Phase 3.3:** **`current_project`** may include **`project_id`** (e.g. **`"produce_unit:warrior"`**, **`"produce_unit:settler"`**), copied from **`SetCityProduction.apply`** into **`City`**. **`cost`** for that project comes from **`CityProjectDefinitions`**. Completed units’ **`Unit.type_id`** comes from **`CityProjectDefinitions.produces_unit_type(project_id)`** in **`ProductionDelivery`**, with a transitional **`"warrior"`** fallback when **`project_id`** is missing or unknown (legacy **`current_project`** rows).

Cities are **immutable** (no mutators): changes happen only via **`GameState.try_apply`** **player** actions (e.g. **`FoundCity`**, **`SetCityProduction`**) **or** via **engine** steps tied to an accepted **`end_turn`** (Phase **2.4a** **`production_progress`**, see [ACTIONS.md](ACTIONS.md)) that return a **new** **`Scenario`**.

## Scenario bundle

**`Scenario`** holds **`HexMap`**, **`units`**, **`cities`**, and two **replay-safe** counters:

- **`peek_next_unit_id()`** — next **`Unit.id`** to allocate when creating units (defaults to **`max(unit.id) + 1`** when omitted at construction, or **`1`** if there are no units).
- **`peek_next_city_id()`** — next **`City.id`** to allocate (defaults to **`max(city.id) + 1`**, or **`1`** if there are no cities).

**Backward compatibility:** **`Scenario.new(map, units)`** remains valid; **`cities`** defaults to **`[]`**, counters default to **auto** (internal sentinel **-1** triggers max-id computation).

When the **_explicit_** counter arguments are used, they **must** be **strictly greater** than every existing id in the corresponding list. That way, **consumed or removed** ids are never reused after a future action passes the prior counters forward. **Auto** mode is only for fresh bundles where no ids were ever issued beyond the listed objects.

**At most one city per hex** is enforced at **`Scenario`** construction.

The canonical **`make_tiny_test_scenario()`** fixture has **no cities** in Phase 2.1; tests that need cities build a **`Scenario`** with explicit **`City`** instances and valid positions on **`HexMap.make_tiny_test_map()`**.

## Presentation (Phase 2.1)

**[CitiesView](../game/presentation/cities_view.gd)** draws **placeholder diamond** markers from **`Scenario.cities()`** via **`compute_marker_items`**. **[main.tscn](../game/main.tscn)** orders **MapView → CitiesView → SelectionView → UnitsView** so terrain sits under cities, selection under units. **`main.gd`** wires **`cities_view.scenario`** at startup; **`SelectionController`** re-points **`cities_view`** after **accepted** **`FoundCity`** (Phase 2.2b). **`MoveUnit`** alone does not require **`cities_view`** updates unless cities already exist on the map.

**Phase 2.2a:** **`MoveUnit.apply`** ([move_unit.gd](../game/domain/actions/move_unit.gd)) passes **`cities()`** and **`peek_next_unit_id()` / `peek_next_city_id()`** forward into the returned **`Scenario`** so moves do not drop cities or replay counters (see [test_move_unit_preserves_scenario_state.gd](../game/domain/tests/test_move_unit_preserves_scenario_state.gd)). **Future** actions that rebuild **`Scenario`** must use the same explicit pass-forward pattern.

**Phase 2.2b:** **`FoundCity`** ([found_city.gd](../game/domain/actions/found_city.gd)) creates a **`City`** at the founder **unit’s hex**, assigns **`city_id = peek_next_city_id()`**, sets **`city_name`** via **`FoundCity.default_city_name_for_owner`** (**`Capital`** / **`Settlement <n>`**), increments **`peek_next_city_id()` by 1** in the returned **`Scenario`**, and **removes** that **unit** from the unit list. **`GameState.try_apply`** dispatches **`FoundCity`** like other versioned actions; **`FoundCity.validate`** does **not** check **`current_player_id`** (**`not_current_player`** is only the common **`try_apply`** gate).

**Phase 3.1:** **founding** is gated by **`UnitDefinitions.can_found_city(unit.type_id)`** (see [UNITS.md](UNITS.md), [ACTIONS.md](ACTIONS.md)). The **F-key** path in **`SelectionController`** remains a manual presentation entry. **Phase 2.5:** **`LegalActions`** and **`RuleBasedAIPlayer`** may choose **`FoundCity`** and **`SetCityProduction`** from the legal list (see [AI_LAYER.md](AI_LAYER.md)); **no** new action schemas.

**Domain validation (structural only):** founder must **own** the **`actor_id`**, have a **`type_id`** that **can found** (**`UnitDefinitions.can_found_city`**), sit at **`position`**, on **land** (**not** **WATER**), on the **map**, on a hex **without** an existing **city**, and on a hex **not** already in another city’s **`owned_tiles`** (**`tile_already_owned`**, **Phase 5.1.16g**).

## Phase 5.1.16g — City territory foundation (domain)

**Phase 5.1.16g (shipped):** **`City.owned_tiles`** lists **`HexCoord`** cells the city controls (**center first**). **`FoundCity`** claims the **center** plus every **on-map** neighbor at hex distance **1** (including **WATER**); tiles already owned by another city are **skipped** on the ring, and founding on **any** owned tile is **`tile_already_owned`**. **`Scenario`** asserts **no** duplicate ownership, **all** owned tiles exist on the map, and each city **owns its center**. Read-only queries: **`tile_owner_city_id`**, **`city_owning_tile`**, **`tile_is_owned`**, **`tiles_owned_by_city`**. **`ProductionTick`**, **`ProductionDelivery`**, and **`SetCityProduction`** preserve **`owned_tiles`**.

**Phase 5.1.17a (shipped):** **`CityYields.city_total_yield`** sums (**1**) **`city_center_yield`**, (**2**) **`building_yield`** over **`building_ids`**, and (**3**) **`worked_tiles_yield`** — **raw terrain** from up to **`population`** **non-center** hexes in **`owned_tiles`**, chosen by **`CityYields.worked_tiles_for_city`**. **5.1.19e:** if **`worked_tiles_mode == auto`**, tiles are chosen by the **same deterministic auto ordering** as **5.1.17a** ( **`manual_worked_tiles`** ignored ). If **`manual`**, only **valid** **`manual_worked_tiles`** count (owned, non-center, nonzero raw yield, deduped, capped by **`population`**); **no** auto-fill for missing slots — **`[]`** yields **no** worked-tile **raw** contribution. **`city_center_yield`** always counts the city tile separately (center rule). **Phase 5.1.17d:** **`CityYields.yield_breakdown_for_city`** returns those same pieces for inspection; **`CityProductionPanel`** shows a short read-only **Center / Buildings / Worked** line (**no** per-tile list beyond planning markers).

**Phase 5.1.16i (shipped, presentation):** **`CityTerritoryView`** draws a **selected-city-only** **territory** **border** (union perimeter, **two-tone** stroke, **no** interior fill) from **`tiles_owned_by_city`** (**[RENDERING.md](RENDERING.md)**) — **not** an all-cities overlay.

## Phase 2.3 — `current_project` and SetCityProduction (Phase 3.3 registry)

**`SetCityProduction`** ([set_city_production.gd](../game/domain/actions/set_city_production.gd)) updates **one** city’s **`current_project`** via **`GameState.try_apply`**. **Phase 3.3:** the player action carries **`project_id`** (**`schema_version` `2`**); **`PROJECT_ID_PRODUCE_UNIT_WARRIOR`** installs the **`produce_unit`** project shape (**`progress`**, **`cost`** from **`CityProjectDefinitions`**, **`project_id`**, **`ready: false`**); **`PROJECT_ID_NONE`** clears (**`current_project`** becomes **`null`**). **No** **unit** creation when setting production; **`progress`** increments on **accepted** **`end_turn`** (**`ProductionTick`**).

**`SetCityProduction.validate`** does **not** check **`current_player_id`** (**`not_current_player`** is only **`GameState.try_apply`**). Idempotent requests (**`project_already_set`**) are **rejected** (no log).

**Phase 2.5 (AI / legal list):** **`LegalActions`** may emit **`set_city_production`** for cities with **`current_project == null`** when **`SetCityProduction.validate`** passes, in deterministic order (**`produce_unit:warrior`** then **`produce_unit:settler`** when the latter is supported and unlocked). **`RuleBasedAIPlayer`** prefers filling an empty project before movement. **`PROJECT_ID_NONE`** clears are **not** enumerated in **2.5**.

## Phase 2.4a–c — Production on EndTurn (engine)

On **accepted** **`end_turn`**, **`ProductionTick`** ([production_tick.gd](../game/domain/production_tick.gd)) increments **`progress`** by **`CityYields.city_total_yield(scenario, city)["production"]`** (**Phase 5.1.16d**; replaces a fixed **+1**). It may set **`ready: true`** for **`produce_unit`** when **`progress` >= `cost`**; cities with **zero** **production** produce **no** **`production_progress`** event for that turn. **`production_progress`** log lines are appended **before** **`FoodGrowthTick`** (**Phase 5.1.19b**), **`ScienceTick`**, and **`turn_state`** advance; **`end_turn`** is logged after those engine ticks; then **`ProductionDelivery`** ([production_delivery.gd](../game/domain/production_delivery.gd)) runs for the **new** **`current_player_id`**, appending **`unit_produced`** and spawning **Units** (see [ACTIONS.md](ACTIONS.md), [TURNS.md](TURNS.md), [UNITS.md](UNITS.md)). Initial **`GameState`** construction may deliver **`ready`** projects for the opening current player.

**Phase 5.1.19b — `FoodGrowthTick`** ([food_growth_tick.gd](../game/domain/food_growth_tick.gd)): after **`ProductionTick`** for the **ending** player, **`surplus = city_total_yield.food − population×2`** per owned city (**sorted by `city.id`**). If **`surplus > 0`**, add to **`food_stored`**; when **`food_stored` ≥ `growth_threshold(population)`**, increment **`population` by `1`** and subtract that threshold (carry remainder). If **`surplus ≤ 0`**, **no** **`food_stored`** change, **no** starvation, **no** log events. Log: **`food_growth_progress`**, then **`city_grew`** when population increased. **Capital tradeoff (prototype):** **auto** worked tile tends to favor **production** on mixed territory; **manual** assignment of a **high-food** tile increases surplus and **faster** stocking toward growth.

**Phase 3.3:** **`ProductionDelivery`** sets **`Unit.type_id`** via **`CityProjectDefinitions.produces_unit_type`** when **`current_project`** has a known **`project_id`**; legacy rows and unknown ids fall back to **`"warrior"`**. **`produce_unit:settler`** uses this same path — headless **`test_settler_production_flow.gd`** (Phase **5.1.3**) proves end-to-end delivery without engine code changes. **`unit_produced`** log rows stay **unchanged** (**no** **`type_id`** / **`unit_type_id`** on the event yet).

**[CitiesView](../game/presentation/cities_view.gd)** continues to draw cities from **`Scenario.cities()`**. **`SelectionController`** re-points **`cities_view.scenario`** after an **accepted** **`FoundCity`** (see [RENDERING.md](RENDERING.md)).

## Phase 5.1 city yields direction

**Phase 5.1.16c (shipped):** **`CityYields`** ([city_yields.gd](../game/domain/city_yields.gd)) computes **v0** **Food** / **Production** / **Science** / **Coin** from **`HexMap`** terrain, an optional **`HexMap.has_woods`** overlay (prototype disk only today), **city-center** minimums (**Food** ≥ 2, **Production** ≥ 1 from center rule), and buildings (**`palace`**: **+1 Science**, **+1 Coin**, **no** extra **Production**). **5.1.17a:** **`city_total_yield`** also adds **raw terrain** from **auto-worked** non-center **`owned_tiles`** (bounded by **`population`**; deterministic order). **`ScienceTick`** consumes **`CityYields.science_for_player`** per **accepted** **end_turn** science step — not a flat **per-city** constant. **`produce_unit`** **production** remains the **`ProductionTick`** / **`ProductionDelivery`** path; **5.1.16d** **`ProductionTick`** advances **`progress`** by **`CityYields.city_total_yield`** **production** each tick (**founding location**, territory, terrain / woods / center rule affect pacing).

**Earlier 5.1.0 docs** — **`produce_unit`** was the primary **visible** city **production** output; narrative “science” also pointed at **`CompleteProgress`** and project meters.

- The Ancient mini-game **embryo v0** reuses the **existing** **`produce_unit`** **`progress` / `cost` / `ready`** mechanic and **`ProductionTick`** / **`ProductionDelivery`** engine events for **unit production**; **5.1.16c** adds **institution**-style **science** from **`Palace`** (capital) toward **`ScienceTick`**.
- “Science progress” in player-facing descriptions still includes **completing** **`ProgressDefinitions`** sciences via **`CompleteProgress`**, **lightning** bonuses, and (**5.1.16c**) **Palace** baseline **science per turn** when tests/scenarios give the capital the **`palace`** building id.
- The **second** project **`produce_unit:settler`** is minted in **`CityProjectDefinitions`**; it is **default-unlocked** from turn **1** in **`ProgressState.with_default_unlocks_for_players`** alongside **`produce_unit:warrior`** (**Phase 5.1.12d**). Completing **`controlled_fire`** no longer adds that **`city_project`** row (see **[PROGRESSION_MODEL.md](PROGRESSION_MODEL.md)**).

See [PHASE_PLAN.md](PHASE_PLAN.md) **Phase 5.1**, [CORE_LOOP.md](CORE_LOOP.md) **Phase 5.1 embryo intent**.

**Player-facing tutorial:** The **intended** early city economy (worked-tile v0 yields, city-center normalization, capital **Palace** baseline **Science**/**Coin**, era-flexible **Coin** flavor, science-from-institutions principle) is summarized for testers in **[player/city-economy.html](player/city-economy.html)**. That page is **design intent**, not a guarantee of current build behavior.

**Phase 5.1.4:** **[CityProductionPanel](../game/presentation/city_production_panel.gd)** is **presentation-only**: it **never** reads **`CityProjectDefinitions`** or **`EffectiveRules`**; production buttons and gating come **only** from filtering **`LegalActions.for_current_player(game_state)`** for **`set_city_production`** rows matching the selected **`city_id`**. Labels derive from **`project_id`** substrings (no registry display names). **Phase 5.1.16e:** the same panel shows **total city yields** (**Food** / **Production** / **Science** / **Coin**) from **`CityYields.city_total_yield`** for the selected city (read-only; **no** dense per-tile breakdown list in the hub). **5.1.17d:** a second line summarizes **`CityYields.yield_breakdown_for_city`** (**Center**, **Buildings**, **Worked**). **5.1.19b:** a third line shows **`Growth: food_stored / threshold (+surplus/turn)`** (current player’s city only; surplus display clamps at **`0`**). **5.1.18a / 5.1.19d / 5.1.19e:** **Manage Citizens** / **PLANNING** map clicks submit **`set_city_worked_tiles`** via **`SelectionController`** (**[ACTIONS.md](ACTIONS.md)**) — up to **`population`** entries (toggle removes; append when under cap; at cap replace **last** slot). **`SetCityWorkedTiles`** always sets **`worked_tiles_mode`** to **`manual`**; **`tiles: []`** means **idle** citizens (**no** worked-tile yield until reassigned; **not** revert **`auto`** in this slice — **no** visible **Auto** control). **Not** a full assignment screen. **Phase 5.1.16f:** **`TileYieldOverlayView`** on the map shows per-hex **`CityYields`** (city totals vs **raw** terrain) when the **Yields** HUD toggle or **`KEY_Y`** is on (prototype inspection; not a new resource layer).

## Explicitly deferred

- **`ProduceUnit`** **player** action, economy/yields beyond this minimal completion rule.
- City **specialists**, **housing**, **happiness**, **amenities**, multi-step **growth** beyond **`FoodGrowthTick`**, full **manual citizen / worked-tile assignment** UI (screens, drag-drop, multi-row pickers) (**5.1.17a** ships **`population`** **1** + deterministic auto-worked **`owned_tiles`**; **5.1.18a** / **5.1.19d** / **5.1.19e** ship **PLANNING** **`set_city_worked_tiles`** + **`worked_tiles_mode`**; **5.1.19b** ships **food_stored** + threshold growth); **garrison**, **zone of control** (culture / dynamic borders).
- Procedural / culture-driven **renaming** and **nation name lists** (**5.1.15** ships deterministic placeholders only).
- **Combat**, **conquest**, **fog**, **save/load**.
- **Final** economy numbers and **Phase 4** visual identity.
