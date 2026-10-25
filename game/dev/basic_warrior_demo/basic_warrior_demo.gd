# Basic Warrior MVP demo (version basic-warrior-demo-v2).
#
# The Basic Warrior figures and two references stand in a row on a flat part of
# the real reference map (the game's TerrainWorld and orbit camera) and repeat,
# in phase from one shared demo clock:
#   Idle_3 -> Left_Slash -> Idle_3   (the game's blend, no held end pose)
# Reused, not rebuilt:
#   * playback and grounding of the game path: WorldUnitLegGrounder on every rig
#     (combat-support grounding while swinging, stationary planting in idle);
#   * the club only through the A2 certified power grip (EquipmentAssembler +
#     power_grip_1h_engine + certified hand fixture). A rig the offline ingest did
#     not certify carries NO club and is labelled with its exact blocker. The
#     palm-socket fallback of v1 is withdrawn (owner, 2026-10-25);
#   * the game reference: generated_warrior_3d.glb through the game path
#     (native Meshy clips, leg grounder, generated_warrior_equipment).
# Development/demo view only: no gameplay state, no provider calls. Everything
# comes from res://artifacts/basic_warrior_v1/demo_manifest.json.
#
#   godot --path game res://dev/basic_warrior_demo/basic_warrior_demo.tscn
#   ... -- --screenshot=<abs png> [--after=<s>] [--clock=<s>] [--distance=<f>] [--yaw=<deg>] [--pitch=<deg>] [--focus=<label prefix>] [--hand]
extends Node3D

const MapContentLoader = preload("res://domain/world/map_content_loader.gd")
const Ts08HeightSolver = preload("res://domain/world/ts08_height_solver.gd")
const TerrainWorldScript = preload("res://presentation/world/terrain_world.gd")
const Native = preload("res://assets/prototype/3d/units/generated_warrior/uthana_a1/uthana_a1_native_import.gd")
const Grounder = preload("res://presentation/world/world_unit_leg_grounder.gd")
const Sampler = preload("res://presentation/world/world_surface_sampler.gd")
const GameEquipment = preload("res://presentation/world/generated_warrior_equipment.gd")
const Composition = preload("res://assets/prototype/3d/units/generated_warrior/uthana_a2/uthana_a2_equipment_composition.gd")
const MvpGrip = preload("res://dev/basic_warrior_demo/mvp_club_grip.gd")
const WeaponNormalize = preload("res://presentation/world/one_handed_weapon_normalize.gd")
const WeaponProfile = preload("res://presentation/world/one_handed_weapon_equipment_profile.gd")
const CLUB_GLB := "res://assets/prototype/3d/equipment/wooden_club/wooden_club.glb"

const VERSION := "basic-warrior-demo-v2"
const MANIFEST_PATH := "res://artifacts/basic_warrior_v1/demo_manifest.json"
const NATIVE_DESCRIPTOR_PATH := "res://bin/eom_native.gdextension"
const GAME_GLB := "res://assets/prototype/3d/units/generated_warrior/generated_warrior_3d.glb"
const LIB_NAME := "bw"
const MODEL_SCALE := 0.30
const MODEL_FORWARD_CORRECTION_YAW := PI  # same convention as world_units_view
const BLEND_SEC := 0.28  # game idle/attack blend (world_units_view)
const GAME_YAW_DEG := 41.5
const GAME_PITCH_DEG := 51.3

