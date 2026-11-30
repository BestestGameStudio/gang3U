extends Node3D

const STATUE := preload("res://assets/models/desert_statue_phase_1.glb")
const GENERAL := preload("res://assets/models/sand_general_phase_2.glb")
const THROW_RELEASE := 1.17
const THROW_LENGTH := 2.14
const DEATH_HOLD := 1.41
const STATUE_HEALTH := 90
const RIG_LIGHT_LAYER := 2

var animation_player: AnimationPlayer
var health := STATUE_HEALTH
var possessed := false
var broken := false
var destroyed_once := false
var ring_position: Vector3
var hit_center: Vector3:
	get:
		return global_position + Vector3.UP * 1.45

var _rig: Node3D
var _halo: Node3D
var _general := false
var _hit_pending := false

func _ready() -> void:
	ring_position = position
	_set_rig(STATUE)
	animation_player.animation_finished.connect(_on_clip_finished)
	animation_player.play(&"idle")

	_halo = Node3D.new()
	_halo.position.y = 0.060
	var outline := _halo_ring(0.88, 1.16, Color("#492716"))
	outline.position.y = -0.024
	_halo.add_child(outline)
	_halo.add_child(_halo_ring(0.96, 1.08, Color("#ff9b3e")))
	_halo.hide()
	add_child(_halo)

func _halo_ring(inner_radius: float, outer_radius: float, color: Color) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner_radius
	mesh.outer_radius = outer_radius
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var ring := MeshInstance3D.new()
	ring.mesh = mesh
	ring.material_override = material
	ring.scale.y = 0.12
	return ring

func _set_rig(scene: PackedScene) -> void:
	_rig = scene.instantiate() as Node3D
	add_child(_rig)
	animation_player = _rig.get_node("AnimationPlayer") as AnimationPlayer
	for node in _rig.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		mesh.layers |= RIG_LIGHT_LAYER

func possess(value: bool) -> void:
	possessed = value
	_halo.visible = value and not _general

func become_general() -> void:
	remove_child(_rig)
	_rig.queue_free()
	_set_rig(GENERAL)
	_general = true
	rotation.y = 0.0
	possess(true)
	broken = false
	visible = true
	scale = Vector3.ONE
	animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	sample(&"idle", 0.0)

func throw_spear(direction: Vector3, fires_in: float, speed: float) -> void:
	var local_direction := basis.inverse() * direction
	var clip := &"throw_down"
	if absf(local_direction.x) > absf(local_direction.z):
		clip = &"throw_right" if local_direction.x > 0.0 else &"throw_left"
	elif local_direction.z < 0.0:
		clip = &"throw_up"
	animation_player.play(clip, -1.0, speed)
	animation_player.seek(maxf(THROW_RELEASE - fires_in * speed, 0.0), true)

func hurt() -> void:
	if String(animation_player.current_animation).begins_with("throw_") and animation_player.is_playing():
		_hit_pending = true
	else:
		animation_player.play(&"hurt")

func crumble() -> void:
	broken = true
	_hit_pending = false
	animation_player.play(&"death")

func rebuild() -> void:
	position = ring_position
	scale = Vector3.ONE
	visible = true
	broken = false
	health = STATUE_HEALTH
	animation_player.play(&"idle")

func _on_clip_finished(_clip: StringName) -> void:
	if broken:
		return
	animation_player.play(&"hurt" if _hit_pending else &"idle")
	_hit_pending = false

func face(direction: Vector3) -> void:
	if Vector2(direction.x, direction.z).length_squared() > 0.0001:
		_rig.rotation.y = atan2(direction.x, direction.z)

func sample(clip: StringName, time: float) -> void:
	if animation_player.current_animation != clip:
		animation_player.play(clip)
	animation_player.seek(minf(time, animation_player.get_animation(clip).length), true)
