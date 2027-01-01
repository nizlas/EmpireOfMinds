# N7d world interaction state (client-side presentation/session state only).
#
# Deterministic, network-free state machine for the world-play interaction
# loop: own-unit selection from terrain picks, revision/selection-bound
# served legality, End Turn gating, and out-of-turn poll gating. The scene
# (cloud_world_play.gd) owns the actual HTTP calls; this class only decides
# WHAT to do and guards the locked contracts:
#
# - Served legality only: this class never computes destinations and never
#   constructs actions client-side (including end_turn). It stores the exact
#   served rows and hands one back verbatim for submission; every marker and
#   submission maps one-to-one to a served row.
# - Two INDEPENDENT served-state slots, both bound to the CURRENT revision:
#   the summary-mode `end_turn` row and the selected-unit `move_unit` rows.
#   Every new own-turn snapshot revision refetches the summary row, and —
#   when a valid selection survives — the selection rows as well. Accepting
#   one response never clears the other; a newer snapshot clears BOTH
#   immediately; a selection change refetches only selection legality while
#   a fresh same-revision summary row stays usable. Nothing is ever retained
#   across revisions.
# - Locked served-legality freshness (docs/PHASE_PLAN.md "Planned N7d–N8d"):
#   every response is bound to its request serial, its returned `revision`,
#   the requesting actor, and the REQUESTED selection mode — the response's
#   echoed `selected_unit_id` must match the request (null for summary mode,
#   the exact unit id for selection mode). Stale or mismatched asynchronous
#   responses are discarded, never rendered, never submitted. A served row
#   is NEVER submitted when its bound revision differs from the held
#   snapshot revision.
# - Locked pick semantics feed selection ON THE OWN TURN ONLY: own-unit tile
#   pick selects, miss clears, cliff pick leaves selection unchanged. Out of
#   turn EVERY pick — including an empty miss — is completely inert (turn
#   ownership is checked before any miss-clear semantics).
# - N7g.3 attack rows: the selection slot additionally stores the served
#   `attack_unit` rows (same revision/selection binding as the move rows).
#   Attack-target tiles are looked up from the held snapshot's defender
#   positions for MARKER PLACEMENT ONLY — legality stays entirely served;
#   picking a marked defender tile submits that exact served row.
#   `capture_unit` rows have the same shape and are kept and picked with them, and
#   `attack_city` rows too: their tile is the city's. `attack_strengths` holds the
#   server's strengths for each target tile, shown while the player points at it.
# - City combat: `city_combat` in the summary response is the server's strength of
#   every city, shown on the banners during the own turn. HP comes from the snapshot.
# - Two units on a tile: a tile pick means the unit already selected there, else
#   the military one; the banner's symbols choose either (`can_select_own_unit`).
#   The served `set_escort` row links them or ends the link.
# - N7g.3 combat gate: while an accepted attack's presentation runs, BOTH
#   served slots are invalidated immediately and every gameplay pick /
#   End Turn / row render is inert. The scene enters the gate on the
#   accepted response and the gate clears on the next snapshot apply (the
#   deferred combat apply, or any superseding authoritative snapshot —
#   which also cancels the presentation itself in the view). Presentation
#   pacing only, never gameplay authority.
# - N8a cities: snapshot `cities` mirror + OWN-city selection only (same
#   ownership rule as units — foreign cities stay visible but never become
#   local selection). Locked shared-tile cycle applies only when an own
#   unit shares an OWN city tile (unit first, then alternate; changing tile
#   or clearing resets). An own unit on an enemy city tile never cycles
#   into that city. Snapshot reconcile clears `selected_city_id` when the
#   city is missing OR no longer owned by `my_actor_id` (covers one-PC
#   actor rebinding before selection validation). Served `found_city` and
#   N8b `set_city_production` rows live in the selection slot; Found City /
#   production choices submit the exact served row — never client-built,
#   never optimistic city create / settler consume / project changes.
#   Consumed selected settlers clear selection safely on the next snapshot
#   apply. Stale production rows clear on revision, selection, or actor
#   change with the rest of the selection slot.
# - Research: `progress_state` is mirrored from the snapshot and always read
#   for `my_actor_id` (never for whoever has the turn). The served
#   `set_current_research` rows arrive in the summary slot and share its
#   freshness; the tech view submits the exact served row. `research_per_turn`
#   in the same response is the server's own number, never summed here.
# - City economy: the selection response of an own city carries `city_economy`,
#   the server's numbers and tiles. Nothing is worked out here. While
#   `managing_citizens` is on, picking one of the city's tiles submits that
#   tile's served `pick` action (lock, unlock or move a lock) instead of the
#   normal pick; any other pick works as usual and ends the mode.
extends RefCounted

const ProgressDefinitionsScript = preload("res://domain/content/progress_definitions.gd")
const UnitDefinitionsScript = preload("res://domain/content/unit_definitions.gd")
const BuildingDefinitionsScript = preload("res://domain/content/building_definitions.gd")
const CloudTurnOwnershipScript = preload("res://cloud/cloud_turn_ownership.gd")
const CloudPlayerIdentityScript = preload("res://cloud/cloud_player_identity.gd")

const PICK_NONE := "none"
const PICK_CLEAR := "clear"
const PICK_SELECT_UNIT := "select_unit"
const PICK_SELECT_CITY := "select_city"
const PICK_SUBMIT_MOVE := "submit_move"
const PICK_SUBMIT_ATTACK := "submit_attack"
const PICK_SUBMIT_CITY_TILE := "submit_city_tile"

const NO_SELECTION := -1

# Result reasons; any other is the victory tech's id.
const RESULT_LAST_PLAYER_STANDING := "last_player_standing"
const RESULT_GAVE_UP := "gave_up"
const CHOOSE_RESEARCH_TEXT := "Choose research"
const RESEARCH_AVAILABLE := "available"
const RESEARCH_CURRENT := "current"
const RESEARCH_DISCOVERED := "discovered"
const RESEARCH_LOCKED := "locked"
var my_actor_id: int = -1

