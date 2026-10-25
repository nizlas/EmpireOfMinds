# Headless, frame-driven (fixed 60 fps):
#   godot --headless --fixed-fps 60 --path game -s res://presentation/tests/test_basic_warrior_game_path.gd [-- --trace=<abs json>] [--baseline]
# Diagnostics (not pass/fail runs): --baseline gives the grounders no surface
# sampler (clips with the game's own timing and blends only); --game-models runs
# the same lifecycle on the game's own warrior models (override off), separating
# existing game-path behaviour from what the figures add.
#
# Basic Warrior v2 (Smart Topology) MVP figures through the game's real unit path
# (WorldUnitsView with env EOM_BASIC_WARRIOR_MODELS=1, package v2): all five
# figures A-E (units 0-4, unit id % 5) as warrior / generated_warrior units,
# each loaded from res://artifacts/basic_warrior_v2/rigs/ and checked at ~6000
# triangles, driven by the view's own
# snapshot, locomotion and present_combat lifecycle (no demo clock):
#   idle -> walk -> idle for all five, idle -> attack -> idle with every figure
#   attacking (B defends and retaliates), repeated attacks, walk -> attack (melee approach),
#   attack -> walk, an attack interrupted mid-swing and followed by a walk,
#   on flat and on sloped ground.
# Every frame the FINAL pose is read inside the modification stage (a probe
# modifier after the MVP grip) and checked for: the club rigid in the hand, no
# recurring knee lift during attacks, no foot anchor that lingers while walking,
# bounded knee speed, finite poses. Other types (settler) keep their own model,
# and generated_warrior equipment is not added to an overridden unit.
extends SceneTree

const WorldUnitsViewScript = preload("res://presentation/world/world_units_view.gd")
const BasicWarrior = preload("res://presentation/world/basic_warrior_visual.gd")
const GeneratedWarriorEquipment = preload("res://presentation/world/generated_warrior_equipment.gd")

const DT := 1.0 / 60.0
# Knee-lift signature removed in demo v2.3: a foot raised above its idle height
# while its knee bends (the grounder lifting the front leg). Stance steps lift
# a foot on purpose by at most STEP_HEIGHT of the leg and are excluded.
const LIFT_MAX_OF_LEG := 0.08
const LIFT_KNEE_DEG := 105.0
# Knee speed (final pose, deg/s). In a running attack (after the crossfade out
# of Walking) the clip alone reaches ~210 and the accepted demo 216-454; the
# bound leaves room for the stance steps. Everywhere else (walking, arrival
# settle, crossfades, cancel) the bound is the game's own warrior models in this
# same lifecycle (--game-models: up to 2276), i.e. not worse than the existing path.
const KNEE_SPEED_ATTACK_MAX_DEG := 650.0
const KNEE_SPEED_OTHER_MAX_DEG := 2400.0
const GRIP_DRIFT_MAX := 1e-3  # of the club length
const LINGER_WEIGHT_MAX := 0.05  # plant weight 0.5 s into a walk
const WALK_BLEND_FRAMES := 17  # the view's 0.28 s clip crossfade

var _total := 0
var _fails := 0
var _rows: Array = []
var _phase := ""
var _frame := 0
var _view = null
var _sampler = null
var _baseline := false
var _game_models := false


class FlatSampler:
	extends RefCounted
	func sample(_x: float, _z: float, _y: float) -> Dictionary:
		return {"ok": true, "height": 0.0, "normal": Vector3.UP}


class SlopeSampler:
	extends RefCounted
	func sample(x: float, _z: float, _y: float) -> Dictionary:
		return {"ok": true, "height": 0.25 * x, "normal": Vector3(-0.25, 1.0, 0.0).normalized()}


class Probe:
	extends SkeletonModifier3D
	var test
	var unit_id := -1
	func _process_modification() -> void:
		test._sample(unit_id, get_skeleton())


func _check(cond: bool, what: String) -> void:
	_total += 1
	if not cond:
		_fails += 1
		print("FAIL: " + what)


func _init() -> void:
	_run.call_deferred()


func _anchors(slope: bool) -> Dictionary:
	var out := {}
	for q in range(0, 5):
		for r in range(0, 3):
			var x := 2.0 * q + 1.0 * r
			var z := 1.732 * r
			out[Vector2i(q, r)] = Vector3(x, 0.25 * x if slope else 0.0, z)
	return out


