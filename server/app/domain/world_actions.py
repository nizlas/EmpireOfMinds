"""N7/N8a/N8b/N8c world actions on world_map matches (snapshot v3).

Deliberately separate from the frozen legacy action modules (no Scenario, no
HexMap, no adapter). World movement v1 legality comes exclusively from the
authoritative WorldMap: destination tile must exist, must be adjacent via the
canonical neighbor deltas, the connecting edge must be smooth (cliff blocks;
a missing edge record between existing adjacent tiles rejects fail-closed),
and the destination must have room (tile_occupancy.py: one military and one
civilian unit per tile, one owner). Each step costs movement points, more into
forest (movement_points.py, docs/MOVEMENT_RULES.md); there is no terrain-category
passability on the world path. Cities never block unit movement (N8a locked).

N7g.1 World Combat 0.1 (warrior-vs-warrior only, locked): attack_unit keeps
the exact legacy wire shape (schema_version 1, actor_id, attacker_id,
defender_id) and resolves through the SHARED pure Local Combat 0.1 core
(combat_rules.resolve_combat — one formula, never a drifting duplicate):
BASE_DAMAGE 30, exp((atk-def)/25) scaling, clamp 1..100, effective strengths
(wounded units are weaker) from the HP before the attack, retaliation only if
the defender survives, elimination at 0 HP. An attacker on a higher tile (the
WorldMap's elevation) gets a fixed attack bonus, not counted in its defence against
the retaliation (melee_strengths). Tile occupation after combat
(locked N7g.3 correction): a surviving defender leaves the attacker on its
original tile; eliminating the defender moves the surviving attacker onto
the defender's former tile (authoritative capture in the resulting snapshot);
an attacker killed by retaliation captures nothing and is removed. Melee
requires a traversable (smooth) edge — cliff or missing edge record blocks
fail-closed, the SAME edge-legality source as movement. A surviving
attacker's has_attacked becomes true: it can neither move nor attack again
until its owner's next turn (accepted world end_turn clears every unit's
has_attacked). An attack needs a movement point left and uses up the rest.

Escort: an own military and an own civilian unit on the same tile can be linked
with set_escort (schema_version 1, actor_id, unit_id of either, active). The link
is one field, escorted_by, on the civilian's row. Linked units move together:
both must have the step, both pay it. The escorted unit takes no part in combat;
it follows when its military unit takes the defender's tile, and the link ends when
either unit is gone or changes owner. An attack that could end in taking the tile
is refused beforehand if the escorted unit could not follow.

Capture: capture_unit (attack_unit's shape) takes an enemy settler that has no
military unit on its tile, under the same rules as an attack but without damage.
An attack that wins the tile takes the settler there too. The captured unit keeps
its HP, has no movement left and cannot found a city until its new owner's next
turn (just_captured). It stays on the taken tile, or goes to the attacker's
former tile when the attacker brought an escorted unit of its own.

Cities: attack_city (schema_version 1, actor_id, attacker_id, city_id) is melee
under the same rules as attack_unit, with the city as defender (city_combat_rules).
An enemy city protects everything on its tile and can only be entered by capture:
no step, attack_unit or capture_unit reaches the tile. At 0 HP it is captured in
the same action: garrison destroyed, settler captured, tile taken, city handed over.
The captured city yields nothing at the end of the turn it was captured in
(captured_in_turn holds that turn's number). attacked_since_owner_turn is separate:
it only stops the healing of units on the tile.

Giving up: give_up (schema_version 1, actor_id) ends a two-player match with the
other player as winner. It is the only action allowed in the opponent's turn, and
it changes nothing but the revision and the result.

Elimination: after attack_unit, capture_unit and attack_city, a player without a
city, a settler and a unit that can capture cities is out; the last one left wins
(settle_elimination).

N8a found_city and N8b set_city_production are thin snapshot-v3 adapters
over the CANONICAL gameplay rules (N8R single-gameplay-core recovery):
the founding decision chain, default Capital / Settlement N naming, and
the COMPLETE founding transition (founder consumption, city-id allocation,
next-city-id advancement) live in city_founding_rules; the production-selection
decision chain, the canonical {project_id, progress, cost} project state,
and the event progress representation live in city_production_rules. This
module owns only the wire/envelope checks (schema, malformed shapes) and
the snapshot-v3 state adaptation (row lookups, list materialization,
sorting, revision bump) — never a second copy of a gameplay rule.

found_city (legacy wire shape: schema_version 1, actor_id, unit_id,
position): consumes an eligible settler and appends a minimal city row
({id, owner_id, position, name, current_project}) allocated from snapshot
next_city_id. Newly founded cities start with current_project null. After
the standard action/unit checks, the founding tile must have no city and
belong to no city's territory; there are no water/elevation/minimum-distance
reasons on schema v1. A player's first city gets the palace, the source of
research income. The city row stores its start territory as owned_tiles
(city_territory_rules over the WorldMap's smooth edges) and starts with one
inhabitant, no stored food and no locked tiles.

set_city_production (legacy wire parity: schema_version 2, actor_id,
city_id, project_id ∈ produce_unit:warrior | produce_unit:settler |
build:hearth | build:pottery_workshop | build:storage_hall |
build:archive_hut | produce_unit:bronze_armed_warrior | none): sets or clears city current_project. Costs come from CityProjectDefinitions (6 each, Archive Hut
and Bronze-Armed Warrior 12). Warrior and Settler are unlocked from the start; each building
needs its owner's tech (Hearth: Controlled Fire, Pottery Workshop: Pottery Craft,
Storage Hall: Seasonal Calendars, Archive Hut: Glyphic Records) and is built once per city;
Bronze-Armed Warrior needs Bronze Alloying. Progress resets to 0
on set/switch; none clears. Selecting the already-active project or
clearing an already-empty project rejects project_already_set with no
mutation. World end_turn feeds the shared tick/delivery loop with the city's
production from city_economy_rules (centre + worked tiles + buildings).

set_city_locked_tiles (schema_version 1, actor_id, city_id, tiles): replaces the
tiles the player has locked inhabitants to. The rest are placed automatically by
city_economy_rules. Which tiles are worked is derived from the state, not stored.

set_current_research (schema_version 1, actor_id, science_id): chooses the
actor's research; all of the tech's prerequisites must be completed. On the owner's
accepted end_turn the palace city adds 1 to the chosen tech; without a palace
or a choice nothing accrues and nothing is saved. A completed tech clears the
choice and its unlocks apply to all the player's cities.

Validation is two-phase so the API layer can resolve + identity-verify the
canonical WorldMap between them (world_match.resolve_world_map_for_snapshot):
  move_unit:            envelope/unit/from checks  ->  map resolve  ->  destination
  attack_unit:          envelope/unit/state checks ->  map resolve  ->  adjacency
  found_city:           envelope/unit/tile checks  ->  map resolve  ->  apply
  set_city_production:  envelope/city/project      ->  map resolve  ->  apply
  set_current_research: envelope/player/science    ->  map resolve  ->  apply
  set_city_locked_tiles: envelope/city/tiles       ->  map resolve  ->  apply
  end_turn:             envelope/current-player    ->  map resolve  ->  apply

Locked first-failure reject order (docs/CLOUD_API_V0.md):
  move_unit: wrong_action_type -> unsupported_schema_version -> malformed_action
    -> not_current_player -> unknown_unit -> unit_not_owned_by_player
    -> from_does_not_match_unit_position -> unit_already_attacked
    -> movement_exhausted
    -> destination_not_on_map -> destination_not_adjacent
    -> destination_edge_missing -> destination_cliff_blocked
    -> destination_enemy_city -> destination_occupied -> not_enough_movement
    -> escort_movement_exhausted
  attack_unit: wrong_action_type -> unsupported_schema_version
    -> malformed_action -> not_current_player -> unknown_attacker
    -> unknown_defender -> actor_not_owner -> attacker_not_warrior
    -> defender_not_warrior -> cannot_attack_own_unit
    -> attacker_already_attacked -> movement_exhausted
    -> escort_movement_exhausted -> target_in_city -> defender_not_adjacent
    -> attack_edge_missing -> attack_cliff_blocked
  capture_unit: as attack_unit, with target_cannot_be_captured in place of
    defender_not_warrior, and target_is_protected after cannot_attack_own_unit
  attack_city: wrong_action_type -> unsupported_schema_version
    -> malformed_action -> not_current_player -> unknown_attacker
    -> unknown_city -> actor_not_owner -> attacker_cannot_capture_city
    -> cannot_attack_own_city -> attacker_already_attacked
    -> movement_exhausted -> escort_movement_exhausted
    -> defender_not_adjacent -> attack_edge_missing -> attack_cliff_blocked
  set_escort: wrong_action_type -> unsupported_schema_version
    -> malformed_action -> not_current_player -> unknown_unit
    -> unit_not_owned_by_player -> no_unit_to_escort -> escort_already_set
  give_up: wrong_action_type -> unsupported_schema_version
    -> malformed_action -> not_a_two_player_match
  found_city: wrong_action_type -> unsupported_schema_version
    -> malformed_action -> not_current_player -> unknown_unit
    -> unit_not_owned_by_player -> unit_cannot_found_city
    -> unit_just_captured -> unit_not_at_position -> tile_already_has_city -> tile_already_owned
  set_city_production: wrong_action_type -> unsupported_schema_version
    -> malformed_action -> not_current_player -> unknown_city
    -> city_not_owned_by_player -> unknown_city_project
    -> city_project_not_unlocked -> project_already_set
    -> building_already_present
  set_current_research: wrong_action_type -> unsupported_schema_version
    -> malformed_action -> not_current_player -> unknown_science
    -> already_completed
    -> prerequisites_not_met -> research_already_set
  set_city_locked_tiles: wrong_action_type -> unsupported_schema_version
    -> malformed_action -> not_current_player -> unknown_city
    -> city_not_owned_by_player -> duplicate_tile -> tile_is_center
    -> tile_not_owned -> too_many_tiles -> assignment_unchanged
  end_turn: wrong_action_type -> unsupported_schema_version -> malformed_action
    -> not_current_player
"""