# N7d one-PC debug (locked dual-entry direction): when true, the effective
# actor ALWAYS follows the authoritative snapshot's current player, so one
# Godot client controls both players in turn against a local authoritative
# server. Set only by the explicit dev-only opt-in (cloud_world_play guards
# EOM_CLOUD_ONE_PC_DEBUG=1 + world_map + loopback + host token); normal
# multiplayer keeps a fixed seat identity with this flag false. Response
# binding still verifies actor/revision/mode, so responses fetched for the
# PREVIOUS actor can never render or submit after a turn change.
var one_pc_debug := false

# Held authoritative snapshot state (mirrors, never mutated locally).
var revision: int = -1
var turn_state: Dictionary = {}
var units: Array = []
var cities: Array = []
var progress_state: Dictionary = {}
var match_result: Dictionary = {}  # empty while the match is running

# Presentation-only selection state (unit id / city id; NO_SELECTION = none).
# At most one of unit/city is selected at a time.
var selected_unit_id: int = NO_SELECTION
var selected_city_id: int = NO_SELECTION

# Served selection legality (move + N7g.3 attack + N8a found_city + N8b
# set_city_production rows), bound to revision + selection (one binding —
# all arrive in the same response).
var served_move_rows: Array = []
var served_attack_rows: Array = []
var _reachable_tiles: Array = []  # Vector2i, where the server says the selected unit can go this turn
var served_found_city_row: Dictionary = {}
var served_escort_row: Dictionary = {}
var served_production_rows: Array = []
var served_move_revision: int = -1
var served_move_selection: int = NO_SELECTION
# Last served economy. Kept while a newer one is on its way so the panel does not
# flicker; its tile actions are used only while the city rows are fresh.
var _city_economy: Dictionary = {}
# The server's strength of the selected unit (`unit_combat`), kept the same way and
# shown only while it belongs to the unit's present HP.
var _unit_combat: Dictionary = {}
var _attack_strengths: Dictionary = {}  # target tile -> served row, used with fresh attack rows only
var _city_combat: Dictionary = {}  # city id -> served row, dropped when the turn changes
var managing_citizens := false
var served_city_selection: int = NO_SELECTION

# Served summary legality (end_turn row), bound to revision — independent of
# the selection slot; both may be fresh at the same time.
var end_turn_row: Dictionary = {}
var end_turn_revision: int = -1
var served_research_rows: Array = []
var _research_per_turn_by_actor: Dictionary = {}

# Independent freshness bookkeeping per request mode.
var _serial_counter: int = 0
var _pending_summary_serial: int = -1
var _pending_summary_revision: int = -1
var _pending_selection_serial: int = -1
var _pending_selection_unit: int = NO_SELECTION
var _pending_selection_city: int = NO_SELECTION
var _pending_selection_revision: int = -1

# N7f.1 arrival gate (presentation pacing only — NEVER gameplay authority
# or anti-skip enforcement; see CLOUD_PLAY.md). Entered ONLY after an
# accepted move_unit response with a usable authoritative snapshot, bound
# to the exact moved unit id and accepted revision. While active, every
# gameplay pick is inert, End Turn is disabled, no destination rows render
# or submit, and no legality is fetched — released only by the matching
# unit's real visual arrival (or a safe cancellation: the gated unit
# vanishing, turn loss, or a different-revision authoritative snapshot
# superseding the gate). Transport activity (_request_busy in the scene)
# is a deliberately separate concern.
var arrival_gate_unit_id: int = NO_SELECTION
var arrival_gate_revision: int = -1

# N7g.3 combat gate (presentation pacing only — NEVER gameplay authority).
# Entered ONLY when an accepted attack_unit's character presentation begins
# (the scene defers the accepted snapshot until the sequence ends). While
# active every gameplay pick is inert, End Turn is disabled, no rows render
# or submit, and no legality is fetched. Cleared by EVERY snapshot apply:
# the deferred combat apply on completion, or any superseding authoritative
# snapshot (which also cancels the view's presentation).
var combat_gate_active := false


func _init(p_my_actor_id: int = -1) -> void:
	my_actor_id = int(p_my_actor_id)


static func current_player_id(ts: Dictionary) -> int:
	var players_variant = ts.get("players", null)
	if typeof(players_variant) != TYPE_ARRAY:
		return -1
	var players: Array = players_variant
	var index := int(ts.get("current_index", -1))
	if index < 0 or index >= players.size():
		return -1
	return int(players[index])


func is_my_turn() -> bool:
	if my_actor_id < 0 or turn_state.is_empty():
		return false
	return current_player_id(turn_state) == my_actor_id


func unit_by_id(unit_id: int) -> Dictionary:
	for row_variant in units:
		if typeof(row_variant) == TYPE_DICTIONARY and int((row_variant as Dictionary).get("id", -1)) == unit_id:
			return row_variant
	return {}


func city_by_id(city_id: int) -> Dictionary:
	for row_variant in cities:
		if typeof(row_variant) == TYPE_DICTIONARY and int((row_variant as Dictionary).get("id", -1)) == city_id:
			return row_variant
	return {}


# Own unit a pick on `tile` means: the selected one if it stands there, else the
# military one, else the civilian (at most one of each per tile, one owner).
func own_unit_id_at(tile: Vector2i) -> int:
	var found := NO_SELECTION
	for row_variant in units:
		if typeof(row_variant) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = row_variant
		var pos_variant = row.get("position", null)
		if typeof(pos_variant) != TYPE_ARRAY or (pos_variant as Array).size() != 2:
			continue
		var pos: Array = pos_variant
		if Vector2i(int(pos[0]), int(pos[1])) != tile:
			continue
		if int(row.get("owner_id", -1)) != my_actor_id:
			return NO_SELECTION
		var id := int(row.get("id", -1))
		if id == selected_unit_id:
			return id
		if found == NO_SELECTION or not UnitDefinitionsScript.takes_civilian_slot(str(row.get("type_id", ""))):
			found = id
	return found


# The other unit of an escort link, from either side; {} when not linked.
func escort_partner(unit: Dictionary) -> Dictionary:
	if unit.has("escorted_by"):
		return unit_by_id(int(unit["escorted_by"]))
	for row in units:
		if typeof(row) == TYPE_DICTIONARY and not unit.is_empty() and int((row as Dictionary).get("escorted_by", -1)) == int(unit.get("id", -2)):
			return row
	return {}


