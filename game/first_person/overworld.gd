extends Node3D

const SOURCE := preload("res://game/world/overworld.tscn")
const ENEMIES := preload("res://game/first_person/overworld_enemies.gd")
const DRESSING := preload("res://game/first_person/overworld_dressing.gd")
const TERRAIN := preload("res://game/first_person/overworld_terrain.gd")
const ENTRANCES := preload("res://game/first_person/overworld_arena_entrances.gd")
const TRAVEL := preload("res://game/first_person/overworld_travel.gd")
const MENU := "res://game/first_person/launch_menu.tscn"
const PLAYER_HEIGHT := DRESSING.VILLAGE_DOOR_HEIGHT
const EYE_HEIGHT := PLAYER_HEIGHT - 0.12
const SPAWN_YAW := -0.69
const WALK_SPEED := 4.7
const DASH_SPEED := 11.25
const DASH_TIME := 0.13
const DASH_COOLDOWN := 0.60
const MOUSE_SENSITIVITY := 0.0023
const GRAVITY := 17.0

@onready var _terrain: TERRAIN = $Terrain
@onready var _player: CharacterBody3D = $Player
@onready var _capsule: CollisionShape3D = $Player/Capsule
@onready var _camera: Camera3D = $Player/Camera
@onready var _prompt: Label = $Interface/Prompt
@onready var _crosshair: Label = $Interface/Crosshair

var _spawn: Vector2
var _dash_left: float
var _dash_cooldown: float
var _dash_direction := Vector3.ZERO


func _ready() -> void:
	(_capsule.shape as CapsuleShape3D).height = PLAYER_HEIGHT
	_capsule.position.y = PLAYER_HEIGHT * 0.5
	_camera.position.y = EYE_HEIGHT
	var source := SOURCE.instantiate() as Node2D
	_spawn = (source.get_node("PlayerSpawn") as Marker2D).position
	_terrain.build(source)
	var enemies := ENEMIES.new(source, source_to_world, PLAYER_HEIGHT)
	add_child(enemies)
	var enemy_positions: Array[Vector3] = []
	for sprite: AnimatedSprite3D in enemies.find_children("*", "AnimatedSprite3D", true, false):
		enemy_positions.append(sprite.position)
	var dressing := DRESSING.new()
	dressing.name = "Landmarks"
	add_child(dressing)
	dressing.build(source, source_to_world, enemy_positions)
	source.free()
	resume_at(_spawn, SPAWN_YAW)
	_mount_entrances()
	_set_mouse(false)


func _mount_entrances() -> void:
	var entrances := ENTRANCES.new()
	entrances.name = "ArenaEntrances"
	add_child(entrances)
	entrances.build(self)
	var pose := TRAVEL.take_return_pose(get_tree())
	if not pose.is_empty():
		var position_on_ground: Vector3 = pose["position"]
		resume_at(world_to_source(position_on_ground), pose["yaw"])


func source_to_world(point: Vector2) -> Vector3:
	return _terrain.ground_position(point)


func world_to_source(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z) * TERRAIN.PIXELS_PER_METER


func resume_at(point: Vector2, yaw: float) -> void:
	_player.position = source_to_world(point) + Vector3.UP * 0.04
	_player.rotation.y = yaw
	_player.velocity = Vector3.ZERO
	_camera.rotation.x = -0.05


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE:
			_set_mouse(false)
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_M:
			_set_mouse(false)
			get_viewport().set_input_as_handled()
			get_tree().change_scene_to_file(MENU)
			return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_set_mouse(true)
		elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_ENTER:
			_set_mouse(true)
		return
	if event is InputEventMouseMotion:
		_player.rotate_y(-event.screen_relative.x * MOUSE_SENSITIVITY)
		_camera.rotation.x = clampf(_camera.rotation.x - event.screen_relative.y * MOUSE_SENSITIVITY, -1.36, 1.36)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		_set_mouse(false)


func _set_mouse(captured: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE
	_prompt.visible = not captured
	_crosshair.visible = captured


func _physics_process(delta: float) -> void:
	var motion := Vector3.ZERO
	var speed := WALK_SPEED
	_dash_left = maxf(0.0, _dash_left - delta)
	_dash_cooldown = maxf(0.0, _dash_cooldown - delta)
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var axes := Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
		motion = _player.basis * Vector3(axes.x, 0.0, axes.y)
		if _dash_cooldown <= 0.0 and Input.is_action_just_pressed(&"dash"):
			_dash_direction = motion.normalized() if motion.length_squared() > 0.0 else -_player.basis.z
			_dash_left = DASH_TIME
			_dash_cooldown = DASH_COOLDOWN
		if _dash_left > 0.0:
			motion = _dash_direction
			speed = DASH_SPEED
	_player.velocity.x = motion.x * speed
	_player.velocity.z = motion.z * speed
	_player.velocity.y -= GRAVITY * delta
	_player.move_and_slide()
	if _player.position.y < TERRAIN.SEA_LEVEL - 3.0:
		resume_at(_spawn, SPAWN_YAW)
