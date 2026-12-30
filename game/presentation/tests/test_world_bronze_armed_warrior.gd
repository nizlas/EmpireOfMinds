# Headless: godot --headless --fixed-fps 60 --path game -s res://presentation/tests/test_world_bronze_armed_warrior.gd
#
# The produced Bronze-Armed Warrior in the game's unit view, without the Basic
# Warrior dev override: its own model, one club that follows the hand, walking,
# attacking and returning to idle; a Warrior beside it keeps its ordinary model.
extends SceneTree

const WorldUnitsViewScript = preload("res://presentation/world/world_units_view.gd")
const Figure = preload("res://presentation/world/basic_warrior_visual.gd")

var _total := 0
var _fails := 0


func _init() -> void:
	_run.call_deferred()


func _check(cond: bool, what: String) -> void:
	_total += 1
	if not cond:
		_fails += 1
		print("FAIL: " + what)


func _unit(id: int, owner: int, q: int, type_id: String) -> Dictionary:
	return {"id": id, "owner_id": owner, "position": [q, 0], "type_id": type_id, "current_hp": 100, "has_attacked": false}


func _run() -> void:
	OS.set_environment(Figure.ENV_FLAG, "")
	var view = WorldUnitsViewScript.new()
	root.add_child(view)
	view.set_tile_anchors({Vector2i(0, 0): Vector3.ZERO, Vector2i(1, 0): Vector3(2, 0, 0), Vector2i(2, 0): Vector3(4, 0, 0)})
	view.apply_snapshot_units([_unit(1, 0, 0, "bronze_armed_warrior"), _unit(2, 1, 2, "warrior")])
	await process_frame
	var info: Dictionary = view.basic_warrior_info(1)
	_check(str(info.get("rig", "")).ends_with("bronze_armed_warrior_3d.glb"), "uses its own model")
	_check(view.basic_warrior_info(2).is_empty(), "the Warrior keeps its ordinary model")
	var grip: Dictionary = info.get("grip", {})
	_check(bool(grip.get("ok")) and bool(grip.get("fingerless")) and not bool(grip.get("certified")), "labelled fingerless MVP grip: %s" % [grip])
	var unit_root: Node3D = view.root_for_unit(1)
	_check(unit_root.find_children("WoodenClub", "", true, false).size() == 1, "exactly one weapon")
	var player: AnimationPlayer = view.animation_player_for_unit(1)
	_check(player.current_animation == "Idle_3", "starts in idle: %s" % player.current_animation)
	var model_root: Node3D = unit_root.get_node("ModelRoot")
	var skeleton: Skeleton3D = model_root.find_children("*", "Skeleton3D", true, false)[0]
	var hips := skeleton.get_bone_global_rest(skeleton.find_bone("LeftUpperLeg")).origin - skeleton.get_bone_global_rest(skeleton.find_bone("RightUpperLeg")).origin
	var forward := (model_root.global_basis.inverse() * skeleton.global_basis * hips.cross(Vector3.UP)).normalized()
	_check(forward.dot(Vector3.FORWARD) > 0.99, "faces the game's forward: %s" % forward)

	var units := [_unit(1, 0, 1, "bronze_armed_warrior"), _unit(2, 1, 2, "warrior")]
	view.apply_snapshot_units(units)
	var clips := {}
	var hand_to_club: Array[float] = []
	var socket: Node3D = unit_root.get_node(Figure.SOCKET_NAME)
	var hand := skeleton.find_bone("RightHand")
	for i in 600:
		await process_frame
		clips[player.current_animation] = true
		if not view.is_unit_moving(1):
			break
	_check(clips.has("Walking") and not view.is_unit_moving(1), "walks and arrives: %s" % [clips.keys()])
	_check(view.visual_position_for_unit(1).distance_to(Vector3(2, 0, 0)) < 0.01, "arrives at its tile")

	clips.clear()
	_check(view.present_combat({
		"attacker_id": 1, "defender_id": 2, "attacker_killed": false, "defender_killed": false,
		"retaliated": true, "attacker_hp_after": 80, "defender_hp_after": 55,
	}, {"units": units}), "combat starts")
	var lowest := INF
	var highest := -INF
	for i in 1800:
		await process_frame
		clips[player.current_animation] = true
		var head := Figure.club_head_world(unit_root)
		lowest = minf(lowest, head.y)
		highest = maxf(highest, head.y)
		hand_to_club.append(socket.global_position.distance_to(skeleton.to_global(skeleton.get_bone_global_pose(hand).origin)))
		if not view.combat_active():
			break
	_check(clips.has("Left_Slash") and clips.has("Hit_Reaction_1") and not view.combat_active(), "attacks, is hit and finishes: %s" % [clips.keys()])
	_check(is_finite(highest) and highest - lowest > 0.2, "the club head swings: %.2f" % (highest - lowest))
	_check(hand_to_club.max() < 0.12, "the club stays at the hand: %.3f" % hand_to_club.max())
	for i in 40:
		await process_frame
	_check(player.current_animation == "Idle_3", "returns to idle: %s" % player.current_animation)
	print("test_world_bronze_armed_warrior: %s (%d checks)" % ["OK" if _fails == 0 else "FAILED", _total])
	quit(1 if _fails > 0 else 0)