# May a banner symbol select this unit now? Same gates as a terrain pick.
func can_select_own_unit(unit_id: int) -> bool:
	return (
		not arrival_gate_active() and not combat_gate_active and is_my_turn()
		and unit_id != selected_unit_id
		and int(unit_by_id(unit_id).get("owner_id", -1)) == my_actor_id
	)


# Own city standing on `tile` (at most one city center per tile — N8a).
# Mirrors `own_unit_id_at`: a foreign city on the tile is never selectable.
func city_id_at(tile: Vector2i) -> int:
	for row_variant in cities:
		if typeof(row_variant) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = row_variant
		var pos_variant = row.get("position", null)
		if typeof(pos_variant) != TYPE_ARRAY or (pos_variant as Array).size() != 2:
			continue
		var pos: Array = pos_variant
		if Vector2i(int(pos[0]), int(pos[1])) != tile:
			continue
		if int(row.get("owner_id", -1)) == my_actor_id:
			return int(row.get("id", -1))
		return NO_SELECTION
	return NO_SELECTION


func arrival_gate_active() -> bool:
	return arrival_gate_unit_id != NO_SELECTION


# Enters the arrival gate for one accepted move (the caller applies the
# accepted snapshot immediately afterwards — gameplay state is never
# delayed; only further local input waits for the visual arrival).
func enter_arrival_gate(unit_id: int, accepted_revision: int) -> void:
	arrival_gate_unit_id = int(unit_id)
	arrival_gate_revision = int(accepted_revision)


func clear_arrival_gate() -> void:
	arrival_gate_unit_id = NO_SELECTION
	arrival_gate_revision = -1


# Accepts one arrival completion. Releases and returns true ONLY when the
# gate is active and the arriving unit is exactly the gated one — stale or
# unrelated completions change nothing and return false.
func try_release_arrival_gate(unit_id: int) -> bool:
	if not arrival_gate_active() or int(unit_id) != arrival_gate_unit_id:
		return false
	clear_arrival_gate()
	return true


# Enters the combat gate for one accepted attack whose presentation just
# began: served legality is invalidated IMMEDIATELY (both slots), so
# nothing bound to the pre-attack state can render or submit while the
# sequence plays. The snapshot itself is deferred by the scene.
func enter_combat_gate() -> void:
	combat_gate_active = true
	_clear_served_move_rows()
	_clear_served_end_turn()


func clear_combat_gate() -> void:
	combat_gate_active = false


# Applies a (newer or initial) authoritative snapshot. Per the locked
# freshness contract BOTH served slots are cleared immediately; the return
# value says what the caller must refetch for the new revision:
# {"summary": bool, "selection": bool} — summary on every own-turn snapshot,
# selection additionally when a valid selection survives. While the
# arrival gate stays active the directives are {false, false}: no legality
# is fetched until the gated unit's real arrival.
func apply_snapshot(snap: Dictionary) -> Dictionary:
	revision = int(snap.get("revision", -1))
	var ts_variant = snap.get("turn_state", null)
	var previous_turn := turn_state
	turn_state = (ts_variant as Dictionary).duplicate(true) if typeof(ts_variant) == TYPE_DICTIONARY else {}
	var units_variant = snap.get("units", null)
	units = (units_variant as Array).duplicate(true) if typeof(units_variant) == TYPE_ARRAY else []
	var cities_variant = snap.get("cities", null)
	cities = (cities_variant as Array).duplicate(true) if typeof(cities_variant) == TYPE_ARRAY else []
	var progress_variant = snap.get("progress_state", null)
	progress_state = (progress_variant as Dictionary).duplicate(true) if typeof(progress_variant) == TYPE_DICTIONARY else {}
	var result_variant = snap.get("match_result", null)
	match_result = (result_variant as Dictionary).duplicate(true) if typeof(result_variant) == TYPE_DICTIONARY else {}

	# Managing citizens ends with the turn and with the match.
	if turn_state != previous_turn or is_finished():
		managing_citizens = false
		_city_combat = {}

	# N7g.3: EVERY snapshot apply resolves the combat gate — the deferred
	# combat apply on sequence completion, and any superseding authoritative
	# snapshot (the scene cancels the view's presentation for those). The
	# gate can never outlive the state it paced.
	combat_gate_active = false

	# One-PC debug: rebind the effective actor to the snapshot's current
	# player BEFORE selection validation, so an actor change invalidates the
	# previous player's selection through the normal ownership rule and all
	# stale previous-actor responses fail the actor binding.
	if one_pc_debug:
		var current := current_player_id(turn_state)
		if current >= 0:
			my_actor_id = current

	_clear_served_move_rows()
	_clear_served_end_turn()

	# Arrival-gate housekeeping: a DIFFERENT-revision authoritative
	# snapshot supersedes the gate (external reconciliation wins; also
	# guarantees reconnect/bootstrap snapshots never keep one), and a gate
	# whose unit vanished or whose turn was lost resolves safely.
	if arrival_gate_active():
		if revision != arrival_gate_revision:
			clear_arrival_gate()
		else:
			var gated := unit_by_id(arrival_gate_unit_id)
			if gated.is_empty() or int(gated.get("owner_id", -1)) != my_actor_id or not is_my_turn():
				clear_arrival_gate()

	if not is_my_turn():
		clear_selection()
		return {"summary": false, "selection": false}
	# N8a: a consumed settler (or any vanished/unowned unit) clears unit
	# selection safely — never retain a stale unit id after founding.
	if selected_unit_id != NO_SELECTION:
		var unit := unit_by_id(selected_unit_id)
		if unit.is_empty() or int(unit.get("owner_id", -1)) != my_actor_id:
			selected_unit_id = NO_SELECTION
	# Clear when missing OR no longer owned (one-PC rebinds my_actor_id
	# before this check, so the previous actor's city cannot survive).
	if selected_city_id != NO_SELECTION:
		var city := city_by_id(selected_city_id)
		if city.is_empty() or int(city.get("owner_id", -1)) != my_actor_id:
			clear_selection()
	if arrival_gate_active():
		return {"summary": false, "selection": false}
	var has_selection := (
		selected_unit_id != NO_SELECTION or selected_city_id != NO_SELECTION
	)
	return {"summary": true, "selection": has_selection}


