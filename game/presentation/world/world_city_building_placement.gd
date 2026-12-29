# Vertical placement of one upright city building on the rendered terrain
# (presentation-only). The one rule for the match and the city demo.
#
# The building never tilts. What decides its height is the FLOOR (top of the
# stone foundation), not the model's lowest point:
#   1. the floor is never below the highest ground under the walls, so the
#      dwelling is not buried;
#   2. the underside of the foundation is below the lowest ground under its own
#      footprint, so it does not hover.
# On flat ground and gentle slopes both hold and the building takes the middle of
# the allowed range: the foundation cuts into the uphill side and shows more on
# the downhill side. Where the ground varies more than the authored foundation is
# tall, rule 1 wins and the shortfall is REPORTED in `gap`; it is not hidden by
# tilting the building or burying its walls.
extends RefCounted

# How far the underside sits into the lowest ground, and the floor above the
# highest (world units). Absorb what the sample grid does not hit.
const FOUNDATION_SEAT := 0.01
const FLOOR_CLEARANCE := 0.005
const GRID := 5


# `center`: world position of the slot (its Y is only the sampler's hint and the
# fallback height). `yaw`: world yaw of the building. Rects are model units.
# Returns {underside_y, floor_y, gap, ground_min, ground_max, samples}; gap is
# how far the lowest ground lies below the underside (0 when the base reaches).
static func solve(
	sampler, center: Vector3, yaw: float, scale: float,
	floor_height: float, walls_xz: Rect2, foundation_xz: Rect2
) -> Dictionary:
	var walls := ground_range(sampler, center, yaw, scale, walls_xz)
	var base := ground_range(sampler, center, yaw, scale, foundation_xz)
	var height := floor_height * scale
	var lowest_allowed: float = float(walls["max"]) + FLOOR_CLEARANCE - height
	var highest_allowed: float = float(base["min"]) - FOUNDATION_SEAT
	var underside := maxf(lowest_allowed, 0.5 * (lowest_allowed + highest_allowed))
	return {
		"underside_y": underside,
		"floor_y": underside + height,
		"gap": maxf(0.0, underside - float(base["min"])),
		"ground_min": float(base["min"]),
		"ground_max": float(walls["max"]),
		"samples": int(walls["samples"]) + int(base["samples"]),
	}


# Lowest and highest rendered ground under a yawed rectangle. Points the sampler
# misses are left out; with no hit at all the slot's own height is used.
static func ground_range(sampler, center: Vector3, yaw: float, scale: float, rect: Rect2) -> Dictionary:
	var low := INF
	var high := -INF
	var hits := 0
	if sampler != null:
		for ix in GRID:
			for iz in GRID:
				var at := rect.position + rect.size * Vector2(ix, iz) / float(GRID - 1)
				var p := center + (Vector3(at.x, 0.0, at.y) * scale).rotated(Vector3.UP, yaw)
				var sample = sampler.sample(p.x, p.z, center.y)
				if typeof(sample) != TYPE_DICTIONARY or not bool(sample.get("ok", false)):
					continue
				var h = sample.get("height", null)
				if (typeof(h) != TYPE_FLOAT and typeof(h) != TYPE_INT) or not is_finite(float(h)):
					continue
				low = minf(low, float(h))
				high = maxf(high, float(h))
				hits += 1
	if hits == 0:
		return {"min": center.y, "max": center.y, "samples": 0}
	return {"min": low, "max": high, "samples": hits}