var world = null
var sampler = null
var figures: Array = []
var manifest: Dictionary = {}
var lib: AnimationLibrary = null
var swing_length := 3.167
var idle_sec := 1.6
var clock := 0.0
var _swinging := false
var paused := false
var row_centre := Vector3.ZERO
var row_axis := Vector3.RIGHT
var facing := Vector3.BACK
var row_half_length := 1.0
var ref_height := 0.5
var ref_hip := 0.26
var _hud: Label = null
var _args := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			_args[a.substr(2).get_slice("=", 0)] = a.get_slice("=", 1) if "=" in a else "1"
	manifest = _load_manifest()
	if manifest.is_empty():
		push_error("basic_warrior_demo: manifest missing or invalid: %s" % MANIFEST_PATH)
		get_tree().quit(1)
		return
	world = TerrainWorldScript.new()
	world.name = "TerrainWorld"
	add_child(world)
	var world_map = MapContentLoader.load_reference_world_map()
	if world_map == null or not world.build(world_map, _auto_backend()):
		push_error("basic_warrior_demo: terrain world failed to build")
		get_tree().quit(1)
		return
	var anim: Dictionary = manifest.get("animation", {})
	idle_sec = float(anim.get("idle_between_swings_sec", 1.6))
	var lib_path := str(anim.get("library", ""))
	if not ResourceLoader.exists(lib_path):
		push_error("basic_warrior_demo: animation library missing: %s (bw_prepare.gd --extract-anim; no provider involved)" % lib_path)
		get_tree().quit(1)
		return
	lib = load(lib_path) as AnimationLibrary
	swing_length = lib.get_animation("Left_Slash").length
	await get_tree().physics_frame
	await get_tree().physics_frame
	sampler = Sampler.for_terrain_world(world)
	await _build_row()
	_build_hud()
	frame_row()
	_start_idle(0.0)
	print("basic_warrior_demo: %s ready, %d slots, cycle idle %.1f s + swing %.2f s" % [VERSION, figures.size(), idle_sec, swing_length])
	for f in figures:
		print("basic_warrior_demo: slot %s -> %s | grounder %s | grip %s %s" % [f["label"], f["status"], str(f.get("grounder_bound", "-")), str(f.get("grip", "-")), str(f.get("grip_report", ""))])
	if _args.has("screenshot"):
		_screenshot_after(float(_args.get("after", "2.0")), str(_args["screenshot"]))
	if _args.has("seq"):
		_sequence(str(_args["seq"]), float(_args.get("seq_sec", "9.6")), float(_args.get("seq_step", "0.2")))
	if _args.has("trace"):
		_trace_run(str(_args["trace"]), float(_args.get("trace_sec", "10.0")))


# --- frame trace (verification only): reads the FINAL pose inside the
# modification stage, after the grounder and grip, every frame ------------------

class Tracer extends SkeletonModifier3D:
	var demo
	var fig: Dictionary
	func _process_modification() -> void:
		demo._trace_sample(fig, get_skeleton())


var _trace_rows: Array = []


## Frames of real playback (verification): one PNG every `step` seconds of the
## shared clock, camera set by the same --focus/--distance/--yaw/--pitch args.
func _sequence(dir: String, seconds: float, step: float) -> void:
	var cam = world.camera
	if _args.has("focus"):
		for f in figures:
			if str(f["label"]).begins_with(str(_args["focus"])):
				cam.target = (f["root"] as Node3D).global_position
	if _args.has("distance"):
		cam.distance *= float(_args["distance"])
	if _args.has("yaw"):
		cam.yaw_deg = float(_args["yaw"])
	if _args.has("pitch"):
		cam.pitch_deg = float(_args["pitch"])
	cam._apply_clamps()
	cam._apply_transform()
	Engine.max_fps = 60
	Engine.time_scale = float(_args.get("time_scale", "1.0"))
	restart_phase()
	var next := float(_args.get("seq_from", "0.0"))
	var i := 0
	while clock < seconds:
		await RenderingServer.frame_post_draw
		if clock >= next:
			get_viewport().get_texture().get_image().save_png("%s/f%03d_t%05.2f.png" % [dir, i, clock])
			i += 1
			next += step
	print("basic_warrior_demo: sequence %d frames -> %s" % [i, dir])
	get_tree().quit(0)


func _trace_run(path: String, seconds: float) -> void:
	for f in figures:
		if f.get("player") == null:
			continue
		var t := Tracer.new()
		t.demo = self
		t.fig = f
		(f["skeleton"] as Skeleton3D).add_child(t)
	Engine.max_fps = 60
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < int(seconds * 1000.0):
		await get_tree().process_frame
	var fa := FileAccess.open(path, FileAccess.WRITE)
	fa.store_string(JSON.stringify(_trace_rows))
	fa.close()
	print("basic_warrior_demo: trace %d rows -> %s" % [_trace_rows.size(), path])
	get_tree().quit(0)