from __future__ import annotations

from typing import Any, Callable

from app.domain import (
    city_combat_rules,
    city_economy_rules,
    city_founding_rules,
    city_production_rules,
    city_territory_rules,
    match_lifecycle,
    movement_points,
    research_rules,
    tile_occupancy,
)
from app.domain.combat_rules import (
    CombatStrength,
    combat_strength_for_type,
    height_bonus,
    resolve_combat,
)
from app.domain.content import building_definitions, progress_definitions, unit_definitions
from app.domain.content import city_project_definitions as cpd
from app.domain.hex_coord import DIRECTIONS
from app.domain.progress_state import ProgressState
from app.domain.turn_state import advance_turn_state
from app.domain.world_map import EDGE_CLIFF, EDGE_SMOOTH, GROUND_FOREST, WorldMap

SCHEMA_VERSION = 1
SET_CITY_PRODUCTION_SCHEMA_VERSION = 2
MOVE_UNIT_ACTION_TYPE = "move_unit"
END_TURN_ACTION_TYPE = "end_turn"
ATTACK_UNIT_ACTION_TYPE = "attack_unit"
CAPTURE_UNIT_ACTION_TYPE = "capture_unit"
ATTACK_CITY_ACTION_TYPE = "attack_city"
SET_ESCORT_ACTION_TYPE = "set_escort"
GIVE_UP_ACTION_TYPE = "give_up"
FOUND_CITY_ACTION_TYPE = "found_city"
SET_CITY_PRODUCTION_ACTION_TYPE = "set_city_production"
SET_CURRENT_RESEARCH_ACTION_TYPE = "set_current_research"
SET_CITY_LOCKED_TILES_ACTION_TYPE = "set_city_locked_tiles"
WARRIOR_TYPE = "warrior"

# Empty after N8b: every previously deferred legacy action type that the world
# path now supports is dispatched explicitly. Unknown types still reject as
# unknown_action_type.
LEGACY_ONLY_ACTION_TYPES: tuple[str, ...] = ()


def _is_exact_int(value: Any) -> bool:
    """Exact JSON integer: booleans are ints in Python and must not pass."""
    return isinstance(value, int) and not isinstance(value, bool)


def _ok() -> dict[str, Any]:
    return {"ok": True, "reason": ""}


def _fail(reason: str) -> dict[str, Any]:
    return {"ok": False, "reason": reason}


def _current_player_id(snap: dict[str, Any]) -> int:
    ts = snap["turn_state"]
    return int(ts["players"][int(ts["current_index"])])


def _unit_by_id(snap: dict[str, Any], unit_id: int) -> dict[str, Any] | None:
    for u in snap.get("units", []):
        if int(u["id"]) == unit_id:
            return u
    return None


def unit_by_id(snap: dict[str, Any], unit_id: int) -> dict[str, Any] | None:
    return _unit_by_id(snap, int(unit_id))


def units_at(snap: dict[str, Any], pos: tuple[int, int]) -> list[dict[str, Any]]:
    return [u for u in snap.get("units", []) if _tile(u["position"]) == pos]


def _occupant(unit: dict[str, Any]) -> tile_occupancy.Occupant:
    return tile_occupancy.Occupant(int(unit["owner_id"]), str(unit["type_id"]))


def escort_partner(snap: dict[str, Any], unit: dict[str, Any]) -> dict[str, Any] | None:
    """The other unit of the escort link, from either side; None when not linked."""
    if "escorted_by" in unit:
        return _unit_by_id(snap, int(unit["escorted_by"]))
    for u in snap.get("units", []):
        if u.get("escorted_by") == unit["id"]:
            return u
    return None


def _tile_companion(snap: dict[str, Any], unit: dict[str, Any]) -> dict[str, Any] | None:
    for u in units_at(snap, _tile(unit["position"])):
        if u["id"] != unit["id"]:
            return u
    return None


def _unlinked(unit: dict[str, Any]) -> dict[str, Any]:
    return {k: v for k, v in unit.items() if k != "escorted_by"}


def city_at(snap: dict[str, Any], pos: tuple[int, int]) -> dict[str, Any] | None:
    for c in snap.get("cities", []):
        if int(c["position"][0]) == pos[0] and int(c["position"][1]) == pos[1]:
            return c
    return None


def city_by_id(snap: dict[str, Any], city_id: int) -> dict[str, Any] | None:
    for c in snap.get("cities", []):
        if int(c["id"]) == city_id:
            return c
    return None


def city_hp(city: dict[str, Any]) -> int:
    """A city saved before city combat has no HP stored: it reads as undamaged."""
    return int(city.get("current_hp", city_combat_rules.MAX_HP))


def city_garrison(snap: dict[str, Any], city: dict[str, Any]) -> dict[str, Any] | None:
    """The owner's military unit on the city tile."""
    for u in units_at(snap, _tile(city["position"])):
        if (
            u["owner_id"] == city["owner_id"]
            and unit_definitions.tile_slot(u["type_id"]) == unit_definitions.SLOT_MILITARY
        ):
            return u
    return None


def city_combat_strength(snap: dict[str, Any], city: dict[str, Any]) -> CombatStrength:
    garrison = city_garrison(snap, city)
    return city_combat_rules.city_strength(
        0
        if garrison is None
        else city_combat_rules.garrison_bonus(garrison["type_id"], int(garrison["current_hp"]))
    )


def enemy_city_at(snap: dict[str, Any], pos: tuple[int, int], owner_id: int) -> bool:
    city = city_at(snap, pos)
    return city is not None and int(city["owner_id"]) != owner_id


def captured_this_turn(snap: dict[str, Any], city: dict[str, Any]) -> bool:
    """Captured in the running turn: a player's turns have different numbers, and
    only the current player captures."""
    return city.get("captured_in_turn") == snap["turn_state"]["turn_number"]


def remaining_movement(unit: dict[str, Any]) -> int:
    """The unit's movement points. A unit saved before they existed has none
    stored: it reads as full, or as spent when it has attacked this turn, and
    gets the field with its next step, attack or own turn."""
    stored = unit.get("remaining_movement")
    if _is_exact_int(stored):
        return stored
    if bool(unit.get("has_attacked", False)):
        return movement_points.AFTER_ATTACK
    return movement_points.full(str(unit["type_id"]))


def step_cost_onto(world_map: WorldMap, snap: dict[str, Any], tile: tuple[int, int]) -> int:
    """What a step onto the tile costs. A city has no forest on its own tile."""
    forest = world_map.tile_at(*tile).ground_cover == GROUND_FOREST
    return movement_points.step_cost(forest and city_at(snap, tile) is None)


