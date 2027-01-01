# PROTOTYPE, off by default: low drifting mist over land the player has not seen, to
# try the mood in the 3D match. It is NOT fog of war.
#
# Started only with the environment variable EOM_MIST_PROTOTYPE=1
# (cloud_world_play.gd). It follows the player whose turn this client plays: what the
# player's units and cities see is added to what that player has seen. That is worked
# out here, for the picture alone: no rule reads it and the server knows nothing of it.
# It is kept in a file on this computer, one per match, so another computer does not
# have it. A server that keeps what each player has seen (`knowledge` in the match)
# decides instead: then nothing is worked out or kept here. Nothing is hidden for real: labels are drawn over the mist.
#
# Sight goes tile by tile, as many steps as the unit has movement points. It stops at a
# cliff that rises above where the unit stands: from below the plateau is not seen,
# from above the low land is. Forest does not limit it.
#
# Drawn by world_mist_effect.gd, which this hangs on the match camera. It reads the
# finished ground once, has no collision, catches no clicks and changes neither light,
# sky, view nor terrain.
# While it is hidden the picture is the ordinary one.
#
# The mist in the ravine, and a little of it on the land behind, is part of the place:
# it stays also where the land is known.
extends Node3D

const WorldMap = preload("res://domain/world/world_map.gd")
const Ts08TerrainMath = preload("res://domain/world/ts08_terrain_math.gd")
const HexWorldProjection = preload("res://domain/world/hex_world_projection.gd")
const UnitDefinitions = preload("res://domain/content/unit_definitions.gd")
const MistEffect = preload("res://presentation/world/world_mist_effect.gd")
const TerrainLighting = preload("res://presentation/world/terrain_lighting.gd")

const SWITCH := "EOM_MIST_PROTOTYPE"
const TOGGLE_KEY := KEY_F6
const REVEAL_KEY := KEY_F7
const RESET_KEY := KEY_F8
const DETAIL_KEY := KEY_F5

const CITY_SIGHT := 2
const MEMORY_FOLDER := "user://mist_prototype"

const MARGIN := 11.0
const CELL := 0.35
const LONG_STEP := 2.0  # as in the shader
const TILE_RADIUS := 0.9
const ROUNDING := 0.35  # of the corners between tiles
const NOISE_SIZE := 64
const SWITCH_SECONDS := 1.2
const REVEAL_SECONDS := 3.0
const PLAYER_SECONDS := 1.8
# Distances outside the seen land are kept within these.
const DEEP_INSIDE := -3.0
const FAR_OUTSIDE := 4.0
const TILE_REACH := 5.5  # beyond it a seen tile no longer counts
# Above a cliff seen only from below the mist begins right at the rim.
const RIM_MIST := 2.8  # as far outside the seen land as such a tile counts
const EDGE_KNOWN := 2.5  # inside the map
# The ravine's own mist, by distance outside the map's edge: all of it, the little
# behind the ravine, and none.
const RAVINE_FROM := 0.55
const RAVINE_TO := [3.2, 4.6]
const BEHIND := 0.82
const BEHIND_TO := [5.0, 8.0]  # edge distances are known up to 8
const RAVINE_FILL := 1.35  # highest above the bottom

var _effect := MistEffect.new()
var _buttons: Array[Button] = []
var _on := true
var _amount := 1.0
var _map = null
var _from := Vector2.ZERO
var _size := Vector2i.ZERO
var _seen := {}  # player -> {tile: true}
var _sums := {}  # player -> per cell, the seen tiles' nearness added up
var _viewer := -1
var _cells := {}  # tile -> the cells on it
var _match_id := ""
var _glimpsed := {}  # player -> {tile: true}, when the server tells
var _show_all := false
var _before := PackedFloat32Array()
var _after := PackedFloat32Array()
var _change := 1.0
var _change_seconds := REVEAL_SECONDS
var _seen_map: ImageTexture = null
var _clock := 0.0


static func wanted() -> bool:
	return OS.get_environment(SWITCH) == "1"


func _init() -> void:
	name = "MistPrototype"


