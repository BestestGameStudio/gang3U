extends Node3D

const TRAVEL := preload("res://game/first_person/overworld_travel.gd")
const FOREST := preload("res://game/first_person/forest.gd")
const STATUE := preload("res://assets/models/desert_statue_phase_1.glb")
const SIGN_FONT := preload("res://assets/fonts/m5x7/m5x7.ttf")
const SUNBOUND_CENTER := Vector2(576.0, -960.0)
const FOREST_OPENING := Vector2(576.0, -1646.0)
const FOREST_RETURN := Vector2(576.0, -1510.0)
const SOURCE_UNITS_PER_METER := 40.0
const SUNBOUND_SEAL_RADIUS := 2.38
const SUNBOUND_STATUE_RADIUS := 12.0
const FOREST_HALF_WIDTH := 1.0

var _source_to_world: Callable
var _player: CharacterBody3D
var _sunbound: Vector3
var _forest: Vector3
var _traveling := false


func build(world: Node3D) -> void:
	_source_to_world = Callable(world, "source_to_world")
	_player = world.get_node("Player") as CharacterBody3D
	_sunbound = _source_to_world.call(SUNBOUND_CENTER)
	_forest = _source_to_world.call(FOREST_OPENING)
	_build_sanctum()
	FOREST.add_gateway(self, _forest, 0.0)


func _physics_process(_delta: float) -> void:
	if _traveling or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	var player_position := _player.global_position
	var offset := Vector3(player_position.x - _sunbound.x, 0.0, player_position.z - _sunbound.z)
	if offset.length_squared() <= SUNBOUND_SEAL_RADIUS * SUNBOUND_SEAL_RADIUS:
		_traveling = true
		var outward := offset.normalized() if not offset.is_zero_approx() else Vector3.BACK
		var return_offset := Vector2(outward.x, outward.z) * (SUNBOUND_SEAL_RADIUS + 1.65) * SOURCE_UNITS_PER_METER
		var return_position: Vector3 = _source_to_world.call(SUNBOUND_CENTER + return_offset)
		var return_yaw := atan2(-outward.x, -outward.z)
		TRAVEL.enter.call_deferred(get_tree(), TRAVEL.SUNBOUND, return_position, return_yaw, offset, _player.rotation.y)
	elif absf(player_position.x - _forest.x) < FOREST_HALF_WIDTH and absf(player_position.z - _forest.z) < 0.35:
		_traveling = true
		var return_position: Vector3 = _source_to_world.call(FOREST_RETURN)
		TRAVEL.enter.call_deferred(get_tree(), TRAVEL.RAPTOR, return_position, PI, Vector3.ZERO, _player.rotation.y)


func _build_sanctum() -> void:
	var ruins := Node3D.new()
	ruins.name = "SunboundSanctum"
	ruins.position = _sunbound
	add_child(ruins)

	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color("#a77e58")
	stone.roughness = 0.93
	var dark_stone := StandardMaterial3D.new()
	dark_stone.albedo_color = Color("#74553e")
	dark_stone.roughness = 0.93
	var bronze := StandardMaterial3D.new()
	bronze.albedo_color = Color("#a87135")
	bronze.metallic = 0.5
	bronze.roughness = 0.55
	var plinth := CylinderMesh.new()
	plinth.top_radius = 0.74
	plinth.bottom_radius = 0.89
	plinth.height = 0.31
	plinth.radial_segments = 8
	for slot in 12:
		var angle := TAU * slot / 12.0
		var point := Vector3.FORWARD.rotated(Vector3.UP, angle) * SUNBOUND_STATUE_RADIUS
		_mesh(ruins, plinth, dark_stone, point + Vector3.UP * 0.14)
		var statue := STATUE.instantiate() as Node3D
		statue.position = point + Vector3.UP * 0.30
		statue.rotation.y = angle
		ruins.add_child(statue)
		var pose := statue.get_node("AnimationPlayer") as AnimationPlayer
		pose.play(&"idle")
		pose.advance(0.0)
		pose.pause()

	var seal := CylinderMesh.new()
	seal.top_radius = SUNBOUND_SEAL_RADIUS
	seal.bottom_radius = SUNBOUND_SEAL_RADIUS
	seal.height = 0.08
	_mesh(ruins, seal, dark_stone, Vector3.UP * 0.01)
	for radius: float in [1.15, SUNBOUND_SEAL_RADIUS - 0.10]:
		var rim := TorusMesh.new()
		rim.inner_radius = radius - 0.045
		rim.outer_radius = radius + 0.045
		rim.ring_segments = 40
		rim.rings = 8
		_mesh(ruins, rim, bronze, Vector3.UP * 0.058)
	var segment := BoxMesh.new()
	segment.size = Vector3(0.064, 0.025, 0.83)
	for slot in 12:
		var angle := TAU * slot / 12.0
		var ray := Vector3.FORWARD.rotated(Vector3.UP, angle) * 1.71
		_mesh(ruins, segment, bronze, ray + Vector3.UP * 0.06).rotation.y = angle

	var arch := Node3D.new()
	arch.position.x = -15.6
	arch.rotation.y = -PI * 0.5
	ruins.add_child(arch)
	var base := BoxMesh.new()
	base.size = Vector3(1.32, 0.42, 1.24)
	var block := BoxMesh.new()
	block.size = Vector3(0.90, 0.60, 1.03)
	for side: float in [-1.0, 1.0]:
		_mesh(arch, base, dark_stone, Vector3(side * 2.0, 0.20, 0.0))
		for course in 4:
			_mesh(arch, block, stone, Vector3(side * 2.0, 0.75 + course * 0.63, 0.0))
		_mesh(arch, base, dark_stone, Vector3(side * 2.0, 2.96, 0.0))
	var lintel := BoxMesh.new()
	lintel.size = Vector3(4.88, 0.58, 1.2)
	_mesh(arch, lintel, stone, Vector3(0.0, 3.43, 0.0))
	var sign := Label3D.new()
	sign.text = "Sunbound Sanctum"
	sign.font = SIGN_FONT
	sign.font_size = 84
	sign.outline_size = 12
	sign.pixel_size = 0.0033
	sign.modulate = Color("#f4d1a0")
	sign.position = Vector3(0.0, 3.45, 0.615)
	arch.add_child(sign)


func _mesh(parent: Node3D, shape: Mesh, material: Material, point: Vector3) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = point
	parent.add_child(mesh)
	return mesh