func _unit(id: int, owner: int, pos: Vector2i, type_id: String) -> Dictionary:
	return {"id": id, "owner_id": owner, "position": [pos.x, pos.y], "type_id": type_id, "current_hp": 100, "has_attacked": false}


func _event(att: int, def: int) -> Dictionary:
	return {
		"attacker_id": att, "defender_id": def, "attacker_killed": false, "defender_killed": false,
		"retaliated": true, "attacker_hp_after": 90, "defender_hp_after": 80,
	}


var _positions := {}
var _types := {}
var _owners := {}


func _snapshot() -> Array:
	var out: Array = []
	for id in _positions:
		out.append(_unit(id, _owners[id], _positions[id], _types[id]))
	return out


func _run() -> void:
	var trace_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--trace="):
			trace_path = a.get_slice("=", 1)
		elif a == "--baseline":
			_baseline = true
		elif a == "--game-models":
			_game_models = true
	OS.set_environment(BasicWarrior.ENV_FLAG, "0" if _game_models else "1")
	if not _game_models:
		await _out_of_tree_snapshot()
	for slope in [false, true]:
		await _scenario(slope)
	if not trace_path.is_empty():
		var fa := FileAccess.open(trace_path, FileAccess.WRITE)
		fa.store_string(JSON.stringify(_rows))
		fa.close()
		print("test_basic_warrior_game_path: trace %d rows -> %s" % [_rows.size(), trace_path])
	print("test_basic_warrior_game_path: %d checks, %s" % [_total, "OK" if _fails == 0 else "FAIL (%d)" % _fails])
	quit(0 if _fails == 0 else 1)


func _scenario(slope: bool) -> void:
	var tag := "slope" if slope else "flat"
	_view = WorldUnitsViewScript.new()
	root.add_child(_view)
	_sampler = SlopeSampler.new() if slope else FlatSampler.new()
	_view.set_surface_sampler(_sampler)
	_view.set_tile_anchors(_anchors(slope))
	# Rigs cycle by unit id: 0 A, 1 B, 2 C, 3 D, 4 E. Unit 5 is a settler.
	_positions = {0: Vector2i(1, 0), 1: Vector2i(2, 0), 2: Vector2i(1, 1), 3: Vector2i(3, 0), 4: Vector2i(2, 1), 5: Vector2i(0, 2)}
	_types = {0: "warrior", 1: "generated_warrior", 2: "generated_warrior", 3: "generated_warrior", 4: "generated_warrior", 5: "settler"}
	_owners = {0: 0, 1: 1, 2: 0, 3: 0, 4: 0, 5: 0}
	_view.apply_snapshot_units(_snapshot())
	GeneratedWarriorEquipment.sync_units_view(_view)

	var rigs := {}
	for id in 5:
		if _game_models:
			_add_probe(id)
			continue
		var info: Dictionary = _view.basic_warrior_info(id)
		var grip: Dictionary = info.get("grip", {})
		_check(not info.is_empty(), "%s: unit %d rendered as a Basic Warrior figure" % [tag, id])
		_check(bool(grip.get("ok", false)) and bool(grip.get("mvp", false)) and not bool(grip.get("certified", true)),
			"%s: unit %d MVP grip bound, labelled MVP, not certified (%s)" % [tag, id, str(grip.get("reason", ""))])
		rigs[str(info.get("rig", ""))] = true
		_check(str(info.get("rig", "")).contains("basic_warrior_v2/rigs/"), "%s: unit %d uses a v2 rig (%s)" % [tag, id, info.get("rig", "")])
		_check(str(info.get("letter", "")) == "ABCDE"[id], "%s: unit %d is figure %s (%s)" % [tag, id, "ABCDE"[id], info.get("letter", "")])
		var tri := _triangles(_view.root_for_unit(id))
		_check(absf(tri - 6000) <= 1500, "%s: unit %d loaded body ~6000 triangles (%d)" % [tag, id, tri])
		var root_node: Node3D = _view.root_for_unit(id)
		_check(GeneratedWarriorEquipment.find_controller(root_node) == null, "%s: unit %d has no generated_warrior equipment" % [tag, id])
		_check(_view.grounder_for_unit(id) != null and bool(_view.grounder_for_unit(id).stance_steps_enabled),
			"%s: unit %d leg grounder bound with stance steps" % [tag, id])
		_check(_view.animation_player_for_unit(id).current_animation == "Idle_3", "%s: unit %d idles on Idle_3" % [tag, id])
		if _baseline:
			_view.grounder_for_unit(id).set("_sampler", null)
		_add_probe(id)
	if not _game_models:
		_check(rigs.size() == 5, "%s: five distinct v2 rigs across units 0-4 (%d)" % [tag, rigs.size()])
		_check(_view.basic_warrior_info(5).is_empty(), "%s: settler keeps its own model" % tag)

	_phase = tag + ":idle"
	await _frames(60)
	# idle -> walk -> idle, every figure (out one tile and back).
	var away := {0: Vector2i(0, 0), 1: Vector2i(4, 1), 2: Vector2i(0, 1), 3: Vector2i(4, 0), 4: Vector2i(2, 2)}
	for id in 5:
		var home: Vector2i = _positions[id]
		for target in [away[id], home]:
			_phase = "%s:walk_%d" % [tag, id]
			_positions[id] = target
			_view.apply_snapshot_units(_snapshot())
			await _until(func(): return not _view.is_unit_moving(id), 600)
			_phase = "%s:idle_after_walk_%d" % [tag, id]
			await _frames(40)
	# idle -> attack -> idle with every figure attacking B (B defends, retaliates).
	for pair in [[0, 1], [2, 1], [3, 1], [4, 1]]:
		_phase = "%s:attack_%d_%d" % [tag, pair[0], pair[1]]
		await _combat(pair[0], pair[1], tag)
		_phase = tag + ":idle_after"
		await _frames(60)
	# attack -> walk at once (attacker leaves as soon as the sequence ends).
	_phase = tag + ":attack_then_walk"
	await _combat(0, 1, tag)
	_phase = tag + ":walk_after_attack"
	_positions[0] = Vector2i(0, 0)
	_view.apply_snapshot_units(_snapshot())
	await _until(func(): return not _view.is_unit_moving(0), 600)
	await _frames(45)
	# walk -> attack: back next to the defender, attack the moment it arrives.
	_phase = tag + ":walk_to_attack"
	_positions[0] = Vector2i(1, 0)
	_view.apply_snapshot_units(_snapshot())
	await _until(func(): return not _view.is_unit_moving(0), 600)
	_phase = tag + ":attack_after_walk"
	await _combat(0, 1, tag)
	# Interrupted mid-swing, then walk away straight from the cancel.
	_phase = tag + ":interrupted"
	_check(_view.present_combat(_event(2, 1), {"units": _snapshot()}), "%s: interrupted sequence starts" % tag)
	await _until(func(): return _view.combat_stage() == "exchange", 600)
	await _frames(25)
	_view.cancel_combat_presentation()
	_phase = tag + ":walk_after_cancel"
	_positions[2] = Vector2i(0, 1)
	_view.apply_snapshot_units(_snapshot())
	await _until(func(): return not _view.is_unit_moving(2), 600)
	_phase = tag + ":idle_end"
	await _frames(90)
	_analyse(tag)
	_view.queue_free()
	await process_frame


