# The tech tree in the 3D match: the existing TechTreePreviewOverlay plus this
# client's OWN research. Every card gets one button that shows the real status and
# reports the choice, and one line that tells working effects from planned ones. Status and legality come from the interaction
# state; this layer builds no action and calls no server.
#
# While open it owns the input: the overlay stops clicks and drags, and this
# layer keeps every key and leftover wheel step from the camera and the HUD.
extends CanvasLayer

signal research_chosen(science_id: String)

const OverlayScript = preload("res://presentation/tech_tree_preview_overlay.gd")
const InteractionStateScript = preload("res://cloud/world_play/world_interaction_state.gd")

const NOTICE_TEXT := (
	"Every tech can be researched once all techs connected to it from the left are discovered.\n"
	+ "First to complete Exoplanet Expedition (far right) wins the match."
)
# What each card's content does in the game today. Everything else on the cards
# is planned: the tech can still be discovered and opens the techs after it.
const WORKING_EFFECTS := {
	"controlled_fire": "In the game: Hearth",
	"pottery_craft": "In the game: Pottery Workshop",
	"seasonal_calendars": "In the game: Storage Hall",
	"glyphic_records": "In the game: Archive Hut",
	"bronze_alloying": "In the game: Bronze-Armed Warrior",
	"exoplanet_expedition": "In the game: wins the match",
}
const PLANNED_TEXT := "Effects planned, not in the game yet"
const STATUS_COLORS := {
	InteractionStateScript.RESEARCH_AVAILABLE: Color(0.14, 0.38, 0.18, 1.0),
	InteractionStateScript.RESEARCH_CURRENT: Color(0.10, 0.28, 0.48, 1.0),
	InteractionStateScript.RESEARCH_DISCOVERED: Color(0.42, 0.32, 0.08, 1.0),
	InteractionStateScript.RESEARCH_LOCKED: Color(0.24, 0.22, 0.20, 0.97),
}
const WAITING_COLOR := Color(0.24, 0.33, 0.25, 1.0)
const WHEEL_BUTTONS := [
	MOUSE_BUTTON_WHEEL_UP,
	MOUSE_BUTTON_WHEEL_DOWN,
	MOUSE_BUTTON_WHEEL_LEFT,
	MOUSE_BUTTON_WHEEL_RIGHT,
]

var _overlay = null
var _status_label: Label = null
var _buttons := {}
var _interaction = null
var _request_busy := false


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
	_show_status()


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
		var item: Control = _overlay.tech_item_for_id(tech_id)
		_add_card_controls(item, tech_id)
	_overlay.add_child(_build_notice())
	# The overlay's own Close button, made easy to see on the 3D HUD scale.
	var close_button: Button = _overlay.find_child("CloseButton", true, false)
	close_button.offset_left = -180.0
	close_button.offset_bottom = 64.0
	close_button.add_theme_font_size_override("font_size", 30)
	close_button.add_theme_stylebox_override("normal", _box(Color(0.45, 0.16, 0.08, 1.0), 8.0))
	close_button.add_theme_stylebox_override("hover", _box(Color(0.62, 0.24, 0.12, 1.0), 8.0))


# Called on every interaction refresh; cheap while closed.
func refresh(interaction, request_busy: bool) -> void:
	_interaction = interaction
	_request_busy = request_busy
	if is_open():
		_show_status()


func _show_status() -> void:
	_status_label.text = "" if _interaction == null else _status_text()
	for tech_id in _buttons:
		var button: Button = _buttons[tech_id]
		if _interaction == null:
			button.text = ""
			button.disabled = true
			continue
		var info: Dictionary = _interaction.research_info(tech_id)
		var amount := "%d/%d" % [info["progress"], info["cost"]]
		button.disabled = _request_busy or _interaction.research_row(tech_id).is_empty()
		# Open for research, but not right now: the opponent's turn or a request.
		var waiting: bool = button.disabled and info["status"] == InteractionStateScript.RESEARCH_AVAILABLE
		button.add_theme_stylebox_override("disabled", _box(WAITING_COLOR if waiting else STATUS_COLORS[info["status"]], 8.0))
		if _interaction.is_finished() and info["status"] != InteractionStateScript.RESEARCH_DISCOVERED:
			button.text = "Not discovered"
			continue
		match info["status"]:
			InteractionStateScript.RESEARCH_DISCOVERED:
				button.text = "Discovered"
			InteractionStateScript.RESEARCH_CURRENT:
				button.text = "Researching " + amount
			InteractionStateScript.RESEARCH_LOCKED:
				button.text = "Requires " + ", ".join(info["missing"])
			_:
				button.text = ("Available " if waiting else "Research ") + amount


# What to do next, in one place: the current research, or the possible choices.
func _status_text() -> String:
	if _interaction.is_finished():
		return _interaction.match_result_text()["reason"]
	var line: String = _interaction.research_status_line()
	if not line.begins_with(InteractionStateScript.CHOOSE_RESEARCH_TEXT):
		return line
	return "%s: %s" % [line, ", ".join(_interaction.available_research_titles())]


func _add_card_controls(item: Control, tech_id: String) -> void:
	var rows := VBoxContainer.new()
	rows.name = "Research"
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override("separation", 0)
	rows.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	rows.grow_vertical = Control.GROW_DIRECTION_BEGIN
	item.add_child(rows)
	var works: bool = WORKING_EFFECTS.has(tech_id)
	var effect := _notice_label("Effect", 18, Color(0.10, 0.30, 0.10) if works else Color(0.42, 0.24, 0.12))
	effect.text = WORKING_EFFECTS.get(tech_id, PLANNED_TEXT)
	effect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	effect.add_theme_stylebox_override("normal", _box(Color(0.93, 0.84, 0.66, 1.0), 2.0))
	rows.add_child(effect)
	var button := Button.new()
	button.name = "ResearchButton"
	button.focus_mode = Control.FOCUS_NONE
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_stylebox_override("normal", _box(STATUS_COLORS[InteractionStateScript.RESEARCH_AVAILABLE], 8.0))
	button.add_theme_stylebox_override("hover", _box(Color(0.20, 0.52, 0.25, 1.0), 8.0))
	button.add_theme_color_override("font_disabled_color", Color(0.92, 0.94, 0.96))
	button.pressed.connect(func() -> void: research_chosen.emit(tech_id))
	rows.add_child(button)
	_buttons[tech_id] = button


func _build_notice() -> Control:
	var panel := PanelContainer.new()
	panel.name = "Notice"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_bottom = -36.0
	panel.add_theme_stylebox_override("panel", _box(Color(0.10, 0.08, 0.06, 0.95), 16.0))
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(rows)
	_status_label = _notice_label("ResearchStatus", 34, Color(1.0, 1.0, 1.0))
	rows.add_child(_status_label)
	var text := _notice_label("NoticeText", 26, Color(0.98, 0.90, 0.68))
	text.text = NOTICE_TEXT
	rows.add_child(text)
	return panel


func _notice_label(label_name: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.name = label_name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


static func _box(color: Color, margin: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(6)
	box.set_content_margin_all(margin)
	return box
