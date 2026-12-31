# Compact unit and city labels for the 3D world match (presentation-only).
#
# Units: owner colour + HP bar; the selected unit also shows its name, exact
# current/max HP and movement points left, and its strength on a second line.
# Cities: owner colour + name; the viewer's OWN cities also show
# production and progress.
#
# Data, never invented here: rows come from the held snapshot (owner_id,
# current_hp, remaining_movement, name, current_project), maximums and names from the content
# definitions, colours from the same per-player palette as the 2D nameplates.
# The owner colour depends on owner_id only, never on whose turn it is. A unit
# without HP data gets a banner without a bar. Presentation-only extras that are
# not in the snapshot get no label.
#
# Everything is drawn on one mouse-transparent Control and re-projected each
# frame, so labels follow gliding units and any camera move. Clicks go through.
extends CanvasLayer

const UnitNameplateViewScript = preload("res://presentation/unit_nameplate_view.gd")
const UnitDefinitionsScript = preload("res://domain/content/unit_definitions.gd")
const CityProjectDefinitionsScript = preload("res://domain/content/city_project_definitions.gd")
const WorldAnchorUiScript = preload("res://presentation/world/world_anchor_ui.gd")

# Label points above the visual position (world units, hex radius S = 1).
const UNIT_LABEL_HEIGHT := 0.66
const CITY_LABEL_HEIGHT := 0.62
# Sizes in the project's 3200-wide UI space at REFERENCE_DISTANCE and closer.
const REFERENCE_DISTANCE := 8.0
const MIN_SCALE := 0.7
const FONT_SIZE := 28
const SMALL_FONT_SIZE := 24
const BAR_SIZE := Vector2(92.0, 12.0)
const STRIP_WIDTH := 24.0
const PAD := Vector2(10.0, 5.0)
const STACK_GAP := 6.0

const PARCHMENT := Color(0.90, 0.84, 0.74, 0.94)
const PARCHMENT_BORDER := Color(0.42, 0.36, 0.30, 0.92)
const INK := Color(0.12, 0.10, 0.09, 0.95)
const BAR_BACK := Color(0.12, 0.10, 0.08, 0.94)

var _world = null
var _units_view = null
var _cities_view = null
var _snapshot: Dictionary = {}
# The accepted attack's snapshot while its animation plays, else {}.
var _combat_snapshot: Dictionary = {}
var _viewer_id := -1
var _selected_unit_id := -1
var _strength_text := ""  # of the selected unit, from the server's answer
var _canvas: Control = null


func _init() -> void:
	layer = 5  # under the tile marker (10) and the status UI (20)
	_canvas = Control.new()
	_canvas.name = "LabelCanvas"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_labels)
	add_child(_canvas)


func attach(world, units_view, cities_view) -> void:
	_world = world
	_units_view = units_view
	_cities_view = cities_view


# `viewer_id` is the player this client acts as (in one-PC debug the player it
# currently controls); it decides only whose production is shown.
func set_state(snapshot: Dictionary, viewer_id: int, selected_unit_id: int, combat_snapshot = null, strength_text := "") -> void:
	_snapshot = snapshot
	_viewer_id = viewer_id
	_selected_unit_id = selected_unit_id
	_strength_text = strength_text
	_combat_snapshot = combat_snapshot if combat_snapshot is Dictionary else {}


func _process(_delta: float) -> void:
	_canvas.queue_redraw()


# --- content ----------------------------------------------------------------


# One entry per living unit with a visual: {id, tile, color, text, detail, hp,
# max_hp}. text and detail are "" unless selected; hp is -1 when the snapshot
# carries none.
func unit_labels() -> Array:
	var out: Array = []
	for row in _rows("units", _snapshot):
		var id := int(row.get("id", -1))
		if _units_view == null or _units_view.root_for_unit(id) == null:
			continue
		var shown: Dictionary = row
		if not _combat_snapshot.is_empty() and _units_view.combat_impact_shown(id):
			shown = _row_by_id("units", _combat_snapshot, id)
			if shown.is_empty():
				continue  # killed: no label over the falling body
		var type_id := str(row.get("type_id", ""))
		var hp := int(shown["current_hp"]) if shown.get("current_hp") != null else -1
		var max_hp := UnitDefinitionsScript.max_hp_for_type(type_id)
		var text := ""
		if id == _selected_unit_id:
			text = UnitNameplateViewScript.display_name_for_type_id(type_id)
			if hp >= 0 and max_hp > 0:
				text += " %d/%d" % [hp, max_hp]
			if row.has("remaining_movement"):
				text += "  Moves %d/%d" % [int(row["remaining_movement"]), UnitDefinitionsScript.max_movement_for_type(type_id)]
		out.append({
			"id": id, "tile": _tile_of(row), "text": text, "hp": hp,
			"detail": _strength_text if id == _selected_unit_id else "", "max_hp": max_hp,
			"color": UnitNameplateViewScript.owner_nameplate_accent_color(int(row.get("owner_id", -1))),
		})
	return out


