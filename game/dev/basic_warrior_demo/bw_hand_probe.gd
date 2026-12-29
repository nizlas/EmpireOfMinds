# Diagnostic (basic-warrior-hand-probe-v1): each rig's anatomical right-hand frame
# (HumanoidHandProfile.derive_frame at rest) expressed in its own hand-bone rest
# frame, plus finger hinge closing values. Identical frames across rigs mean the
# hand mesh sits on the bone the same way.
#   godot --headless --path game -s res://dev/basic_warrior_demo/bw_hand_probe.gd
extends SceneTree

const Native = preload("res://assets/prototype/3d/units/generated_warrior/uthana_a1/uthana_a1_native_import.gd")
const Family = preload("res://presentation/equipment/mixamo_52_hand_family.gd")
const HandProfile = preload("res://presentation/equipment/humanoid_hand_profile.gd")
const RIGS := {
	"a1": "res://assets/prototype/3d/units/generated_warrior/uthana_a1/import_sources/a1_uthana_target.glb",
	"A": "res://artifacts/basic_warrior_v1/rigs/bw_v1_a_river_valley_militia.glb",
	"B": "res://artifacts/basic_warrior_v1/rigs/bw_v1_b_forest_hunter_warrior.glb",
	"C": "res://artifacts/basic_warrior_v1/rigs/bw_v1_c_highland_village_guard.glb",
	"E": "res://artifacts/basic_warrior_v1/rigs/bw_v1_e_coastal_work_warrior.glb",
}


func _init() -> void:
	for name in RIGS:
		var m: Node = (load(RIGS[name]) as PackedScene).instantiate()
		var sk := Native.find_skeleton(m)
		var bones: Dictionary = Family.resolved_bone_map(sk, "right")
		var fr: Dictionary = HandProfile.derive_frame(sk, Family, bones, "right", true, HandProfile.SPACE_SKELETON)
		var hb: Basis = sk.get_bone_global_rest(int(fr["hand_bone_index"])).basis.orthonormalized()
		var inv := hb.inverse()
		var v := func(x: Vector3) -> String: var l: Vector3 = inv * x; return "(%+.2f %+.2f %+.2f)" % [l.x, l.y, l.z]
		var closes := []
		for f in ["index", "middle", "ring", "pinky"]:
			closes.append("%s %+.2f" % [f, ((fr["hinge"][f] as Vector3).cross(fr["longitudinal"])).dot(fr["volar"])])
		print("HANDPROBE %-3s long %s volar %s radial %s | %s" % [name, v.call(fr["longitudinal"]), v.call(fr["volar"]), v.call(fr["radial"]), ", ".join(closes)])
		m.free()
	quit(0)
