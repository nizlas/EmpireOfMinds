# Tech Tree button target for the 3D match: a read-only overview of the tech
# DESIGN. Hosts the existing TechTreePreviewOverlay and adds what the player
# must know: research does not exist on the world path yet. No player state,
# progress, choices, or server calls live here.
#
# While open it owns the input: the overlay stops clicks and drags, and this
# layer keeps every key and leftover wheel step from the camera and the HUD.
extends CanvasLayer

const OverlayScript = preload("res://presentation/tech_tree_preview_overlay.gd")
const ProgressDefinitionsScript = preload("res://domain/content/progress_definitions.gd")

const NOTICE_TEXT := (
	"DESIGN OVERVIEW - research is not connected in this match yet.\n"
	+ "Nothing here can be researched, and the unlocks shown have no effect. "
	+ "Warrior and Settler can be trained from the start.\n"
	+ "The connecting lines are a layout sketch and do not show the decided prerequisites."
)
const DESIGN_ONLY_TEXT := "Planned - no cost decided yet"
const WHEEL_BUTTONS := [
	MOUSE_BUTTON_WHEEL_UP,
	MOUSE_BUTTON_WHEEL_DOWN,
	MOUSE_BUTTON_WHEEL_LEFT,
	MOUSE_BUTTON_WHEEL_RIGHT,
]

var _overlay = null


func _init() -> void:
	layer = 30  # above the match status UI (20)


func is_open() -> bool:
	return _overlay != null and _overlay.visible


func open() -> void:
	if is_open():
		return
	if _overlay == null:
		_build()
	# A focused button under the overlay must not react to Space/Enter.
	get_viewport().gui_release_focus()
	_overlay.open_overlay()


func close() -> void:
	if is_open():
		_overlay.close_overlay()


func _input(event: InputEvent) -> void:
	if not is_open():
		return
	# The overlay handles its own wheel scrolling first; a wheel step at the
	# screen edge outside its scroll area would otherwise zoom the map.
	var button := event as InputEventMouseButton
	if button != null and button.button_index in WHEEL_BUTTONS:
		get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key == null:
		return
	if key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		close()
	get_viewport().set_input_as_handled()


# Built on first open, so a match start does not load the tree's textures.
func _build() -> void:
	_overlay = OverlayScript.new()
	_overlay.name = "TechTreePreviewOverlay"
	add_child(_overlay)
	for tech_id in _overlay.tech_ids():
		if not ProgressDefinitionsScript.has(tech_id):
			_mark_design_only(_overlay.tech_item_for_id(tech_id))
	_overlay.add_child(_build_notice())
	# The overlay's own Close button, made easy to see on the 3D HUD scale.
	var close_button: Button = _overlay.find_child("CloseButton", true, false)
	close_button.offset_left = -180.0
	close_button.offset_bottom = 64.0
	close_button.add_theme_font_size_override("font_size", 30)
	close_button.add_theme_stylebox_override("normal", _box(Color(0.45, 0.16, 0.08, 1.0), 8.0))
	close_button.add_theme_stylebox_override("hover", _box(Color(0.62, 0.24, 0.12, 1.0), 8.0))


func _build_notice() -> Control:
	var panel := PanelContainer.new()
	panel.name = "DesignNotice"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_bottom = -36.0
	panel.add_theme_stylebox_override("panel", _box(Color(0.10, 0.08, 0.06, 0.95), 16.0))
	var label := Label.new()
	label.name = "DesignNoticeLabel"
	label.text = NOTICE_TEXT
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 28)
	label.add_theme_color_override("font_color", Color(0.98, 0.90, 0.68))
	panel.add_child(label)
	return panel


func _mark_design_only(item: Control) -> void:
	var tag := Label.new()
	tag.name = "DesignOnlyTag"
	tag.text = DESIGN_ONLY_TEXT
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tag.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	tag.grow_vertical = Control.GROW_DIRECTION_BEGIN
	tag.add_theme_font_size_override("font_size", 18)
	tag.add_theme_color_override("font_color", Color(1.0, 0.92, 0.75))
	tag.add_theme_stylebox_override("normal", _box(Color(0.45, 0.16, 0.08, 0.95), 6.0))
	item.add_child(tag)


static func _box(color: Color, margin: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(6)
	box.set_content_margin_all(margin)
	return box
