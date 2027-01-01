# Compact unit and city labels for the 3D world match (presentation-only).
#
# Units: owner colour + HP bar; the selected unit also shows its name, exact
# current/max HP and movement points left, and its strength on a second line.
# Two units on a tile share the shown one's banner, which then carries one symbol
# for each (military, civilian; the chosen one framed) and a chain when they are
# linked. The viewer's own symbols are buttons that report `unit_symbol_pressed`.
# Cities: owner colour + name; the viewer's OWN cities also show
# production and progress. Every city shows its HP bar and, while the server has
# told it, its defence.
# The attack target the player points at also shows the strengths of that attack.
#
# Data, never invented here: rows come from the held snapshot (owner_id,
# current_hp, remaining_movement, name, current_project), maximums and names from the content
# definitions, colours from the same per-player palette as the 2D nameplates.
# The owner colour depends on owner_id only, never on whose turn it is. A unit
# without HP data gets a banner without a bar. Presentation-only extras that are
# not in the snapshot get no label.
#
# Everything is drawn on one mouse-transparent Control and re-projected each
# frame, so labels follow gliding units and any camera move. Clicks go through,
# except on the symbols.
extends CanvasLayer

signal unit_symbol_pressed(unit_id: int)

const UnitNameplateViewScript = preload("res://presentation/unit_nameplate_view.gd")
const UnitDefinitionsScript = preload("res://domain/content/unit_definitions.gd")
const UnitUnlockAssetsScript = preload("res://domain/content/unit_unlock_assets.gd")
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
const CITY_MAX_HP := 150  # city_combat_rules.py; also the HP of a city saved without any
const SYMBOL_SIZE := 64.0
const SYMBOL_GAP := 26.0  # room for the chain
const SYMBOL_PIXELS := 128

const PARCHMENT := Color(0.90, 0.84, 0.74, 0.94)
const PARCHMENT_BORDER := Color(0.42, 0.36, 0.30, 0.92)
const INK := Color(0.12, 0.10, 0.09, 0.95)
const SYMBOL_BACK := Color(0.72, 0.65, 0.54, 0.96)
const SYMBOL_SELECTED := Color(1.0, 0.84, 0.25)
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
var _city_defence: Dictionary = {}  # city id -> text, from the server's answer
var _attack_hint: Dictionary = {}  # {unit_id, city_id, text} of the target pointed at
var _canvas: Control = null
var _symbol_buttons: Dictionary = {}  # unit id -> Button
var _symbol_textures: Dictionary = {}  # type id -> Texture2D or null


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
func set_state(snapshot: Dictionary, viewer_id: int, selected_unit_id: int, combat_snapshot = null, strength_text := "", city_defence := {}) -> void:
	_city_defence = city_defence
	_snapshot = snapshot
	_viewer_id = viewer_id
	_selected_unit_id = selected_unit_id
	_strength_text = strength_text
	_combat_snapshot = combat_snapshot if combat_snapshot is Dictionary else {}


func set_attack_hint(hint: Dictionary) -> void:
	_attack_hint = hint


func _process(_delta: float) -> void:
	_place_symbol_buttons()
	_canvas.queue_redraw()


# --- content ----------------------------------------------------------------


# What is only glimpsed at the edge of the mist has no label.
#
# One entry per living unit with a shown visual: {id, tile, color, text, detail, hp,
# max_hp, symbols, linked}. text and detail are "" unless selected or the attack target pointed at; hp is -1 when the snapshot
# carries none. symbols is [] unless another unit stands hidden on the tile; then
# {id, type_id, selected, own} for the military and the civilian one, in that order.
func unit_labels() -> Array:
	var out: Array = []
	var hidden := {}
	for row in _rows("units", _snapshot):
		if _units_view != null:
			hidden[_units_view.hidden_companion(int(row.get("id", -1)))] = true
	for row in _rows("units", _snapshot):
		var id := int(row.get("id", -1))
		if _units_view == null or _units_view.root_for_unit(id) == null or hidden.has(id) or row.get("glimpsed", false):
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
		var targeted := id == int(_attack_hint.get("unit_id", -1))
		if id == _selected_unit_id or targeted:
			text = UnitNameplateViewScript.display_name_for_type_id(type_id)
			if hp >= 0 and max_hp > 0:
				text += " %d/%d" % [hp, max_hp]
			if not targeted and row.has("remaining_movement"):
				text += "  Moves %d/%d" % [int(row["remaining_movement"]), UnitDefinitionsScript.max_movement_for_type(type_id)]
		var companion := _row_by_id("units", _snapshot, _units_view.hidden_companion(id))
		out.append({
			"symbols": _symbols(row, companion),
			"linked": not companion.is_empty() and (row.has("escorted_by") or companion.has("escorted_by")),
			"id": id, "tile": _tile_of(row), "text": text, "hp": hp,
			"detail": str(_attack_hint["text"]) if targeted else (_strength_text if id == _selected_unit_id else ""),
			"max_hp": max_hp,
			"color": UnitNameplateViewScript.owner_nameplate_accent_color(int(row.get("owner_id", -1))),
		})
	return out


