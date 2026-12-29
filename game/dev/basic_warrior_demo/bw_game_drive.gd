# Basic Warrior v2 in the REAL game client (verification driver, dev only).
# Version basic-warrior-game-drive-v1.
#
# Loads the game's main scene (cloud front door -> world play) in a window
# against a local server, then plays a short scripted sequence by calling the
# terrain's own click entry point (TerrainWorld.pick_at_screen_position) at
# the screen position of a tile and the End Turn button handler, exactly the
# path a mouse click takes. It clicks only rows the game itself serves as
# legal (destination / attack markers) and logs every step. Frames of the
# live viewport are saved while each action plays.
#
# Server: EOM_DEBUG_BASIC_WARRIOR_LINEUP=1 (units 5-9 = figures A-E).
# Client env: EOM_CLOUD_CLIENT=1 EOM_CLOUD_MATCH_KIND=world_map
#   EOM_CLOUD_BASE_URL=http://127.0.0.1:8000 EOM_CLOUD_ONE_PC_DEBUG=1
#   EOM_BASIC_WARRIOR_MODELS=1
#   godot --path game -s res://dev/basic_warrior_demo/bw_game_drive.gd -- --out=<abs dir>
extends SceneTree

const MAIN_SCENE := "res://cloud/cloud_front_door.tscn"
const FRAME_EVERY := 6  # one saved frame per 0.1 s at 60 fps

var _out := ""
var _play = null
var _step := 0
var _log: Array = []
var _close := 0.0  # --close=<distance>: frame each action at this distance


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.get_slice("=", 1)
		elif a.begins_with("--close="):
			_close = float(a.get_slice("=", 1))
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	change_scene_to_packed(load(MAIN_SCENE) as PackedScene)
	var waited := 0
	while _play == null and waited < 60 * 120:
		await process_frame
		waited += 1
		_play = _find_play(root)
	if _play == null:
		_note("FAIL: world play never appeared")
		_finish(1)
		return
	while (_play.get("interaction") == null or _play.get("units_view") == null) and waited < 60 * 180:
		await process_frame
		waited += 1
	await _settle(120)
	_frame_camera(Vector2i(3, 1))
	var view = _play.get("units_view")
	for id in [5, 6, 7, 8, 9]:
		_note("unit %d -> %s" % [id, str(view.basic_warrior_info(id).get("letter", "?"))])
	await _shoot("00_lineup_idle", 90)
	# Player 0: E (9) walks uphill (2,2)->(3,2), then attacks D (8) uphill.
	await _act("01_E_walk_uphill", 9, Vector2i(3, 2), false)
	await _act("02_E_attacks_D_uphill", 9, Vector2i(4, 1), true)
	# C (7) attacks B (6) on flat ground, then A (5) attacks B again (repeat).
	await _act("03_C_attacks_B_flat", 7, Vector2i(3, 0), true)
	await _act("04_A_attacks_B_repeat", 5, Vector2i(3, 0), true)
	await _end_turn("05_end_turn_p0")
	# Player 1: B (6) attacks C (7); D (8) walks down to (4,2) then back.
	await _act("06_B_attacks_C", 6, Vector2i(3, 1), true)
	await _act("07_D_walk", 8, Vector2i(4, 2), false)
	await _end_turn("08_end_turn_p1")
	# Player 0: attack -> walk: A walks away after last turn's attack, then
	# walk -> attack: C walks (3,1)->(2,1)? occupied, so E steps down and back.
	await _act("09_A_walk_after_attack", 5, Vector2i(1, 0), false)
	await _act("10_E_walk_down", 9, Vector2i(2, 2), false)
	await _act("11_C_attacks_B_again", 7, Vector2i(3, 0), true)
	await _end_turn("12_end_turn_p0")
	# Player 1: D walks back up next to E's old tile and attacks C if served.
	await _act("13_D_walk_back", 8, Vector2i(4, 1), false)
	await _act("14_B_attacks_C_again", 6, Vector2i(3, 1), true)
	await _shoot("15_final_idle", 90)
	_finish(0)


