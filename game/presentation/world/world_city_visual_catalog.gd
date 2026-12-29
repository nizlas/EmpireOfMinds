# WorldMap city visual asset catalog (presentation-only).
#
# Owns the production scene paths for modular Ancient Era city visuals.
# It also owns the layout and foundation metadata of the city's visual group.
# WorldCitiesView is the only production consumer today. The frozen legacy
# ancient_village path (warrior_3d_unit_experiment.city_scene_path) is
# intentionally NOT routed here and must remain available to the deprecated
# HexMap/2D presentation path.
class_name WorldCityVisualCatalog
extends RefCounted

const MAIN_BUILDING_SCENE_PATH := (
	"res://assets/prototype/3d/cities/ancient_era/buildings/main_building/"
	+ "ancient_era_city_main_building.glb"
)


static func main_building_scene_path() -> String:
	if ResourceLoader.exists(MAIN_BUILDING_SCENE_PATH):
		return MAIN_BUILDING_SCENE_PATH
	return ""


static func load_main_building_scene() -> PackedScene:
	var path := main_building_scene_path()
	if path.is_empty():
		return null
	return load(path) as PackedScene


const _BUILDINGS_DIR := "res://assets/prototype/3d/cities/ancient_era/buildings/"

# The visual group every city shows for now: three models, NOT three gameplay
# buildings. Nothing here grants production, bonuses or city data.
#
# slot_offset     LayoutRoot-local XZ in world units (hex radius S = 1).
# floor_height    top of the authored stone foundation above the model's lowest
#                 point: where the timber walls and the floor begin.
# walls_xz        extent of the walls (porch posts included) at floor height.
# foundation_xz   extent of the stone base at the ground, entrance steps included.
# The last three are authored model units (before BUILDING scale), read off the
# GLB geometry. The entrance is authored on +Z.
const CITY_GROUP: Array[Dictionary] = [
	{
		"id": "main",
		"slot_name": "MainBuildingSlot",
		"building_name": "MainBuilding",
		"scene_path": MAIN_BUILDING_SCENE_PATH,
		"slot_offset": Vector3(0.40, 0.0, 0.0),
		"floor_height": 0.286,
		"walls_xz": Rect2(-0.425, -0.86, 0.85, 1.52),
		"foundation_xz": Rect2(-0.491, -0.901, 0.982, 1.845),
	},
	{
		"id": "house",
		"slot_name": "HouseSlot",
		"building_name": "HouseBuilding",
		"scene_path": _BUILDINGS_DIR + "house_building/ancient_era_city_house_building.glb",
		"slot_offset": Vector3(-0.18, 0.0, 0.34),
		"floor_height": 0.11,
		"walls_xz": Rect2(-0.455, -0.35, 0.915, 0.666),
		"foundation_xz": Rect2(-0.5, -0.396, 1.0, 0.816),
	},
	{
		"id": "storage",
		"slot_name": "StorageSlot",
		"building_name": "StorageBuilding",
		"scene_path": _BUILDINGS_DIR + "storage_building/ancient_era_city_storage_building.glb",
		"slot_offset": Vector3(-0.18, 0.0, -0.34),
		"floor_height": 0.173,
		"walls_xz": Rect2(-0.235, -0.40, 0.47, 0.72),
		"foundation_xz": Rect2(-0.307, -0.465, 0.614, 0.965),
	},
]
