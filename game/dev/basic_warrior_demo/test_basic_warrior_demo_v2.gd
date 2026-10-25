# Focused headless check of the Basic Warrior v2 (Smart Topology) demo (basic-warrior-demo-v2-test-v1).
#   godot --headless --path game -s res://dev/basic_warrior_demo/test_basic_warrior_demo_v2.gd
extends SceneTree

const MANIFEST := "res://artifacts/basic_warrior_v2/demo_manifest.json"
const TARGET_TRIANGLES := 6000
const TRIANGLE_TOLERANCE := 0.25  # ~6000 is approximate; a 31k body must not pass

var _checks := 0
var _fails := 0


func _init() -> void:
	_run.call_deferred()


func _ok(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("FAIL: " + what)


func _run() -> void:
	var demo: Node = (load("res://dev/basic_warrior_demo/basic_warrior_demo_v2.tscn") as PackedScene).instantiate()
	root.add_child(demo)
	var waited := 0
	while demo.get("figures").size() < 7 or demo.get("_hud") == null:
		await process_frame
		waited += 1
		if waited > 20000:
			break
	_ok(str(demo.get("manifest_path")) == MANIFEST, "demo reads the v2 manifest")
	var figs: Array = demo.get("figures")
	_ok(figs.size() == 7, "five slots + two references, got %d" % figs.size())
	var by := {}
	for f in figs:
		if str(f["kind"]) == "generated":
			by[str(f["label"]).substr(0, 1)] = f
	for p in ["A", "B", "C", "D", "E"]:
		var f: Dictionary = by.get(p, {})
		_ok(str(f.get("status", "")) == "GENERERAD", "%s generated (no stand-in)" % p)
		_ok(str(f.get("rig", "")).contains("basic_warrior_v2/rigs/"), "%s uses its v2 rig" % p)
		var tri := int(f.get("triangles", 0))
		_ok(absf(tri - TARGET_TRIANGLES) <= TARGET_TRIANGLES * TRIANGLE_TOLERANCE, "%s body ~6000 triangles (%d)" % [p, tri])
		var r: Dictionary = f.get("grip_report", {})
		_ok(bool(r.get("ok", false)) and bool(r.get("mvp", false)) and not bool(r.get("certified", true)), "%s MVP grip bound, not certified" % p)
		_ok(bool(f.get("grounder_bound", false)), "%s leg grounder bound" % p)
	# The clips never lift the pelvis off its rest height (v2 C/D import motion_scale 1).
	demo.set("clock", 0.5)
	for i in 10:
		await process_frame
	for p in ["A", "B", "C", "D", "E"]:
		var sk: Skeleton3D = by[p]["skeleton"]
		var hi := sk.find_bone("Hips")
		var lift := sk.get_bone_pose_position(hi).y - sk.get_bone_rest(hi).origin.y
		_ok(absf(lift) < 0.25, "%s pelvis stays at rest height (%.3f skeleton units)" % [p, lift])
	# Hidden references hide their equipment too.
	for f in figs:
		if str(f["kind"]) in ["a2_certified", "game_path"]:
			for n in (f["root"] as Node3D).find_children("*", "MeshInstance3D", true, false):
				_ok(not (n as MeshInstance3D).is_visible_in_tree(), "hidden reference mesh %s" % n.name)
	# Mid-swing: every club is finite and with its figure.
	demo.set("clock", 2.6)
	for i in 30:
		await process_frame
	for p in ["A", "B", "C", "D", "E"]:
		var sock: Node3D = (by[p]["root"] as Node3D).get_node_or_null("MvpClubSocket")
		_ok(sock != null and sock.global_transform.origin.is_finite(), "%s club socket finite" % p)
		if sock != null:
			_ok(sock.global_transform.origin.distance_to((by[p]["root"] as Node3D).global_position) < 1.0, "%s club stays with its figure" % p)
	print("test_basic_warrior_demo_v2: %d checks, %s" % [_checks, "OK" if _fails == 0 else "FAIL"])
	quit(0 if _fails == 0 else 1)