# One entry per rendered city: {id, tile, color, name, production}. production is
# "" for every city the viewer does not own.
func city_labels() -> Array:
	var out: Array = []
	for row in _rows("cities", _snapshot):
		var id := int(row.get("id", -1))
		if _cities_view == null or _cities_view.root_for_city(id) == null:
			continue
		var owner_id := int(row.get("owner_id", -1))
		out.append({
			"id": id, "tile": _tile_of(row), "name": str(row.get("name", "")),
			"color": UnitNameplateViewScript.owner_nameplate_accent_color(owner_id),
			"production": production_text(row.get("current_project")) if owner_id == _viewer_id else "",
		})
	return out


static func production_text(project) -> String:
	if typeof(project) != TYPE_DICTIONARY:
		return "No production"
	var project_id := str(project.get("project_id", ""))
	if project_id.is_empty() or project_id == CityProjectDefinitionsScript.PROJECT_ID_NONE:
		return "No production"
	var label := "Production"
	var definition = CityProjectDefinitionsScript.get_definition(project_id)
	if definition != null and not str(definition.get("produces_unit_type", "")).is_empty():
		label = UnitNameplateViewScript.display_name_for_type_id(str(definition["produces_unit_type"]))
	elif definition != null:
		label = str(definition.get("display_name", label))
	return "%s %d/%d" % [label, int(project.get("progress", 0)), int(project.get("cost", 0))]


func _rows(key: String, snap: Dictionary) -> Array:
	var rows = snap.get(key, [])
	return rows.filter(func(r): return r is Dictionary) if rows is Array else []


func _row_by_id(key: String, snap: Dictionary, id: int) -> Dictionary:
	for row in _rows(key, snap):
		if int(row.get("id", -1)) == id:
			return row
	return {}


static func _tile_of(row: Dictionary) -> Vector2i:
	var p = row.get("position", null)
	return Vector2i(int(p[0]), int(p[1])) if p is Array and p.size() == 2 else Vector2i.MAX


# --- drawing ----------------------------------------------------------------


func _draw_labels() -> void:
	if _world == null or _world.camera == null:
		return
	# Highest unit label per tile, so a city's banner stacks above its garrison.
	var top_by_tile := {}
	var units: Array = []
	for u in unit_labels():
		var at := _screen_point(_units_view.visual_position_for_unit(u["id"]) + Vector3.UP * UNIT_LABEL_HEIGHT)
		if at.is_empty():
			continue
		var rect := _unit_rect(u, at)
		units.append([u, rect, at])
		if not _units_view.is_unit_moving(u["id"]):
			top_by_tile[u["tile"]] = minf(float(top_by_tile.get(u["tile"], INF)), rect.position.y)
	for c in city_labels():
		var at := _screen_point(_cities_view.root_for_city(c["id"]).global_position + Vector3.UP * CITY_LABEL_HEIGHT)
		if not at.is_empty():
			at["screen"].y = minf(at["screen"].y, float(top_by_tile.get(c["tile"], INF)) - STACK_GAP * at["scale"])
			_draw_city(c, at)
	units.sort_custom(func(a, b): return a[2]["distance"] > b[2]["distance"])
	for entry in units:
		_draw_unit(entry[0], entry[1], entry[2]["scale"])


# {} behind the camera or outside the view; else {screen, scale, distance}.
func _screen_point(point: Vector3) -> Dictionary:
	var camera: Camera3D = _world.camera
	var projected: Dictionary = WorldAnchorUiScript.project_anchor(camera, point)
	if not projected["visible"] or not _canvas.get_rect().grow(120.0).has_point(projected["screen"]):
		return {}
	var distance := camera.global_position.distance_to(point)
	return {
		"screen": projected["screen"],
		"distance": distance,
		"scale": clampf(REFERENCE_DISTANCE / maxf(distance, 0.01), MIN_SCALE, 1.0),
	}