func attach(world) -> void:
	var t0 := Time.get_ticks_msec()
	var area := Rect2()
	for p in world.tile_anchors.values():
		var at := Vector2(p.x, p.z)
		area = Rect2(at, Vector2.ZERO) if area.size == Vector2.ZERO and area.position == Vector2.ZERO else area.expand(at)
	area = area.grow(MARGIN)
	var size := Vector2i((area.size / CELL).ceil()) + Vector2i.ONE
	var heights := _heights(world, area.position, size)
	var ground := _smoothed(_smoothed(heights, size, 1), size, 1)
	# The highest ground close by, so that the mist also lies over the rims.
	var tops := _smoothed(_highest(heights, size, 2), size, 1)
	var wide := _smoothed(_smoothed(heights, size, 5), size, 4)
	var ground_map := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBAF)
	var ravine_map := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBAF)
	var surface := PackedFloat32Array()
	surface.resize(heights.size())
	var lowest := INF
	var highest := -INF
	for j in size.y:
		for i in size.x:
			var n := j * size.x + i
			var at := area.position + Vector2(i, j) * CELL
			var outside: float = world.surroundings._hull_distance(at) if world.surroundings != null else 0.0
			# Beyond the map it lies in the ravine, not over the hills behind it.
			var over := lerpf(maxf(tops[n], wide[n]), minf(ground[n] + 1.2, wide[n]), smoothstep(0.3, 2.5, outside))
			surface[n] = over
			ground_map.set_pixel(i, j, Color(over, ground[n], minf(outside, 100.0), _ravine_share(world, at)))
			var inside := 0.0
			if world.surroundings != null and world.surroundings._on_map(at):
				inside = world.surroundings._edge_distance(at, EDGE_KNOWN)
				var tile := HexWorldProjection.world_xz_to_axial(at.x, at.y)
				if not _cells.has(tile):
					_cells[tile] = []
				_cells[tile].append(n)
			ravine_map.set_pixel(i, j, Color(minf(wide[n], ground[n] + RAVINE_FILL) - 0.35, inside, 0.0))
			if outside < MARGIN:
				lowest = minf(lowest, heights[n])
				highest = maxf(highest, over)
	# The longest step of the shader, and a cell more.
	var roof := surface
	for pass_ in 2:
		roof = _highest(roof, size, ceili((LONG_STEP / CELL + 1.0) / 2.0))
	for j in size.y:
		for i in size.x:
			var c := ravine_map.get_pixel(i, j)
			ravine_map.set_pixel(i, j, Color(c.r, c.g, roof[j * size.x + i]))
	_map = world.world_map
	_from = area.position
	_size = size
	_before.resize(size.x * size.y)
	_before.fill(FAR_OUTSIDE)
	_after = _before.duplicate()
	_seen_map = ImageTexture.create_from_image(_seen_image())
	# A texel's middle is the place it was read at.
	var from := area.position - Vector2.ONE * CELL * 0.5
	var span := Vector2(size) * CELL
	var low := Vector3(from.x, lowest - 0.5, from.y)
	var high := Vector3(from.x + span.x, highest + 2.0, from.y + span.y)
	var noise := ImageTexture3D.new()
	var slices := _noise_slices()
	noise.create(slices[0].get_format(), NOISE_SIZE, NOISE_SIZE, NOISE_SIZE, false, slices)
	var sun: Node3D = world.get_node("%s/%s" % [TerrainLighting.RIG_NAME, TerrainLighting.SUN_NAME])
	_effect.map_from = from
	_effect.map_size = span
	_effect.box_from = low
	_effect.box_to = high
	_effect.to_sun = sun.global_basis.z.normalized()
	_effect.maps = {
		"ground_map": ImageTexture.create_from_image(ground_map), "ravine_map": ImageTexture.create_from_image(ravine_map),
		"seen_map": _seen_map, "noise_map": noise,
	}
	var compositor := Compositor.new()
	compositor.compositor_effects = [_effect]
	world.camera.compositor = compositor
	_build_buttons()
	_show()
	print("world_mist_prototype: %d x %d, %d ms" % [size.x, size.y, Time.get_ticks_msec() - t0])


