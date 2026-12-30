# The selected city's tiles in the 3D match: what each gives, who works it, and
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


# `tiles` are the served rows; [] when no own city is selected.
func set_tiles(tiles: Array) -> void:
	if tiles.is_empty() and _tiles.is_empty():
		return
	_tiles = tiles
	_canvas.queue_redraw()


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