func _trace_sample(f: Dictionary, sk: Skeleton3D) -> void:
	var g := func(n: String) -> Transform3D:
		var i := sk.find_bone(n)
		if i < 0:
			i = sk.find_bone({"LeftUpperLeg": "LeftUpLeg", "RightUpperLeg": "RightUpLeg", "LeftLowerLeg": "LeftLeg", "RightLowerLeg": "RightLeg", "LeftToes": "LeftToeBase", "RightToes": "RightToeBase"}.get(n, n))
		return sk.global_transform * sk.get_bone_global_pose(i) if i >= 0 else Transform3D()
	var row := {"t": clock, "fig": str(f["label"]).substr(0, 12), "swing": _swinging}
	for side in ["Left", "Right"]:
		var up: Vector3 = g.call(side + "UpperLeg").origin
		var lo: Vector3 = g.call(side + "LowerLeg").origin
		var ft: Vector3 = g.call(side + "Foot").origin
		var toe: Vector3 = g.call(side + "Toes").origin
		row[side + "_foot"] = [ft.x, ft.y, ft.z]
		row[side + "_toe"] = [toe.x, toe.y, toe.z]
		row[side + "_knee_deg"] = rad_to_deg((up - lo).angle_to(ft - lo))
	var hand: Transform3D = g.call("RightHand")
	row["hand_basis"] = [hand.basis.x.normalized(), hand.basis.y.normalized(), hand.basis.z.normalized()].map(func(v): return [v.x, v.y, v.z])
	var sock: Node3D = (f["root"] as Node3D).get_node_or_null("MvpClubSocket")
	if sock != null:
		var b := sock.global_transform.basis
		row["club_y"] = [b.y.normalized().x, b.y.normalized().y, b.y.normalized().z]
	_trace_rows.append(row)


func _load_manifest() -> Dictionary:
	if not FileAccess.file_exists(MANIFEST_PATH):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	return parsed if parsed is Dictionary else {}


# --- row -------------------------------------------------------------------

func _build_row() -> void:
	var yaw := deg_to_rad(GAME_YAW_DEG)
	facing = Vector3(sin(yaw), 0.0, cos(yaw)).normalized()
	row_axis = facing.cross(Vector3.UP).normalized()
	var place: Dictionary = manifest.get("placement", {})
	var tile_arr: Array = place.get("row_centre_tile", [1, 13])
	row_centre = world.tile_anchors.get(Vector2i(int(tile_arr[0]), int(tile_arr[1])), Vector3.ZERO)
	ref_hip = _game_reference_height()
	ref_height = ref_hip * 1.9  # approximate full height, layout only
	var entries: Array = []
	for s in manifest.get("slots", []):
		entries.append(s)
	for r in manifest.get("references", []):
		entries.append(r)
	var spacing: float = float(place.get("spacing_heights", 1.2)) * ref_height
	# The five slots are centred on the row; the references stand beyond the
	# end and are hidden by default (G toggles them).
	var n := entries.size()
	var n_slots: int = (manifest.get("slots", []) as Array).size()
	for i in n:
		var pos: Vector3 = row_centre + row_axis * ((float(i) - float(n_slots - 1) * 0.5) * spacing)
		figures.append(_make_figure(entries[i], pos))
	row_half_length = float(n_slots - 1) * 0.5 * spacing
	_set_references_visible(_args.has("references"))
	await get_tree().process_frame
	for f in figures:
		_equip_and_ground(f)


## The game warrior's world height at the game's ModelRoot scale (the height every
## figure is normalised to; intended height variation is kept in the manifest).
func _game_reference_height() -> float:
	var holder := Node3D.new()
	holder.scale = Vector3.ONE * MODEL_SCALE
	add_child(holder)
	var model := (load(GAME_GLB) as PackedScene).instantiate() as Node3D
	holder.add_child(model)
	var h := _hip_height(Native.find_skeleton(model))
	holder.queue_free()
	return h


## Rest hip height above the lower ankle, in world units.
func _hip_height(sk: Skeleton3D) -> float:
	if sk == null:
		return 0.0
	var hips := sk.find_bone("Hips")
	var lf := sk.find_bone("LeftFoot")
	var rf := sk.find_bone("RightFoot")
	if hips < 0 or lf < 0 or rf < 0:
		return 0.0
	var y := func(b: int) -> float: return (sk.global_transform * sk.get_bone_global_rest(b)).origin.y
	return float(y.call(hips)) - minf(float(y.call(lf)), float(y.call(rf)))