def walk(
    world_map: WorldMap, snap: dict[str, Any], action: dict[str, Any]
) -> tuple[list[dict[str, Any]], str]:
    """Takes a move_unit action step by step, each by the rules of a single step.
    Returns the snapshot after each step taken, and why it stopped before the end ("" if
    it did not)."""
    taken: list[dict[str, Any]] = []
    at = action["from"]
    for to in action.get("path", [action["to"]]):
        step = {**action, "from": at, "to": to}
        step.pop("path", None)
        for check in (
            lambda: validate_move_unit_pre_map(snap, step),
            lambda: validate_move_unit_destination(world_map, snap, step),
        ):
            vr = check()
            if not vr["ok"]:
                return taken, str(vr["reason"])
        snap = apply_move_unit(world_map, snap, step)
        taken.append(snap)
        at = to
    return taken, ""


def routes(
    world_map: WorldMap, snap: dict[str, Any], unit_id: int
) -> dict[tuple[int, int], list[tuple[int, int]]]:
    """Every tile the unit can stand on this turn by steps alone, its own excluded, with
    the way there: the one that leaves most movement points, then the one with fewest
    steps. Found by taking the legal steps one after another, so the step rules decide."""
    start = _tile(_unit_by_id(snap, unit_id)["position"])
    best = {start: remaining_movement(_unit_by_id(snap, unit_id))}
    ways: dict[tuple[int, int], list[tuple[int, int]]] = {start: []}
    queue = [(snap, [])]
    while queue:
        at, way = queue.pop(0)
        unit = _unit_by_id(at, unit_id)
        q, r = _tile(unit["position"])
        for dq, dr in DIRECTIONS:
            to = (q + dq, r + dr)
            taken, _ = walk(world_map, at, {
                "schema_version": SCHEMA_VERSION,
                "action_type": MOVE_UNIT_ACTION_TYPE,
                "actor_id": int(unit["owner_id"]),
                "unit_id": unit_id,
                "from": [q, r],
                "to": list(to),
            })
            if not taken:
                continue
            left = remaining_movement(_unit_by_id(taken[-1], unit_id))
            if left > best.get(to, -1):
                best[to] = left
                ways[to] = [*way, to]
                queue.append((taken[-1], ways[to]))
    del ways[start]
    return dict(sorted(ways.items()))


def reachable_tiles(
    world_map: WorldMap, snap: dict[str, Any], unit_id: int
) -> list[tuple[int, int]]:
    """How far the unit's movement points last this turn, its own tile excluded: by the
    step rules, as if no other unit and no enemy city were there. An escort partner
    still has to have the points to follow."""
    unit = _unit_by_id(snap, unit_id)
    partner = escort_partner(snap, unit)
    owner = int(unit["owner_id"])
    return list(routes(world_map, {
        **snap,
        "units": [u for u in (unit, partner) if u is not None],
        "cities": [{**c, "owner_id": owner} for c in snap.get("cities", [])],
    }, unit_id))


def _owned_city_count(snap: dict[str, Any], owner_id: int) -> int:
    return sum(1 for c in snap.get("cities", []) if int(c["owner_id"]) == owner_id)


def progress_state_for(snap: dict[str, Any]) -> ProgressState:
    """The match's research state. A match saved before research existed has
    none: it reads as the start defaults, and is only written with the next
    accepted research choice or end_turn."""
    stored = snap.get("progress_state")
    if isinstance(stored, dict):
        return ProgressState.from_snapshot_dict(stored)
    return ProgressState.with_default_unlocks_for_players(
        [int(p) for p in snap["turn_state"]["players"]]
    )


def city_building_ids(snap: dict[str, Any], city: dict[str, Any]) -> list[str]:
    """The city's finished buildings. A city saved before buildings existed
    has no list: the owner's first city (lowest id) is the capital and has the
    palace. A capture stores the list on every city, so this never reads a
    city that has changed owner."""
    stored = city.get("building_ids")
    if isinstance(stored, list):
        return [str(b) for b in stored]
    first_id = min(
        int(c["id"]) for c in snap["cities"] if int(c["owner_id"]) == int(city["owner_id"])
    )
    return [building_definitions.BUILDING_ID_PALACE] if int(city["id"]) == first_id else []


def _tile(value: Any) -> tuple[int, int]:
    return (int(value[0]), int(value[1]))


def tile_is_owned(snap: dict[str, Any], pos: tuple[int, int]) -> bool:
    return any(
        pos == _tile(t) for c in snap.get("cities", []) for t in c.get("owned_tiles", [])
    )


def smooth_edges(world_map: WorldMap):
    """WorldMap fact for the territory rule: a missing edge record or a cliff
    does not connect."""
    return lambda a, b: (
        world_map.has_edge_between(a, b)
        and world_map.edge_between(a, b).transition == EDGE_SMOOTH
    )


def lacks_territory(snap: dict[str, Any]) -> bool:
    return any("owned_tiles" not in c for c in snap.get("cities", []))


def with_territory(snap: dict[str, Any], world_map: WorldMap) -> dict[str, Any]:
    """The snapshot with owned_tiles on every city. Cities saved before
    territory existed get the derived start territory; nothing else changes,
    the revision included."""
    cities = snap.get("cities", [])
    filled = city_territory_rules.fill_missing(
        (
            (
                int(c["id"]),
                _tile(c["position"]),
                [_tile(t) for t in c["owned_tiles"]] if "owned_tiles" in c else None,
            )
            for c in cities
        ),
        smooth_edges(world_map),
    )
    return {
        **snap,
        "cities": [
            {**c, "owned_tiles": [list(t) for t in filled[int(c["id"])]]}
            if int(c["id"]) in filled
            else c
            for c in cities
        ],
    }


def economy_of_city(
    city: dict[str, Any], building_ids: list[str], world_map: WorldMap
) -> city_economy_rules.CityEconomy:
    """Snapshot-v3 and WorldMap facts for the canonical economy rule."""
    return city_economy_rules.city_economy(
        population=int(city["population"]),
        center=_tile(city["position"]),
        owned_tiles=[_tile(t) for t in city["owned_tiles"]],
        locked_tiles=[_tile(t) for t in city["locked_tiles"]],
        building_ids=building_ids,
        ground_at=lambda t: world_map.tile_at(*t).ground_cover,
    )


def _founder_facts(
    snap: dict[str, Any], unit_id: int
) -> city_founding_rules.FounderFacts | None:
    """Snapshot-v3 adapter: minimal founder facts for the canonical rules."""
    unit = _unit_by_id(snap, unit_id)
    if unit is None:
        return None
    return city_founding_rules.FounderFacts(
        owner_id=int(unit["owner_id"]),
        type_id=str(unit["type_id"]),
        position=(int(unit["position"][0]), int(unit["position"][1])),
        just_captured=bool(unit.get("just_captured", False)),
    )


def _is_coord_pair(value: Any) -> bool:
    return (
        isinstance(value, list)
        and len(value) == 2
        and all(_is_exact_int(x) for x in value)
    )