func _text_width(text: String, size: int) -> float:
	return ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


# Bottom-centred on the projected point.
func _unit_rect(u: Dictionary, at: Dictionary) -> Rect2:
	var k: float = at["scale"]
	var size := Vector2(STRIP_WIDTH + BAR_SIZE.x + 6.0, BAR_SIZE.y + 6.0) * k
	if not str(u["text"]).is_empty():
		var font_size := int(SMALL_FONT_SIZE * k)
		size.x = maxf(size.x, _text_width(u["text"], font_size) + (STRIP_WIDTH + 2.0 * PAD.x) * k)
		size.y += (SMALL_FONT_SIZE + PAD.y) * k
		if not str(u["detail"]).is_empty():
			size.x = maxf(size.x, _text_width(u["detail"], font_size) + (STRIP_WIDTH + 2.0 * PAD.x) * k)
			size.y += (SMALL_FONT_SIZE + PAD.y) * k
	return Rect2(at["screen"] - Vector2(size.x * 0.5, size.y), size)


func _draw_unit(u: Dictionary, rect: Rect2, k: float) -> void:
	_draw_plate(rect, u["color"], k)
	var left := rect.position.x + STRIP_WIDTH * k
	if not str(u["text"]).is_empty():
		_draw_text(u["text"], Vector2(left + PAD.x * k, rect.position.y + 2.0 * k), int(SMALL_FONT_SIZE * k))
		if not str(u["detail"]).is_empty():
			_draw_text(
				u["detail"],
				Vector2(left + PAD.x * k, rect.position.y + (2.0 + SMALL_FONT_SIZE + PAD.y) * k),
				int(SMALL_FONT_SIZE * k)
			)
	if int(u["hp"]) < 0 or int(u["max_hp"]) <= 0:
		return
	var ratio := clampf(float(u["hp"]) / float(u["max_hp"]), 0.0, 1.0)
	var bar := Rect2(
		left + 3.0 * k, rect.end.y - (BAR_SIZE.y + 3.0) * k,
		rect.end.x - left - 6.0 * k, BAR_SIZE.y * k
	)
	_canvas.draw_rect(bar, BAR_BACK)
	var fill := bar.grow(-1.0)
	fill.size.x *= ratio
	_canvas.draw_rect(fill, UnitNameplateViewScript.hp_bar_fill_color(ratio))


func _draw_city(c: Dictionary, at: Dictionary) -> void:
	var k: float = at["scale"]
	var name_size := int(FONT_SIZE * k)
	var small_size := int(SMALL_FONT_SIZE * k)
	var width := _text_width(c["name"], name_size)
	var height := (FONT_SIZE + 2.0 * PAD.y) * k
	if not str(c["production"]).is_empty():
		width = maxf(width, _text_width(c["production"], small_size))
		height += (SMALL_FONT_SIZE + 2.0) * k
	var size := Vector2(width + (STRIP_WIDTH + 2.0 * PAD.x) * k, height)
	var rect := Rect2(at["screen"] - Vector2(size.x * 0.5, size.y), size)
	_draw_plate(rect, c["color"], k)
	var left := rect.position + Vector2((STRIP_WIDTH + PAD.x) * k, PAD.y * k * 0.5)
	_draw_text(c["name"], left, name_size)
	if not str(c["production"]).is_empty():
		_draw_text(c["production"], left + Vector2(0.0, (FONT_SIZE + 3.0) * k), small_size)


func _draw_plate(rect: Rect2, accent: Color, k: float) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = PARCHMENT
	box.border_color = PARCHMENT_BORDER
	box.set_border_width_all(1)
	box.set_corner_radius_all(4)
	_canvas.draw_style_box(box, rect)
	_canvas.draw_rect(Rect2(rect.position + Vector2.ONE, Vector2(STRIP_WIDTH * k, rect.size.y - 2.0)), accent)


func _draw_text(text: String, top_left: Vector2, size: int) -> void:
	var font := ThemeDB.fallback_font
	_canvas.draw_string(
		font, top_left + Vector2(0.0, font.get_ascent(size)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, INK
	)