func _make_figure(e: Dictionary, pos: Vector3) -> Dictionary:
	var kind := str(e.get("kind", "generated"))
	var f := {"label": str(e.get("label", "?")), "kind": kind, "status": "", "reason": "", "player": null}
	var unit_root := Node3D.new()
	unit_root.name = "Figure_%d" % figures.size()
	add_child(unit_root)
	pos.y = _ground_y(pos)
	unit_root.global_position = pos
	f["root"] = unit_root
	var rig := str(e.get("rig", ""))
	if kind == "generated" or not e.has("kind"):
		if not rig.is_empty() and ResourceLoader.exists(rig):
			f["status"] = "GENERERAD"
		elif e.has("failed_reason"):
			return _mark_missing(f, "MISSLYCKAD", str(e["failed_reason"]))
		else:
			return _mark_missing(f, "SAKNAS", "rigg saknas: %s" % rig)
	else:
		f["status"] = "REFERENS"
	var model_root := Node3D.new()
	model_root.name = "ModelRoot"
	model_root.scale = Vector3.ONE * MODEL_SCALE
	unit_root.add_child(model_root)
	var model := (load(rig) as PackedScene).instantiate() as Node3D
	model_root.add_child(model)
	var sk: Skeleton3D = Native.find_skeleton(model)
	if sk == null or sk.find_bone("Hips") < 0:
		model_root.queue_free()
		return _mark_missing(f, "MISSLYCKAD", "riggen saknar humanoidskelett")
	# Facing: the game rigs face +Z (world_units_view's convention-level yaw);
	# retargeted rigs are turned by their own rest feet. No per-figure value.
	if kind == "game_path":
		unit_root.rotation.y = atan2(facing.x, facing.z) + PI
		model.rotation.y = MODEL_FORWARD_CORRECTION_YAW
	else:
		var fwd: Vector3 = (model.global_transform.basis.inverse() * sk.global_transform.basis) * Native.measure_forward_xz(sk)
		fwd.y = 0.0
		if fwd.length_squared() > 1e-8:
			model.rotation.y = atan2(facing.x, facing.z) - atan2(fwd.x, fwd.z)
	# Height: normalise the rest hip height (hips above ankles, from the skeleton,
	# so it is in rendered units on every rig family) to the game warrior's. The
	# skinned-mesh AABB is not usable here: the Uthana meshes report bind units
	# while their skeleton scales by 0.01. The model origin is the sole plane
	# (both rig families are authored standing on it); the leg grounder owns
	# contact from there.
	var hh := _hip_height(sk)
	if hh > 1e-6:
		model_root.scale *= ref_hip / hh
	model_root.global_position.y = pos.y
	# Animation player with the shared clips (native clips for the game path).
	var player: AnimationPlayer
	if kind == "game_path":
		player = Native.find_animation_player(model)
		f["idle"] = "Idle_3"
		f["swing"] = "Left_Slash"
	else:
		player = AnimationPlayer.new()
		player.name = "DemoAnimationPlayer"
		model.add_child(player)
		player.add_animation_library(LIB_NAME, lib)
		f["idle"] = LIB_NAME + "/Idle_3"
		f["swing"] = LIB_NAME + "/Left_Slash"
	f["player"] = player
	f["skeleton"] = sk
	f["model"] = model
	f["model_root"] = model_root
	player.play(f["idle"])
	player.seek(0.0, true)
	f["entry"] = e
	f["pos"] = pos
	return f


## Second pass, one frame after every animated pose has been applied: the weapon
## in the A2 preview's order (animated pose, then assemble, before any
## post-animation modifier exists), then the game's leg grounder.
func _equip_and_ground(f: Dictionary) -> void:
	if f.get("player") == null:
		return
	var sk: Skeleton3D = f["skeleton"]
	# Stand the skinned soles of the idle start pose on the ground (one sample of
	# the existing sole sampler). Uthana rig origins are not at the soles.
	# The model moves inside its ModelRoot, so ModelRoot stays on the ground as in
	# the game and its origin is the sole plane the leg grounder works from.
	var model: Node3D = f["model"]
	var ground_y := float((f["pos"] as Vector3).y)
	var ts := Time.get_ticks_msec()
	print("basic_warrior_demo: step sole sample %s" % f["label"])
	var c: Dictionary = Native.sample_sole_ground_contact(model, sk, f["player"], f["idle"], 1)
	print("basic_warrior_demo: step sole sampled %s in %d ms" % [f["label"], Time.get_ticks_msec() - ts])
	var sole_skel := 0.0
	if bool(c.get("ok", false)):
		model.global_position.y += ground_y - float(c["lowest_sole_y"])
		var p: Vector3 = (f["root"] as Node3D).global_position
		sole_skel = (sk.global_transform.affine_inverse() * Vector3(p.x, ground_y, p.z)).y
	f["sole_skel"] = sole_skel
	(f["player"] as AnimationPlayer).play(f["idle"])
	(f["player"] as AnimationPlayer).seek(0.0, true)
	sk.force_update_all_bone_transforms()
	_equip(f, f["entry"], str(f["kind"]), f["root"], f["model"])
	print("basic_warrior_demo: step equipped %s" % f["label"])
	if _args.has("no-grounder"):
		_validate(f)
		_add_label(f, f["pos"])
		return
	var g = Grounder.new()
	g.name = "LegGrounder"
	sk.add_child(g)
	g.set_rest_sole_height(float(f["sole_skel"]))
	g.stance_steps_enabled = true
	f["grounder_bound"] = g.setup(sampler, f["model_root"])
	if f["grounder_bound"]:
		f["grounder"] = g
	else:
		g.queue_free()
	# The MVP grip reads the final hand pose, so it runs after the grounder.
	var grip := sk.get_node_or_null("MvpClubGrip")
	if grip != null:
		sk.move_child(grip, -1)
	_validate(f)
	_add_label(f, f["pos"])