func is_newer_snapshot(snap: Dictionary) -> bool:
	return int(snap.get("revision", -1)) > revision


# Registers one outgoing SUMMARY-mode legal-actions request (no selection
# parameter). Returns the serial the response must present.
func begin_summary_fetch() -> int:
	_serial_counter += 1
	_pending_summary_serial = _serial_counter
	_pending_summary_revision = revision
	return _pending_summary_serial


# Registers one outgoing SELECTION-mode legal-actions request for the
# CURRENT selection (unit or city). Returns the serial the response must
# present.
func begin_selection_fetch() -> int:
	_serial_counter += 1
	_pending_selection_serial = _serial_counter
	_pending_selection_unit = selected_unit_id
	_pending_selection_city = selected_city_id
	_pending_selection_revision = revision
	return _pending_selection_serial


# Shared response binding: serial, transport health, actor echo, and the
# returned revision must all match the held state.
func _response_binding_ok(response: Dictionary, expected_revision: int) -> bool:
	if response.has("_error"):
		return false
	if int(response.get("actor_id", -2147483648)) != my_actor_id:
		return false  # response for a different actor is never ours
	if int(response.get("revision", -1)) != revision:
		return false  # bound to a revision we no longer hold
	if expected_revision != revision:
		return false  # snapshot advanced while the request was in flight
	return true


# Accepts or discards one SUMMARY-mode response. The echoed selected_unit_id
# must be null (summary mode); a mismatched echo is discarded unrendered.
# Accepting never touches the selection slot. Returns true when stored.
func accept_summary_legal_actions(serial: int, response: Dictionary) -> bool:
	if serial != _pending_summary_serial:
		return false  # superseded by a newer summary request
	if not _response_binding_ok(response, _pending_summary_revision):
		return false
	if response.get("selected_unit_id", -1) != null:
		return false  # echoed selection does not match the summary request

	_clear_served_end_turn()
	if bool(response.get("is_current_player", false)):
		var actions_variant = response.get("actions", null)
		var actions: Array = actions_variant if typeof(actions_variant) == TYPE_ARRAY else []
		for row_variant in actions:
			if typeof(row_variant) == TYPE_DICTIONARY and str((row_variant as Dictionary).get("action_type", "")) == "end_turn":
				end_turn_row = (row_variant as Dictionary).duplicate(true)
				end_turn_revision = revision
				break
		if response.has("research_per_turn"):
			_research_per_turn_by_actor[int(response["actor_id"])] = int(response["research_per_turn"])
		_city_combat = {}
		for row in response.get("city_combat", []):
			_city_combat[int(row["city_id"])] = row
		var research_variant = response.get("research_actions", null)
		for row_variant in (research_variant if typeof(research_variant) == TYPE_ARRAY else []):
			if typeof(row_variant) == TYPE_DICTIONARY:
				served_research_rows.append((row_variant as Dictionary).duplicate(true))
	return true


# Accepts or discards one SELECTION-mode response. Echoed selected_unit_id /
# selected_city_id must match the request, and that selection must still be
# current. Accepting never touches the summary slot. Returns true when stored.
func accept_selection_legal_actions(serial: int, response: Dictionary) -> bool:
	if serial != _pending_selection_serial:
		return false  # superseded by a newer selection request
	if not _response_binding_ok(response, _pending_selection_revision):
		return false
	if (
		_pending_selection_unit != selected_unit_id
		or _pending_selection_city != selected_city_id
	):
		return false  # selection changed while the request was in flight

	var echoed_unit = response.get("selected_unit_id", null)
	var echoed_city = response.get("selected_city_id", null)
	if _pending_selection_unit != NO_SELECTION:
		if typeof(echoed_unit) != TYPE_INT and typeof(echoed_unit) != TYPE_FLOAT:
			return false
		if int(echoed_unit) != _pending_selection_unit:
			return false
	elif _pending_selection_city != NO_SELECTION:
		if typeof(echoed_city) != TYPE_INT and typeof(echoed_city) != TYPE_FLOAT:
			return false
		if int(echoed_city) != _pending_selection_city:
			return false
	else:
		return false

	_clear_served_move_rows()
	var combat = response.get("unit_combat", null)
	_unit_combat = (combat as Dictionary).duplicate(true) if typeof(combat) == TYPE_DICTIONARY else {}
	for tile in response.get("reachable_tiles", []):
		_reachable_tiles.append(Vector2i(int(tile[0]), int(tile[1])))
	_attack_strengths = {}
	for row in response.get("attack_strengths", []):
		_attack_strengths[Vector2i(int(row["target"][0]), int(row["target"][1]))] = row
	if bool(response.get("is_current_player", false)):
		var actions_variant = response.get("actions", null)
		var actions: Array = actions_variant if typeof(actions_variant) == TYPE_ARRAY else []
		for row_variant in actions:
			if typeof(row_variant) != TYPE_DICTIONARY:
				continue
			var action_type := str((row_variant as Dictionary).get("action_type", ""))
			if action_type == "move_unit":
				served_move_rows.append((row_variant as Dictionary).duplicate(true))
			elif action_type in ["attack_unit", "capture_unit", "attack_city"]:
				served_attack_rows.append((row_variant as Dictionary).duplicate(true))
			elif action_type == "found_city" and served_found_city_row.is_empty():
				served_found_city_row = (row_variant as Dictionary).duplicate(true)
			elif action_type == "set_escort":
				served_escort_row = (row_variant as Dictionary).duplicate(true)
			elif action_type == "set_city_production":
				served_production_rows.append((row_variant as Dictionary).duplicate(true))
		var economy = response.get("city_economy", null)
		if typeof(economy) == TYPE_DICTIONARY:
			_city_economy = (economy as Dictionary).duplicate(true)
		served_move_revision = revision
		served_move_selection = _pending_selection_unit
		served_city_selection = _pending_selection_city
	return true


func _served_rows_fresh() -> bool:
	# While the arrival or combat gate is active no rows render or submit —
	# markers may only return from the fresh post-release fetch.
	if arrival_gate_active() or combat_gate_active:
		return false
	if selected_unit_id == NO_SELECTION:
		return false
	return (
		served_move_revision == revision
		and served_move_selection == selected_unit_id
	)


