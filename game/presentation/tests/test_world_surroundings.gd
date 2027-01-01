# Headless test: godot --headless --path game -s res://presentation/tests/test_world_surroundings.gd
#
# The landscape around the map (world_surroundings.gd, world_rock_walls.gd), on the
# match map and on maps of other sizes and shapes: tight against the drawn edge, never
# over the map, no way out on the level, edges within their limit, tile centres and
# collision untouched, and a camera that stays above the ground. Requires the built
# GDExtension.
extends SceneTree

const SurroundingsScript = preload("res://presentation/world/world_surroundings.gd")
const WorldMapScript = preload("res://domain/world/world_map.gd")
const TerrainWorldScript = preload("res://presentation/world/terrain_world.gd")
const MapContentLoader = preload("res://domain/world/map_content_loader.gd")
const Ts08HeightSolver = preload("res://domain/world/ts08_height_solver.gd")

var _total := 0
var _fails := 0
var _map_name := ""


func _init() -> void:
	if not ClassDB.class_exists("EomTerrainSolver"):
		GDExtensionManager.load_extension("res://bin/eom_native.gdextension")
	_check_map("match map", MapContentLoader.load_reference_world_map())
	_check_map("one tile", _map(func(q, r): return q == 0 and r == 0))
	# Holes in the middle and two cliffs across x = 0, where the sign of zero matters.
	_check_map("ring", _map(func(q, r): return _steps(q, r) in [1, 2, 3] and Vector2i(q, r) != Vector2i(2, 0)))
	_check_map("long strip", _map(func(q, r): return absi(q) <= 5 and absi(r) <= 0))
	_check_map("two islands", _map(func(q, r): return _steps(q - 3, r) <= 1 or _steps(q + 3, r) <= 1))
	print("test_world_surroundings: %s (%d checks)" % ["OK" if _fails == 0 else "FAILED", _total])
	quit(1 if _fails > 0 else 0)


static func _steps(q: int, r: int) -> int:
	return (absi(q) + absi(r) + absi(q + r)) / 2


# A map of the tiles `has` accepts, with a high part that gives smooth and cliff edges.
static func _map(has: Callable):
	var tiles := {}
	for q in range(-5, 6):
		for r in range(-5, 6):
			if has.call(q, r):
				tiles[Vector2i(q, r)] = WorldMapScript.WorldTile.new(q, r, 4 if r > 0 else 1)
	return WorldMapScript.new(null, 0.4, 1, 1, tiles, MapContentLoader._derive_edges(tiles, 1))


