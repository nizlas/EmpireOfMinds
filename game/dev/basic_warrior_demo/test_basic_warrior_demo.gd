# Focused headless check of the Basic Warrior MVP demo (basic-warrior-demo-test-v1).
#   godot --headless --path game -s res://dev/basic_warrior_demo/test_basic_warrior_demo.gd
extends SceneTree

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
	var demo: Node = (load("res://dev/basic_warrior_demo/basic_warrior_demo.tscn") as PackedScene).instantiate()
	root.add_child(demo)
	var waited := 0
	while demo.get("figures").size() < 7 or demo.get("_hud") == null:
		await process_frame
		waited += 1
		if waited > 20000:
			break
	var figs: Array = demo.get("figures")
	_ok(figs.size() == 7, "seven slots (A-E + two references), got %d" % figs.size())
	var by := {}
	for f in figs:
		by[str(f["label"]).substr(0, 1) if str(f["label"]).length() > 1 and str(f["label"])[1] == " " else str(f["label"])] = f
	for p in ["A", "B", "C", "E"]:
		var f: Dictionary = by.get(p, {})
		_ok(str(f.get("status", "")) == "GENERERAD", "%s generated" % p)
		var r: Dictionary = f.get("grip_report", {})
		_ok(bool(r.get("ok", false)), "%s MVP grip bound (%s)" % [p, str(r.get("reason", ""))])
		_ok(bool(r.get("mvp", false)) and not bool(r.get("certified", true)), "%s grip labelled MVP, not certified" % p)
		_ok(bool(f.get("grounder_bound", false)), "%s leg grounder bound" % p)
		_ok(str(f.get("certification", "")).begins_with("grepp blockerat"), "%s strict refusal kept as diagnostics" % p)
	_ok(str(by.get("D", {}).get("status", "")) == "MISSLYCKAD", "D marked failed, not replaced")
	var a1: Dictionary = {}
	for f in figs:
		if str(f["kind"]) == "a2_certified":
			a1 = f
	_ok(str(a1.get("grip", "")).begins_with("A2 certifierat"), "a1 reference keeps the certified A2 grip")
	_ok(not (a1["root"] as Node3D).visible, "references hidden by default")
	demo.call("_set_references_visible", true)
	_ok((a1["root"] as Node3D).visible, "G toggle shows references")
	demo.call("_set_references_visible", false)
	# Club axes agree across the four rigs (B's 43 deg outlier was the v1 fault).
	demo.set("clock", 2.4)
	for i in 10:
		await process_frame
	var ref_axis: Vector3 = ((by["A"]["root"] as Node3D).get_node("MvpClubSocket") as Node3D).global_transform.basis.y.normalized()
	for p in ["B", "C", "E"]:
		var ax: Vector3 = ((by[p]["root"] as Node3D).get_node("MvpClubSocket") as Node3D).global_transform.basis.y.normalized()
		_ok(rad_to_deg(ax.angle_to(ref_axis)) < 15.0, "%s club axis within 15 deg of A (%.1f)" % [p, rad_to_deg(ax.angle_to(ref_axis))])
	# Mid-swing: every MVP club has a finite transform near its owner.
	demo.set("clock", 3.0)
	for i in 30:
		await process_frame
	for p in ["A", "B", "C", "E"]:
		var f: Dictionary = by[p]
		var sock: Node3D = (f["root"] as Node3D).get_node_or_null("MvpClubSocket")
		_ok(sock != null, "%s club socket exists" % p)
		if sock != null:
			var xf := sock.global_transform
			_ok(xf.origin.is_finite() and xf.basis.x.is_finite(), "%s club transform finite" % p)
			_ok(xf.origin.distance_to((f["root"] as Node3D).global_position) < 1.0, "%s club stays with its figure" % p)
	print("test_basic_warrior_demo: %d checks, %s" % [_checks, "OK" if _fails == 0 else "FAIL"])
	quit(0 if _fails == 0 else 1)