func _process(delta: float) -> void:
	_amount = move_toward(_amount, 1.0 if _on else 0.0, delta / SWITCH_SECONDS)
	_clock += delta
	_change = move_toward(_change, 1.0, delta / _change_seconds)
	_show()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.get_modifiers_mask() != 0:
		return
	match key.keycode:
		TOGGLE_KEY:
			toggle()
		REVEAL_KEY:
			show_all()
		RESET_KEY:
			show_seen()
		DETAIL_KEY:
			set_half(not _effect.half)
		_:
			return
	get_viewport().set_input_as_handled()


func toggle() -> void:
	_on = not _on


func shows() -> bool:
	return _effect.enabled


# For comparing the two; half costs less.
func set_half(half: bool) -> void:
	_effect.half = half


# The whole map without mist, to look at the ravine alone; and back.
func show_all() -> void:
	_on = true
	_show_all = true
	_turn_to(REVEAL_SECONDS)


func show_seen() -> void:
	_on = true
	_show_all = false
	_turn_to(REVEAL_SECONDS)


# Called with every change of the match or of the player this client plays.
func follow(player: int, snapshot: Dictionary) -> void:
	if _map == null or player < 0:
		return
	if str(snapshot.get("match_id", "")) != _match_id:
		_match_id = str(snapshot.get("match_id", ""))
		if not snapshot.has("knowledge"):
			_recall()
		else:
			_seen = {}
			_sums = {}
			_glimpsed = {}
	var new_player := player != _viewer
	_viewer = player
	var found := false
	for row in snapshot.get("knowledge", []):
		if int(row["player_id"]) == player:
			for tile in row["seen"]:
				found = _note(player, Vector2i(int(tile[0]), int(tile[1]))) or found
			if row.has("glimpsed"):
				_glimpsed[player] = {}
				for tile in row["glimpsed"]:
					_glimpsed[player][Vector2i(int(tile[0]), int(tile[1]))] = true
	for group in [] if snapshot.has("knowledge") else ["units", "cities"]:
		for thing in snapshot.get(group, []):
			if int(thing["owner_id"]) != player:
				continue
			var sight := CITY_SIGHT if group == "cities" else UnitDefinitions.max_movement_for_type(str(thing["type_id"]))
			for tile in tiles_in_sight(Vector2i(int(thing["position"][0]), int(thing["position"][1])), sight):
				found = _note(player, tile) or found
	if found and not snapshot.has("knowledge"):
		_remember()
	if new_player or found:
		_turn_to(PLAYER_SECONDS if new_player else REVEAL_SECONDS)


func _note(player: int, tile: Vector2i) -> bool:
	if not _seen.has(player):
		_seen[player] = {}
		var none := PackedFloat32Array()
		none.resize(_size.x * _size.y)
		_sums[player] = none
	if _seen[player].has(tile) or not _map.has_tile_coord(tile):
		return false
	_seen[player][tile] = true
	_add_near(_sums[player], tile, TILE_REACH)
	return true


static func memory_path(match_id: String) -> String:
	return "%s/%s.json" % [MEMORY_FOLDER, match_id.validate_filename()]


func _recall() -> void:
	_seen = {}
	_sums = {}
	if _match_id.is_empty() or not FileAccess.file_exists(memory_path(_match_id)):
		return
	var kept = JSON.parse_string(FileAccess.get_file_as_string(memory_path(_match_id)))
	if not kept is Dictionary:
		return  # unreadable: start from what is seen now
	for player in kept:
		for tile in kept[player]:
			_note(int(player), Vector2i(int(tile[0]), int(tile[1])))


func _remember() -> void:
	if _match_id.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(MEMORY_FOLDER)
	var kept := {}
	for player in _seen:
		kept[str(player)] = _seen[player].keys().map(func(tile): return [tile.x, tile.y])
	var file := FileAccess.open(memory_path(_match_id), FileAccess.WRITE)
	if file == null:
		push_warning("world_mist_prototype: could not save what has been seen")
		return
	file.store_string(JSON.stringify(kept))


func seen_tiles(player: int) -> Array:
	return _seen.get(player, {}).keys()


