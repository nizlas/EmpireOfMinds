# N3c.6 shared runtime 3D terrain world (presentation/integration-side).
#
# The single reusable assembly of the accepted N3 chain:
#   caller-supplied WorldMap -> Ts08CutLattice -> Ts08HeightSolver
#   -> Ts08SurfaceGeometry -> top/wall ArrayMesh + N3c.3a/3b materials
#   -> N3c.4 TerrainCollision -> orbit camera -> N3c.5 tile/cliff picking.
#
# Locked dual-entry direction (docs/CURRENT_ARCHITECTURE.md,
# docs/PHASE_PLAN.md): remote multiplayer runs against the remote
# authoritative server; the future one-PC debug mode runs against a locally
# running authoritative server. Both use the same client-server API/action
# path and both feed THIS scene an already constructed authoritative
# WorldMap. The server-fed WorldMap bootstrap is N6
# (cloud/world_play/cloud_world_play.gd: snapshot v3 carries the map
# identity, the client loads canonical content by map_id and verifies the
# content hash before building this world); server-authoritative gameplay on
# world matches arrives with N7. This component:
# - never loads or constructs the WorldMap itself (the caller owns it) and
#   never mutates it — read-only input;
# - never constructs gameplay state and has no dependency on the legacy
#   HexMap / Scenario path;
# - never chooses the solver backend: the backend string is caller-supplied
#   (Ts08HeightSolver.BACKEND_*). There is deliberately no backend policy
#   here — the dev preview and the dev runtime harness own their own
#   policies.
#
# Picking is exposed as presentation output only: `terrain_picked(pick)` is
# emitted for every classified left-CLICK (tile / cliff / no pick as defined
# by TerrainPicker) and `last_pick` mirrors the latest result — suitable
# input for N4 selection/overlays. Camera gestures (orbit/pan drags) are
# never picks: see the N4 click-vs-drag classification at _unhandled_input.
# No selection state, overlays, rings, or gameplay here.
#
# N4 world anchors: `tile_anchors` maps every WorldMap tile to its
# center-pin position on the solver-generated terrain (terrain_anchors.gd).
# Derived presentation data for projected screen-space UI — never gameplay
# authority (WorldMap stays the sole logical authority).
#
# Lighting: the N3c.7 production rig (terrain_lighting.gd) is built here so
# every entry (dev harness, dev preview, future server-fed gameplay) shares
# the exact same deterministic lighting/environment.
extends Node3D

signal terrain_picked(pick: Dictionary)
# A left press, before it is known what it becomes. Whoever wants the press for itself
# answers with hold(); then the camera stays still, hold_moved tells every physics frame
# what the pointer is over, and hold_ended what it was released over. {} = nothing that
# counts: off the map, over a control, or called off (right button, window left).
signal terrain_pressed(pick: Dictionary)
signal hold_moved(pick: Dictionary)
signal hold_ended(pick: Dictionary)

const Ts08CutLattice = preload("res://domain/world/ts08_cut_lattice.gd")
const Ts08HeightSolver = preload("res://domain/world/ts08_height_solver.gd")
const Ts08SurfaceGeometry = preload("res://domain/world/ts08_surface_geometry.gd")
const TerrainSurfaceMaterial = preload("res://presentation/terrain_surface_material.gd")
const TerrainCliffWallMaterial = preload("res://presentation/terrain_cliff_wall_material.gd")
const TerrainCollision = preload("res://presentation/terrain_collision.gd")
const TerrainPicker = preload("res://presentation/terrain_picker.gd")
const TerrainAnchors = preload("res://presentation/world/terrain_anchors.gd")
const TerrainLighting = preload("res://presentation/world/terrain_lighting.gd")
const OrbitCameraScript = preload("res://presentation/world/orbit_camera.gd")