func _equip(f: Dictionary, e: Dictionary, kind: String, unit_root: Node3D, model: Node3D) -> void:
	if kind == "game_path":
		GameEquipment.ensure_on_unit_root(unit_root, "generated_warrior")
		f["grip"] = "spelets befintliga utrustning"
	elif kind == "a2_certified":
		var asm = Composition.make_assembler()
		asm.name = "EquipmentAssembler"
		unit_root.add_child(asm)
		var res: Dictionary = asm.assemble(model, "right")
		if bool(res.get("ok", false)):
			f["grip"] = "A2 certifierat kraftgrepp"
			f["assembler"] = asm
		else:
			f["grip"] = "A2 vägrade: %s %s" % [res.get("error_class", ""), res.get("reason", "")]
			var gr: Dictionary = res.get("grip", {})
			print("basic_warrior_demo: A2 refusal detail wrap=%s contour=%s surface=%s" % [
				str(gr.get("thumb_wrap_failures", [])), str(gr.get("thumb_contour_failures", [])), str(gr.get("thumb_surface_failures", []))])
			asm.queue_free()
	else:
		# Strict ingest refused this rig (kept as diagnostics in the manifest):
		# the labelled MVP grip, never presented as certified.
		f["certification"] = str(e.get("grip_blocker", "inget certifierat handfixtur"))
		_equip_mvp(f, unit_root)


func _equip_mvp(f: Dictionary, unit_root: Node3D) -> void:
	var sk: Skeleton3D = f["skeleton"]
	var socket := Node3D.new()
	socket.name = "MvpClubSocket"
	unit_root.add_child(socket)
	var club := (load(CLUB_GLB) as PackedScene).instantiate() as Node3D
	club.name = "WoodenClub"
	socket.add_child(club)
	var analysis: Dictionary = WeaponNormalize.analyze(club, ref_height * WeaponProfile.TARGET_LENGTH_RATIO)
	if not bool(analysis.get("ok", false)):
		socket.queue_free()
		f["grip"] = "MVP-grepp misslyckades: klubbnormalisering"
		return
	WeaponNormalize.apply_normalize(club, analysis)
	var t0 := Time.get_ticks_msec()
	var radius := _club_grip_radius(socket, float(analysis.get("target_length", 0.2)))
	var t1 := Time.get_ticks_msec()
	var grip = MvpGrip.new()
	grip.name = "MvpClubGrip"
	sk.add_child(grip)
	var r: Dictionary = grip.bind(sk, socket, radius)
	print("basic_warrior_demo: mvp grip %s radius %.4f (%d ms) bind %d ms" % [f["label"], radius, t1 - t0, Time.get_ticks_msec() - t1])
	f["grip_report"] = r
	if bool(r.get("ok", false)):
		f["grip"] = "MVP-grepp (ej certifierat)"
	else:
		grip.queue_free()
		socket.queue_free()
		f["grip"] = "MVP-grepp misslyckades: %s" % str(r.get("reason", "?"))


## Median distance of the club's vertices around the grip point from the shaft
## axis (+Y of the socket), within 10% of the club length.
func _club_grip_radius(socket: Node3D, length: float) -> float:
	var radii: Array[float] = []
	var to_socket := socket.global_transform.affine_inverse()
	for node in socket.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var xf: Transform3D = to_socket * mi.global_transform
		for s in mi.mesh.get_surface_count():
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v in verts:
				var p: Vector3 = xf * v
				if absf(p.y) < 0.1 * length:
					radii.append(Vector2(p.x, p.z).length())
	if radii.is_empty():
		return 0.012 * length / 0.2
	radii.sort()
	return radii[radii.size() / 2]