func tiles_in_sight(at: Vector2i, steps: int) -> Array:
	if not _map.has_tile_coord(at):
		return []
	var eye: int = _map.tile_elevation(at.x, at.y)
	var out := [at]
	var edge := [at]
	for step in steps:
		var next := []
		for tile in edge:
			for delta in Ts08TerrainMath.NEIGHBOR_DELTAS:
				var to: Vector2i = tile + delta
				if to in out or not _map.has_tile_coord(to) or _cliff_up(tile, to) and _map.tile_elevation(to.x, to.y) > eye:
					continue
				out.append(to)
				next.append(to)
		edge = next
	return out


func _cliff_up(from: Vector2i, to: Vector2i) -> bool:
	return (
		_map.tile_elevation(to.x, to.y) > _map.tile_elevation(from.x, from.y)
		and _map.has_edge_between(from, to) and _map.edge_between(from, to).transition == WorldMap.EDGE_CLIFF
	)


# Unseen tiles beside seen ones where the mist is dense at once. With a server that
# tells what is glimpsed: all others. Else those that stand a cliff's height above all seen land within two steps, or on
# a cliff right above some of it.
func _hidden_above(seen: Dictionary) -> Array:
	if _glimpsed.has(_viewer):
		var dense := {}
		for tile in seen:
			for delta in Ts08TerrainMath.NEIGHBOR_DELTAS:
				var beside: Vector2i = tile + delta
				if _map.has_tile_coord(beside) and not seen.has(beside) and not _glimpsed[_viewer].has(beside):
					dense[beside] = true
		return dense.keys()
	var highest_seen := {}  # unseen tile -> highest seen tile near it
	var out := {}
	for tile in seen:
		var height: int = _map.tile_elevation(tile.x, tile.y)
		for q in range(-2, 3):
			for r in range(maxi(-2, -q - 2), mini(2, 2 - q) + 1):
				var to: Vector2i = tile + Vector2i(q, r)
				if seen.has(to) or not _map.has_tile_coord(to):
					continue
				highest_seen[to] = maxi(highest_seen.get(to, height), height)
				if Vector2i(q, r) in Ts08TerrainMath.NEIGHBOR_DELTAS and _cliff_up(tile, to):
					out[to] = true
	for tile in highest_seen:
		if _map.tile_elevation(tile.x, tile.y) - highest_seen[tile] >= _map.cliff_threshold:
			out[tile] = true
	return out.keys()


# Tiles are taken as round and melted together, so that no hex corner shows.
func _add_near(sums: PackedFloat32Array, tile: Vector2i, within: float) -> void:
	var centre := (HexWorldProjection.axial_to_world_xz(tile.x, tile.y) - _from) / CELL
	var reach := within / CELL
	for j in range(maxi(ceili(centre.y - reach), 0), mini(floori(centre.y + reach), _size.y - 1) + 1):
		for i in range(maxi(ceili(centre.x - reach), 0), mini(floori(centre.x + reach), _size.x - 1) + 1):
			sums[j * _size.x + i] += exp(-centre.distance_to(Vector2(i, j)) * CELL / ROUNDING)


# From the mist as it stands now to the one that is right now.
func _turn_to(seconds: float) -> void:
	var share := smoothstep(0.0, 1.0, _change)
	var sums: PackedFloat32Array = _sums.get(_viewer, PackedFloat32Array())
	for n in _after.size():
		_before[n] = lerpf(_before[n], _after[n], share)
		var to := DEEP_INSIDE if _show_all else FAR_OUTSIDE
		if not _show_all and not sums.is_empty() and sums[n] > 0.0:
			to = clampf(ROUNDING - TILE_RADIUS - ROUNDING * log(sums[n]), DEEP_INSIDE, FAR_OUTSIDE)
		_after[n] = to
	if not _show_all:
		for tile in _hidden_above(_seen.get(_viewer, {})):
			for n in _cells.get(tile, []):
				_after[n] = maxf(_after[n], RIM_MIST)
	_change = 0.0
	_change_seconds = seconds
	_seen_map.update(_seen_image())


