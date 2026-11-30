extends RefCounted

const SAVE_PATH := "user://first_person_bestiary.cfg"
const SECTION := "encounters"
const MUSTACHE := &"mustache_warrior"
const RED_MUSTACHE := &"red_mustache"
const FISHY := &"fishy"
const SCORPION := &"scorpion"
const DESERT_MUSTACHE := &"desert_mustache"
const SOVEREIGN := &"sunbound_sovereign"
const FOREST_RAPTOR := &"forest_raptor"
const PACK_RAPTOR := &"pack_raptor"

const ENTRIES: Array[Dictionary] = [
	{"id": MUSTACHE, "name": "Mustache Warrior", "region": "Overworld plains", "frames": preload("res://data/sprites/mustache_warrior_frames.tres")},
	{"id": RED_MUSTACHE, "name": "Red Mustache", "region": "Southern grasslands", "frames": preload("res://data/sprites/red_mustache_frames.tres")},
	{"id": FISHY, "name": "Fishy", "region": "Southern grasslands", "frames": preload("res://data/sprites/fishy_frames.tres")},
	{"id": SCORPION, "name": "Scorpion", "region": "Outside Sunbound Sanctum", "frames": preload("res://data/sprites/scorpion_frames.tres"), "animation": &"idle_s"},
	{"id": DESERT_MUSTACHE, "name": "Desert Mustache", "region": "Desert patrol", "frames": preload("res://data/sprites/desert_mustache_frames.tres")},
	{"id": SOVEREIGN, "name": "Sunbound Sovereign", "region": "Sunbound Sanctum boss", "frames": preload("res://assets/sprites/stationary_statues_frames.tres")},
	{"id": FOREST_RAPTOR, "name": "Forest Raptor", "region": "Forest clearing boss", "frames": preload("res://data/sprites/raptor_frames.tres"), "animation": &"idle_s"},
	{"id": PACK_RAPTOR, "name": "Pack Raptor", "region": "Forest clearing", "frames": preload("res://data/sprites/raptor_frames.tres"), "animation": &"idle_s"},
]

static var save_path := SAVE_PATH
static var _loaded_path := ""
static var _records := ConfigFile.new()


static func record(id: StringName, count := 1) -> void:
	_ensure_loaded()
	_records.set_value(SECTION, String(id), encounters(id) + count)
	var error := _records.save(save_path)
	if error != OK:
		push_warning("Could not save first-person bestiary: %s" % error_string(error))


static func encounters(id: StringName) -> int:
	_ensure_loaded()
	var value: Variant = _records.get_value(SECTION, String(id), 0)
	return maxi(0, value) if value is int else 0


static func _ensure_loaded() -> void:
	if _loaded_path == save_path:
		return
	_loaded_path = save_path
	_records.clear()
	var error := _records.load(save_path)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		_records.clear()