# The production scene can apply its first snapshot before the view is in the
# tree: the figure is marked at once (so equipment sync skips it) and finishes
# its sole plane and grip when it enters the tree.
func _out_of_tree_snapshot() -> void:
	var view = WorldUnitsViewScript.new()
	view.set_surface_sampler(FlatSampler.new())
	view.set_tile_anchors(_anchors(false))
	view.apply_snapshot_units([_unit(0, 0, Vector2i(1, 0), "warrior")])
	_check(not view.basic_warrior_info(0).is_empty(), "out of tree: unit marked as a Basic Warrior figure")
	_check((view.basic_warrior_info(0)["grip"] as Dictionary).is_empty(), "out of tree: grip waits for the tree")
	root.add_child(view)
	var grip: Dictionary = view.basic_warrior_info(0)["grip"]
	_check(bool(grip.get("ok", false)) and bool(grip.get("mvp", false)), "out of tree: grip bound on entering the tree")
	_check(view.animation_player_for_unit(0).current_animation == "Idle_3", "out of tree: idles on Idle_3")
	view.queue_free()
	await process_frame


func _triangles(unit_root: Node) -> int:
	var n := 0
	for node in unit_root.find_children("*", "MeshInstance3D", true, false):
		if not node.get_parent() is Skeleton3D:
			continue  # the body is skinned; the club and labels are not
		var mesh: Mesh = (node as MeshInstance3D).mesh
		for si in mesh.get_surface_count():
			n += (mesh.surface_get_arrays(si)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return n


func _add_probe(id: int) -> void:
	var probe := Probe.new()
	probe.test = self
	probe.unit_id = id
	_skeleton(id).add_child(probe)


func _combat(att: int, def: int, tag: String) -> void:
	_check(_view.present_combat(_event(att, def), {"units": _snapshot()}), "%s: combat %d->%d starts" % [tag, att, def])
	await _until(func(): return not _view.combat_active(), 1200)
	_check(not _view.combat_active(), "%s: combat %d->%d finished" % [tag, att, def])
	_view.apply_snapshot_units(_snapshot())


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _until(pred: Callable, max_frames: int) -> void:
	var n := 0
	while not bool(pred.call()) and n < max_frames:
		await process_frame
		n += 1


func _skeleton(id: int) -> Skeleton3D:
	return (_view.root_for_unit(id) as Node3D).find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


# --- per-frame final pose ------------------------------------------------------

func _sample(id: int, sk: Skeleton3D) -> void:
	var g := func(n: String) -> Transform3D:
		var i := sk.find_bone(n)
		if i < 0:  # game rigs (Mixamo names)
			i = sk.find_bone({"LeftUpperLeg": "LeftUpLeg", "RightUpperLeg": "RightUpLeg", "LeftLowerLeg": "LeftLeg", "RightLowerLeg": "RightLeg"}.get(n, n))
		return sk.global_transform * sk.get_bone_global_pose(i)
	var grounder = _view.grounder_for_unit(id)
	var row := {
		"f": Engine.get_process_frames(), "phase": _phase, "unit": id,
		"clip": _view.animation_player_for_unit(id).current_animation,
		"stage": _view.combat_stage(), "moving": _view.is_unit_moving(id),
		"stepping": grounder.get("_stepping").duplicate(), "plant_w": grounder.get("_plant_weight").duplicate(),
		"loco": grounder.is_locomotion_active(),
	}
	var hips: Vector3 = g.call("Hips").origin
	row["hips"] = [hips.x, hips.y, hips.z]
	var finite := hips.is_finite()
	for side in ["Left", "Right"]:
		var up: Vector3 = g.call(side + "UpperLeg").origin
		var lo: Vector3 = g.call(side + "LowerLeg").origin
		var ft: Vector3 = g.call(side + "Foot").origin
		var ground := float(_sampler.sample(ft.x, ft.z, ft.y)["height"])
		row[side + "_h"] = ft.y - ground
		row[side + "_xz"] = [ft.x, ft.z]
		row[side + "_knee"] = rad_to_deg((up - lo).angle_to(ft - lo))
		row[side + "_leg"] = up.distance_to(lo) + lo.distance_to(ft)
		finite = finite and ft.is_finite() and lo.is_finite()
	var socket := (_view.root_for_unit(id) as Node3D).get_node_or_null(BasicWarrior.SOCKET_NAME) as Node3D
	if socket != null:
		var in_hand: Transform3D = (g.call("RightHand") as Transform3D).affine_inverse() * socket.global_transform
		row["club_o"] = [in_hand.origin.x, in_hand.origin.y, in_hand.origin.z]
		var q := in_hand.basis.orthonormalized().get_rotation_quaternion()
		row["club_q"] = [q.x, q.y, q.z, q.w]
		row["club_len"] = float(socket.get_meta("club_length", 0.0))
		row["club_scale_hand"] = (g.call("RightHand") as Transform3D).basis.get_scale().x
		finite = finite and socket.global_transform.origin.is_finite()
	row["finite"] = finite
	_rows.append(row)


# --- checks ----------------------------------------------------------------------

func _analyse(tag: String) -> void:
	var by_unit := {}
	for r in _rows:
		if str(r["phase"]).begins_with(tag + ":"):
			if not by_unit.has(r["unit"]):
				by_unit[r["unit"]] = []
			by_unit[r["unit"]].append(r)
	for id in by_unit:
		var rows: Array = by_unit[id]
		var first: Dictionary = rows[0]
		var idle_h := {"Left": float(first["Left_h"]), "Right": float(first["Right_h"])}
		var leg := float(first["Left_leg"])
		var grip_drift := 0.0
		var grip_turn := 0.0
		var lift_frames := 0
		var lift_max := 0.0
		var knee_attack := 0.0
		var knee_other := 0.0
		var nonfinite := 0
		var linger := 0.0
		var walk_frames := 0
		var foot_reach := 0.0
		var prev := {}
		var has_club := first.has("club_q")
		var q0 := Quaternion.IDENTITY
		var o0 := Vector3.ZERO
		if has_club:
			q0 = Quaternion(first["club_q"][0], first["club_q"][1], first["club_q"][2], first["club_q"][3])
			o0 = Vector3(first["club_o"][0], first["club_o"][1], first["club_o"][2])
		var walk_start := -1
		var since_walk := 1000
		for r in rows:
			if not bool(r["finite"]):
				nonfinite += 1
				continue
			# Club rigid in the hand (hand-space transform constant, in world units).
			if has_club:
				var o := Vector3(r["club_o"][0], r["club_o"][1], r["club_o"][2])
				grip_drift = maxf(grip_drift, o.distance_to(o0) * float(r["club_scale_hand"]) / maxf(float(r["club_len"]), 1e-6))
				var q := Quaternion(r["club_q"][0], r["club_q"][1], r["club_q"][2], r["club_q"][3])
				grip_turn = maxf(grip_turn, rad_to_deg(q0.angle_to(q)))
			# The game's 0.28 s crossfade out of Walking still carries the walking
			# swing leg; lifts are counted once it is over.
			since_walk = 0 if str(r["clip"]) == "Walking" else since_walk + 1
			var attacking := str(r["clip"]) in ["Left_Slash", "Hit_Reaction_1"] and since_walk > WALK_BLEND_FRAMES
			for si in 2:
				var side: String = ["Left", "Right"][si]
				var lift := float(r[side + "_h"]) - float(idle_h[side])
				if attacking and not bool(r["stepping"][0]) and not bool(r["stepping"][1]):
					lift_max = maxf(lift_max, lift / leg)
					if lift > LIFT_MAX_OF_LEG * leg and float(r[side + "_knee"]) < LIFT_KNEE_DEG:
						lift_frames += 1
				if prev.has(side) and int(r["f"]) == int(prev["f"]) + 1:
					var speed := absf(float(r[side + "_knee"]) - float(prev[side])) / DT
					if attacking:
						knee_attack = maxf(knee_attack, speed)
					else:
						knee_other = maxf(knee_other, speed)
				prev[side] = float(r[side + "_knee"])
			prev["f"] = r["f"]
			# While walking: anchors released (plant weight gone 0.5 s in) and each
			# foot within reach of the hips (not held behind on an old anchor).
			if bool(r["moving"]):
				if walk_start < 0:
					walk_start = int(r["f"])
				walk_frames += 1
				if int(r["f"]) - walk_start > 30:
					linger = maxf(linger, maxf(float(r["plant_w"][0]), float(r["plant_w"][1])))
				var hips := Vector2(r["hips"][0], r["hips"][2])
				for side in ["Left", "Right"]:
					foot_reach = maxf(foot_reach, Vector2(r[side + "_xz"][0], r[side + "_xz"][1]).distance_to(hips) / leg)
			else:
				walk_start = -1
		print("%s unit %d: frames %d, grip drift %.5f of club / turn %.3f deg, attack lift max %.3f leg, knee-lift frames %d, knee speed max %.0f deg/s in attacks / %.0f elsewhere, walk frames %d, plant weight after 0.5 s walking %.3f, foot reach max %.2f leg" % [
			tag, id, rows.size(), grip_drift, grip_turn, lift_max, lift_frames, knee_attack, knee_other, walk_frames, linger, foot_reach])
		if _baseline or _game_models:
			continue
		_check(nonfinite == 0, "%s unit %d: finite final poses (%d bad)" % [tag, id, nonfinite])
		_check(grip_drift < GRIP_DRIFT_MAX and grip_turn < 0.5, "%s unit %d: club stays fixed in the hand" % [tag, id])
		_check(lift_frames == 0, "%s unit %d: no knee lift during attacks (%d frames)" % [tag, id, lift_frames])
		_check(knee_attack < KNEE_SPEED_ATTACK_MAX_DEG, "%s unit %d: no knee snap in attacks (%.0f deg/s)" % [tag, id, knee_attack])
		_check(knee_other < KNEE_SPEED_OTHER_MAX_DEG, "%s unit %d: knee speed elsewhere within the game path's (%.0f deg/s)" % [tag, id, knee_other])
		if walk_frames > 0:
			_check(linger < LINGER_WEIGHT_MAX, "%s unit %d: no foot anchor lingers while walking (%.3f)" % [tag, id, linger])
			# A foot held on an old anchor stretches past the leg (> 1.0); the
			# stride-matched Walking cadence reaches up to ~0.91 of the leg.
			_check(foot_reach < 0.95, "%s unit %d: feet follow the walk (reach %.2f leg)" % [tag, id, foot_reach])