func _seen_image() -> Image:
	var both := PackedFloat32Array()
	both.resize(_after.size() * 2)
	for n in _after.size():
		both[2 * n] = _before[n]
		both[2 * n + 1] = _after[n]
	return Image.create_from_data(_size.x, _size.y, false, Image.FORMAT_RGF, both.to_byte_array())


func _show() -> void:
	_effect.enabled = _amount > 0.0
	_effect.amount = smoothstep(0.0, 1.0, _amount)
	_effect.change = smoothstep(0.0, 1.0, _change)
	_effect.clock = _clock
	if not _buttons.is_empty():
		_buttons[0].text = "Mist: %s (F6)" % ("on" if _on else "off")
		_buttons[3].text = "Detail: %s (F5)" % ("half" if _effect.half else "full")


func _build_buttons() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	for row in [["", toggle], ["Show all (F7)", show_all], ["Show seen (F8)", show_seen], ["", func(): set_half(not _effect.half)]]:
		var button := Button.new()
		button.text = row[0]
		button.focus_mode = Control.FOCUS_NONE
		button.position = Vector2(16.0, 200.0 + 44.0 * _buttons.size())
		button.size = Vector2(170.0, 36.0)
		button.pressed.connect(row[1])
		layer.add_child(button)
		_buttons.append(button)


# --- fields over the ground -----------------------------------------------------


# The shown ground: the map's own points averaged per cell, the scenery outside.
func _heights(world, from: Vector2, size: Vector2i) -> PackedFloat32Array:
	var sums := PackedFloat32Array()
	var counts := PackedInt32Array()
	sums.resize(size.x * size.y)
	counts.resize(size.x * size.y)
	var drawn: PackedVector3Array = world.surroundings.cliffs["drawn"] if world.surroundings != null else world.geometry.top_positions
	for p in drawn:
		var n := roundi((p.z - from.y) / CELL) * size.x + roundi((p.x - from.x) / CELL)
		sums[n] += p.y
		counts[n] += 1
	for j in size.y:
		for i in size.x:
			var n := j * size.x + i
			if counts[n] > 0:
				sums[n] /= counts[n]
			elif world.surroundings != null:
				sums[n] = world.surroundings._height(from + Vector2(i, j) * CELL)
	return sums


# How much of the ravine's own mist belongs at a place outside the map.
func _ravine_share(world, at: Vector2) -> float:
	if world.surroundings == null or world.surroundings._on_map(at):
		return 0.0
	var away: float = world.surroundings._edge_distance(at, BEHIND_TO[1])
	return smoothstep(0.0, RAVINE_FROM, away) * lerpf(
		1.0, BEHIND * (1.0 - smoothstep(BEHIND_TO[0], BEHIND_TO[1], away)), smoothstep(RAVINE_TO[0], RAVINE_TO[1], away)
	)


static func _highest(values: PackedFloat32Array, size: Vector2i, reach: int) -> PackedFloat32Array:
	var out := values.duplicate()
	for j in size.y:
		for i in size.x:
			for y in range(maxi(j - reach, 0), mini(j + reach, size.y - 1) + 1):
				for x in range(maxi(i - reach, 0), mini(i + reach, size.x - 1) + 1):
					out[j * size.x + i] = maxf(out[j * size.x + i], values[y * size.x + x])
	return out


static func _smoothed(values: PackedFloat32Array, size: Vector2i, reach: int) -> PackedFloat32Array:
	for across in [true, false]:
		var out := PackedFloat32Array()
		out.resize(values.size())
		for j in size.y:
			for i in size.x:
				var sum := 0.0
				for k in range(-reach, reach + 1):
					var at := Vector2i(clampi(i + k, 0, size.x - 1), j) if across else Vector2i(i, clampi(j + k, 0, size.y - 1))
					sum += values[at.y * size.x + at.x]
				out[j * size.x + i] = sum / (2 * reach + 1)
		values = out
	return values


static func _noise_slices() -> Array[Image]:
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.frequency = 0.045
	noise.fractal_octaves = 4
	noise.fractal_gain = 0.48
	return noise.get_seamless_image_3d(NOISE_SIZE, NOISE_SIZE, NOISE_SIZE)
