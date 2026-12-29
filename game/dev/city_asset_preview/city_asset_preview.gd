# Development-only Ancient Era city-asset visual preview.
#
# Reuses production TerrainWorld (+ lighting/camera), WorldCitiesView, and
# WorldUnitsView for three preview cities, each with a centered warrior. The
# building group and its placement come entirely from WorldCitiesView; this scene
# adds no building and no correction of its own.
#
# Run from the Godot editor: open this scene and press F6, or:
#   godot --path game res://dev/city_asset_preview/city_asset_preview.tscn
#
# Optional screenshot (output/ is gitignored):
#   godot --path game res://dev/city_asset_preview/city_asset_preview.tscn -- --screenshot[=low]
extends Node3D

const MapContentLoader = preload("res://domain/world/map_content_loader.gd")
const Ts08HeightSolver = preload("res://domain/world/ts08_height_solver.gd")
const TerrainWorldScript = preload("res://presentation/world/terrain_world.gd")
const WorldCitiesViewScript = preload("res://presentation/world/world_cities_view.gd")
const WorldUnitsViewScript = preload("res://presentation/world/world_units_view.gd")
const WorldSurfaceSamplerScript = preload("res://presentation/world/world_surface_sampler.gd")
const WorldAnchorUiScript = preload("res://presentation/world/world_anchor_ui.gd")
const Warrior3DExperimentScript = preload("res://presentation/warrior_3d_unit_experiment.gd")

const NATIVE_DESCRIPTOR_PATH := "res://bin/eom_native.gdextension"
const SCREENSHOT_DIR := "res://dev/city_asset_preview/output"

# Preview-only synthetic cities. Intentionally cover nearly flat → curved tiles.
# City ids are assigned 1..3 in this order so production
# WorldCitiesView.deterministic_city_yaw_rad matches these exact yaws.
const PREVIEW_TILES: Array[Vector2i] = [
	Vector2i(1, 11),
	Vector2i(2, 7),
	Vector2i(3, 6),
]
const PREVIEW_YAW_DEG_BY_TILE := {
	Vector2i(1, 11): 0.0,
	Vector2i(2, 7): 60.0,
	Vector2i(3, 6): 120.0,
}
# Preview-only warrior ids — presentation scale references, never gameplay.
const PREVIEW_WARRIOR_IDS: Array[int] = [901, 902, 903]


var world = null
var cities_view = null
var units_view = null
var anchor_ui = null


func _ready() -> void:
	print("city_asset_preview: loading canonical WorldMap (handdrawn_test_map_full_01)...")
	var world_map = MapContentLoader.load_reference_world_map()
	if world_map == null:
		push_error("city_asset_preview: canonical WorldMap failed to load")
		get_tree().quit(1)
		return

	for tile in PREVIEW_TILES:
		if not world_map.has_tile_coord(tile):
			push_error(
				"city_asset_preview: preview tile (%d, %d) missing from handdrawn_test_map_full_01"
				% [tile.x, tile.y]
			)
			get_tree().quit(1)
			return

	var backend := _auto_backend()
	if backend == Ts08HeightSolver.BACKEND_GDSCRIPT:
		print("city_asset_preview: native extension unavailable; GDScript solve takes about a minute")
	world = TerrainWorldScript.new()
	world.name = "TerrainWorld"
	add_child(world)
	if not world.build(world_map, backend):
		push_error("city_asset_preview: terrain world build failed")
		get_tree().quit(1)
		return

	var sampler = WorldSurfaceSamplerScript.for_terrain_world(world)

	cities_view = WorldCitiesViewScript.new()
	cities_view.name = "WorldCitiesView"
	add_child(cities_view)
	cities_view.set_surface_sampler(sampler)
	cities_view.set_tile_anchors(world.tile_anchors)

	units_view = WorldUnitsViewScript.new()
	units_view.name = "WorldUnitsView"
	add_child(units_view)
	units_view.set_surface_sampler(sampler)
	units_view.set_tile_anchors(world.tile_anchors)

	var preview_city_rows: Array = []
	var preview_unit_rows: Array = []
	var idx := 0
	for tile in PREVIEW_TILES:
		if not world.tile_anchors.has(tile):
			push_error(
				"city_asset_preview: missing N4 tile anchor for (%d, %d) — fail closed"
				% [tile.x, tile.y]
			)
			get_tree().quit(1)
			return
		idx += 1
		preview_city_rows.append(
			{
				"id": idx,
				"owner_id": 0,
				"position": [tile.x, tile.y],
				"name": "Preview Main %d" % idx,
			}
		)
		preview_unit_rows.append(
			{
				"id": PREVIEW_WARRIOR_IDS[idx - 1],
				"owner_id": 0,
				"position": [tile.x, tile.y],
				"type_id": "warrior",
				"current_hp": 100,
				"has_attacked": false,
			}
		)
	cities_view.apply_snapshot_cities(preview_city_rows)
	units_view.apply_snapshot_units(preview_unit_rows)
	print(
		"city_asset_preview: placed %d cities (scale=%.3f) + %d centered warriors (scale=%.3f) via production views"
		% [
			cities_view.city_count(),
			WorldCitiesViewScript.MAIN_BUILDING_SCALE,
			units_view.unit_count(),
			WorldUnitsViewScript.MODEL_ROOT_SCALE,
		]
	)
	var warrior_path: String = Warrior3DExperimentScript.animated_scene_path_for_type("warrior")
	print("city_asset_preview: warrior asset path=%s" % warrior_path)

	anchor_ui = WorldAnchorUiScript.new()
	anchor_ui.name = "WorldAnchorUi"
	add_child(anchor_ui)
	anchor_ui.attach(world)
	var mid: Vector2i = PREVIEW_TILES[1]
	anchor_ui.focus_tile(mid)
	_frame_preview_cities()

	var args := OS.get_cmdline_user_args()
	var preset := _screenshot_preset_from_args(args)
	if preset != "":
		await get_tree().process_frame
		await get_tree().process_frame
		await _save_screenshot(preset)


