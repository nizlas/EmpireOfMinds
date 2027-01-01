# Empire of Minds — Actions and local session (Phase 1.6+)

## Overview

Gameplay changes are expressed as **explicit actions** (see [ARCHITECTURE_PRINCIPLES.md](ARCHITECTURE_PRINCIPLES.md)), not as ad-hoc mutation from UI or AI:

```text
intent
  -> validation
  -> application (domain)
  -> structured log append (accepted only)
  -> presentation reflects new Scenario
```

**Forward pointer (Phase 3.4a+):** **breakthroughs** and **unlock state** from [PROGRESSION_MODEL.md](PROGRESSION_MODEL.md) may **later** feed **which actions are legal** or **which targets exist**, but **Phase 3.4a** changes **no** action **`schema_version`** or payload — modeling only. **Phase 3.4b:** action **legality** does **not** consult **`ProgressDefinitions`** yet ([progress_definitions.gd](../game/domain/content/progress_definitions.gd)).

## World actions (N7a — server-authoritative, `world_map` matches)

The opt-in **`world_map`** match path has its own server-side action set in `server/app/domain/world_actions.py` (thin adapters over the canonical N8R core — no private founding/production algorithms; no `Scenario`/`HexMap` imports on the world path). N7a supports **`move_unit`** and **`end_turn`**, **N7g.1 (2026-08-07)** added **`attack_unit`**, **N8a (2026-08; gate PASS 2026-08-08)** added **`found_city`** (same wire shapes and `schema_version` `1` as the legacy actions), and **N8b (2026-08; gate PASS 2026-08-08)** added **`set_city_production`** (`schema_version` `2`). Unrecognized types reject with **`unknown_action_type`**. World `move_unit` legality comes exclusively from the authoritative `WorldMap` (smooth edges permit, cliffs block, occupancy blocks, `has_attacked` blocks — [MOVEMENT_RULES.md](MOVEMENT_RULES.md)); world `attack_unit` reuses the shared pure Local Combat 0.1 core (warrior-vs-warrior over a smooth edge, retaliation/elimination server-side — [CLOUD_API_V0.md](CLOUD_API_V0.md)); world `found_city` consumes an eligible settler and appends a minimal snapshot city from `next_city_id` (cities never block movement; tile-already-has-city is the only city-placement restriction); world `set_city_production` sets or clears city `current_project` with **no unlock gating**; world `end_turn` advances `turn_state` and clears every `has_attacked` flag, with **no** production/food/science ticks, delivery, or movement refresh until **N8c** (unblocked; not yet implemented — see below). Full wire contract, gate order, literal rejection strings, and fail-closed map-identity verification: [CLOUD_API_V0.md](CLOUD_API_V0.md). Clients never validate world actions locally; the served `legal-actions` list (N7b, implemented) is the only legality source clients consume.

