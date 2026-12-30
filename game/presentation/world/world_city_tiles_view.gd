# The managed city's tiles in the 3D match: what each gives, who works it, and
# which the player has locked. Icons are the 2D game's citizen and yield markers.
#
# Presentation only: every value is the server's `city_economy.tiles` row. Drawn on
# one mouse-transparent Control and re-projected each frame, so clicks go through to
# the terrain.
extends CanvasLayer

const WorldAnchorUiScript = preload("res://presentation/world/world_anchor_ui.gd")
const WORKED = preload("res://assets/prototype/map_markers/city_citizens/citizen_marker_worked.png")
const NOT_WORKED = preload("res://assets/prototype/map_markers/city_citizens/citizen_marker_dim.png")
const FOOD = preload("res://assets/prototype/yield_icons/food_resource.png")
const PRODUCTION = preload("res://assets/prototype/yield_icons/production_resource.png")

# Pixels in the project's 3200-wide UI space.
const CITIZEN_SIZE := 104.0
const YIELD_SIZE := 50.0
# Height of one tile's icons: the citizen above its anchor, the yields below.
const ICONS_HEIGHT := CITIZEN_SIZE - 8.0 + YIELD_SIZE
# Below this tilt, tiles behind each other overlap however close the camera is.
const LOWEST_READABLE_PITCH_DEG := 30.0
const LOCK_COLOR := Color(1.0, 0.82, 0.3)
const INK := Color(0.12, 0.10, 0.09, 0.95)

var _world = null
var _tiles: Array = []
var _canvas: Control = null


func _init() -> void:
	name = "WorldCityTiles"
	layer = 4  # under the unit and city labels (5)
	_canvas = Control.new()
	_canvas.name = "TileCanvas"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_canvas.draw.connect(_draw_tiles)
	add_child(_canvas)


func attach(world) -> void:
	_world = world


# `tiles` are the served rows; [] when no city is being managed.
func set_tiles(tiles: Array) -> void:
	if tiles.is_empty() and _tiles.is_empty():
		return
	_tiles = tiles
	_canvas.queue_redraw()


# The farthest camera distance at which no two neighbouring tiles' icons overlap,
# in the current window and tilt, whatever way the map is turned.
func readable_distance(city_tile: Vector2i) -> float:
	var spacing := INF
	var reach := 0.0
	var center: Vector3 = _world.tile_anchors[city_tile]
	for row in _tiles:
		var offset: Vector3 = _world.tile_anchors[Vector2i(int(row["tile"][0]), int(row["tile"][1]))] - center
		var length := Vector2(offset.x, offset.z).length()
		spacing = minf(spacing, length)
		reach = maxf(reach, length)
	if reach == 0.0:
		return INF
	var camera: Camera3D = _world.camera
	var pitch := deg_to_rad(maxf(camera.pitch_deg, LOWEST_READABLE_PITCH_DEG))
	# Neighbours clear each other sideways or, foreshortened by the tilt, in height;
	# the worst direction needs both combined.
	var pixels := Vector2(CITIZEN_SIZE, ICONS_HEIGHT / sin(pitch)).length()
	var focal := camera.get_viewport().get_visible_rect().size.y * 0.5 / tan(deg_to_rad(camera.fov * 0.5))
	return focal * spacing / pixels - reach * cos(pitch)


func _process(_delta: float) -> void:
	if not _tiles.is_empty():
		_canvas.queue_redraw()


func _draw_tiles() -> void:
	if _world == null or _world.camera == null:
		return
	for row in _tiles:
		var tile := Vector2i(int(row["tile"][0]), int(row["tile"][1]))
		if not _world.tile_anchors.has(tile):
			continue
		var projected: Dictionary = WorldAnchorUiScript.project_anchor(_world.camera, _world.tile_anchors[tile])
		if projected["visible"]:
			_draw_tile(row, projected["screen"])


func _draw_tile(row: Dictionary, at: Vector2) -> void:
	var worked := bool(row["worked"])
	var fade := Color.WHITE if worked else Color(1, 1, 1, 0.75)
	var citizen := Rect2(at - Vector2(CITIZEN_SIZE * 0.5, CITIZEN_SIZE), Vector2.ONE * CITIZEN_SIZE)
	_canvas.draw_texture_rect(WORKED if worked else NOT_WORKED, citizen, false, fade)
	if bool(row["locked"]):
		_draw_lock(citizen.position + Vector2(CITIZEN_SIZE * 0.80, CITIZEN_SIZE * 0.30))
	var icons: Array = []
	for n in int(row["food"]):
		icons.append(FOOD)
	for n in int(row["production"]):
		icons.append(PRODUCTION)
	var x := at.x - icons.size() * YIELD_SIZE * 0.5
	for icon in icons:
		_canvas.draw_texture_rect(icon, Rect2(x, at.y - 8.0, YIELD_SIZE, YIELD_SIZE), false, fade)
		x += YIELD_SIZE


# A padlock: body and shackle.
func _draw_lock(center: Vector2) -> void:
	_canvas.draw_circle(center, 23.0, INK)
	_canvas.draw_arc(center - Vector2(0, 3), 8.0, PI, TAU, 12, LOCK_COLOR, 4.0, true)
	_canvas.draw_rect(Rect2(center + Vector2(-11, -3), Vector2(22, 16)), LOCK_COLOR)