func _check_map(map_name: String, world_map) -> void:
	_map_name = map_name
	var world = TerrainWorldScript.new()
	root.add_child(world)
	_check(world.build(world_map, Ts08HeightSolver.BACKEND_NATIVE), "terrain builds")
	var before: PackedVector3Array = world.geometry.top_positions.duplicate()
	var ground_shape: PackedVector3Array = world.get_node("TerrainCollision").get_child(0).shape.get_faces()
	var scenery = SurroundingsScript.new()
	world.add_child(scenery)
	scenery.attach(world)
	_check(world.geometry.top_positions == before, "the map's own surface is untouched")

	# Near ground (0) and cliffs (2); the far rings (1) never meet the map.
	var mesh: ArrayMesh = scenery.get_node("Landscape").mesh
	var v := PackedVector3Array()
	var ground: Array = mesh.surface_get_arrays(0)
	for i in ground[Mesh.ARRAY_INDEX]:
		v.append(ground[Mesh.ARRAY_VERTEX][i])
	var level := v.size()
	v.append_array(mesh.surface_get_arrays(2)[Mesh.ARRAY_VERTEX])
	var longest := 0.0
	for t in range(0, v.size(), 3):
		for k in 3:
			longest = maxf(longest, Vector2(v[t + k].x - v[t + (k + 1) % 3].x, v[t + k].z - v[t + (k + 1) % 3].z).length())
	_check(longest < 2.0, "the ground around the map has no stretched triangles (%.2f)" % longest)
	var sides := {}
	var over := 0
	for t in range(0, v.size(), 3):
		var tri := [v[t], v[t + 1], v[t + 2]]
		for k in 3:
			sides[[tri[k], tri[(k + 1) % 3]]] = true
			sides[[tri[(k + 1) % 3], tri[k]]] = true
		var middle: Vector3 = (tri[0] + tri[1] + tri[2]) / 3.0
		var area := absf(Vector2(tri[1].x - tri[0].x, tri[1].z - tri[0].z).cross(Vector2(tri[2].x - tri[0].x, tri[2].z - tri[0].z)))
		if t < level and area > 1e-4 and scenery._on_map(Vector2(middle.x, middle.z)):
			over += 1
	var open := 0
	var outline: Array = SurroundingsScript._outer_edges(world.geometry)
	for e in outline:
		if not sides.has([scenery.cliffs["drawn"][e[0]], scenery.cliffs["drawn"][e[1]]]):
			open += 1
	_check(not outline.is_empty() and open == 0, "every piece of the map's outline is joined (%d of %d open)" % [open, outline.size()])
	_check(over == 0, "no scenery lies over the map")

	# Straight out from the edge the ground falls steeply at once, all the way round.
	var least := INF
	for p in scenery._edge:
		var at := Vector2(p.x, p.z)
		var out := Vector2.ZERO
		for k in 24:
			var way := Vector2.from_angle(TAU * k / 24.0)
			if not scenery._on_map(at + way * 0.1):
				out += way
		var fall := 0.0
		for k in range(1, 23):
			var q := at + out.normalized() * 0.05 * k
			if scenery._on_map(q):
				break  # across a notch in the outline
			fall = maxf(fall, p.y - scenery._height(q))
		least = minf(least, fall)
	_check(least > 0.75, "no level way out of the map: the least fall is %.2f" % least)

	_check(scenery.cliffs["widest"] <= 0.08 * sqrt(3.0) + 1e-5, "the drawn edges keep within 8 %% of the hex width (%.4f)" % scenery.cliffs["widest"])
	_check(world.get_node("TerrainCollision").get_child(0).shape.get_faces() == ground_shape, "the ground that units and clicks meet is unchanged")
	var rims := {}
	var strays := 0
	for i in before.size():
		var to: Vector3 = scenery.cliffs["drawn"][i]
		rims[to] = true
		if Vector2(to.x - before[i].x, to.z - before[i].z).length() > 0.08 * sqrt(3.0) + 1e-5:
			strays += 1
	_check(strays == 0, "no ground is drawn farther away than that")
	var centres := 0
	for tile in world.tile_anchors:
		var node: int = before.find(world.tile_anchors[tile])
		if node >= 0 and scenery.cliffs["drawn"][node] == before[node]:
			centres += 1
	_check(centres == world.tile_anchors.size(), "every tile's centre is drawn where it was")
	# A shifted triangle must not turn over.
	var turned := 0
	var tris: PackedInt32Array = world.geometry.top_triangles
	var drawn: PackedVector3Array = scenery.cliffs["drawn"]
	for t in range(0, tris.size(), 3):
		if (drawn[tris[t + 1]] - drawn[tris[t]]).cross(drawn[tris[t + 2]] - drawn[tris[t]]).y * (before[tris[t + 1]] - before[tris[t]]).cross(before[tris[t + 2]] - before[tris[t]]).y <= 0.0:
			turned += 1
	_check(turned == 0, "no ground triangle turns over (%d)" % turned)
	# Inside the walls every side has two triangles; the free ones are the rim, the
	# foot and the upright lines where cliffs meet or end.
	var rock := PackedVector3Array()
	var cliff_mesh: ArrayMesh = world.get_node("RockCliffs").mesh
	_check((cliff_mesh.get_surface_count() > 0) == (world_map.cliff_edge_count() > 0), "%d cliff edges are drawn as rock" % world_map.cliff_edge_count())
	if cliff_mesh.get_surface_count() > 0:
		rock = cliff_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var overhang := 0
	for t in range(0, rock.size(), 3):
		# Front faces run clockwise, so this points out of the rock.
		var face := (rock[t + 2] - rock[t]).cross(rock[t + 1] - rock[t]).normalized()
		if (rims.has(rock[t]) or rims.has(rock[t + 1]) or rims.has(rock[t + 2])) and face.y < -0.1:
			overhang += 1
	_check(overhang == 0, "no cliff hangs out over its own wall at the rim (%d)" % overhang)
	var uses := {}
	for t in range(0, rock.size(), 3):
		for k in 3:
			var a := rock[t + k]
			var b := rock[t + (k + 1) % 3]
			var side := [a, b] if a < b else [b, a]
			uses[side] = uses.get(side, 0) + 1
	var gaps := 0
	for side in uses:
		var feet: Dictionary = scenery.cliffs["feet"]
		var upright: bool = Vector2(side[0].x - side[1].x, side[0].z - side[1].z).length() < 1e-3
		if uses[side] == 1 and not upright and not (rims.has(side[0]) and rims.has(side[1])) and not (feet.has(side[0]) and feet.has(side[1])):
			gaps += 1
	_check(gaps == 0, "the cliffs have no gaps (%d of %d sides open)" % [gaps, uses.size()])

	_check_camera(world, scenery)
	world.free()