static func _screenshot_preset_from_args(args: PackedStringArray) -> String:
	for arg in args:
		if arg == "--screenshot":
			return "strategic"
		if arg.begins_with("--screenshot="):
			return arg.get_slice("=", 1)
	return ""


func _frame_preview_cities() -> void:
	if world == null or world.camera == null:
		return
	var sum := Vector3.ZERO
	var count := 0
	for tile in PREVIEW_TILES:
		if not world.tile_anchors.has(tile):
			continue
		sum += world.tile_anchors[tile]
		count += 1
	if count == 0:
		return
	var centroid := sum / float(count)
	var max_span := 0.0
	for tile in PREVIEW_TILES:
		if not world.tile_anchors.has(tile):
			continue
		var p: Vector3 = world.tile_anchors[tile]
		max_span = maxf(
			max_span,
			Vector2(p.x - centroid.x, p.z - centroid.z).length()
		)
	world.camera.target = centroid
	world.camera.distance = clampf(max_span * 3.4, 7.0, 20.0)
	world.camera.yaw_deg = 41.5
	world.camera.pitch_deg = 28.0
	world.camera.orbit(0.0, 0.0)


func _save_screenshot(preset: String) -> void:
	if world.camera == null:
		push_error("city_asset_preview: no camera for screenshot")
		get_tree().quit(1)
		return
	if preset == "low":
		world.camera.preset_low_angle()
	else:
		world.camera.preset_strategic()
	_frame_preview_cities()
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var global_path := ProjectSettings.globalize_path(
		"%s/city_main_building_%s.png" % [SCREENSHOT_DIR, preset]
	)
	DirAccess.make_dir_recursive_absolute(global_path.get_base_dir())
	var image := get_viewport().get_texture().get_image()
	if image == null:
		push_error("city_asset_preview: screenshot image is null")
		get_tree().quit(1)
		return
	var error := image.save_png(global_path)
	if error == OK:
		print("city_asset_preview: wrote %s" % global_path)
		get_tree().quit(0)
	else:
		push_error("city_asset_preview: failed to save screenshot (%d)" % error)
		get_tree().quit(1)


func _auto_backend() -> String:
	if not FileAccess.file_exists(NATIVE_DESCRIPTOR_PATH):
		return Ts08HeightSolver.BACKEND_GDSCRIPT
	if not GDExtensionManager.is_extension_loaded(NATIVE_DESCRIPTOR_PATH):
		if GDExtensionManager.load_extension(NATIVE_DESCRIPTOR_PATH) != GDExtensionManager.LOAD_STATUS_OK:
			return Ts08HeightSolver.BACKEND_GDSCRIPT
	if ClassDB.can_instantiate(&"EomTerrainNative"):
		return Ts08HeightSolver.BACKEND_NATIVE
	return Ts08HeightSolver.BACKEND_GDSCRIPT
