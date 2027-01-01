# Low drifting mist over land the player has not seen, and a slight dimming of land they
# remember but do not see now (docs/MOVEMENT_RULES.md, "Sight and memory").
#
# Only draws: the server decides what is seen, in sight and glimpsed (`knowledge` in the
# snapshot) and sends nothing of what the mist hides. The match scene calls follow()
# with every change. A finished match, and one without `knowledge`, shows the whole map.
#
# Drawn by world_mist_effect.gd, which this hangs on the match camera. It reads the
# finished ground once, has no collision, catches no clicks and changes neither light,
# sky, view nor terrain.
#
# The mist in the ravine, and a little of it on the land behind, is part of the place:
# it stays also where the land is known.
extends Node3D

const Ts08TerrainMath = preload("res://domain/world/ts08_terrain_math.gd")
const HexWorldProjection = preload("res://domain/world/hex_world_projection.gd")
const MistEffect = preload("res://presentation/world/world_mist_effect.gd")
const TerrainLighting = preload("res://presentation/world/terrain_lighting.gd")

const MARGIN := 11.0
const CELL := 0.35
const LONG_STEP := 2.0  # as in the shader
const TILE_RADIUS := 0.9
const ROUNDING := 0.35  # of the corners between tiles
const NOISE_SIZE := 64
const REVEAL_SECONDS := 3.0
const PLAYER_SECONDS := 1.8
# Distances outside the seen land are kept within these.
const DEEP_INSIDE := -3.0
const FAR_OUTSIDE := 4.0
const TILE_REACH := 5.5  # beyond it a seen tile no longer counts
# Remembered land is dimmed from about the edge of what is in sight.
const DIM_REACH := 2.5
const DIM_FROM := -0.15
const DIM_TO := 0.6
# Beside seen land where nothing is glimpsed, such as above a cliff seen only from below,
# the mist is dense at once.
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
var _world = null
var _map = null
var _from := Vector2.ZERO
var _size := Vector2i.ZERO
var _seen := {}  # player -> {tile: true}
var _sums := {}  # player -> per cell, the seen tiles' nearness added up
var _viewer := -1
var _cells := {}  # tile -> the cells on it
var _match_id := ""
var _glimpsed := {}  # the viewer's, {tile: true}
var _in_sight := {}  # the viewer's now, {tile: true}
var _open := false  # the whole map is shown
var _before := PackedFloat32Array()
var _after := PackedFloat32Array()
var _dim_before := PackedFloat32Array()  # 0..1
var _dim_after := PackedFloat32Array()
var _change := 1.0
var _change_seconds := REVEAL_SECONDS
var _seen_map: ImageTexture = null
var _clock := 0.0


func _init() -> void:
	name = "WorldMist"


func attach(world) -> void:
	if world == _world:
		return
	_world = world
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
			var inside := 0.0  # distance to the map's edge, negative outside
			if world.surroundings != null and not world.surroundings._on_map(at):
				inside = -world.surroundings._edge_distance(at, BEHIND_TO[1])
			ground_map.set_pixel(i, j, Color(over, ground[n], minf(outside, 100.0), _ravine_share(-inside)))
			if inside == 0.0 and world.surroundings != null:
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
	_dim_before.resize(size.x * size.y)
	_dim_before.fill(0.0)
	_dim_after = _dim_before.duplicate()
	_seen = {}
	_sums = {}
	_viewer = -1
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
	_show()


func _process(delta: float) -> void:
	_clock += delta
	_change = move_toward(_change, 1.0, delta / _change_seconds)
	_show()


# Called with every change of the match or of the player this client plays.
func follow(player: int, snapshot: Dictionary) -> void:
	if _map == null or player < 0:
		return
	if str(snapshot.get("match_id", "")) != _match_id:
		_match_id = str(snapshot.get("match_id", ""))
		_seen = {}
		_sums = {}
		_viewer = -1
	var open := not snapshot.has("knowledge") or snapshot.get("match_result") is Dictionary
	var row := {}
	if not open:
		for each in snapshot["knowledge"]:
			if int(each["player_id"]) == player:
				row = each
		if row.is_empty():
			return  # another player's view: this one's is on its way
	var new_player := player != _viewer
	var changed := new_player or open != _open
	_viewer = player
	_open = open
	for tile in row.get("seen", []):
		changed = _note(player, Vector2i(int(tile[0]), int(tile[1]))) or changed
	var glimpsed := _tiles(row.get("glimpsed", []))
	# A server that does not tell what is in sight now: nothing is dimmed.
	var in_sight := _tiles(row.get("in_sight", row.get("seen", [])))
	if changed or glimpsed != _glimpsed or in_sight != _in_sight:
		_glimpsed = glimpsed
		_in_sight = in_sight
		_turn_to(PLAYER_SECONDS if new_player else REVEAL_SECONDS)