func _served_city_rows_fresh() -> bool:
	if arrival_gate_active() or combat_gate_active:
		return false
	if selected_city_id == NO_SELECTION:
		return false
	return (
		served_move_revision == revision
		and served_city_selection == selected_city_id
	)


# Destination tiles of the fresh served move rows (empty when
# the binding is stale — stale rows are never rendered).
func destination_tiles() -> Array:
	if not _served_rows_fresh():
		return []
	var tiles: Array = []
	for row in served_move_rows:
		var to_variant = (row as Dictionary).get("to", null)
		if typeof(to_variant) == TYPE_ARRAY and (to_variant as Array).size() == 2:
			tiles.append(Vector2i(int(to_variant[0]), int(to_variant[1])))
	return tiles


# The tiles from the selected unit's own to `tile` as served, or [] when it cannot go
# there this turn.
func route_to(tile: Vector2i) -> Array:
	var row := move_row_for_tile(tile)
	if row.is_empty():
		return []
	return [selected_tile()] + row.get("path", [row["to"]]).map(func(t): return Vector2i(int(t[0]), int(t[1])))


# Whether a press there may become a move of the selected unit: on its own tile or one
# it can reach.
func walk_can_start(pick: Dictionary) -> bool:
	if str(pick.get("kind", "")) != "tile" or managing_citizens or not is_my_turn() or destination_tiles().is_empty():
		return false
	return pick["tile"] == selected_tile() or not move_row_for_tile(pick["tile"]).is_empty()


# The selected unit's own tile and every tile it can reach this turn, as served;
# empty when it can go nowhere or the rows are stale.
func movement_area() -> Array:
	if not _served_rows_fresh() or _reachable_tiles.is_empty() or selected_tile() == null:
		return []
	return [selected_tile()] + _reachable_tiles


# The EXACT served row targeting `tile`, or {} when none / stale binding.
# This is the only path to a move submission — never a client-built action.
func move_row_for_tile(tile: Vector2i) -> Dictionary:
	if not _served_rows_fresh():
		return {}
	for row in served_move_rows:
		var to_variant = (row as Dictionary).get("to", null)
		if typeof(to_variant) == TYPE_ARRAY and (to_variant as Array).size() == 2 \
				and Vector2i(int(to_variant[0]), int(to_variant[1])) == tile:
			return row
	return {}


# Tile a served attack row targets: the row carries only defender_id (the
# exact N7g.1 wire shape), so the tile is the defender's position in the
# HELD authoritative snapshot — a presentation lookup for marker placement
# only, never legality. Returns null when the defender is not in the
# snapshot (the row is then unrenderable and unclickable).
func _attack_row_tile(row: Dictionary):
	var defender := city_by_id(int(row["city_id"])) if row.has("city_id") else unit_by_id(int(row.get("defender_id", -1)))
	var pos_variant = defender.get("position", null)
	if typeof(pos_variant) != TYPE_ARRAY or (pos_variant as Array).size() != 2:
		return null
	return Vector2i(int(pos_variant[0]), int(pos_variant[1]))


# Defender tiles of the fresh served attack rows (attack-marker input;
# empty when the binding is stale — stale rows are never rendered).
func attack_target_tiles() -> Array:
	if not _served_rows_fresh():
		return []
	var tiles: Array = []
	for row in served_attack_rows:
		var tile = _attack_row_tile(row as Dictionary)
		if tile != null:
			tiles.append(tile)
	return tiles


# The EXACT served attack row whose defender stands on `tile`, or {} when
# none / stale binding. The only path to an attack submission — never a
# client-built action.
func attack_row_for_tile(tile: Vector2i) -> Dictionary:
	if not _served_rows_fresh():
		return {}
	for row in served_attack_rows:
		if _attack_row_tile(row as Dictionary) == tile:
			return row
	return {}


# What the selected unit would attack `tile` with, from the server's numbers:
# {unit_id, city_id, text}, the id that is not the target's being NO_SELECTION. {} when
# the tile is no target, for a capture, and while the rows are stale.
func attack_hint(tile: Vector2i) -> Dictionary:
	var target := attack_row_for_tile(tile)
	if target.is_empty() or not _attack_strengths.has(tile):
		return {}
	var row: Dictionary = _attack_strengths[tile]
	var parts := str(int(row["base"]))
	if int(row["height"]) > 0:
		parts += " + %d height" % int(row["height"])
	if int(row["wounded"]) > 0:
		parts += " − %d wounded" % int(row["wounded"])
	return {
		"unit_id": int(target.get("defender_id", NO_SELECTION)),
		"city_id": int(target.get("city_id", NO_SELECTION)),
		"text": "Attack %d%s; defence against retaliation %d" % [
			int(row["attack"]), " (%s)" % parts if parts.contains(" ") else "", int(row["defence"]),
		],
	}


func can_submit_end_turn() -> bool:
	if arrival_gate_active() or combat_gate_active:
		return false
	return not is_finished() and is_my_turn() and not end_turn_row.is_empty() and end_turn_revision == revision


# Exact served set_current_research row, or {} when none / stale / gated.
func research_row(science_id: String) -> Dictionary:
	if not can_submit_end_turn():
		return {}  # same slot, revision and gates as the end_turn row
	for row in served_research_rows:
		if str((row as Dictionary).get("science_id", "")) == science_id:
			return row
	return {}


# Own research row of the snapshot; {} for a match saved before research.
func _own_progress() -> Dictionary:
	var rows = progress_state.get("by_owner", [])
	for row in (rows if typeof(rows) == TYPE_ARRAY else []):
		if typeof(row) == TYPE_DICTIONARY and int((row as Dictionary).get("owner_id", -1)) == my_actor_id:
			return row
	return {}


# {status, progress, cost, missing} of one tech for this client's own player.
func research_info(science_id: String) -> Dictionary:
	var own := _own_progress()
	var completed := own.get("completed_progress_ids", []) as Array
	var missing: Array[String] = []
	for required in ProgressDefinitionsScript.prerequisites(science_id):
		if not completed.has(required):
			missing.append(_tech_title(str(required)))
	var status := RESEARCH_AVAILABLE
	if completed.has(science_id):
		status = RESEARCH_DISCOVERED
	elif str(own.get("current_research_id", "")) == science_id:
		status = RESEARCH_CURRENT
	elif not missing.is_empty():
		status = RESEARCH_LOCKED
	return {
		"status": status,
		"progress": int((own.get("science_progress", {}) as Dictionary).get(science_id, 0)),
		"cost": ProgressDefinitionsScript.cost(science_id),
		"missing": missing,
	}