# Read-only after build() (references, never copies; never mutated here).
var world_map = null
var geometry = null
var backend_used := ""
var material_stage := "final"
var timings: Dictionary = {}
var counts: Dictionary = {}
var last_pick: Dictionary = {}
# N4: { Vector2i(q, r) -> Vector3 } — one anchor per tile from its
# center-pin node on the solved terrain. Derived presentation data only.
var tile_anchors: Dictionary = {}

var camera: Camera3D = null
# The landscape around the map (world_surroundings.gd), or null without one.
var surroundings = null
# Length of the pick ray: the camera's ordinary reach. A far longer ray, as the
# scenery's view distance would give, is too coarse and misses between triangles.
var _pick_reach := 0.0
# What stands up from the ground and is pointed at in its own right: called with a screen
# position, answers the tile it belongs to or null. Asked before the ground behind it.
var figure_at := Callable()

# N4 input contract: pointer movement beyond this screen distance (small
# natural click jitter allowed) reclassifies the LMB interaction as a camera
# gesture and cancels the click candidate for the whole press-move-release.
const CLICK_MAX_DRAG_PX := 6.0

var _top_material: ShaderMaterial = null
var _wall_material: ShaderMaterial = null
var _wall_triangle_map := PackedInt32Array()
var _pending_pick_screen_pos := Vector2.ZERO
var _pick_requested := false
var _click_candidate := false
var _click_start_pos := Vector2.ZERO
var _press_requested := false
var _held := false
var _hold_released := false
var _pointer := Vector2.ZERO


# Builds the full terrain world from an already constructed authoritative
# WorldMap. `backend` must be a Ts08HeightSolver backend id (caller-supplied;
# no policy here). Returns false (with push_error) on failure.
func build(
	p_world_map,
	backend: String,
	p_material_stage := "final",
	verbose_solve := false
) -> bool:
	if p_world_map == null:
		push_error("terrain_world: build requires a constructed WorldMap")
		return false
	world_map = p_world_map
	backend_used = backend
	material_stage = p_material_stage

	var t0 := Time.get_ticks_msec()
	var lattice = Ts08CutLattice.build_from_world_map(world_map)
	timings["lattice_msec"] = Time.get_ticks_msec() - t0
	print("terrain_world: lattice %d ms (%d nodes)" % [timings["lattice_msec"], lattice.node_count])

	var solve = Ts08HeightSolver.solve(world_map, lattice, verbose_solve, backend)
	if solve == null or not solve.converged:
		push_error("terrain_world: height solve failed (backend %s)" % backend)
		return false
	timings["solve_msec"] = solve.solve_msec
	print("terrain_world: solve %d ms, converged=%s" % [solve.solve_msec, solve.converged])

	geometry = Ts08SurfaceGeometry.build(world_map, lattice, solve.heights)
	if geometry == null:
		push_error("terrain_world: surface geometry build failed")
		return false
	timings["geometry_msec"] = geometry.build_msec
	print(
		"terrain_world: geometry %d ms (%d wall faces: %d quads, %d crack-tip triangles)"
		% [
			geometry.build_msec,
			geometry.wall_faces.size(),
			geometry.wall_quad_count,
			geometry.wall_triangle_count,
		]
	)
	counts = {
		"nodes": lattice.node_count,
		"top_triangles": geometry.top_triangles.size() / 3,
		"wall_faces": geometry.wall_faces.size(),
		"wall_quads": geometry.wall_quad_count,
		"wall_triangles": geometry.wall_triangle_count,
	}

	tile_anchors = TerrainAnchors.build_tile_anchors(world_map, lattice, solve.heights)
	if tile_anchors.is_empty():
		push_error("terrain_world: tile anchor derivation failed")
		return false
	counts["tile_anchors"] = tile_anchors.size()

	var t_mesh := Time.get_ticks_msec()
	var top_mesh := _build_top_mesh()
	if top_mesh == null:
		return false
	var top_instance := MeshInstance3D.new()
	top_instance.name = "TopSurface"
	top_instance.mesh = top_mesh
	add_child(top_instance)
	var wall_mesh := _build_wall_mesh()
	if wall_mesh != null:
		var wall_instance := MeshInstance3D.new()
		wall_instance.name = "CliffWalls"
		wall_instance.mesh = wall_mesh
		add_child(wall_instance)
	timings["mesh_msec"] = Time.get_ticks_msec() - t_mesh

	var t_collision := Time.get_ticks_msec()
	var collision_body := TerrainCollision.build_static_body(geometry)
	add_child(collision_body)
	_wall_triangle_map = TerrainPicker.build_wall_triangle_map(geometry)
	timings["collision_msec"] = Time.get_ticks_msec() - t_collision
	var top_shape: ConcavePolygonShape3D = collision_body.get_node(
		TerrainCollision.TOP_SHAPE_NAME
	).shape
	var wall_shape_node := collision_body.get_node_or_null(TerrainCollision.WALL_SHAPE_NAME)
	counts["collision_top_triangles"] = top_shape.get_faces().size() / 3
	counts["collision_wall_triangles"] = (
		wall_shape_node.shape.get_faces().size() / 3 if wall_shape_node != null else 0
	)
	print(
		"terrain_world: collision %d ms (%d top + %d wall triangles)"
		% [
			timings["collision_msec"],
			counts["collision_top_triangles"],
			counts["collision_wall_triangles"],
		]
	)

	add_child(TerrainLighting.build_rig(top_mesh.get_aabb()))
	camera = OrbitCameraScript.new()
	camera.name = "OrbitCamera"
	add_child(camera)
	camera.configure_from_aabb(top_mesh.get_aabb())
	_pick_reach = camera.far
	camera.current = true
	return true