static func _tiles(pairs: Array) -> Dictionary:
	var out := {}
	for pair in pairs:
		out[Vector2i(int(pair[0]), int(pair[1]))] = true
	return out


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


# Unseen tiles beside seen ones where nothing is glimpsed.
func _dense_beside(seen: Dictionary) -> Array:
	var dense := {}
	for tile in seen:
		for delta in Ts08TerrainMath.NEIGHBOR_DELTAS:
			var beside: Vector2i = tile + delta
			if _map.has_tile_coord(beside) and not seen.has(beside) and not _glimpsed.has(beside):
				dense[beside] = true
	return dense.keys()


# Tiles are taken as round and melted together, so that no hex corner shows.
func _add_near(sums: PackedFloat32Array, tile: Vector2i, within: float) -> void:
	var centre := (HexWorldProjection.axial_to_world_xz(tile.x, tile.y) - _from) / CELL
	var reach := within / CELL
	for j in range(maxi(ceili(centre.y - reach), 0), mini(floori(centre.y + reach), _size.y - 1) + 1):
		for i in range(maxi(ceili(centre.x - reach), 0), mini(floori(centre.x + reach), _size.x - 1) + 1):
			sums[j * _size.x + i] += exp(-centre.distance_to(Vector2(i, j)) * CELL / ROUNDING)


# Distance outside the land whose nearness is added up; negative inside.
static func _outside(sum: float) -> float:
	return ROUNDING - TILE_RADIUS - ROUNDING * log(sum) if sum > 0.0 else FAR_OUTSIDE


# From the mist as it stands now to the one that is right now.
func _turn_to(seconds: float) -> void:
	var share := smoothstep(0.0, 1.0, _change)
	var sums: PackedFloat32Array = _sums.get(_viewer, PackedFloat32Array())
	var near := PackedFloat32Array()
	near.resize(_after.size())
	if not _open:
		for tile in _in_sight:
			_add_near(near, tile, DIM_REACH)
	for n in _after.size():
		_before[n] = lerpf(_before[n], _after[n], share)
		_dim_before[n] = lerpf(_dim_before[n], _dim_after[n], share)
		_after[n] = DEEP_INSIDE if _open else FAR_OUTSIDE
		_dim_after[n] = 0.0
		if not _open and not sums.is_empty() and sums[n] > 0.0:
			_after[n] = clampf(_outside(sums[n]), DEEP_INSIDE, FAR_OUTSIDE)
			_dim_after[n] = smoothstep(DIM_FROM, DIM_TO, _outside(near[n]))
	if not _open:
		for tile in _dense_beside(_seen.get(_viewer, {})):
			for n in _cells.get(tile, []):
				_after[n] = maxf(_after[n], RIM_MIST)
	_change = 0.0
	_change_seconds = seconds
	_seen_map.update(_seen_image())


func _seen_image() -> Image:
	var all := PackedFloat32Array()
	all.resize(_after.size() * 4)
	for n in _after.size():
		all[4 * n] = _before[n]
		all[4 * n + 1] = _after[n]
		all[4 * n + 2] = _dim_before[n]
		all[4 * n + 3] = _dim_after[n]
	return Image.create_from_data(_size.x, _size.y, false, Image.FORMAT_RGBAF, all.to_byte_array())


func _show() -> void:
	_effect.change = smoothstep(0.0, 1.0, _change)
	_effect.clock = _clock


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


# How much of the ravine's own mist belongs at a place this far outside the map.
static func _ravine_share(away: float) -> float:
	if away <= 0.0:
		return 0.0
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