static func _tech_title(science_id: String) -> String:
	var definition = ProgressDefinitionsScript.get_definition(science_id)
	return science_id if definition == null else str(definition["display_name"])


# One HUD line about the own player's research; "" once the match is over.
func research_status_line() -> String:
	if my_actor_id < 0 or turn_state.is_empty() or is_finished():
		return ""
	var income := research_per_turn()
	var rate := " (+%d per turn)" % income if income > 0 else ""
	var current := str(_own_progress().get("current_research_id", ""))
	if current.is_empty():
		return CHOOSE_RESEARCH_TEXT + rate
	var info := research_info(current)
	var line := "Researching: %s %d/%d" % [_tech_title(current), info["progress"], info["cost"]]
	return line + rate if _has_own_city() else line + " - needs a capital"


# Names of the techs that can be chosen next, in tree data order.
func available_research_titles() -> Array[String]:
	var out: Array[String] = []
	for science_id in ProgressDefinitionsScript.ids():
		if research_info(science_id)["status"] == RESEARCH_AVAILABLE:
			out.append(_tech_title(science_id))
	return out


# The server's stored result decides; this client never works out a winner.
func is_finished() -> bool:
	return not match_result.is_empty()


# {title, reason} of a finished match, else {}. One-PC debug controls both
# sides, so it names the winner instead of saying victory or defeat.
func match_result_text() -> Dictionary:
	if not is_finished():
		return {}
	var winner := int(match_result.get("winner_id", -1))
	var winner_name := player_name(winner)
	var title := "%s wins!" % winner_name
	if not one_pc_debug and my_actor_id >= 0:
		title = "Victory!" if my_actor_id == winner else "Defeat"
	var reason := str(match_result.get("reason", ""))
	var text := "%s completed %s first." % [winner_name, _tech_title(reason)]
	if reason == RESULT_LAST_PLAYER_STANDING:
		text = "%s is the last player left in the match." % winner_name
	elif reason == RESULT_GAVE_UP:
		text = "%s gave up." % player_name(opponent_of(winner))
	return {"title": title, "reason": text}


# The other player of a two-player match, else -1.
func opponent_of(player_id: int) -> int:
	var others: Array = (turn_state.get("players", []) as Array).filter(func(p): return int(p) != player_id)
	return int(others[0]) if others.size() == 1 else -1


func can_give_up() -> bool:
	return my_actor_id >= 0 and not is_finished() and opponent_of(my_actor_id) >= 0


# The one action the client writes itself: legality is served only to the player
# whose turn it is, while giving up is always allowed.
static func give_up_action(actor_id: int) -> Dictionary:
	return {"schema_version": 1, "action_type": "give_up", "actor_id": actor_id}


# The server's research per own turn for the controlled player: the latest it has
# told, kept through the opponent's turn. -1 before it has told any.
func research_per_turn() -> int:
	return int(_research_per_turn_by_actor.get(my_actor_id, -1))


func _has_own_city() -> bool:
	return cities.any(func(row): return typeof(row) == TYPE_DICTIONARY and int(row.get("owner_id", -1)) == my_actor_id)


# Finished buildings of a city row. A city saved before buildings existed has
# no list; its owner's first city is the capital (same reading as the server).
func building_ids_of(city: Dictionary) -> Array:
	var stored = city.get("building_ids", null)
	if typeof(stored) == TYPE_ARRAY:
		return stored
	for row in cities:
		if (
			typeof(row) == TYPE_DICTIONARY
			and int((row as Dictionary).get("owner_id", -1)) == int(city.get("owner_id", -2))
			and int((row as Dictionary).get("id", -1)) < int(city.get("id", -1))
		):
			return []
	return [BuildingDefinitionsScript.BUILDING_ID_PALACE]


# Classifies one terrain pick into an interaction directive.
# Locked semantics: OUT OF TURN every pick — tile, cliff, or empty miss — is
# completely inert (turn ownership is checked before miss-clear). On the own
# turn: a fresh served attack target submits that exact attack row, a fresh
# served destination submits that exact move row, then the N8a shared-tile
# selection rule for an own unit + OWN city (unit first; repeated picks
# alternate), miss/foreign/empty/enemy-city tiles clear, cliffs leave
# selection unchanged.
func classify_pick(pick: Dictionary) -> Dictionary:
	# Arrival/combat gate: EVERY gameplay pick — destinations, attack
	# targets, other own units, empty tiles, misses, cliffs — is completely
	# inert until release. Selection stays untouched; camera gestures were
	# never picks (locked N4 input contract).
	if arrival_gate_active() or combat_gate_active:
		return {"kind": PICK_NONE}
	if not is_my_turn():
		return {"kind": PICK_NONE}
	if pick.is_empty():
		return {"kind": PICK_CLEAR}
	if str(pick.get("kind", "")) != "tile":
		return {"kind": PICK_NONE}
	var tile: Vector2i = pick.get("tile", Vector2i.ZERO)
	if managing_citizens:
		var row := city_tile_row(tile)
		if not row.is_empty():
			return {"kind": PICK_SUBMIT_CITY_TILE, "action": row["pick"]} if _served_city_rows_fresh() else {"kind": PICK_NONE}
		if selected_tile() == tile:
			return {"kind": PICK_NONE}
	# A marked defender tile is enemy-occupied and can never also be a
	# served move destination (occupied tiles are never legal moves).
	var attack := attack_row_for_tile(tile)
	if not attack.is_empty():
		return {"kind": PICK_SUBMIT_ATTACK, "action": attack}
	var move := move_row_for_tile(tile)
	if not move.is_empty():
		return {"kind": PICK_SUBMIT_MOVE, "action": move}
	var own_id := own_unit_id_at(tile)
	var city_id := city_id_at(tile)
	if own_id >= 0 and city_id >= 0:
		# Locked shared-tile cycle: first pick → unit; same-tile repeats
		# alternate city ↔ unit. Changing tile resets via this branch.
		if selected_unit_id == own_id:
			return {"kind": PICK_SELECT_CITY, "city_id": city_id}
		if selected_city_id == city_id:
			return {"kind": PICK_SELECT_UNIT, "unit_id": own_id}
		return {"kind": PICK_SELECT_UNIT, "unit_id": own_id}
	if own_id >= 0:
		if own_id == selected_unit_id:
			return {"kind": PICK_NONE}
		return {"kind": PICK_SELECT_UNIT, "unit_id": own_id}
	if city_id >= 0:
		if city_id == selected_city_id:
			return {"kind": PICK_NONE}
		return {"kind": PICK_SELECT_CITY, "city_id": city_id}
	return {"kind": PICK_CLEAR}