def validate_move_unit_pre_map(snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    """Envelope, current-player, unit, and from checks (no WorldMap needed)."""
    if action.get("action_type") != MOVE_UNIT_ACTION_TYPE:
        return _fail("wrong_action_type")
    schema = action.get("schema_version")
    if not _is_exact_int(schema) or schema != SCHEMA_VERSION:
        return _fail("unsupported_schema_version")
    if (
        "actor_id" not in action
        or "unit_id" not in action
        or "from" not in action
        or "to" not in action
    ):
        return _fail("malformed_action")
    if not _is_exact_int(action["actor_id"]) or not _is_exact_int(action["unit_id"]):
        return _fail("malformed_action")
    if not _is_coord_pair(action["from"]) or not _is_coord_pair(action["to"]):
        return _fail("malformed_action")
    if "path" in action:
        path = action["path"]
        if (
            not isinstance(path, list) or not path
            or not all(_is_coord_pair(tile) for tile in path) or path[-1] != action["to"]
        ):
            return _fail("malformed_action")

    if int(action["actor_id"]) != _current_player_id(snap):
        return _fail("not_current_player")

    unit = _unit_by_id(snap, int(action["unit_id"]))
    if unit is None:
        return _fail("unknown_unit")
    if int(unit["owner_id"]) != int(action["actor_id"]):
        return _fail("unit_not_owned_by_player")
    if [int(unit["position"][0]), int(unit["position"][1])] != [
        int(action["from"][0]),
        int(action["from"][1]),
    ]:
        return _fail("from_does_not_match_unit_position")
    if bool(unit.get("has_attacked", False)):
        return _fail("unit_already_attacked")
    if not movement_points.can_step(remaining_movement(unit)):
        return _fail("movement_exhausted")
    return _ok()


def validate_move_unit_destination(
    world_map: WorldMap,
    snap: dict[str, Any],
    action: dict[str, Any],
) -> dict[str, Any]:
    """Destination legality from the authoritative WorldMap only."""
    from_c = (int(action["from"][0]), int(action["from"][1]))
    to_c = (int(action["to"][0]), int(action["to"][1]))

    if not world_map.has_tile_coord(to_c):
        return _fail("destination_not_on_map")
    delta = (to_c[0] - from_c[0], to_c[1] - from_c[1])
    if delta not in DIRECTIONS:
        return _fail("destination_not_adjacent")
    # Both tiles exist and are adjacent => the derived edge record must exist.
    # A missing record is a content/derivation invariant violation: fail
    # closed as a rejection, never treat it as passable.
    if not world_map.has_edge_between(from_c, to_c):
        return _fail("destination_edge_missing")
    if world_map.edge_between(from_c, to_c).transition == EDGE_CLIFF:
        return _fail("destination_cliff_blocked")
    unit = _unit_by_id(snap, int(action["unit_id"]))
    if enemy_city_at(snap, to_c, int(unit["owner_id"])):
        return _fail("destination_enemy_city")
    partner = escort_partner(snap, unit)
    present = [_occupant(u) for u in units_at(snap, to_c)]
    for mover in [unit] if partner is None else [unit, partner]:
        if not tile_occupancy.has_room(_occupant(mover), present):
            return _fail("destination_occupied")
    cost = step_cost_onto(world_map, snap, to_c)
    if not movement_points.can_step(remaining_movement(unit), cost):
        return _fail("not_enough_movement")
    if partner is not None and not movement_points.can_step(remaining_movement(partner), cost):
        return _fail("escort_movement_exhausted")
    return _ok()


def apply_move_unit(
    world_map: WorldMap, snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    """New snapshot with the unit, and its escort partner, moved, the step paid by
    each and revision bumped. Only after both validation phases returned ok. Units
    stay sorted ascending by id."""
    unit = _unit_by_id(snap, int(action["unit_id"]))
    partner = escort_partner(snap, unit)
    movers = {u["id"] for u in (unit, partner) if u is not None}
    cost = step_cost_onto(world_map, snap, _tile(action["to"]))
    new_units: list[dict[str, Any]] = []
    for u in snap["units"]:
        if u["id"] in movers:
            new_units.append(
                {
                    **u,
                    "position": [int(action["to"][0]), int(action["to"][1])],
                    "remaining_movement": movement_points.after_step(remaining_movement(u), cost),
                }
            )
        else:
            new_units.append(dict(u))
    new_units.sort(key=lambda u: int(u["id"]))
    return {
        **snap,
        "revision": int(snap["revision"]) + 1,
        "units": new_units,
    }


def validate_attack_unit_pre_map(snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    """Envelope, current-player, unit, and combat-state checks (no WorldMap
    needed); adjacency/edge checks run after the caller resolved +
    identity-verified the map."""
    return _validate_melee_pre_map(snap, action, ATTACK_UNIT_ACTION_TYPE)


def validate_capture_unit_pre_map(snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    return _validate_melee_pre_map(snap, action, CAPTURE_UNIT_ACTION_TYPE)


def _validate_melee_pre_map(
    snap: dict[str, Any], action: dict[str, Any], action_type: str
) -> dict[str, Any]:
    """The one chain for both melee actions; they differ in what the target is."""
    capture = action_type == CAPTURE_UNIT_ACTION_TYPE
    if action.get("action_type") != action_type:
        return _fail("wrong_action_type")
    schema = action.get("schema_version")
    if not _is_exact_int(schema) or schema != SCHEMA_VERSION:
        return _fail("unsupported_schema_version")
    if (
        "actor_id" not in action
        or "attacker_id" not in action
        or "defender_id" not in action
    ):
        return _fail("malformed_action")
    if not all(
        _is_exact_int(action[k]) for k in ("actor_id", "attacker_id", "defender_id")
    ):
        return _fail("malformed_action")

    if int(action["actor_id"]) != _current_player_id(snap):
        return _fail("not_current_player")

    attacker = _unit_by_id(snap, int(action["attacker_id"]))
    if attacker is None:
        return _fail("unknown_attacker")
    defender = _unit_by_id(snap, int(action["defender_id"]))
    if defender is None:
        return _fail("unknown_defender")
    if int(attacker["owner_id"]) != int(action["actor_id"]):
        return _fail("actor_not_owner")
    # Combat 0.1 is melee-combatant only (locked): production warrior plus
    # debug generated_warrior (same role/stats). Settlers and other types stay
    # outside N7g — rejection reasons keep the historical warrior wording.
    if not unit_definitions.is_melee_combatant(str(attacker["type_id"])):
        return _fail("attacker_not_warrior")
    if capture:
        if not unit_definitions.can_be_captured(str(defender["type_id"])):
            return _fail("target_cannot_be_captured")
    elif not unit_definitions.is_melee_combatant(str(defender["type_id"])):
        return _fail("defender_not_warrior")
    if int(attacker["owner_id"]) == int(defender["owner_id"]):
        return _fail("cannot_attack_own_unit")
    if capture and _tile_companion(snap, defender) is not None:
        return _fail("target_is_protected")
    vr = _attack_budget(snap, attacker)
    if not vr["ok"]:
        return vr
    city = city_at(snap, _tile(defender["position"]))
    if city is not None and city["owner_id"] == defender["owner_id"]:
        return _fail("target_in_city")
    return _ok()


def validate_attack_city_pre_map(snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    if action.get("action_type") != ATTACK_CITY_ACTION_TYPE:
        return _fail("wrong_action_type")
    schema = action.get("schema_version")
    if not _is_exact_int(schema) or schema != SCHEMA_VERSION:
        return _fail("unsupported_schema_version")
    if not all(_is_exact_int(action.get(k)) for k in ("actor_id", "attacker_id", "city_id")):
        return _fail("malformed_action")
    if action["actor_id"] != _current_player_id(snap):
        return _fail("not_current_player")
    attacker = _unit_by_id(snap, action["attacker_id"])
    if attacker is None:
        return _fail("unknown_attacker")
    city = city_by_id(snap, action["city_id"])
    if city is None:
        return _fail("unknown_city")
    if int(attacker["owner_id"]) != action["actor_id"]:
        return _fail("actor_not_owner")
    if not unit_definitions.can_capture_city(str(attacker["type_id"])):
        return _fail("attacker_cannot_capture_city")
    if int(city["owner_id"]) == action["actor_id"]:
        return _fail("cannot_attack_own_city")
    return _attack_budget(snap, attacker)


def _attack_budget(snap: dict[str, Any], attacker: dict[str, Any]) -> dict[str, Any]:
    """One attack per turn, a point left, and an escorted unit that can follow."""
    if bool(attacker.get("has_attacked", False)):
        return _fail("attacker_already_attacked")
    if not movement_points.can_attack(remaining_movement(attacker)):
        return _fail("movement_exhausted")
    # Taking the tile must be possible for the pair before any damage is done.
    # Its edge is checked with the target, and the taken tile always has room.
    # Following is part of the attack, not a step: one point is enough in forest too.
    escorted = escort_partner(snap, attacker)
    if escorted is not None and not movement_points.can_step(remaining_movement(escorted)):
        return _fail("escort_movement_exhausted")
    return _ok()


def validate_attack_unit_target(
    world_map: WorldMap,
    snap: dict[str, Any],
    action: dict[str, Any],
) -> dict[str, Any]:
    """Adjacency + edge legality from the authoritative WorldMap only — the
    SAME single edge-legality source movement uses: melee requires a smooth
    connecting edge; a cliff or a missing record blocks fail-closed."""
    defender = _unit_by_id(snap, int(action["defender_id"]))
    return _validate_melee_edge(world_map, snap, action, _tile(defender["position"]))


def validate_attack_city_target(
    world_map: WorldMap, snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    city = city_by_id(snap, action["city_id"])
    return _validate_melee_edge(world_map, snap, action, _tile(city["position"]))


def _validate_melee_edge(
    world_map: WorldMap, snap: dict[str, Any], action: dict[str, Any], d_pos: tuple[int, int]
) -> dict[str, Any]:
    a_pos = _tile(_unit_by_id(snap, int(action["attacker_id"]))["position"])
    delta = (d_pos[0] - a_pos[0], d_pos[1] - a_pos[1])
    if delta not in DIRECTIONS:
        return _fail("defender_not_adjacent")
    if not world_map.has_edge_between(a_pos, d_pos):
        return _fail("attack_edge_missing")
    if world_map.edge_between(a_pos, d_pos).transition == EDGE_CLIFF:
        return _fail("attack_cliff_blocked")
    return _ok()


def unit_combat_strength(unit: dict[str, Any]) -> CombatStrength | None:
    """The unit's strength as it stands; None for a unit that cannot fight."""
    return combat_strength_for_type(str(unit["type_id"]), int(unit["current_hp"]))


def melee_strengths(
    world_map: WorldMap, attacker: dict[str, Any], target: tuple[int, int]
) -> tuple[CombatStrength, CombatStrength]:
    """The attacker's strength in its blow against the tile, and against the blow in
    return. The one source for the exchange and for what is shown before it."""
    bonus = height_bonus(
        world_map.tile_elevation(*_tile(attacker["position"])), world_map.tile_elevation(*target)
    )
    attack = combat_strength_for_type(
        str(attacker["type_id"]), int(attacker["current_hp"]), bonus
    )
    defence = unit_combat_strength(attacker)
    assert attack is not None and defence is not None
    return attack, defence


def resolve_attack_combat(
    world_map: WorldMap, snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    """Deterministic combat result via the SHARED pure Local Combat 0.1
    core; both strengths are the effective ones at the HP before the attack.
    Only after both validation phases returned ok."""
    attacker = _unit_by_id(snap, int(action["attacker_id"]))
    defender = _unit_by_id(snap, int(action["defender_id"]))
    attack, defence = melee_strengths(world_map, attacker, _tile(defender["position"]))
    defender_strength = unit_combat_strength(defender)
    assert defender_strength is not None
    return {
        "attacker_id": int(attacker["id"]),
        "defender_id": int(defender["id"]),
        **resolve_combat(
            attack.effective,
            defender_strength.effective,
            int(attacker["current_hp"]),
            int(defender["current_hp"]),
            defence.effective,
        ),
        "attacker_defence": defence.effective,
    }


def _take_tile(units: list[dict[str, Any]], attacker_id: int, to: list[int]) -> None:
    """The winning attacker takes the tile. Changes the given fresh rows in place;
    a defeated defender is already gone from them. The attacker's escorted unit
    follows; an enemy unit still on the tile changes owner."""
    attacker = next(u for u in units if u["id"] == attacker_id)
    origin = attacker["position"]
    escorted = next((u for u in units if u.get("escorted_by") == attacker_id), None)
    captured = [
        u for u in units if u["position"] == to and u["owner_id"] != attacker["owner_id"]
    ]
    for u in captured:
        u.pop("escorted_by", None)
        u.update(
            owner_id=attacker["owner_id"],
            position=list(origin if escorted is not None else to),
            remaining_movement=movement_points.AFTER_ATTACK,
            just_captured=True,
        )
    attacker.update(
        position=list(to), has_attacked=True, remaining_movement=movement_points.AFTER_ATTACK
    )
    if escorted is not None:
        escorted.update(position=list(to), remaining_movement=movement_points.AFTER_ATTACK)


def _with_units(snap: dict[str, Any], units: list[dict[str, Any]]) -> dict[str, Any]:
    return {
        **snap,
        "revision": int(snap["revision"]) + 1,
        "units": sorted(units, key=lambda u: int(u["id"])),
    }


def captured_unit_ids(before: dict[str, Any], after: dict[str, Any]) -> list[int]:
    owners = {u["id"]: u["owner_id"] for u in before["units"]}
    return [u["id"] for u in after["units"] if owners.get(u["id"]) != u["owner_id"]]


def apply_capture_unit(snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    """Only after both validation phases returned ok."""
    units = [dict(u) for u in snap["units"]]
    target = _unit_by_id(snap, int(action["defender_id"]))
    _take_tile(units, int(action["attacker_id"]), list(target["position"]))
    return _with_units(snap, units)


def apply_attack_city(
    world_map: WorldMap, snap: dict[str, Any], action: dict[str, Any]
) -> tuple[dict[str, Any], dict[str, Any]]:
    """The whole attack, capture included, as one new snapshot plus the combat
    result. Only after both validation phases returned ok."""
    attacker_id, city_id = action["attacker_id"], action["city_id"]
    attacker, city = _unit_by_id(snap, attacker_id), city_by_id(snap, city_id)
    attack, defence = melee_strengths(world_map, attacker, _tile(city["position"]))
    result = resolve_combat(
        attack.effective,
        city_combat_strength(snap, city).effective,
        int(attacker["current_hp"]),
        city_hp(city),
        defence.effective,
    )
    result["attacker_defence"] = defence.effective
    captured = bool(result["defender_killed"])
    garrison = city_garrison(snap, city) if captured else None
    units = []
    for u in snap["units"]:
        if garrison is not None and u["id"] == garrison["id"]:
            continue
        if u["id"] == attacker_id:
            if result["attacker_killed"]:
                continue
            units.append(
                {
                    **u,
                    "current_hp": result["attacker_hp_after"],
                    "has_attacked": True,
                    "remaining_movement": movement_points.AFTER_ATTACK,
                }
            )
        elif result["attacker_killed"] and u.get("escorted_by") == attacker_id:
            units.append(_unlinked(u))
        else:
            units.append(dict(u))
    if captured:
        _take_tile(units, attacker_id, list(city["position"]))
        cities = _cities_after_capture(snap, city_id, int(attacker["owner_id"]))
    else:
        cities = [
            {**c, "current_hp": result["defender_hp_after"], "attacked_since_owner_turn": True}
            if c["id"] == city_id
            else c
            for c in snap["cities"]
        ]
    return {**_with_units(snap, units), "cities": cities}, {**result, "garrison": garrison}


def _cities_after_capture(
    snap: dict[str, Any], city_id: int, new_owner_id: int
) -> list[dict[str, Any]]:
    buildings = city_combat_rules.buildings_after_capture(
        {
            c["id"]: city_combat_rules.CityHolding(c["owner_id"], city_building_ids(snap, c))
            for c in snap["cities"]
        },
        city_id,
        new_owner_id,
    )
    out = []
    for c in snap["cities"]:
        row = {**c, "building_ids": buildings[c["id"]]}
        if c["id"] == city_id:
            row.update(
                owner_id=new_owner_id,
                current_hp=city_combat_rules.CAPTURED_HP,
                population=city_combat_rules.population_after_capture(int(c["population"])),
                food_stored=0,
                locked_tiles=[],
                current_project=None,
                attacked_since_owner_turn=True,
                captured_in_turn=snap["turn_state"]["turn_number"],
            )
        out.append(row)
    return out


def _is_in_the_match(snap: dict[str, Any], player: int) -> bool:
    return any(c["owner_id"] == player for c in snap.get("cities", [])) or any(
        u["owner_id"] == player
        and (
            unit_definitions.can_found_city(u["type_id"])
            or unit_definitions.can_capture_city(u["type_id"])
        )
        for u in snap["units"]
    )


def settle_elimination(
    snap: dict[str, Any],
) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    """Called on the finished state of an action that can cost a player a city or
    a unit. Eliminated players lose their remaining units; the last player left
    wins. Returns the snapshot and the unstamped match_finished event, if any."""
    left = [p for p in snap["turn_state"]["players"] if _is_in_the_match(snap, p)]
    if len(left) == len(snap["turn_state"]["players"]):
        return snap, []
    snap = {**snap, "units": [u for u in snap["units"] if u["owner_id"] in left]}
    if len(left) != 1:
        return snap, []
    snap, event = match_lifecycle.finish_match(
        snap, left[0], match_lifecycle.REASON_LAST_PLAYER_STANDING
    )
    return snap, [event]


def validate_give_up(snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    """No check of whose turn it is: the seat credential decides who may give up."""
    if action.get("action_type") != GIVE_UP_ACTION_TYPE:
        return _fail("wrong_action_type")
    schema = action.get("schema_version")
    if not _is_exact_int(schema) or schema != SCHEMA_VERSION:
        return _fail("unsupported_schema_version")
    if not _is_exact_int(action.get("actor_id")):
        return _fail("malformed_action")
    players = snap["turn_state"]["players"]
    if len(players) != 2 or action["actor_id"] not in players:
        return _fail("not_a_two_player_match")
    return _ok()


def apply_give_up(
    snap: dict[str, Any], action: dict[str, Any]
) -> tuple[dict[str, Any], dict[str, Any]]:
    """The finished snapshot and the unstamped match_finished event."""
    winner = next(p for p in snap["turn_state"]["players"] if p != action["actor_id"])
    return match_lifecycle.finish_match(
        {**snap, "revision": int(snap["revision"]) + 1},
        winner,
        match_lifecycle.REASON_GAVE_UP,
    )


def validate_set_escort(snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    if action.get("action_type") != SET_ESCORT_ACTION_TYPE:
        return _fail("wrong_action_type")
    schema = action.get("schema_version")
    if not _is_exact_int(schema) or schema != SCHEMA_VERSION:
        return _fail("unsupported_schema_version")
    if (
        not _is_exact_int(action.get("actor_id"))
        or not _is_exact_int(action.get("unit_id"))
        or not isinstance(action.get("active"), bool)
    ):
        return _fail("malformed_action")
    if action["actor_id"] != _current_player_id(snap):
        return _fail("not_current_player")
    unit = _unit_by_id(snap, action["unit_id"])
    if unit is None:
        return _fail("unknown_unit")
    if int(unit["owner_id"]) != action["actor_id"]:
        return _fail("unit_not_owned_by_player")
    if _tile_companion(snap, unit) is None:
        return _fail("no_unit_to_escort")
    if (escort_partner(snap, unit) is not None) == action["active"]:
        return _fail("escort_already_set")
    return _ok()


def apply_set_escort(snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    """Links or unlinks the two units on the tile; nothing else changes. Only
    after validate_set_escort returned ok."""
    unit = _unit_by_id(snap, action["unit_id"])
    pair = [unit, _tile_companion(snap, unit)]
    civilian, military = sorted(
        pair, key=lambda u: unit_definitions.tile_slot(u["type_id"])
    )
    units = []
    for u in snap["units"]:
        row = _unlinked(u) if u["id"] == civilian["id"] else dict(u)
        if action["active"] and u["id"] == civilian["id"]:
            row["escorted_by"] = military["id"]
        units.append(row)
    return _with_units(snap, units)


def apply_attack_unit(
    snap: dict[str, Any],
    action: dict[str, Any],
    combat_result: dict[str, Any],
) -> dict[str, Any]:
    """New snapshot after resolved combat, revision bumped exactly once.

    Units at 0 HP are eliminated. A surviving attacker gets has_attacked =
    true. Tile occupation (authoritative, in the snapshot position only —
    no presentation fields): surviving defender → attacker stays on its
    original tile; defender eliminated and attacker survives → attacker
    captures the defender's former tile; attacker killed by retaliation →
    no capture (attacker removed, its escorted unit stays, unlinked). Taking
    the tile brings the escorted unit and captures a settler (_take_tile). A
    surviving defender only takes damage. Units stay sorted ascending by id."""
    attacker_id = int(action["attacker_id"])
    defender_id = int(action["defender_id"])
    attacker_killed = bool(combat_result["attacker_killed"])
    defender_killed = bool(combat_result["defender_killed"])
    defender = _unit_by_id(snap, defender_id)
    killed_ids = {
        i for i, killed in ((attacker_id, attacker_killed), (defender_id, defender_killed)) if killed
    }
    new_units: list[dict[str, Any]] = []
    for u in snap["units"]:
        uid = int(u["id"])
        if uid in killed_ids:
            continue
        if uid == attacker_id:
            new_units.append(
                {
                    **u,
                    "current_hp": int(combat_result["attacker_hp_after"]),
                    "has_attacked": True,
                    "remaining_movement": movement_points.AFTER_ATTACK,
                }
            )
        elif uid == defender_id:
            new_units.append(
                {**u, "current_hp": int(combat_result["defender_hp_after"])}
            )
        elif u.get("escorted_by") in killed_ids:
            new_units.append(_unlinked(u))
        else:
            new_units.append(dict(u))
    if defender_killed and not attacker_killed:
        _take_tile(new_units, attacker_id, list(defender["position"]))
    return _with_units(snap, new_units)


def validate_found_city(snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    """N8a found_city wire/envelope checks, then the CANONICAL founding
    decision chain (city_founding_rules) over snapshot-v3 facts.

    Locked first-failure order through tile_already_owned (owned by the
    canonical rules). No WorldMap reads: city positions and stored territory
    are the only city-placement restrictions after the unit checks.
    """
    if action.get("action_type") != FOUND_CITY_ACTION_TYPE:
        return _fail("wrong_action_type")
    schema = action.get("schema_version")
    if not _is_exact_int(schema) or schema != SCHEMA_VERSION:
        return _fail("unsupported_schema_version")
    if (
        "actor_id" not in action
        or "unit_id" not in action
        or "position" not in action
    ):
        return _fail("malformed_action")
    if not _is_exact_int(action["actor_id"]) or not _is_exact_int(action["unit_id"]):
        return _fail("malformed_action")
    if not _is_coord_pair(action["position"]):
        return _fail("malformed_action")

    pos = (int(action["position"][0]), int(action["position"][1]))
    # A missing, dead, or already-consumed unit yields founder=None →
    # unknown_unit from the canonical chain (duplicate/stale founding posts
    # after a successful consume land there; no partial mutation).
    return city_founding_rules.validate_found_city(
        actor_id=int(action["actor_id"]),
        current_player_id=_current_player_id(snap),
        founder=_founder_facts(snap, int(action["unit_id"])),
        position=pos,
        tile_has_city=city_at(snap, pos) is not None,
        tile_is_owned=tile_is_owned(snap, pos),
    )


def apply_found_city(
    snap: dict[str, Any], action: dict[str, Any], world_map: WorldMap
) -> dict[str, Any]:
    """Atomic founding: materialize the ONE canonical founding transition
    into snapshot v3. Only after validate_found_city returned ok. The
    transition decides founder consumption, city-id allocation, and
    next-city-id advancement — this adapter only reshapes it into v3 rows
    (cities sorted ascending by id; remaining units keep all combat fields
    unchanged), adds the start territory and bumps revision."""
    snap = with_territory(snap, world_map)
    actor_id = int(action["actor_id"])
    t = city_founding_rules.found_city_transition(
        owner_id=actor_id,
        founder_unit_id=int(action["unit_id"]),
        position=(int(action["position"][0]), int(action["position"][1])),
        owned_city_count=_owned_city_count(snap, actor_id),
        next_city_id=int(snap["next_city_id"]),
    )
    new_city = {
        "id": t.city_id,
        "owner_id": t.owner_id,
        "position": [t.position[0], t.position[1]],
        "name": t.name,
        "current_project": t.current_project,
        "building_ids": [building_definitions.BUILDING_ID_PALACE] if t.is_capital else [],
        "current_hp": city_combat_rules.MAX_HP,
        "owned_tiles": [
            list(tile)
            for tile in city_territory_rules.starting_tiles(
                t.position,
                smooth_edges(world_map),
                {_tile(o) for c in snap["cities"] for o in c["owned_tiles"]},
            )
        ],
        "population": city_economy_rules.STARTING_POPULATION,
        "food_stored": 0,
        "locked_tiles": [],
    }
    new_cities = [dict(c) for c in snap.get("cities", [])]
    new_cities.append(new_city)
    new_cities.sort(key=lambda c: int(c["id"]))
    new_units = [
        dict(u) for u in snap["units"] if int(u["id"]) != t.consumed_unit_id
    ]
    new_units.sort(key=lambda u: int(u["id"]))
    return {
        **snap,
        "revision": int(snap["revision"]) + 1,
        "units": new_units,
        "cities": new_cities,
        "next_city_id": t.next_city_id,
    }


def _city_production_facts(
    snap: dict[str, Any], city_id: int
) -> city_production_rules.CityProductionFacts | None:
    """Snapshot-v3 adapter: minimal city facts for the canonical rules."""
    city = city_by_id(snap, city_id)
    if city is None:
        return None
    return city_production_rules.CityProductionFacts(
        owner_id=int(city["owner_id"]),
        active_project_id=city_production_rules.active_project_id(
            city.get("current_project", None)
        ),
        building_ids=tuple(city_building_ids(snap, city)),
    )


def validate_set_city_production(
    snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    """N8b set_city_production wire/envelope checks, then the CANONICAL
    selection decision chain (city_production_rules) over snapshot-v3 facts.

    Locked first-failure order through building_already_present (owned by the
    canonical rules). No WorldMap reads. The actor's own unlocks are the policy.
    """
    if action.get("action_type") != SET_CITY_PRODUCTION_ACTION_TYPE:
        return _fail("wrong_action_type")
    schema = action.get("schema_version")
    if (
        not _is_exact_int(schema)
        or schema != SET_CITY_PRODUCTION_SCHEMA_VERSION
    ):
        return _fail("unsupported_schema_version")
    if (
        "actor_id" not in action
        or "city_id" not in action
        or "project_id" not in action
    ):
        return _fail("malformed_action")
    if not _is_exact_int(action["actor_id"]) or not _is_exact_int(action["city_id"]):
        return _fail("malformed_action")
    if not isinstance(action["project_id"], str):
        return _fail("malformed_action")

    actor_id = int(action["actor_id"])
    progress = progress_state_for(snap)
    return city_production_rules.validate_set_city_production(
        actor_id=actor_id,
        current_player_id=_current_player_id(snap),
        city=_city_production_facts(snap, int(action["city_id"])),
        project_id=str(action["project_id"]),
        is_project_unlocked=lambda pid: progress.has_unlocked_target(
            actor_id, *cpd.unlock_target(pid)
        ),
    )


def apply_set_city_production(
    snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    """Atomic production selection: materialize the canonical project state
    into snapshot v3 (set/switch/clear current_project), bump revision. Only
    after validate_set_city_production returned ok. New and switched projects
    start at progress 0 with registry cost; none clears.
    """
    city_id = int(action["city_id"])
    new_project = city_production_rules.new_project_state(str(action["project_id"]))

    new_cities: list[dict[str, Any]] = []
    for c in snap.get("cities", []):
        row = dict(c)
        if int(row["id"]) == city_id:
            row["current_project"] = new_project
        new_cities.append(row)
    new_cities.sort(key=lambda c: int(c["id"]))
    return {
        **snap,
        "revision": int(snap["revision"]) + 1,
        "cities": new_cities,
    }


def project_progress_for_event(city: dict[str, Any]) -> int | None:
    """Event project_progress via the canonical representation rule."""
    return city_production_rules.project_progress_for_event(
        city.get("current_project", None)
    )


def validate_set_city_locked_tiles(
    snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    if action.get("action_type") != SET_CITY_LOCKED_TILES_ACTION_TYPE:
        return _fail("wrong_action_type")
    schema = action.get("schema_version")
    if not _is_exact_int(schema) or schema != SCHEMA_VERSION:
        return _fail("unsupported_schema_version")
    tiles = action.get("tiles")
    if (
        not _is_exact_int(action.get("actor_id"))
        or not _is_exact_int(action.get("city_id"))
        or not isinstance(tiles, list)
        or not all(_is_coord_pair(t) for t in tiles)
    ):
        return _fail("malformed_action")
    city = city_by_id(snap, action["city_id"])
    return city_economy_rules.validate_locked_tiles(
        actor_id=action["actor_id"],
        current_player_id=_current_player_id(snap),
        city_owner_id=None if city is None else int(city["owner_id"]),
        population=0 if city is None else int(city["population"]),
        center=(0, 0) if city is None else _tile(city["position"]),
        owned_tiles=[] if city is None else [_tile(t) for t in city["owned_tiles"]],
        current=[] if city is None else [_tile(t) for t in city["locked_tiles"]],
        requested=[_tile(t) for t in tiles],
    )


def apply_set_city_locked_tiles(
    snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    """Only after validate_set_city_locked_tiles returned ok."""
    return {
        **snap,
        "revision": int(snap["revision"]) + 1,
        "cities": [
            {**c, "locked_tiles": [list(t) for t in action["tiles"]]}
            if int(c["id"]) == action["city_id"]
            else c
            for c in snap["cities"]
        ],
    }


def validate_set_current_research(
    snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    if action.get("action_type") != SET_CURRENT_RESEARCH_ACTION_TYPE:
        return _fail("wrong_action_type")
    schema = action.get("schema_version")
    if not _is_exact_int(schema) or schema != SCHEMA_VERSION:
        return _fail("unsupported_schema_version")
    if not _is_exact_int(action.get("actor_id")) or not isinstance(
        action.get("science_id"), str
    ):
        return _fail("malformed_action")
    return research_rules.validate_set_current_research(
        actor_id=int(action["actor_id"]),
        current_player_id=_current_player_id(snap),
        progress_state=progress_state_for(snap),
        science_id=action["science_id"],
    )


def apply_set_current_research(
    snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    """Only after validate_set_current_research returned ok."""
    progress = progress_state_for(snap).with_current_research(
        int(action["actor_id"]), action["science_id"]
    )
    return {
        **snap,
        "revision": int(snap["revision"]) + 1,
        "progress_state": progress.to_snapshot_dict(),
    }


def research_per_turn(snap: dict[str, Any], owner_id: int) -> int:
    """What the player's finished buildings give at the end of the player's present
    or next turn. A city captured this turn gives nothing yet."""
    return sum(
        building_definitions.total_yield(city_building_ids(snap, c), "science")
        for c in snap.get("cities", [])
        if int(c["owner_id"]) == owner_id and not captured_this_turn(snap, c)
    )


def _apply_research_tick(
    snap: dict[str, Any], owner_id: int
) -> tuple[ProgressState, list[dict[str, Any]]]:
    """One research contribution for the ending player, through the canonical
    accrual rule. No choice or no income: nothing accrues, nothing is saved."""
    progress = progress_state_for(snap)
    target = progress.current_research_for(owner_id)
    income = research_per_turn(snap, owner_id)
    if target == "" or income == 0:
        return progress, []
    progress, events = research_rules.accrue_research(progress, owner_id, income, target)
    if progress.has_completed_progress(owner_id, target):
        progress = progress.with_current_research(owner_id, "")
    return progress, events


def validate_end_turn(snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    if action.get("action_type") != END_TURN_ACTION_TYPE:
        return _fail("wrong_action_type")
    schema = action.get("schema_version")
    if not _is_exact_int(schema) or schema != SCHEMA_VERSION:
        return _fail("unsupported_schema_version")
    if "actor_id" not in action or not _is_exact_int(action["actor_id"]):
        return _fail("malformed_action")
    if int(action["actor_id"]) != _current_player_id(snap):
        return _fail("not_current_player")
    return _ok()


def _producing_city_facts(
    cities: list[dict[str, Any]],
) -> list[city_production_rules.ProducingCityFacts]:
    facts: list[city_production_rules.ProducingCityFacts] = []
    for row in cities:
        proj = row.get("current_project", None)
        facts.append(
            city_production_rules.ProducingCityFacts(
                city_id=int(row["id"]),
                owner_id=int(row["owner_id"]),
                position=(int(row["position"][0]), int(row["position"][1])),
                current_project=proj if isinstance(proj, dict) else None,
            )
        )
    return facts


def resolve_production_spawn_tile(
    world_map: WorldMap,
    city_pos: tuple[int, int],
    has_room_at: Callable[[tuple[int, int]], bool],
) -> tuple[int, int] | None:
    """N8c WorldMap placement fact: city tile if it has room for the unit, else
    first smooth-adjacent tile with room in canonical DIRECTIONS order.
    Missing edge records and cliffs fail closed (skip that candidate)."""
    if world_map.has_tile_coord(city_pos) and has_room_at(city_pos):
        return city_pos
    cq, cr = int(city_pos[0]), int(city_pos[1])
    for dq, dr in DIRECTIONS:
        cand = (cq + dq, cr + dr)
        if not has_room_at(cand):
            continue
        if not world_map.has_tile_coord(cand):
            continue
        if not world_map.has_edge_between(city_pos, cand):
            continue
        if world_map.edge_between(city_pos, cand).transition != EDGE_SMOOTH:
            continue
        return cand
    return None


def _heal_cities(
    units: list[dict[str, Any]], cities: list[dict[str, Any]], player: int
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """The start of ``player``'s turn: every city heals; its units only if it was
    not attacked since the last time. The mark is read before it is cleared."""
    resting = {
        _tile(c["position"])
        for c in cities
        if c["owner_id"] == player and not c.get("attacked_since_owner_turn", False)
    }
    healed_units = [
        {
            **u,
            "current_hp": city_combat_rules.healed(
                int(u["current_hp"]), unit_definitions.max_hp_for_type(u["type_id"])
            ),
        }
        if u["owner_id"] == player and _tile(u["position"]) in resting
        else u
        for u in units
    ]
    healed_cities = [
        {
            **{k: v for k, v in c.items() if k != "attacked_since_owner_turn"},
            "current_hp": city_combat_rules.healed(city_hp(c), city_combat_rules.MAX_HP),
        }
        if c["owner_id"] == player
        else c
        for c in cities
    ]
    return healed_units, healed_cities


def apply_end_turn(
    snap: dict[str, Any], world_map: WorldMap
) -> tuple[dict[str, Any], list[dict[str, Any]], list[dict[str, Any]]]:
    """N8c locked end_turn apply (legacy-equivalent timing):

    (1) for each of the ending player's cities, what it yields is worked out
        ONCE from the state before this end_turn; then the production tick,
        then food (store and growth), then one research tick;
    (2) turn advance + N7g.1 has_attacked reset for ALL units, and full
        movement for the units of the player who has just become current, whose
        captured settlers may found from now on and whose cities, with the units
        in them, heal (_heal_cities);
    (3) delivery for the player who has just become current: buildings, then
        units with WorldMap spawn placement / defer through the SAME canonical
        delivery loop.

    Timing: a tech completed here is usable from its owner's next turn. A
    building completed by this tick stands when its owner is current again, so
    its bonus counts from that turn's end_turn, never for the tick that
    finished it. A new inhabitant works, and eats, first at its owner's next
    end_turn.

    Completing the victory tech stores the match result in this same snapshot.

    Returns (new_snap, unstamped production_progress + food + science events,
    unstamped building_completed + unit_produced + match_finished events). The API stamps events and keeps the POST primary
    event/index on the accepted end_turn row.
    """
    ending_player = _current_player_id(snap)
    city_rows = [
        {**c, "building_ids": city_building_ids(snap, c)} for c in snap.get("cities", [])
    ]
    city_facts = _producing_city_facts(city_rows)
    economies = {
        int(c["id"]): economy_of_city(c, c["building_ids"], world_map)
        for c in city_rows
        if int(c["owner_id"]) == ending_player and not captured_this_turn(snap, c)
    }
    new_project_by_id, tick_events = city_production_rules.tick_production(
        city_facts, ending_player, {cid: e.production for cid, e in economies.items()}
    )
    if new_project_by_id:
        updated: list[dict[str, Any]] = []
        for row in city_rows:
            cid = int(row["id"])
            if cid in new_project_by_id:
                updated.append({**row, "current_project": new_project_by_id[cid]})
            else:
                updated.append(row)
        city_rows = updated

    food_events: list[dict[str, Any]] = []
    for i, row in enumerate(city_rows):
        economy = economies.get(int(row["id"]))
        if economy is None:
            continue
        population, food_stored, events = city_economy_rules.advance_food(
            city_id=int(row["id"]),
            owner_id=ending_player,
            population=economy.population,
            food_stored=int(row["food_stored"]),
            total_food=economy.food_income,
            consumption=economy.food_consumption,
        )
        city_rows[i] = {**row, "population": population, "food_stored": food_stored}
        food_events.extend(events)

    progress, science_events = _apply_research_tick(snap, ending_player)

    new_turn = advance_turn_state(snap["turn_state"])
    next_player = int(new_turn["players"][int(new_turn["current_index"])])
    new_units: list[dict[str, Any]] = []
    for u in snap["units"]:
        row = {**u, "has_attacked": False} if "has_attacked" in u else dict(u)
        if int(u["owner_id"]) == next_player:
            row["remaining_movement"] = movement_points.full(str(u["type_id"]))
            row.pop("just_captured", None)
        new_units.append(row)
    new_units, city_rows = _heal_cities(new_units, city_rows, next_player)

    built, building_events = city_production_rules.deliver_completed_buildings(
        _producing_city_facts(city_rows), next_player
    )
    city_rows = [
        {
            **row,
            "building_ids": sorted([*row["building_ids"], built[int(row["id"])]]),
            "current_project": None,
        }
        if int(row["id"]) in built
        else row
        for row in city_rows
    ]

    after_tick_facts = _producing_city_facts(city_rows)
    on_tile: dict[tuple[int, int], list[tile_occupancy.Occupant]] = {}
    for u in new_units:
        on_tile.setdefault(_tile(u["position"]), []).append(_occupant(u))

    def _resolve(
        city: city_production_rules.ProducingCityFacts, unit_type: str, spawns
    ) -> tuple[int, int] | None:
        unit = tile_occupancy.Occupant(city.owner_id, unit_type)

        def has_room_at(tile: tuple[int, int]) -> bool:
            placed = [
                tile_occupancy.Occupant(s["owner_id"], s["unit_type_id"])
                for s in spawns
                if s["position"] == tile
            ]
            present = [*on_tile.get(tile, []), *placed]
            return not enemy_city_at(
                snap, tile, city.owner_id
            ) and tile_occupancy.has_room(unit, present)

        return resolve_production_spawn_tile(world_map, city.position, has_room_at)

    # Alpha-store recreates matches on shape extension; defensive max+1 only
    # covers hand-seeded fixtures that omit next_unit_id.
    if "next_unit_id" in snap and _is_exact_int(snap["next_unit_id"]):
        next_unit_id = int(snap["next_unit_id"])
    elif new_units:
        next_unit_id = max(int(u["id"]) for u in new_units) + 1
    else:
        next_unit_id = 1

    spawns, delivery_events, new_next_unit_id = (
        city_production_rules.deliver_completed_production(
            after_tick_facts,
            next_player,
            next_unit_id,
            resolve_spawn_position=_resolve,
        )
    )
    delivered_city_ids = {int(s["city_id"]) for s in spawns}
    if delivered_city_ids:
        city_rows = [
            {**row, "current_project": None}
            if int(row["id"]) in delivered_city_ids
            else row
            for row in city_rows
        ]
    for s in spawns:
        unit_type = str(s["unit_type_id"])
        pos = s["position"]
        new_units.append(
            {
                "id": int(s["unit_id"]),
                "owner_id": int(s["owner_id"]),
                "position": [int(pos[0]), int(pos[1])],
                "type_id": unit_type,
                "current_hp": unit_definitions.max_hp_for_type(unit_type),
                "has_attacked": False,
                "remaining_movement": movement_points.full(unit_type),
            }
        )
    new_units.sort(key=lambda u: int(u["id"]))
    city_rows.sort(key=lambda c: int(c["id"]))

    new_snap = {
        **snap,
        "revision": int(snap["revision"]) + 1,
        "turn_state": new_turn,
        "units": new_units,
        "cities": city_rows,
        "next_unit_id": int(new_next_unit_id),
        "progress_state": progress.to_snapshot_dict(),
    }
    after_events = [*building_events, *delivery_events]
    if any(
        e["action_type"] == "science_completed"
        and e["progress_id"] == progress_definitions.VICTORY_SCIENCE_ID
        for e in science_events
    ):
        new_snap, finished_event = match_lifecycle.finish_match(
            new_snap, ending_player, progress_definitions.VICTORY_SCIENCE_ID
        )
        after_events.append(finished_event)
    return new_snap, [*tick_events, *food_events, *science_events], after_events