func _rest_extent(model: Node) -> AABB:
	var box := AABB()
	var first := true
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _ground_y(pos: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 50.0, pos + Vector3.DOWN * 50.0)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return float((hit["position"] as Vector3).y) if not hit.is_empty() else pos.y


func _validate(f: Dictionary) -> void:
	var sk: Skeleton3D = f["skeleton"]
	for b in sk.get_bone_count():
		var t: Transform3D = sk.get_bone_global_pose(b)
		if not (t.origin.is_finite() and t.basis.x.is_finite() and t.basis.y.is_finite() and t.basis.z.is_finite()):
			f["status"] = "MISSLYCKAD"
			f["reason"] = "NaN i benpose (%s)" % sk.get_bone_name(b)
			return


func _mark_missing(f: Dictionary, status: String, reason: String) -> Dictionary:
	f["status"] = status
	f["reason"] = reason
	var marker := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.04
	mesh.bottom_radius = 0.04
	mesh.height = 0.35
	marker.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.1, 0.1)
	marker.material_override = mat
	marker.position.y = 0.175
	(f["root"] as Node3D).add_child(marker)
	_add_label(f, (f["root"] as Node3D).global_position)
	return f


func _add_label(f: Dictionary, pos: Vector3) -> void:
	var label := Label3D.new()
	var status := str(f["status"])
	var lines: Array = [str(f["label"])]
	if status == "MISSLYCKAD" or status == "SAKNAS":
		lines.append("[%s]" % status)
		lines.append(str(f["reason"]))
	elif str(f.get("grip", "")).begins_with("MVP-grepp"):
		lines.append(str(f["grip"]))
	elif str(f.get("grip", "")).begins_with("grepp blockerat") or str(f.get("grip", "")).begins_with("A2 vägrade"):
		var g := str(f["grip"]).get_slice(" (", 0)
		lines.append(g.get_slice(": ", 0))
		lines.append(g.get_slice(": ", 1))
	label.text = "\n".join(lines)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = ref_height * 0.0012
	label.font_size = 36
	label.outline_size = 10
	label.modulate = Color(1, 1, 1) if status == "GENERERAD" else (Color(0.75, 0.9, 1.0) if status == "REFERENS" else Color(1.0, 0.4, 0.4))
	(f["root"] as Node3D).add_child(label)
	label.global_position = pos + Vector3.UP * ref_height * 1.2


# --- shared clock: Idle_3 -> Left_Slash -> Idle_3 -----------------------------

func _process(delta: float) -> void:
	if paused:
		return
	clock += delta
	var cycle := idle_sec + swing_length
	var t := fmod(clock, cycle)
	var want_swing := t >= idle_sec
	if want_swing and not _swinging:
		_start_swing()
	elif not want_swing and _swinging:
		_start_idle(BLEND_SEC)
	_update_plant_gate()


func _start_swing() -> void:
	_swinging = true
	for f in figures:
		var p = f.get("player")
		if p == null:
			continue
		(p as AnimationPlayer).play(f["swing"], BLEND_SEC)
		(p as AnimationPlayer).seek(0.0, false)
		if f.get("grounder") != null:
			f["grounder"].set_combat_support_grounding(true)


func _start_idle(blend: float) -> void:
	_swinging = false
	for f in figures:
		var p = f.get("player")
		if p == null:
			continue
		(p as AnimationPlayer).play(f["idle"], blend)
		if f.get("grounder") != null:
			# Feet planted during the swing stay planted into Idle (the grounder
			# releases a foot only while an animation lifts it).
			f["grounder"].set_combat_support_grounding(false)


var _plant_release_at := -1.0


func _update_plant_gate() -> void:
	if _plant_release_at >= 0.0 and clock >= _plant_release_at and not _swinging:
		_plant_release_at = -1.0
		for f in figures:
			if f.get("grounder") != null:
				f["grounder"].set_locomotion_active(false)


func set_paused(value: bool) -> void:
	paused = value
	for f in figures:
		var p = f.get("player")
		if p != null:
			(p as AnimationPlayer).speed_scale = 0.0 if paused else 1.0


var references_visible := false