func _symbols(shown: Dictionary, companion: Dictionary) -> Array:
	if companion.is_empty():
		return []
	var pair := [shown, companion]
	if UnitDefinitionsScript.takes_civilian_slot(str(shown.get("type_id", ""))):
		pair.reverse()
	return pair.map(func(row): return {
		"id": int(row["id"]), "type_id": str(row.get("type_id", "")),
		"selected": int(row["id"]) == _selected_unit_id,
		"own": int(row.get("owner_id", -1)) == _viewer_id,
	})


# One entry per rendered city: {id, tile, color, name, production, hp, defence, attack}. production
# is "" for every city the viewer does not own, attack unless it is the target pointed at.
func city_labels() -> Array:
	var out: Array = []
	for row in _rows("cities", _snapshot):
		var id := int(row.get("id", -1))
		if _cities_view == null or _cities_view.root_for_city(id) == null or row.get("glimpsed", false):
			continue
		var owner_id := int(row.get("owner_id", -1))
		out.append({
			"id": id, "tile": _tile_of(row), "name": str(row.get("name", "")),
			"color": UnitNameplateViewScript.owner_nameplate_accent_color(owner_id),
			"production": production_text(row.get("current_project")) if owner_id == _viewer_id else "",
			"hp": int(row.get("current_hp", CITY_MAX_HP)),
			"defence": str(_city_defence.get(id, "")),
			"attack": str(_attack_hint["text"]) if id == int(_attack_hint.get("city_id", -1)) else "",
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
	var units := _placed_units()
	for entry in units:
		var u: Dictionary = entry[0]
		if not _units_view.is_unit_moving(u["id"]):
			var top: float = entry[1].position.y
			if not u["symbols"].is_empty():
				top = _symbol_rect(entry[1], 0, entry[2]["scale"]).position.y
			top_by_tile[u["tile"]] = minf(float(top_by_tile.get(u["tile"], INF)), top)
	var aimed_city := []
	for c in city_labels():
		var at := _screen_point(_cities_view.root_for_city(c["id"]).global_position + Vector3.UP * CITY_LABEL_HEIGHT)
		if not at.is_empty():
			at["screen"].y = minf(at["screen"].y, float(top_by_tile.get(c["tile"], INF)) - STACK_GAP * at["scale"])
			if str(c["attack"]).is_empty():
				_draw_city(c, at)
			else:
				aimed_city = [c, at]
	# Far to near, the attack target pointed at last: nothing covers its line.
	var aimed := int(_attack_hint.get("unit_id", -1))
	units.sort_custom(func(a, b):
		if (a[0]["id"] == aimed) != (b[0]["id"] == aimed):
			return b[0]["id"] == aimed
		return a[2]["distance"] > b[2]["distance"])
	for entry in units:
		_draw_unit(entry[0], entry[1], entry[2]["scale"])
	if not aimed_city.is_empty():
		_draw_city(aimed_city[0], aimed_city[1])


# [label, banner rect, screen point] of every unit label in view.
func _placed_units() -> Array:
	var out: Array = []
	for u in unit_labels():
		var at := _screen_point(_units_view.visual_position_for_unit(u["id"]) + Vector3.UP * UNIT_LABEL_HEIGHT)
		if not at.is_empty():
			out.append([u, _unit_rect(u, at), at])
	return out


# Symbol 0 or 1 of a shared tile, above the banner.
static func _symbol_rect(banner: Rect2, index: int, k: float) -> Rect2:
	var size := SYMBOL_SIZE * k
	var left := banner.get_center().x - size - SYMBOL_GAP * k * 0.5
	return Rect2(left + index * (size + SYMBOL_GAP * k), banner.position.y - size - 4.0 * k, size, size)


# The viewer's own symbols are clickable; the drawing itself is on the canvas.
func _place_symbol_buttons() -> void:
	if _world == null or _world.camera == null:
		return
	var used := {}
	for entry in _placed_units():
		var symbols: Array = entry[0]["symbols"]
		for i in symbols.size():
			if not symbols[i]["own"]:
				continue
			var button := _symbol_button(symbols[i]["id"])
			var rect := _symbol_rect(entry[1], i, entry[2]["scale"])
			button.position = rect.position
			button.size = rect.size
			button.tooltip_text = "Select %s" % UnitNameplateViewScript.display_name_for_type_id(symbols[i]["type_id"])
			used[symbols[i]["id"]] = true
	for id in _symbol_buttons:
		_symbol_buttons[id].visible = used.has(id)


func _symbol_button(unit_id: int) -> Button:
	if not _symbol_buttons.has(unit_id):
		var button := Button.new()
		button.name = "UnitSymbol%d" % unit_id
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state in ["normal", "hover", "pressed", "disabled", "focus"]:
			button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		button.pressed.connect(func() -> void: unit_symbol_pressed.emit(unit_id))
		_canvas.add_child(button)
		_symbol_buttons[unit_id] = button
	return _symbol_buttons[unit_id]


# Head and shoulders of the existing map marker, small enough to draw smoothly.
func _symbol_texture(type_id: String) -> Texture2D:
	if not _symbol_textures.has(type_id):
		var path: String = UnitUnlockAssetsScript.marker_path_for_unlock_id(
			UnitDefinitionsScript.resolve_unit_id_for_gameplay_type(type_id)
		)
		var source: Texture2D = load(path) if ResourceLoader.exists(path) else null
		if source != null:
			var image := source.get_image()
			var used := image.get_used_rect()
			var side := mini(used.size.x, used.size.y)
			image = image.get_region(Rect2i(used.position, Vector2i(side, side)))
			image.resize(SYMBOL_PIXELS, SYMBOL_PIXELS, Image.INTERPOLATE_LANCZOS)
			image.generate_mipmaps()
			source = ImageTexture.create_from_image(image)
		_symbol_textures[type_id] = source
	return _symbol_textures[type_id]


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


func _draw_symbols(u: Dictionary, banner: Rect2, k: float) -> void:
	for i in u["symbols"].size():
		var symbol: Dictionary = u["symbols"][i]
		var rect := _symbol_rect(banner, i, k)
		var box := StyleBoxFlat.new()
		box.bg_color = SYMBOL_BACK
		box.border_color = SYMBOL_SELECTED if symbol["selected"] else u["color"]
		box.set_border_width_all(maxi(2, int((6.0 if symbol["selected"] else 3.0) * k)))
		box.set_corner_radius_all(int(12.0 * k))
		_canvas.draw_style_box(box, rect)
		var texture := _symbol_texture(symbol["type_id"])
		if texture != null:
			_canvas.draw_texture_rect(texture, rect.grow(-6.0 * k), false)
		else:
			_draw_text(symbol["type_id"].left(1).to_upper(), rect.position + Vector2(20.0, 14.0) * k, int(FONT_SIZE * k))
	if u["linked"]:
		var middle := _symbol_rect(banner, 0, k).get_center() + Vector2((SYMBOL_SIZE + SYMBOL_GAP) * 0.5 * k, 0.0)
		for pass_width in [[9.0, INK], [5.0, SYMBOL_SELECTED]]:
			for side in [-1.0, 0.0, 1.0]:
				_canvas.draw_arc(middle + Vector2(side * 12.0 * k, 0.0), 9.0 * k, 0.0, TAU, 20, pass_width[1], pass_width[0] * k * 0.6, true)


func _draw_unit(u: Dictionary, rect: Rect2, k: float) -> void:
	_draw_symbols(u, rect, k)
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
	_draw_hp_bar(bar, ratio)


func _draw_hp_bar(bar: Rect2, ratio: float) -> void:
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
	var lines: Array[String] = ["HP %d/%d" % [c["hp"], CITY_MAX_HP]]
	if not str(c["defence"]).is_empty():
		lines[0] += "  " + c["defence"]
	if not str(c["production"]).is_empty():
		lines.append(c["production"])
	if not str(c["attack"]).is_empty():
		lines.append(c["attack"])
	for line in lines:
		width = maxf(width, _text_width(line, small_size))
	height += (lines.size() * (SMALL_FONT_SIZE + 4.0) + BAR_SIZE.y + 6.0) * k
	var size := Vector2(width + (STRIP_WIDTH + 2.0 * PAD.x) * k, height)
	var rect := Rect2(at["screen"] - Vector2(size.x * 0.5, size.y), size)
	_draw_plate(rect, c["color"], k)
	var left := rect.position + Vector2((STRIP_WIDTH + PAD.x) * k, PAD.y * k * 0.5)
	_draw_text(c["name"], left, name_size)
	for i in lines.size():
		_draw_text(lines[i], left + Vector2(0.0, (FONT_SIZE + 3.0 + i * (SMALL_FONT_SIZE + 4.0)) * k), small_size)
	var bar_left := rect.position.x + (STRIP_WIDTH + 3.0) * k
	_draw_hp_bar(
		Rect2(bar_left, rect.end.y - (BAR_SIZE.y + 3.0) * k, rect.end.x - bar_left - 3.0 * k, BAR_SIZE.y * k),
		clampf(float(c["hp"]) / CITY_MAX_HP, 0.0, 1.0)
	)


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