# Sets the material debug stage on both terrain shaders (presentation-side
# diagnostic capability of the N3c.3a/3b materials; dev UIs own the cycling).
func set_material_stage(stage: String) -> void:
	if _top_material == null:
		return
	material_stage = stage
	TerrainSurfaceMaterial.set_debug_stage(_top_material, stage)
	if _wall_material != null:
		TerrainCliffWallMaterial.set_debug_stage(_wall_material, stage)


# Resolves one screen position against the terrain collision and publishes
# the result (last_pick + terrain_picked). Presentation output only.
func pick_at_screen_position(screen_pos: Vector2) -> Dictionary:
	var pick := _resolve_screen_pick(screen_pos)
	last_pick = pick
	terrain_picked.emit(pick)
	return pick


# The same pick without reporting it: what a click there would hit. Physics frame only.
func peek_at_screen_position(screen_pos: Vector2) -> Dictionary:
	return _resolve_screen_pick(screen_pos)


# N4 click ownership (this component is the single pick-input boundary; the
# orbit camera keeps seeing the same events and owns only camera movement):
# terrain selection is deferred until the complete press-move-release LMB
# interaction is classified.
# - LMB press starts a click candidate (Shift+LMB is the pan gesture and is
#   never a candidate; MMB pan and wheel zoom involve no candidate at all);
# - pointer movement beyond CLICK_MAX_DRAG_PX from the press position
#   cancels the candidate for the ENTIRE interaction (orbit/pan drags never
#   select, clear, or otherwise change the focus — regardless of where they
#   start or end: terrain, sky, outside the map, or outside the viewport);
# - only a still-valid candidate's release requests the pick raycast (at the
#   release position); the raycast itself runs in _physics_process, where
#   the physics space is safe to query.
func _unhandled_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_pointer = motion.position
		if _click_candidate and motion.position.distance_to(_click_start_pos) > CLICK_MAX_DRAG_PX:
			_click_candidate = false
		return
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
		_call_off_hold()
	if button == null or button.button_index != MOUSE_BUTTON_LEFT:
		return
	_pointer = button.position
	if button.pressed:
		_click_candidate = not button.shift_pressed
		_click_start_pos = button.position
		_press_requested = _click_candidate
		_hold_released = false
		return
	_hold_released = true
	if not _click_candidate:
		return
	_click_candidate = false
	_pending_pick_screen_pos = button.position
	_pick_requested = true