func _set_references_visible(v: bool) -> void:
	references_visible = v
	for f in figures:
		if str(f.get("kind", "")) in ["a2_certified", "game_path"]:
			(f["root"] as Node3D).visible = v


func restart_phase() -> void:
	clock = 0.0
	_start_idle(0.0)
	for f in figures:
		var p = f.get("player")
		if p != null:
			(p as AnimationPlayer).seek(0.0, true)


# --- camera ------------------------------------------------------------------

func frame_row() -> void:
	var cam = world.camera
	cam._min_distance = ref_height * 0.6
	cam._map_center.y = row_centre.y + ref_height * 0.45
	cam.target = row_centre
	cam.yaw_deg = GAME_YAW_DEG
	cam.pitch_deg = GAME_PITCH_DEG
	cam.distance = maxf(row_half_length * 2.0, ref_height * 3.0) * 0.9
	cam._apply_clamps()
	cam._apply_transform()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var cam = world.camera if world != null else null
	match (event as InputEventKey).keycode:
		KEY_SPACE:
			set_paused(not paused)
		KEY_BACKSPACE, KEY_T:
			restart_phase()
		KEY_G:
			_set_references_visible(not references_visible)
		KEY_R, KEY_HOME:
			frame_row.call_deferred()
		KEY_A, KEY_D:
			if cam != null:
				var step := ref_height * (-0.5 if (event as InputEventKey).keycode == KEY_A else 0.5)
				cam.target += row_axis * step
				cam._apply_clamps()
				cam._apply_transform()
	_update_hud()


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(12, 10)
	_hud.add_theme_font_size_override("font_size", 16)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 4)
	layer.add_child(_hud)
	_update_hud()


func _update_hud() -> void:
	if _hud == null:
		return
	var n_gen := 0
	var n_grip := 0
	for f in figures:
		if str(f["status"]) == "GENERERAD":
			n_gen += 1
			if str(f.get("grip", "")).begins_with("A2 certifierat"):
				n_grip += 1
	_hud.text = (
		"Basic Warrior MVP-demo   %d av 5 genererade, %d med certifierat grepp   %s\n" % [n_gen, n_grip, "PAUS" if paused else ""]
		+ "Vänsterdrag: orbitera   Mittendrag eller Shift+drag: panorera   Hjul: zoom\n"
		+ "A/D: längs raden   R: hela raden   Mellanslag: paus   Backsteg: omstart av cykeln   G: visa/dölj referenser"
	)


# --- screenshot (verification only) ------------------------------------------

func _screenshot_after(seconds: float, path: String) -> void:
	var cam = world.camera
	if _args.has("focus"):
		for f in figures:
			if str(f["label"]).begins_with(str(_args["focus"])):
				cam.target = (f["root"] as Node3D).global_position + Vector3.UP * ref_height * (0.15 if _args.has("feet") else 0.0)
	if _args.has("distance"):
		cam.distance *= float(_args["distance"])
	if _args.has("yaw"):
		cam.yaw_deg = float(_args["yaw"])
	if _args.has("pitch"):
		cam.pitch_deg = float(_args["pitch"])
	cam._apply_clamps()
	cam._apply_transform()
	if _args.has("clock"):
		# Run the real clock up to the requested time, then freeze.
		var target := float(_args["clock"])
		while clock < target:
			await get_tree().process_frame
		set_paused(true)
	await get_tree().create_timer(seconds).timeout
	await RenderingServer.frame_post_draw
	var err := get_viewport().get_texture().get_image().save_png(path)
	print("basic_warrior_demo: screenshot %s (%s)" % [path, "ok" if err == OK else "error %d" % err])
	get_tree().quit(0 if err == OK else 1)


func _auto_backend() -> String:
	if not FileAccess.file_exists(NATIVE_DESCRIPTOR_PATH):
		return Ts08HeightSolver.BACKEND_GDSCRIPT
	if not GDExtensionManager.is_extension_loaded(NATIVE_DESCRIPTOR_PATH):
		if GDExtensionManager.load_extension(NATIVE_DESCRIPTOR_PATH) != GDExtensionManager.LOAD_STATUS_OK:
			return Ts08HeightSolver.BACKEND_GDSCRIPT
	if ClassDB.can_instantiate(&"EomTerrainNative"):
		return Ts08HeightSolver.BACKEND_NATIVE
	return Ts08HeightSolver.BACKEND_GDSCRIPT