func _find_play(n: Node):
	if n.has_method("_on_end_turn_pressed") and n.has_method("_on_terrain_picked"):
		return n
	for c in n.get_children():
		var f = _find_play(c)
		if f != null:
			return f
	return null


func _world():
	return _play.get("world")


func _frame_camera(tile: Vector2i, distance := 4.2, toward := Vector2i(-999, -999)) -> void:
	var w = _world()
	var cam = w.camera
	cam.target = w.tile_anchors.get(tile, cam.target)
	if w.tile_anchors.has(toward):
		cam.target = (cam.target + w.tile_anchors[toward]) * 0.5
	cam.yaw_deg = 41.5
	cam.pitch_deg = 48.0 if distance > 3.0 else 30.0
	cam.distance = distance
	cam._apply_clamps()
	cam._apply_transform()


func _busy() -> bool:
	var it = _play.get("interaction")
	return bool(_play.get("_request_busy")) or it.arrival_gate_active() or bool(it.combat_gate_active)


func _settle(max_frames: int) -> void:
	var n := 0
	while _busy() and n < max_frames:
		await process_frame
		n += 1
	for i in 20:
		await process_frame


func _click_tile(tile: Vector2i) -> void:
	var w = _world()
	var anchor: Vector3 = w.tile_anchors[tile]
	var pos: Vector2 = w.camera.unproject_position(anchor)
	var pick: Dictionary = w.pick_at_screen_position(pos)
	var it = _play.get("interaction")
	_note("  click %s at %s -> %s %s | my turn %s" % [str(tile), str(pos), str(pick.get("kind", "")), str(pick.get("tile", "")), str(it.is_my_turn())])


func _act(name: String, unit_id: int, target: Vector2i, attack: bool) -> void:
	var it = _play.get("interaction")
	var view = _play.get("units_view")
	await _settle(600)
	var from_tile := _unit_tile(unit_id)
	if from_tile == Vector2i(-999, -999):
		_note("%s: SKIP unit %d not on the map" % [name, unit_id])
		return
	_click_tile(from_tile)
	await _settle(600)
	var row: Dictionary = it.attack_row_for_tile(target) if attack else it.move_row_for_tile(target)
	if row.is_empty():
		_note("%s: SKIP no served %s row for unit %d to %s (selected %d)" % [name, "attack" if attack else "move", unit_id, str(target), int(it.selected_unit_id)])
		return
	if _close > 0.0:
		_frame_camera(from_tile, _close, target)
		await process_frame
	_note("%s: unit %d (%s) %s %s -> %s" % [name, unit_id, str(view.basic_warrior_info(unit_id).get("letter", "?")), "attacks" if attack else "moves", str(from_tile), str(target)])
	_click_tile(target)
	await _record(name, 6.0)


func _end_turn(name: String) -> void:
	await _settle(600)
	_play._on_end_turn_pressed()
	_note("%s: end turn" % name)
	await _settle(600)


func _unit_tile(unit_id: int) -> Vector2i:
	var snap = _play.get("snapshot")
	for u in snap.get("units", []):
		if int(u["id"]) == unit_id:
			return Vector2i(int(u["position"][0]), int(u["position"][1]))
	return Vector2i(-999, -999)


func _record(name: String, seconds: float) -> void:
	var frames := int(seconds * 60.0)
	var i := 0
	var saved := 0
	while i < frames:
		await process_frame
		if i % FRAME_EVERY == 0:
			_save("%s/%s_%03d.png" % [_out, name, saved])
			saved += 1
		i += 1
		if i > 120 and not _busy() and i % 60 == 0 and i > 240:
			break
	_note("%s: %d frames" % [name, saved])


func _shoot(name: String, frames: int) -> void:
	for i in frames:
		await process_frame
	await RenderingServer.frame_post_draw
	_save("%s/%s.png" % [_out, name])


func _save(path: String) -> void:
	var img := root.get_viewport().get_texture().get_image()
	if img != null:
		img.save_png(path)


func _note(s: String) -> void:
	_log.append(s)
	print("bw_game_drive: " + s)


func _finish(code: int) -> void:
	var f := FileAccess.open(_out + "/drive_log.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_log))
		f.close()
	quit(code)