# Selection changes touch ONLY the selection slot: the summary end_turn row
# stays usable while it remains bound to the current revision.
func select_unit(unit_id: int) -> void:
	selected_unit_id = int(unit_id)
	selected_city_id = NO_SELECTION
	managing_citizens = false
	_clear_served_move_rows()


func select_city(city_id: int) -> void:
	selected_city_id = int(city_id)
	selected_unit_id = NO_SELECTION
	managing_citizens = false
	_clear_served_move_rows()


func clear_selection() -> void:
	selected_unit_id = NO_SELECTION
	selected_city_id = NO_SELECTION
	managing_citizens = false
	_clear_served_move_rows()


# Tile of the selected unit or city (Variant: Vector2i or null) for the highlight.
func selected_tile():
	if selected_unit_id != NO_SELECTION:
		var unit := unit_by_id(selected_unit_id)
		var upos = unit.get("position", null)
		if typeof(upos) == TYPE_ARRAY and (upos as Array).size() == 2:
			return Vector2i(int(upos[0]), int(upos[1]))
		return null
	if selected_city_id != NO_SELECTION:
		var city := city_by_id(selected_city_id)
		var cpos = city.get("position", null)
		if typeof(cpos) == TYPE_ARRAY and (cpos as Array).size() == 2:
			return Vector2i(int(cpos[0]), int(cpos[1]))
	return null


func can_submit_found_city() -> bool:
	if arrival_gate_active() or combat_gate_active:
		return false
	if selected_unit_id == NO_SELECTION:
		return false
	if not _served_rows_fresh():
		return false
	return not served_found_city_row.is_empty()


# Exact served found_city row, or {} when none / stale.
func found_city_row() -> Dictionary:
	if not can_submit_found_city():
		return {}
	return served_found_city_row


# Exact served set_escort row (link, or end the link), or {} when none / stale.
func escort_row() -> Dictionary:
	return served_escort_row if _served_rows_fresh() else {}


# Fresh served set_city_production rows for the selected city (exact payloads
# for UI buttons — empty when stale / no city selection / gated).
func production_rows() -> Array:
	if not _served_city_rows_fresh():
		return []
	return served_production_rows


# Exact served production row for project_id, or {} when none / stale.
func production_row_for_project_id(project_id: String) -> Dictionary:
	if not _served_city_rows_fresh():
		return {}
	for row_variant in served_production_rows:
		if typeof(row_variant) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = row_variant
		if str(row.get("project_id", "")) == project_id:
			return row
	return {}


func can_submit_production_row(row: Dictionary) -> bool:
	if arrival_gate_active() or combat_gate_active:
		return false
	if row.is_empty() or not _served_city_rows_fresh():
		return false
	# Must be the exact held served Dictionary instance (never a client-built
	# lookalike — value-equal copies are rejected).
	for held_variant in served_production_rows:
		if typeof(held_variant) != TYPE_DICTIONARY:
			continue
		if is_same(held_variant, row):
			return true
	return false


# Conservative waiting poll (C14d-4b pattern, dictionary turn_state): poll
# only while seated, out of turn, and no request is already in flight.
func should_poll(request_in_flight: bool) -> bool:
	if request_in_flight or my_actor_id < 0 or turn_state.is_empty() or is_finished():
		return false
	return not is_my_turn()


# In the own turn only the opponent's giving up can change the match. One-PC debug
# controls both players and has nobody to wait for.
func should_watch_for_end() -> bool:
	return is_my_turn() and not one_pc_debug and not is_finished()


static func player_name(player_id: int) -> String:
	return "%s (Player %d)" % [player_label(player_id), player_id]


static func player_label(player_id: int) -> String:
	var display: String = CloudPlayerIdentityScript.display_name_for_player_id(player_id)
	if display.is_empty():
		return "Player %d" % player_id
	return display


# N7g.3 minimal selected-unit line for the status UI ("" when nothing is
# selected): authoritative type + id + current_hp straight from the held
# snapshot row (never client-computed; no max-HP invention — the snapshot
# carries current_hp only), its movement points left of its type's maximum, and
# the has_attacked state. The last two explain an empty marker set.
func selected_unit_status_line() -> String:
	if selected_unit_id == NO_SELECTION:
		return ""
	var unit := unit_by_id(selected_unit_id)
	if unit.is_empty():
		return ""
	var line := "Selected: %s %d" % [str(unit.get("type_id", "unit")), selected_unit_id]
	if unit.has("current_hp"):
		line += " — HP %d" % int(unit.get("current_hp"))
	var strength := selected_unit_strength_text()
	if not strength.is_empty():
		line += " — " + strength
	if unit.has("remaining_movement"):
		line += " — Moves %s" % moves_text(unit)
	if bool(unit.get("has_attacked", false)):
		line += " (has attacked)"
	var partner := escort_partner(unit)
	if not partner.is_empty():
		line += "\nEscort: moves together with %s %d" % [str(partner.get("type_id", "unit")), int(partner.get("id", -1))]
		if partner.has("remaining_movement"):
			line += " — Moves %s" % moves_text(partner)
	if bool(unit.get("just_captured", false)):
		line += "\nCaptured this turn: can act from its owner's next turn"
	return line