# Keeps the press that terrain_pressed just told of: no camera turn and no click from it.
func hold() -> void:
	_held = true
	camera.end_gesture()


func _call_off_hold() -> void:
	_press_requested = false
	if _held:
		_held = false
		hold_ended.emit({})


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_call_off_hold()


func _physics_process(_delta: float) -> void:
	if _press_requested:
		_press_requested = false
		terrain_pressed.emit(_resolve_screen_pick(_click_start_pos))
	if _held:
		_click_candidate = false
		_pick_requested = false
		var over := {} if get_viewport().gui_get_hovered_control() != null else _resolve_screen_pick(_pointer)
		if _hold_released:
			_held = false
			hold_ended.emit(over)
		else:
			hold_moved.emit(over)
	if not _pick_requested:
		return
	_pick_requested = false
	pick_at_screen_position(_pending_pick_screen_pos)


func _resolve_screen_pick(screen_pos: Vector2) -> Dictionary:
	if camera == null or world_map == null or geometry == null:
		return {}
	var figure = figure_at.call(screen_pos) if figure_at.is_valid() else null
	if figure != null:
		return {"kind": "tile", "tile": figure}
	var origin := camera.project_ray_origin(screen_pos)
	var direction := camera.project_ray_normal(screen_pos)
	var params := PhysicsRayQueryParameters3D.create(origin, origin + direction * _pick_reach)
	var hit := get_world_3d().direct_space_state.intersect_ray(params)
	if surroundings != null and surroundings.is_click_stop(hit.get("collider")):
		return {}
	return TerrainPicker.resolve_pick(hit, world_map, geometry, _wall_triangle_map)


# Top surface from the builder's Y-up oriented triangles and smooth normals,
# with the N3c.3a world-anchored UVs and slope-aware tangents. Godot front
# faces are clockwise, so the index buffer emits each triangle in reversed
# order.
func _build_top_mesh() -> ArrayMesh:
	var tri_count: int = geometry.top_triangles.size() / 3
	var indices := PackedInt32Array()
	indices.resize(geometry.top_triangles.size())
	var cursor := 0
	for t in tri_count:
		indices[cursor] = geometry.top_triangles[3 * t]
		indices[cursor + 1] = geometry.top_triangles[3 * t + 2]
		indices[cursor + 2] = geometry.top_triangles[3 * t + 1]
		cursor += 3

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = geometry.top_positions
	arrays[Mesh.ARRAY_NORMAL] = geometry.top_normals
	arrays[Mesh.ARRAY_TEX_UV] = TerrainSurfaceMaterial.build_world_uv_array(geometry.top_positions)
	arrays[Mesh.ARRAY_TANGENT] = TerrainSurfaceMaterial.build_top_surface_tangents(
		geometry.top_normals
	)
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	_top_material = TerrainSurfaceMaterial.create_material(material_stage)
	if _top_material == null:
		push_error("terrain_world: failed to create the terrain surface material")
		return null
	mesh.surface_set_material(0, _top_material)
	return mesh


# Wall faces are stored counter-clockwise around the outward normal that
# points toward the lower tile. Flat shading: the N3c.3b module emits the
# deterministic fan triangulation with wall-local UVs and per-triangle
# tangents (identical vertex stream to the collision shape).
func _build_wall_mesh() -> ArrayMesh:
	if geometry.wall_faces.is_empty():
		return null
	var wall_arrays: Dictionary = TerrainCliffWallMaterial.build_wall_mesh_arrays(
		geometry.top_positions, geometry.wall_faces
	)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = wall_arrays["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = wall_arrays["normals"]
	arrays[Mesh.ARRAY_TEX_UV] = wall_arrays["uvs"]
	arrays[Mesh.ARRAY_TANGENT] = wall_arrays["tangents"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	_wall_material = TerrainCliffWallMaterial.create_material(material_stage)
	if _wall_material == null:
		push_error("terrain_world: failed to create the cliff-wall material")
		return mesh
	mesh.surface_set_material(0, _wall_material)
	return mesh