**World action growth ([PHASE_PLAN.md](PHASE_PLAN.md) “Planned N7d–N8d”):** **`found_city`** landed in **N8a** (settler consumed; additive snapshot `cities` + `next_city_id`; locked: an existing city on the founding tile is the only city-placement restriction; **manual/visual gate PASS 2026-08-08**); **`set_city_production`** landed in **N8b** (flat yields v2 constant established; both `produce_unit` projects selectable from the start; since 2026-12-30 also `build:hearth`, gated by research through **`set_current_research`**, see [CLOUD_API_V0.md](CLOUD_API_V0.md); **manual/visual gate PASS 2026-08-08**). Production completion/spawn is **engine-side `end_turn` processing** (**N8c** Done; manual/two-client runtime gate PENDING; unblocked by N8R review PASS at `709810c`; locked legacy-equivalent timing: tick the ending player's production, advance the turn, deliver for the player who has just become current; event order `production_progress`* → `end_turn` → `unit_produced`*), never a player action — mirroring the legacy rule that `unit_produced` is engine-generated.

Everything below is the **legacy (Godot local + Cloud v2) action inventory**, frozen until its retirement in N9.

**Phase 1.6** introduces **`move_unit`**, **`GameState`**, and **`ActionLog`**. **Local Combat 0.1** adds **`attack_unit`** (**Warrior** vs adjacent **Warrior**) with **`CombatRules`** + **`AttackUnit.apply_with_result`** (see **AttackUnit** below). **Phase 1.7** adds **`TurnState`**, **`end_turn`**, and a **common current-player gate** in **`GameState.try_apply`** (see [TURNS.md](TURNS.md)). **Phase 1.8** adds **legal-action enumeration** for the current player (see below, [AI_LAYER.md](AI_LAYER.md)). **Phase 2.2b** adds **`found_city`** (`FoundCity`): structural validation and **`Scenario`** rebuild that consumes the founding unit and appends a **`City`** with **`city_id = peek_next_city_id()`** before apply (see [CITIES.md](CITIES.md)). **Phase 2.3** adds **`set_city_production`** (`SetCityProduction`): sets a city’s **`current_project`** primitive **`Dictionary`** (or **`null`** to clear); **no** production progress or unit creation in that phase (see [CITIES.md](CITIES.md)). **Phase 5.1.18a** adds **`set_city_worked_tiles`** (`SetCityWorkedTiles`): updates **`City.manual_worked_tiles`** for worked-tile assignment (see [CITIES.md](CITIES.md)). **Phase 2.4a** adds an **engine** **`production_progress`** log step on **accepted** **`end_turn`**. **Phase 2.4b** introduced **`produce_unit`** **completion** (threshold) on tick. **Phase 2.4c** **defers** **`unit_produced`** / unit spawn until the **owner** becomes **`current_player_id`** again (**`ProductionDelivery`** after **`end_turn`**); see **Production on EndTurn (Phase 2.4a–c, engine)** below.

## Legal action enumeration (Phase 1.8, extended Phase 2.5)

**`LegalActions.for_current_player(game_state) -> Array`** in [legal_actions.gd](../game/domain/legal_actions.gd) returns a **deterministically ordered** list of player-action **`Dictionary`** values:

1. All legal **`MoveUnit.make(...)`** for **`game_state.scenario`** under **`MovementRules.legal_destinations`** for each **current-player** unit (deterministic unit and destination order; see [AI_LAYER.md](AI_LAYER.md)).
2. **Phase 2.5:** each **current-player** unit’s **`FoundCity.make`** at its current tile, **only** if **`FoundCity.validate`** passes (policy-agnostic; multiple cities per player are still enumerated if legal). **Phase 3.1:** validation includes **unit-type** founding eligibility via **`UnitDefinitions`**, so only units whose **`type_id`** can found appear here.
3. **Phase 2.5:** for each **current-player** city with **`current_project == null`**, **`SetCityProduction.make(..., SetCityProduction.PROJECT_ID_PRODUCE_UNIT_WARRIOR)`** ( **`"produce_unit:warrior"`** ) **only** if **`SetCityProduction.validate`** passes. Cities with any non-**`null`** project (including **`ready: true`**) emit **no** **`set_city_production`** here; **`SetCityProduction.PROJECT_ID_NONE`** (**`"none"`**) clear actions are **not** enumerated in this phase.
4. **Phase 5.1.18a:** for each **current-player** city, deterministic **`set_city_worked_tiles`** actions: one per **eligible** **non-center** **owned** tile with **nonzero** **`CityYields.raw_terrain_yield`**, ordered **`q`** ascending then **`r`** ascending; plus **`tiles: []`** **clear-to-auto** when **`city.manual_worked_tiles`** is non-empty. Entries are **omitted** when **`SetCityWorkedTiles.validate`** fails (e.g. **`assignment_unchanged`** for the tile already manual).
5. Exactly one **`EndTurn.make(current_player_id)`**, **last**.

**`production_progress`** and **`unit_produced`** remain **engine-only** log types and are **never** included in this list. Returns **`[]`** if **`game_state`** is **`null`**.

Enumeration is a **read-only query**: it does not mutate **`GameState`**, call **`try_apply`**, or filter by AI taste. **AI and debug UI** pick one entry from this list (or pass it to **`RuleBasedAIPlayer.decide`**) and still submit only through **`GameState.try_apply`**.

**Cloud / Slice C7–C10:** the HTTP authority exposes **`GET /v1/matches/{match_id}/legal-actions`** (see [CLOUD_API_V0.md](CLOUD_API_V0.md)) returning **submit-ready** **`Dictionary`**-shaped JSON for **`end_turn`**, **`move_unit`**, **`found_city`**, **`set_city_production`**, and **`attack_unit`** — no new authority semantics; it reuses the same validators as **`POST .../actions`**.

**Phase 1.8b:** AI turn length for **movement** is still gated by **`RuleBasedAIPolicy.has_actor_moved_this_turn`** ([rule_based_ai_policy.gd](../game/ai/rule_based_ai_policy.gd)). **Phase 2.5:** **`found_city`**, **`set_city_production`**, and **`set_city_worked_tiles`** do **not** count as **`move_unit`** for that policy (see [AI_LAYER.md](AI_LAYER.md)).

**Phase 3.0 / 3.1+:** Player-action **`Dictionary`** schemas may later carry content **IDs** (e.g. **`unit_type_id`**, **`project_id`**) per [CONTENT_MODEL.md](CONTENT_MODEL.md). Any required-field change **must** bump **`schema_version`** on that action. **Phase 3.0** introduces **no** schema changes.

## MoveUnit schema (Dictionary)

Actions are plain **`Dictionary`** values with **primitive** fields so they stay **easy to serialize** later for save/load and cloud. **Server (Cloud / Slice C1):** the HTTP authority accepts **`move_unit`** as documented in [CLOUD_API_V0.md](CLOUD_API_V0.md): one adjacent step, flat cost **1**, **`actor_id`** / **`schema_version`** **`1`**, same field names as below. Rejection reasons for illegal destinations are **more specific** on the server than Godot’s umbrella **`destination_not_legal`** (see Cloud API doc).

| Field | Type | Meaning |
|--------|------|--------|
| `schema_version` | `int` | Currently `1` (`MoveUnit.SCHEMA_VERSION`). |
| `action_type` | `String` | Must be `"move_unit"` (`MoveUnit.ACTION_TYPE`). |
| `actor_id` | `int` | **Owner** of the unit (`unit.owner_id`); must match **`GameState.turn_state.current_player_id()`** when **`try_apply`** runs (common gate). |
| `unit_id` | `int` | Unit to move. |
| `from` | `Array` of two `int` | `[q, r]` must match the unit’s current `position`. |
| `to` | `Array` of two `int` | `[q, r]` destination; must be in **`MovementRules.legal_destinations`** for that unit. |

Built with **`MoveUnit.make(actor_id, unit_id, from_q, from_r, to_q, to_r)`** in [game/domain/actions/move_unit.gd](../game/domain/actions/move_unit.gd).

## Validation

**`MoveUnit.validate(scenario, action) -> { "ok": bool, "reason": String }`** runs checks in a **fixed order** (stable, testable reasons):

1. `scenario_null`
2. `wrong_action_type`
3. `unsupported_schema_version`
4. `malformed_action`
5. `unknown_unit`
6. `actor_not_owner`
7. `from_does_not_match_unit_position`
8. `destination_not_legal` — uses **`MovementRules.legal_destinations`** (which consults **`TerrainRuleDefinitions`** for terrain passability per [MOVEMENT_RULES.md](MOVEMENT_RULES.md)) and **`HexCoord.equals`**.

## Application

**`MoveUnit.apply(scenario, action)`** may run only when **`validate`** returned **`ok`**.

- **Does not** mutate the input **`Unit`** or **`Scenario`**.
- Builds a **new** **`Unit`** for the moved id with the new **`HexCoord`**, copies other unit references from **`scenario.units()`**, and returns **`Scenario.new(...)`** passing forward **`scenario.map`**, **`new_units`**, **`scenario.cities()`**, **`scenario.peek_next_unit_id()`**, and **`scenario.peek_next_city_id()`** (see [CITIES.md](CITIES.md)) — **no** city or counter recomputation from remaining entities in **`apply`**.

## AttackUnit schema (Local Combat 0.1)

**Slice:** current-player **Warrior** attacks an **adjacent** enemy **Warrior** only. No terrain, RNG, ranged, promotions, or **`LegalActions`** enumeration in this slice.

| Field | Type | Meaning |
|--------|------|--------|
| `schema_version` | `int` | `1` (`AttackUnit.SCHEMA_VERSION`). |
| `action_type` | `String` | `"attack_unit"` (`AttackUnit.ACTION_TYPE`). |
| `actor_id` | `int` | Must equal **`turn_state.current_player_id()`** at **`try_apply`** (**`not_current_player`** is enforced only in **`GameState`**, same as other actions). Must own **`attacker_id`**. |
| `attacker_id` | `int` | Attacking unit; **`type_id`** must be **`"warrior"`**. |
| `defender_id` | `int` | Target unit; **`type_id`** must be **`"warrior"`**, different **owner**, **axial_distance** **1** from attacker. |

Built with **`AttackUnit.make(actor_id, attacker_id, defender_id)`** in [attack_unit.gd](../game/domain/actions/attack_unit.gd).

### AttackUnit validation order

**`AttackUnit.validate(scenario, action)`** runs in this **fixed order** (does **not** check **`current_player_id`**):

1. `scenario_null`
2. `wrong_action_type`
3. `unsupported_schema_version`
4. `malformed_action` — missing / non-int **`actor_id`**, **`attacker_id`**, **`defender_id`**
5. `unknown_attacker`
6. `unknown_defender`
7. `actor_not_owner`
8. `attacker_not_warrior`
9. `defender_not_warrior`
10. `cannot_attack_own_unit`
11. `defender_not_adjacent`
12. `movement_exhausted` — attacker **`remaining_movement < 1`**

### Resolution and apply

- **`GameState.try_apply`** (**`attack_unit`**): after **`validate`** → **`CombatRules.resolve_attack(scenario, action)`** **once** → **`AttackUnit.apply_with_result(scenario, action, combat_result)`**. There is **no** **`AttackUnit.apply`** that re-resolves combat; tests that need apply **without** **`GameState`** call **`resolve_attack`** then **`apply_with_result`**.
- **Damage** (deterministic): **`base_damage = 30`**, per strike **`round(30 * exp((attacker_effective_strength - defender_effective_strength) / 25.0))`**, clamped **1..100**. **Local Combat 0.1** uses **`UnitDefinitions.combat_strength_for_type`** as effective strength (e.g. Warrior **20** vs **20** → **30** each). Defender **retaliates** only if still alive after the first strike. Units at **`hp <= 0`** are removed. Accepted attack sets attacker **`remaining_movement = 0`**; defender MP unchanged.

**Wounded units (owner, 2026-12-31; server, `server/app/domain/combat_rules.py`).** For a living unit that can fight:

- `deduction = floor(10 * (max_hp - current_hp) / max_hp)`, so 0-9. It follows the share of max HP lost, not HP points: 50/100 and 75/150 both give 5.
- `effective strength = max(1, base + bonuses - deduction)`. The bonus from high ground is below. A unit without strength of its own, such as a Settler, gets none from the floor.
- The damage formula is unchanged. The same effective strength counts for attack, defence and retaliation, except for the attack bonus from high ground. Both sides' strengths are fixed from their HP **before** the attack and hold for the whole exchange. A defender that dies does not strike back.
- The attack event carries the strengths used. `*_damage_taken` is HP actually lost, so a unit with 10 HP loses 10 even when the blow is computed to 43.
- **Where it applies:** the 3D match and the old 2D mode's server matches share this code. The frozen local 2D game (`game/domain/combat_rules.gd`) keeps its old combat without the deduction.

**High ground (owner, 2027-01-01; server, 3D match only).** `combat_rules.height_bonus`, applied in `world_actions.melee_strengths`. The value is provisional and not balanced.

- An attacker whose tile has a higher `elevation` in the map content than the target's gets **+5** attack strength, against units and cities. The bonus is fixed, not per level. Level ground gives nothing, and attacking uphill has no penalty.
- It counts only for the blow the attacker deals: `attack = max(1, base + 5 - deduction)`. Against the blow in return the attacker has `max(1, base - deduction)`. Both use the HP before the attack.
- The defender never gets it, and city defence and garrison bonus are unchanged. If the extra damage kills the defender, there is no blow in return.
- Melee still needs a smooth edge; a cliff blocks whatever the height.
- Healthy Warrior against Warrior: 37 damage downhill instead of 30, and 30 in return either way. Against a Bronze-Armed Warrior: 25 instead of 20, and 45 in return. Against an empty city: 37 instead of 30, and 30 in return.
- Pointing at an attack target shows the server's strengths on its label, for example "Attack 25 (20 + 5 height); defence against retaliation 20". The unit's own strength never includes the height.
- The old 2D mode, local and on the server, has no height and is unchanged.

**Ranged combat: decided, NOT implemented (owner, 2027-01-01).** For Slinger and Archer in the 3D match. All values are provisional.

| | HP | Moves | Melee defence | Ranged strength | Range | Production |
|---|---|---|---|---|---|---|
| Slinger (Stone Tools) | 100 | 2 | 5 | 15 | 1 | 5 |
| Archer (Timber Working) | 100 | 2 | 15 | 25 | 2; 3 against a lower target | 10 |

1. Cost: Slinger 5, Archer 10.
2. They only shoot, also at adjacent targets. Melee defence is used when they are attacked in melee, and for the blow in return. They cannot capture cities.
3. Ranged strength against a city is 10 lower. The floor of 1 is applied once, last: `max(1, ranged + height - 10 - deduction)`.
4. A lone Settler defends against shots with strength 1. It can be hurt and killed but not captured by them, and does not strike back.
5. A city at 0 HP cannot be shot at.
6. Sight is a straight line between the tile centres, one level above the ground at both ends, so the line itself is the same in both directions. Implemented since 2027-01-01 as the rule for what a player sees, with one addition by the owner: land on a cliff above the viewer is not seen from below ([MOVEMENT_RULES.md](MOVEMENT_RULES.md), "Sight and memory"). One can shoot only what one sees, by any own unit or city. So an archer below a plateau needs another unit that sees the target, while one on top can shoot down. A tile between them blocks if it is higher than the line; touching is free. For step `i` of `n`, with end elevations `a` and `b`: blocked if `n * (mid - 1) > (n - i) * a + i * b`. Where the line runs along the edge between two tiles, one free side is enough, and if one is missing the other decides. Units, forest and cliff edges do not block. Extra range never overrides blocked sight.
7. An escorted shooter may shoot when the civilian has no movement left. The link holds and the civilian's points do not change. Melee still needs the civilian to be able to follow.

Also decided: the height bonus applies to shots, they get no blow in return, and the shooter never moves. A shot needs an attack and 1 point left, and uses up the rest.

**Escort and capture (owner, 2026-12-31; server, `server/app/domain/world_actions.py`, 3D match only).** Which units may share a tile, and how a linked pair moves: [MOVEMENT_RULES.md](MOVEMENT_RULES.md).

- An escorted unit takes no part in the combat: no damage given or taken, no effect on strength. If the defender survives, the pair stays. If the attacker wins the tile, the escorted unit follows, the link holds and both have 0 movement left. If the attacker dies, the escorted unit stays where it was, unlinked.
- An attack or capture is refused before any damage if the escorted unit has no movement left to follow with. Ending the escort makes it possible.
- An enemy settler without a military unit on its tile is taken with `capture_unit`: the same requirements as an attack (adjacent over a smooth edge, an attack and at least 1 point left), but no damage. The attacker takes the tile and has no movement or attack left.
- A settler guarded by a military unit cannot be captured until that unit is defeated. The attack that defeats it and wins the tile captures the settler in the same action. A failed attack captures nothing.
- The captured settler keeps its HP, has 0 movement and is not linked. It cannot found a city until its new owner's next turn (`just_captured`). It stays on the taken tile with the attacker; if the attacker already escorted a unit, that pair takes the tile and the captured settler goes to the attacker's former tile.
- In an enemy city nothing can be attacked or captured directly. The city is attacked instead (`attack_city`), and capturing it also captures a settler there: [CITIES.md](CITIES.md), "City combat in the 3D match".
- Only settlers can be captured. Cart and siege units have no rule yet.

### Accepted log entry shape

Append **`result: "accepted"`** plus combat snapshot fields (from **`CombatRules`** / resolve step), including: **`attacker_id`**, **`defender_id`**, **`attacker_position`**, **`defender_position`** (`[q,r]` arrays), **`attacker_strength`**, **`defender_strength`**, **`attacker_damage_taken`**, **`defender_damage_taken`**, **`attacker_hp_before`**, **`defender_hp_before`**, **`attacker_hp_after`**, **`defender_hp_after`**, **`attacker_killed`**, **`defender_killed`**, **`retaliated`**.

**Server (Cloud / Slice C10):** `POST /v1/matches/{id}/actions` accepts **`attack_unit`** with the same fields as **`AttackUnit.make`**: **`schema_version` `1`**, **`action_type`**, **`actor_id`**, **`attacker_id`**, **`defender_id`** only (no **`from`** / **`to`**). Server **`combat_rules.resolve_attack`** mirrors Godot **`CombatRules.resolve_attack`**; **`attack_unit.apply_with_result`** sets attacker **`remaining_movement = 0`**. Accepted events include the combat snapshot fields above (see [CLOUD_API_V0.md](CLOUD_API_V0.md)). Selection-mode **`GET .../legal-actions`** lists adjacent enemy **Warrior** attacks for the selected unit; summary mode omits per-unit attacks.

## EndTurn schema (Phase 1.7)

| Field | Type | Meaning |
|--------|------|--------|
| `schema_version` | `int` | `1` (`EndTurn.SCHEMA_VERSION`). |
| `action_type` | `String` | `"end_turn"`. |
| `actor_id` | `int` | Must equal **`turn_state.current_player_id()`** at **`try_apply`** (enforced in **`GameState`**, not in **`EndTurn.validate`**). |

Built with **`EndTurn.make(actor_id)`** in [end_turn.gd](../game/domain/actions/end_turn.gd). **`EndTurn.validate`** is structural only; **`not_current_player`** is returned only from **`GameState.try_apply`**.

**`EndTurn.apply(turn_state, action)`** returns **`turn_state.advance()`** (new **`TurnState`**).

### Production on EndTurn (Phase 2.4a–c, engine)

**`production_progress`** and **`unit_produced`** are **not** player **`action_type`** values and **may not** be submitted through **`try_apply`**.

**On accepted `end_turn`, in order (authoritative: [game_state.gd](../game/domain/game_state.gd)):**

1. **`ProductionTick.apply_for_player(scenario, ending_player_id)`** ([production_tick.gd](../game/domain/production_tick.gd)) runs **after** **`EndTurn.validate` succeeds** and **before** **`TurnState.advance`**. It emits only **`production_progress`** events. It **does not** spawn units or emit **`unit_produced`**.

2. **`FoodGrowthTick.apply_for_player(scenario, ending_player_id)`** ([food_growth_tick.gd](../game/domain/food_growth_tick.gd)) runs next. It may emit **`food_growth_progress`** and **`city_grew`** engine entries. It **does not** change **`current_project`**.

3. **`ScienceTick.apply_for_player(progress_state, scenario, ending_player_id)`** ( **[science_tick.gd](../game/domain/science_tick.gd)** ) runs next; it may append **`science_no_target`**, **`science_progress`**, **`science_completed`** rows and mutate **`progress_state`**. **`ScienceTick.add_observation_bonus_if_eligible`** (move + **`ActionLog`**) is **Godot-only** for now — **not** on Cloud 0.1.

4. **`TurnState`** is updated with **`EndTurn.apply`**.

5. The **`end_turn`** log entry is appended. **`try_apply(end_turn)`** returns this entry’s **`index`** (not any following **`unit_produced`** indices).

6. **`ProductionDelivery.deliver_pending_for_player(scenario, turn_state.current_player_id())`** ([production_delivery.gd](../game/domain/production_delivery.gd)) runs with the **new** current player. **`unit_produced`** events are appended **after** the **`end_turn`** entry.

**Cloud 0.1 (Slice C6):** **`POST /v1/matches/{id}/actions`** **`end_turn`** mirrors Godot steps **1–7** for production, food, **`ScienceTick.apply_for_player`** (**not** **`add_observation_bonus_if_eligible`**), **`end_turn`**, delivery, and movement refresh — see **`CLOUD_API_V0.md`**.

**`GameState._init`** may run **`ProductionDelivery`** for the **opening** **`current_player_id`** when the initial **`Scenario`** already has **`ready`** **`produce_unit`** projects, appending **`unit_produced`** to a fresh **`ActionLog`** (**no** **`ProductionTick`** in **`_init`**).

**Who ticks (`ProductionTick`):** cities owned by the **ending** player with **`current_project != null`**, **`ready != true`** (missing **`ready`** treated as false), in **ascending `city.id`**.

**Phase 3.3:** **`production_progress`** may include an **optional** **`project_id`** when **`current_project`** had that key; **`LogView`** formatting stays **project_type-based** only ( **`project_id`** on progress rows is ignored for now).

**Tick increment:** **`progress` += 1** per eligible city; each tick emits **`production_progress`** with **`progress_after` = `progress_before` + 1**. When **`String(project_type) == "produce_unit"`** and **`progress_after` >= `cost`**, the project's **`ready`** is set **`true`**; **`current_project`** stays **non-null** until delivery. Other **`project_type`** values set **`ready`**: **`false`**. **No** **`peek_next_unit_id`** change in tick.

**Delivery (`ProductionDelivery`):** cities owned by the passed-in **`owner_id`** with **`produce_unit`**, **`ready == true`**, sorted by **`city.id`** ascending: allocate **`unit_id`**, append **`Unit`** at **`city.position`** with **`type_id`** from **`CityProjectDefinitions.produces_unit_type(project_id)`** when **`current_project`** has a known **`project_id`**, else **`"warrior"`** (legacy), set **`current_project`** to **`null`**, advance **`peek_next_unit_id()`** by completion count; **`peek_next_city_id()`** unchanged. **Stacking** on the city hex **allowed**.

**`production_progress`** entry shape ( **`source`: `"engine"`** ):

| Field | Type | Meaning |
|--------|------|--------|
| `schema_version` | `int` | `1` (constant on **`ProductionTick`**, not an action schema). |
| `action_type` | `String` | `"production_progress"`. |
| `actor_id` | `int` | **Ending** player id. |
| `city_id` | `int` | City that gained **progress**. |
| `project_type` | `String` | From **`current_project`**. |
| `progress_before` | `int` | Old progress. |
| `progress_after` | `int` | **`progress_before + 1`**. |
| `cost` | `int` | From **`current_project`**. |
| `source` | `String` | `"engine"`. |
| `result` | `String` | `"accepted"`. |
| `project_id` | `String` | **Optional (Phase 3.3).** Present when **`current_project`** had **`project_id`**. |

**`unit_produced`** entry shape ( **not** registered in **`try_apply`** ):

| Field | Type | Meaning |
|--------|------|--------|
| `schema_version` | `int` | `1`. |
| `action_type` | `String` | `"unit_produced"`. |
| `actor_id` | `int` | **Recipient** / **city owner** (player whose pending production was delivered). |
| `city_id` | `int` | City that **completed**. |
| `unit_id` | `int` | Allocated from **`peek_next_unit_id()`** at delivery. |
| `position` | `Array` of two `int` | `[q, r]` = **`city.position`**. |
| `project_type` | `String` | `"produce_unit"`. |
| `source` | `String` | `"engine"`. |
| `result` | `String` | `"accepted"`. |

## FoundCity schema (Phase 2.2b)

| Field | Type | Meaning |
|--------|------|--------|
| `schema_version` | `int` | `1` (`FoundCity.SCHEMA_VERSION`). |
| `action_type` | `String` | `"found_city"`. |
| `actor_id` | `int` | Must match **`unit.owner_id`** in **`FoundCity.validate`**; must equal **`turn_state.current_player_id()`** at **`try_apply`** (common gate). |
| `unit_id` | `int` | Founder unit; **removed** from the returned **`Scenario`**. |
| `position` | `Array` of two `int` | `[q, r]` must match the unit’s current **`HexCoord`**. |

**Server (Cloud / Slice C2):** `POST /v1/matches/{id}/actions` accepts **`found_city`** with the same fields as **`FoundCity.make`**: **`schema_version` `1`**, **`action_type`**, **`actor_id`**, **`unit_id`**, **`position`** (no separate **`at`** or **`name`** on the wire). The founding unit is **removed** from **`scenario.units`**; **`city_name`** follows **`FoundCity.default_city_name_for_owner`**. HTTP responses map **`actor_not_owner`** → **`unit_not_owned_by_player`** and **`unit_type_cannot_found`** → **`unit_cannot_found_city`** (see [CLOUD_API_V0.md](CLOUD_API_V0.md)).

Built with **`FoundCity.make(actor_id, unit_id, q, r)`** in [found_city.gd](../game/domain/actions/found_city.gd).

### FoundCity validation order

**`FoundCity.validate(scenario, action)`** runs in this **fixed order** (does **not** check **`current_player_id`** — that is only **`GameState.try_apply`**):

1. `scenario_null`
2. `wrong_action_type` — `action` null, not a **`Dictionary`**, missing **`action_type`**, or **`action_type` != **`"found_city"`**
3. `unsupported_schema_version`
4. `malformed_action` — **`actor_id`**, **`unit_id`**, **`position`** shape and integer **`q`/`r`**
5. `unknown_unit`
6. `actor_not_owner`
7. **`unit_type_cannot_found`** — **`UnitDefinitions.can_found_city(unit.type_id)`** is **false** (Phase **3.1**; unknown **`type_id`** fails here)
8. `unit_not_at_position`
9. `tile_not_on_map`
10. `tile_is_water`
11. `tile_already_has_city`
12. **`tile_already_owned`** — **`ProgressState` / culture growth** does **not** gate this in v0; any coordinate present in **`City.owned_tiles`** of **any** city blocks founding (see **`FoundCity.validate`** in [found_city.gd](../game/domain/actions/found_city.gd)).

### FoundCity application

**`FoundCity.apply(scenario, action)`** runs only when **`validate`** returns **`ok`**.

- Does **not** mutate the input **`Scenario`**, **`Unit`**, or **`City`** instances.
- **`city_id`** for the new **`City`** is **`scenario.peek_next_city_id()`** at apply time.
- Returned **`Scenario`** passes forward **`map`**, **`peek_next_unit_id()`**, all **non-founder** units, **existing cities** plus the new **`City`**, and **`peek_next_city_id() + 1`** for the next-city counter (no recomputation from entity lists).

## SetCityProduction schema (Phase 2.3, Phase 3.3)

**Intentional breaking change:** **`schema_version` `1`** (**`project_type`**) actions are **unsupported**; clients must emit **`schema_version` `2`** with **`project_id`** only — **no** translate path in **`validate`**. **`current_project`** **`Dictionary`** objects still carry **`project_type`** (and **`project_id`** when set from **`apply`**) for engine compatibility.

| Field | Type | Meaning |
|--------|------|--------|
| `schema_version` | `int` | `2` (`SetCityProduction.SCHEMA_VERSION`). |
| `action_type` | `String` | `"set_city_production"`. |
| `actor_id` | `int` | Must match **`city.owner_id`** in **`SetCityProduction.validate`**; must equal **`turn_state.current_player_id()`** at **`try_apply`** (common gate). |
| `city_id` | `int` | Target **city** to update. |
| `project_id` | `String` | **`SetCityProduction.PROJECT_ID_PRODUCE_UNIT_WARRIOR`** (**`"produce_unit:warrior"`**) to start that project; **`SetCityProduction.PROJECT_ID_NONE`** (**`"none"`**) to clear **`current_project`**. |

Built with **`SetCityProduction.make(actor_id, city_id, project_id)`** in [set_city_production.gd](../game/domain/actions/set_city_production.gd). **`cost`** is **not** part of the action payload: for a supported project, **`apply`** copies **`cost`** from **`CityProjectDefinitions`** into **`current_project`**.

**Server (Cloud / Slice C3):** `POST /v1/matches/{id}/actions` accepts **`set_city_production`** with **`schema_version` `2`** and the same fields as **`SetCityProduction.make`**. The unlock step is enforced server-side: responses use **`city_project_not_unlocked`** where Godot **`GameState.try_apply`** returns **`project_not_unlocked`**; **`unsupported_project_id`** is surfaced as **`unknown_city_project`**; **`actor_not_owner`** as **`city_not_owned_by_player`**. **`"none"`** clears **`current_project`** and is **not** unlock-gated.

### SetCityProduction validation order

**`SetCityProduction.validate(scenario, action)`** runs in this **fixed order** (does **not** check **`current_player_id`**):

1. `scenario_null`
2. `wrong_action_type`
3. `unsupported_schema_version`
4. `malformed_action` — **`actor_id`**, **`city_id`**, **`project_id`** (must be **`TYPE_STRING`**)
5. `unknown_city`
6. `actor_not_owner`
7. `unsupported_project_id` — **`project_id`** is neither **`PROJECT_ID_NONE`** nor a row in **`CityProjectDefinitions`**
8. `project_already_set` — supported **produce** **`project_id`** requested but city already has a matching **`produce_unit`** project (**including** legacy **`current_project`** with **`project_type`** **`produce_unit`** and **no** **`project_id`**), or **`PROJECT_ID_NONE`** requested when **`current_project`** is already **`null`**

**`project_not_unlocked` is not** a **`SetCityProduction.validate`** reason — it exists only in **`GameState.try_apply`** after **`validate`** returns **`ok`**.

### SetCityProduction and GameState.try_apply (Phase 3.4c)

For **`set_city_production`**, **`GameState.try_apply`** runs **in this order**:

1. **Common** **`actor_id`** / **current-player** gate (**`not_current_player`** / **`malformed_action`** as today).
2. **`SetCityProduction.validate(scenario, action)`** — structural / scenario reasons (**`unknown_city`**, **`unsupported_project_id`**, **`project_already_set`**, etc.).
3. **Unlock gate** (only if **`validate`** succeeded): if **`game_state.progress_state` is not** **`null`**, **`project_id` is not** **`SetCityProduction.PROJECT_ID_NONE`**, and the **actor** lacks **`has_unlocked_target(actor_id, "city_project", project_id)`**, return **`project_not_unlocked`** (**`accepted: false`**, **`index: -1`**, **no** log append, **no** scenario mutation).
4. **`SetCityProduction.apply`** and log append as before.

**`PROJECT_ID_NONE`** (**clear**) is **never** blocked by the unlock gate (step 3 skipped for **`none`**).

### SetCityProduction application

**`SetCityProduction.apply(scenario, action)`** runs only when **`validate`** returns **`ok`**.

- Does **not** mutate the input **`Scenario`** or **`City`** instances; replaces only the target **`City`** with **`City.new(id, owner, position, new_project)`** (see [CITIES.md](CITIES.md) for **`current_project`** deep-copy at construction).
- Returned **`Scenario`** passes forward **`map`**, **all** **`units()`**, all **non-target** **`City`** references as-is, **`peek_next_unit_id()`**, **`peek_next_city_id()`** unchanged.
- **Phase 2.4a–c** advance **`progress`**, mark **`produce_unit`** **`ready`**, and **deliver** units via **`ProductionDelivery`** (see **Production on EndTurn** above); there is **no** **`ProduceUnit`** player action.

## SetCityWorkedTiles schema (Phase 5.1.18a)

| Field | Type | Meaning |
|--------|------|--------|
| `schema_version` | `int` | `1` (`SetCityWorkedTiles.SCHEMA_VERSION`). |
| `action_type` | `String` | `"set_city_worked_tiles"`. |
| `actor_id` | `int` | Must match **`city.owner_id`** in **`validate`**; must equal **`turn_state.current_player_id()`** at **`try_apply`**. |
| `city_id` | `int` | Target city. |
| `tiles` | `Array` | Each element **`[q, r]`** (`int` pair). **`[]`** clears manual assignment (**all-auto**). Count must be **`<= city.population`**. |

Built with **`SetCityWorkedTiles.make(actor_id, city_id, tiles)`** in [set_city_worked_tiles.gd](../game/domain/actions/set_city_worked_tiles.gd). **`apply`** rebuilds the target **`City`** with normalized **`manual_worked_tiles`** (fresh **`HexCoord`** rows).

### SetCityWorkedTiles validation order

**`SetCityWorkedTiles.validate(scenario, action)`** (does **not** check **`current_player_id`**):

1. `scenario_null`
2. `wrong_action_type`
3. `unsupported_schema_version`
4. `malformed_action` — **`actor_id`**, **`city_id`**, **`tiles`** (**must** be **`Array`**; each tile **`[q,r]`** with **`TYPE_INT`** coords)
5. `unknown_city`
6. `actor_not_owner`
7. `too_many_tiles` — **`tiles.size() > city.population`**
8. Per payload tile in order: `malformed_action` (inner shape), `duplicate_tile`, `tile_is_center`, `tile_not_owned`, `tile_zero_yield`
9. `assignment_unchanged`

### SetCityWorkedTiles and GameState.try_apply

After the **common** **`actor_id`** / **`current_player`** gate: **`validate` → `apply` →** log entry includes **`city_id`**, **`tiles`** (array of **`[q,r]`** int pairs), **`result: "accepted"`**.

## CompleteProgress schema (Phase 3.4e)

| Field | Type | Meaning |
|--------|------|--------|
| `schema_version` | `int` | `1` (`CompleteProgress.SCHEMA_VERSION`). |
| `action_type` | `String` | `"complete_progress"` (`CompleteProgress.ACTION_TYPE`). |
| `actor_id` | `int` | **`ProgressState`** owner for completion; must equal **`turn_state.current_player_id()`** at **`try_apply`** (common gate only — **`CompleteProgress.validate`** does **not** check this). |
| `progress_id` | `String` | **`ProgressDefinitions`** row id; must be **non-empty**; must exist in **`ProgressDefinitions.has`**. |

Built with **`CompleteProgress.make(actor_id, progress_id)`** in [complete_progress.gd](../game/domain/actions/complete_progress.gd). **No** **`apply`** method: **`GameState.try_apply`** calls **`ProgressUnlockResolver.complete_progress`** after **`validate`** succeeds.

### CompleteProgress validation order

**`CompleteProgress.validate(progress_state, action)`** runs in this **fixed order** (does **not** check **`current_player_id`** — only **`GameState.try_apply`**):

1. `progress_state_null`
2. `wrong_action_type` — `action` null, not a **`Dictionary`**, missing **`action_type`**, or **`action_type` != **`"complete_progress"`**
3. `unsupported_schema_version` — missing or **`!= CompleteProgress.SCHEMA_VERSION`**
4. `malformed_action` — **`actor_id`** missing or not **`TYPE_INT`**; **`progress_id`** missing, not **`TYPE_STRING`**, or **empty** **`""`**
5. `unknown_progress_id` — **`not ProgressDefinitions.has(progress_id)`**
6. `progress_already_completed` — **`progress_state.has_completed_progress(actor_id, progress_id)`** (prevents duplicate log entries; resolver idempotence would otherwise return **`ok: true`** with an empty delta)

### CompleteProgress and GameState.try_apply

For **`complete_progress`**, after the **common** **`actor_id`** / **`current_player_id`** gate:

1. **`CompleteProgress.validate(game_state.progress_state, action)`** — reasons above.
2. **`ProgressUnlockResolver.complete_progress(progress_state, actor_id, progress_id)`** — if **`ok` is false** (defense-in-depth), reject with that **`reason`** and **no** mutation.
3. Replace **`game_state.progress_state`** with **`result["progress_state"]`**.
4. Append log entry: **`schema_version`**, **`action_type`**, **`actor_id`**, **`progress_id`**, **`unlocked_targets`** (resolver delta **`Array`**), **`result: "accepted"`**. **`ActionLog.append`** **deep-copies** the entry.

**Non-enumeration:** **`LegalActions`** does **not** enumerate **`complete_progress`**. **AI** does **not** submit it. **Phase 3.4e** shipped the action **without** presentation binding; **Phase 3.4f** adds **`KEY_G`** in **`SelectionController`** only (hardcoded **`foraging_systems`** debug slice — **not** **`LegalActions`** / **AI**). **`ProgressDetector`** may **propose** **`CompleteProgress`** action **`Dictionary`** values from accepted **`found_city`** log entries; **Phase 3.4h** adds **`KEY_H`** to submit the **first** **current-player-filtered** candidate via **`try_apply`**. **`LegalActions`** and **AI** still **do not** enumerate or submit **`complete_progress`**.

## GameState

**[game_state.gd](../game/domain/game_state.gd)** (`class_name GameState`, `RefCounted`):

- **`var scenario`** — current authoritative **`Scenario`**.
- **`var turn_state`** — immutable **`TurnState`** snapshot; replaced when **`end_turn`** applies.
- **`var log`** — **`ActionLog`**.
- **`var progress_state`** — optional **`ProgressState`** (**Phase 3.4c**); **`null`** is permitted only for **synthetic** test helpers — **ungated** **`SetCityProduction`** in **`LegalActions`** and no unlock check in **`try_apply`** in that case. **`GameState.new(scenario)`** seeds **default** unlocks for **`turn_state.players`** (**`city_project` / `produce_unit:warrior`**).

**`try_apply(action) -> { "accepted": bool, "reason": String, "index": int }`**

- **`action`** must be a **`Dictionary`** with string **`action_type`** **`move_unit`**, **`attack_unit`**, **`end_turn`**, **`found_city`**, **`set_city_production`**, **`set_city_worked_tiles`**, **`set_current_research`**, or **`complete_progress`**; otherwise **`unknown_action_type`** (also **`null`** / non-dict / missing **`action_type`** / non-string **`action_type`**).
- **Common gate** (these action types): **`actor_id`** must be present and **`TYPE_INT`**; **`actor_id == turn_state.current_player_id()`** or **`malformed_action`** / **`not_current_player`**.
- **`move_unit`**: **`MoveUnit.validate` → apply →** log entry as in Phase 1.6.
- **`attack_unit`**: **`AttackUnit.validate` → `CombatRules.resolve_attack` → `AttackUnit.apply_with_result` →** log entry with **`CombatResult`** fields (see **AttackUnit** above); **`PlayerVisibilityState.recompute_for_actor`** for the actor matches **`move_unit`**.
- **`found_city`**: **`FoundCity.validate` →** read **`created_city_id = scenario.peek_next_city_id()`** **before** **`apply`** (deterministic log) **`→ FoundCity.apply →`** log entry includes **`city_id`**, **`position`** (duplicate), **`unit_id`**, **`result: "accepted"`**.
- **`set_city_production`**: **`SetCityProduction.validate` →** (optional **`project_not_unlocked`** from **`GameState`**) **`→ apply →`** log entry includes **`city_id`**, **`project_id`**, **`result: "accepted"`** (**no** **`project_type`** on the action log row in **Phase 3.3**).
- **`set_city_worked_tiles`**: **`SetCityWorkedTiles.validate` → apply →** log entry includes **`city_id`**, **`tiles`**, **`result: "accepted"`**.
- **`complete_progress`**: **`CompleteProgress.validate(progress_state, action)`** **`→`** **`ProgressUnlockResolver.complete_progress`** **`→`** replace **`progress_state`** **`→`** log entry includes **`progress_id`**, **`unlocked_targets`**, **`result: "accepted"`**.
- **`end_turn`**: **`EndTurn.validate` →** **`ProductionTick.apply_for_player`** (optional **`production_progress`** **0..N**) **→** **`FoodGrowthTick.apply_for_player`** (optional **`food_growth_progress`** / **`city_grew`** **0..K**) **→** **`ScienceTick.apply_for_player`** (optional **`science_no_target`**, **`science_progress`**, **`science_completed`** **0..R**; **`add_observation_bonus_if_eligible`** is Godot-only today) **→** **`EndTurn.apply` (`turn_state`)** **→** append **`end_turn`** **→** **`ProductionDelivery.deliver_pending_for_player`** (optional **`unit_produced`** **0..M**) **after** **`end_turn`**. Returned **`index`** is the **`end_turn`** entry only. **Cloud 0.1 (Slice C6):** **`science_tick_rules.apply_science_tick_for_player`** mirrors **`ScienceTick.apply_for_player`**; observation-bonus path **omitted** — see **`CLOUD_API_V0.md`**.

On **reject**: **`accepted: false`**, **`index: -1`**, no log append, **`scenario` / `turn_state` / `progress_state` / `log`** unchanged (except where only validation failed after gate — still no mutation).

On **accept**: updates **`scenario`** and/or **`turn_state`** and/or **`progress_state`**, appends **deep-copied** log entries; for **`end_turn`**, **`production_progress`** entries, then **`food_growth_progress`** / **`city_grew`**, then **`science_no_target`** / **`science_progress`** / **`science_completed`** ( **`ScienceTick.apply_for_player`** ), then **`end_turn`**, then **`unit_produced`** entries; returns **`index`** for **`move_unit`**, **`attack_unit`**, **`found_city`**, **`set_city_production`**, **`set_city_worked_tiles`**, **`complete_progress`**, **`set_current_research`** as that entry’s index; for **`end_turn`**, **`index`** is always the **`end_turn`** entry.

## ActionLog

**[action_log.gd](../game/domain/action_log.gd)** stores **accepted** player **actions** (**`move_unit`**, **`attack_unit`**, **`end_turn`**, **`found_city`**, **`set_city_production`**, **`set_city_worked_tiles`**, **`set_current_research`**, **`complete_progress`**) **and** engine **`production_progress`**, **`food_growth_progress`**, **`city_grew`**, **`science_no_target`**, **`science_progress`**, **`science_completed`**, **`science_bonus`** (Godot observation path), **`unit_produced`**, etc. (Phase 2.4a+ / 5.1.19b+).

- **`append(entry)`** stores **`entry.duplicate(true)`** and sets **`index`** on the stored copy.
- **`get_entry`** and **`entries()`** each return **duplicates** so callers cannot corrupt history.

**Rejected** moves are **not** logged (return reason only); rejection logging / replay of failures is deferred.

**Phase 1.9:** presentation **`LogView`** ([log_view.gd](../game/presentation/log_view.gd)) surfaces **`ActionLog`** **read-only** (tail of accepted entries, explicit **`refresh()`** from input controllers). **`ActionLog`** append semantics, schemas, and **`GameState.try_apply`** behavior are **unchanged**.

## Presentation boundary

- **[selection_controller.gd](../game/presentation/selection_controller.gd)** submits **`MoveUnit`** via **`try_apply`** on **left-click** (or **`AttackUnit`** when a **Warrior** is selected and the click targets an **adjacent** enemy **Warrior**) and **`FoundCity`** on **`F`** when a unit is selected; **`KEY_P`** is a **debug** hook that submits **`SetCityProduction.make(..., PROJECT_ID_PRODUCE_UNIT_WARRIOR)`** for the **lowest-id** **current-player** city with **`current_project == null`**; **`KEY_G`** submits **`CompleteProgress.make(current_player_id, "foraging_systems")`**; **`KEY_H`** calls **`ProgressCandidateFilter.for_current_player`** and **`try_apply`** on the **first** candidate (detector-driven **`controlled_fire`** when eligible) — all **presentation / debug** only (**still** **outside** **`LegalActions`** / **AI**; see [RENDERING.md](RENDERING.md)). **[end_turn_controller.gd](../game/presentation/end_turn_controller.gd)** submits **`EndTurn`** on **Space**. **[ai_turn_controller.gd](../game/presentation/ai_turn_controller.gd)** drives **one** **`try_apply`** per **`A`** key press using **`LegalActions`** + **`RuleBasedAIPlayer.decide`**. None assign **`unit.position`** or re-build **`Scenario`** outside **`try_apply`**.
- After an **accepted** **`MoveUnit`**, **`SelectionController`** re-points **`selection_view.scenario`**, **`units_view.scenario`**, and its optional **`scenario`** mirror to **`game_state.scenario`**, **clears selection**, **`queue_redraw()`**, **`turn_label.refresh()`** / **`log_view.refresh()`** when wired ( **`cities_view`** unchanged on move in this phase).
- After an **accepted** **`FoundCity`**, **`SelectionController`** also re-points **`cities_view.scenario`** when **`cities_view`** is wired, **`queue_redraw()`** on **`cities_view`**, **`log_view.refresh()`**, and **clears selection**.
- After an **accepted** **`SetCityProduction`** via **`KEY_P`**, **`SelectionController`** re-points **`cities_view`** and **`scenario`** mirror when wired, **`queue_redraw()`** **`cities_view`**, **`turn_label.refresh()`**, **`log_view.refresh()`**; **does not** change **selection**.
- After an **accepted** **`CompleteProgress`** via **`KEY_G`**, **`SelectionController`** calls **`turn_label.refresh()`** / **`log_view.refresh()`** when wired only; **does not** re-point **`scenario`**, **does not** **`queue_redraw()`** map/city/unit/selection views, **does not** change **selection**.
- After an **accepted** **`CompleteProgress`** via **`KEY_H`** (detector candidate), the **same** refresh rules apply as **`KEY_G`**.
- After an **accepted** **`EndTurn`**, **`EndTurnController`** **clears selection**, re-points **`selection_view` / `units_view`**, **`queue_redraw()`**, **`turn_label.refresh()`**.

## Explicitly deferred

- Turn **phases** (movement vs production), **lobby / seating**, **async** turn submission.
- Broader **AI** (LLM, planners, multi-action plans per turn, auto-run) — later phases; every submitted action still uses **`try_apply`**.
- **Save/load**, JSON/binary serialization, network transport — later phases.
- **Animation** of movement; units **teleport** in Phase 1.6.
- **Combat** beyond **Local Combat 0.1** (Warrior vs adjacent Warrior only): terrain, RNG, ranged, stacking combat rules, UI polish — **deferred**. **economy/yields**, multi-hex pathfinding, movement points, stacking **enforcement** beyond **`found_city`** placement rules (multiple units per hex are **allowed** after engine delivery at cities).
- **`SetCityProduction`** — enumerated for **`PROJECT_ID_PRODUCE_UNIT_WARRIOR`** only when **`LegalActions`** + **`SetCityProduction.validate`** pass and (**`game_state.progress_state == null`** or the **current player** has the **`city_project`** unlock for that **`project_id`**); **`RuleBasedAIPlayer`** / **`decide`** unchanged (**Phase 3.4c**).
- A **`ProduceUnit`** **player** action — **not** used; **`produce_unit`** uses **`ready`** + **`ProductionDelivery`** (**Phase 2.4c**).
- **`FoundCity`** in **`LegalActions`** / **AI** — deferred to Phase **2.6**; **settler-only** founding — **Phase 3.1** unit definitions.
- **Undo / redo**, replay UI, structured rejection log.
