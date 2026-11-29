extends RefCounted

const WORLD := "res://game/first_person/overworld.tscn"
const SUNBOUND := "res://game/first_person/sandstone_arena.tscn"
const RAPTOR := "res://game/first_person/arena.tscn"
const CHOOSER := "res://game/first_person/launch_menu.tscn"
const TRIP := &"first_person_overworld_trip"


static func enter(
	tree: SceneTree,
	fight: String,
	arrival: Vector3,
	yaw: float,
	arena_position := Vector3.ZERO,
	arena_yaw := 0.0,
) -> void:
	tree.root.set_meta(TRIP, {
		"fight": fight,
		"position": arrival,
		"yaw": yaw,
		"arena_position": arena_position,
		"arena_yaw": arena_yaw,
	})
	if tree.change_scene_to_file(fight) != OK:
		tree.root.remove_meta(TRIP)


static func arena_pose(tree: SceneTree, fight: String) -> Dictionary:
	var trip: Dictionary = tree.root.get_meta(TRIP, {})
	return trip if trip.get("fight") == fight else {}


static func take_return_pose(tree: SceneTree) -> Dictionary:
	var trip: Dictionary = tree.root.get_meta(TRIP, {})
	tree.root.remove_meta(TRIP)
	return trip