# "Strength 15 (20 − 5 wounded)" from the server's numbers; "" for a unit that
# cannot fight, or while the server has not answered for its present HP.
func selected_unit_strength_text() -> String:
	var unit := unit_by_id(selected_unit_id) if selected_unit_id != NO_SELECTION else {}
	if (
		unit.is_empty()
		or int(_unit_combat.get("unit_id", -1)) != selected_unit_id
		or int(_unit_combat.get("current_hp", -1)) != int(unit.get("current_hp", -2))
	):
		return ""
	var text := "Strength %d" % int(_unit_combat["strength"])
	if int(_unit_combat["wounded"]) > 0:
		text += " (%d − %d wounded)" % [int(_unit_combat["base"]), int(_unit_combat["wounded"])]
	return text


# "Defence 30 (20 + 10 garrison)" per city id, from the server's numbers.
func city_defence_texts() -> Dictionary:
	var out := {}
	for id in _city_combat:
		var row: Dictionary = _city_combat[id]
		out[id] = "Defence %d" % int(row["strength"])
		if int(row["garrison"]) > 0:
			out[id] += " (%d + %d garrison)" % [int(row["base"]), int(row["garrison"])]
	return out


# One line about an accepted city attack: HP really lost, from the server's event.
static func city_attack_text(event: Dictionary) -> String:
	var city := str(event["city_name"])
	if bool(event["city_captured"]):
		return "%s captured!" % city
	var text := "%s lost %d HP (%d left)." % [city, int(event["city_damage_taken"]), int(event["city_hp_after"])]
	if bool(event["attacker_killed"]):
		return text + " The attacker was killed."
	return text + " The attacker lost %d HP." % int(event["attacker_damage_taken"])


# "1/2": the snapshot's movement points left, of the type's maximum.
static func moves_text(unit: Dictionary) -> String:
	return "%d/%d" % [int(unit["remaining_movement"]), UnitDefinitionsScript.max_movement_for_type(str(unit.get("type_id", "")))]


# N8a/N8b minimal selected-city line ("" when no city is selected):
# authoritative name + id + owner, plus current_project progress/cost from
# the held snapshot row only (never optimistic).
func selected_city_status_line() -> String:
	if selected_city_id == NO_SELECTION:
		return ""
	var city := city_by_id(selected_city_id)
	if city.is_empty():
		return ""
	var line := "Selected city: %s (#%d, owner %d)" % [
		str(city.get("name", "City")),
		selected_city_id,
		int(city.get("owner_id", -1)),
	]
	var project = city.get("current_project", null)
	if project == null:
		line += " — production: none"
	elif typeof(project) == TYPE_DICTIONARY:
		var proj: Dictionary = project
		line += " — production: %s %d/%d" % [
			str(proj.get("project_id", "?")),
			int(proj.get("progress", 0)),
			int(proj.get("cost", 0)),
		]
	return line


# The server's economy of the selected own city, or {} before it has been served.
func city_economy() -> Dictionary:
	if selected_city_id == NO_SELECTION or int(_city_economy.get("city_id", -1)) != selected_city_id:
		return {}
	return _city_economy


# Served row of one of the selected city's workable tiles, or {}.
func city_tile_row(tile: Vector2i) -> Dictionary:
	for row in city_economy().get("tiles", []):
		if Vector2i(int(row["tile"][0]), int(row["tile"][1])) == tile:
			return row
	return {}


# Population, food, production and finished buildings of the selected city.
func selected_city_economy_text() -> String:
	var city := city_by_id(selected_city_id) if selected_city_id != NO_SELECTION else {}
	if city.is_empty():
		return ""
	var lines: Array[String] = []
	var e := city_economy()
	if bool(e.get("captured_this_turn", false)):
		lines.append("Captured this turn: gives nothing until your next turn")
	if not e.is_empty():
		var net := int(e["food_net"])
		var stored := int(e["food_stored"])
		var threshold := int(e["growth_threshold"])
		lines.append("Population: %d (%d without work)" % [int(e["population"]), int(e["unemployed"])])
		lines.append("Food per turn: %d - %d eaten = %+d" % [int(e["food_income"]), int(e["food_consumption"]), net])
		var growth := "no growth"
		if net > 0:
			growth = "grows in %d turns" % maxi(1, ceili(float(threshold - stored) / net))
		elif net < 0:
			growth = "store shrinking" if stored > 0 else "food shortage"
		lines.append("Food stored: %d/%d, %s" % [stored, threshold, growth])
		lines.append("Production per turn: %d (centre %d, tiles %d, buildings %d)" % [
			int(e["production"]), int(e["production_center"]), int(e["production_tiles"]), int(e["production_buildings"]),
		])
	var names: Array[String] = []
	for building_id in building_ids_of(city):
		if str(building_id) != BuildingDefinitionsScript.BUILDING_ID_PALACE:
			names.append(BuildingDefinitionsScript.display_name(str(building_id)))
	lines.append("Built: %s" % ("none" if names.is_empty() else ", ".join(names)))
	return "\n".join(lines)


# Minimal turn/status line (current player + own seat identity).
func status_text() -> String:
	if is_finished():
		return "Match over"
	if my_actor_id < 0:
		return "No seat identity — actions disabled (claim a seat and reconnect)."
	if turn_state.is_empty():
		return ""
	var moving_suffix := ""
	if combat_gate_active:
		moving_suffix = " — combat…"
	elif arrival_gate_active():
		moving_suffix = " — unit moving…"
	if one_pc_debug:
		return "One-PC debug — controlling %s (Player %d)%s" % [player_label(my_actor_id), my_actor_id, moving_suffix]
	if is_my_turn():
		return "Your turn — %s (Player %d)%s" % [player_label(my_actor_id), my_actor_id, moving_suffix]
	return (
		"%s — you are %s (Player %d)"
		% [
			CloudTurnOwnershipScript.WAITING_STATUS_TEXT,
			player_label(my_actor_id),
			my_actor_id,
		]
	)


func _clear_served_move_rows() -> void:
	served_move_rows = []
	_reachable_tiles = []
	served_attack_rows = []
	served_found_city_row = {}
	served_escort_row = {}
	served_production_rows = []
	served_move_revision = -1
	served_move_selection = NO_SELECTION
	served_city_selection = NO_SELECTION


func _clear_served_end_turn() -> void:
	served_research_rows = []
	end_turn_row = {}
	end_turn_revision = -1