# The farthest zoom just shows the whole map from straight above, the camera backs out
# only a little past the edge, and the foothills leave it room.
func _check_camera(world, scenery) -> void:
	var camera = world.camera
	var outline: PackedVector2Array = scenery._hull
	var most: float = camera._max_distance
	_check(camera.distance == most and camera.target.is_equal_approx(camera._map_center), "the strategic view is the farthest")
	for aspect in [1.0, 4.0 / 3.0, 5.0 / 3.0, 21.0 / 9.0]:
		camera.distance = camera.farthest_zoom(outline, aspect)
		var fills := INF  # 1 is the window's side
		for yaw in range(0, 360, 5):
			var turn := deg_to_rad(yaw)
			var farthest := 0.0
			for p in outline:
				var v := (p - Vector2(camera._map_center.x, camera._map_center.z)).rotated(turn)
				farthest = maxf(farthest, maxf(absf(v.x) / aspect, absf(v.y)) / (camera.distance * tan(deg_to_rad(camera.fov) * 0.5)))
			fills = minf(fills, farthest)
		if camera.distance > camera.FULL_FIT:
			_check(fills > 1.0, "too large for a window %.2f wide at the full fit, and seen from little higher (%.1f)" % [aspect, camera.distance])
		else:
			var small: bool = camera.distance == camera.LEAST_FIT
			_check(fills <= 1.001 and (small or fills > 0.99), "the whole map just fits a window %.2f wide, seen from above (%.2f)" % [aspect, fills])
	var larger := PackedVector2Array()
	for p in outline:
		larger.append(Vector2(camera._map_center.x, camera._map_center.z) + (p - Vector2(camera._map_center.x, camera._map_center.z)) * 40.0)
	var fit: float = camera.farthest_zoom(larger, 5.0 / 3.0)
	_check(fit > camera.FULL_FIT, "a much larger map is seen from higher up (%.1f)" % fit)
	camera.farthest_zoom(outline, 5.0 / 3.0)

	# Dragged as far as it goes in every direction, at every tilt and zoom.
	var middle := Vector2(camera._map_center.x, camera._map_center.z)
	var beyond := 0.0
	var off_map := 0.0
	for part in [0.3, 0.7, 1.0]:
		for pitch in [camera.MIN_PITCH_DEG, 20.0, 51.0, camera.MAX_PITCH_DEG]:
			for yaw in range(0, 360, 45):
				for way in 8:
					camera.distance = part * most
					camera.pitch_deg = pitch
					camera.yaw_deg = yaw
					camera.target = camera._map_center
					for step in 6:
						camera.pan_screen(cos(TAU * way / 8.0) * 600.0, sin(TAU * way / 8.0) * 600.0)
					var focus := Vector2(camera.target.x, camera.target.z)
					var at := Vector2(camera.position.x, camera.position.z)
					for side in camera._sides:
						off_map = maxf(off_map, focus.dot(side[0]) - side[1])
						# Where the map is too narrow the focus stays at its centre line.
						var free: float = maxf(side[1] + camera.BACK_OUT * most, middle.dot(side[0]) + (at - focus).dot(side[0]))
						beyond = maxf(beyond, at.dot(side[0]) - free)
	_check(off_map < 0.05, "the focus stays on the map (%.3f outside)" % off_map)
	_check(beyond < 0.05, "the camera backs out no farther than it may (%.3f too far)" % beyond)

	# Turning and zooming move the focus evenly and give the chosen place back.
	var slide := 0.0
	var lost := 0.0
	for corner in outline:
		for pitch in [15.0, 51.0, 80.0]:
			camera.distance = camera._min_distance
			camera.pitch_deg = pitch
			camera.yaw_deg = 0.0
			camera.target = Vector3(corner.x, camera._map_center.y, corner.y)
			camera._apply_clamps()
			var chosen: Vector3 = camera.target
			while camera.distance < most:
				var before: Vector3 = camera.target
				var from: float = camera.distance
				camera.zoom_by(1.02)
				slide = maxf(slide, before.distance_to(camera.target) / (camera.distance - from) * 0.3 if camera.distance - from > 1e-3 else 0.0)
			for yaw in 180:
				var before: Vector3 = camera.target
				camera.orbit(2.0, 0.0)
				slide = maxf(slide, before.distance_to(camera.target) / most * 10.0)
			camera.zoom_by(0.001)
			lost = maxf(lost, chosen.distance_to(camera.target))
	_check(slide < 1.0, "turning and zooming move the focus evenly (%.2f)" % slide)
	_check(lost < 0.02, "the chosen focus comes back (%.3f away)" % lost)

	# All round, from the middle and the corners, at low and ordinary tilts.
	var under := 0
	var most_lift := 0.0
	var jerk := 0.0
	for part in [0.3, 0.6, 1.0]:
		for corner_at in [Vector2.ZERO, Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			for pitch in [camera.MIN_PITCH_DEG, 8.0, 15.0, 30.0]:
				var last := INF
				for yaw in range(0, 361, 2):
					camera.distance = maxf(part * camera._max_distance, 3.6)  # the match map's closest zoom
					camera.target = camera._map_center + Vector3(corner_at.x, 0.0, corner_at.y) * 1e3
					camera.pitch_deg = pitch
					camera.yaw_deg = yaw
					camera._apply_clamps()
					camera._apply_transform()
					var at := Vector2(camera.position.x, camera.position.z)
					if not scenery._on_map(at) and camera.position.y <= scenery._height(at):
						under += 1
					# Close up on a few tiles the ravine's own far side is right under the camera.
					if pitch == 30.0 and (part >= 0.6 or world.tile_anchors.size() > 50):
						most_lift = maxf(most_lift, camera.position.y - camera.target.y - camera.distance * 0.5)
					if last < INF:
						jerk = maxf(jerk, absf(camera.position.y - last) / 2.0 / camera.distance)
					last = camera.position.y
	_check(under == 0, "the camera is above the ground all the way round (%d below)" % under)
	_check(most_lift < 0.01, "the foothills do not touch the ordinary views (%.2f)" % most_lift)
	_check(jerk < 0.025, "the camera turns past the hills evenly (%.3f of its distance per degree)" % jerk)

	# Every tile at the edge can be seen over the scenery, from every direction.
	var hidden := 0
	for tile in world.tile_anchors:
		var goal: Vector3 = world.tile_anchors[tile]
		if scenery._edge_distance(Vector2(goal.x, goal.z), 1.1) >= 1.1:
			continue
		for part in [0.35, 1.0]:
			for yaw in range(0, 360, 15):
				camera.distance = part * camera._max_distance
				camera.target = goal
				camera.pitch_deg = 30.0
				camera.yaw_deg = yaw
				camera._apply_clamps()
				camera._apply_transform()
				for k in range(1, 60):
					var p: Vector3 = goal.lerp(camera.position, k / 60.0)
					if not scenery._on_map(Vector2(p.x, p.z)) and p.y < scenery._height(Vector2(p.x, p.z)):
						hidden += 1
						break
	_check(hidden == 0, "no tile at the edge is hidden by the scenery (%d views)" % hidden)


func _check(cond: bool, msg: String) -> void:
	_total += 1
	if not cond:
		_fails += 1
	print("%s: %s: %s" % ["PASS" if cond else "FAIL", _map_name, msg])
