extends Node3D

const TRAVEL := preload("res://game/first_person/overworld_travel.gd")
const FOREST := preload("res://game/first_person/forest.gd")
const ENCOUNTER := preload("res://game/first_person/sandstone_encounter.gd")
const SIGN_FONT := preload("res://assets/fonts/m5x7/m5x7.ttf")
const FOREST_OPENING := Vector2(576.0, -1646.0)
const FOREST_RETURN := Vector2(576.0, -1510.0)
const SUNBOUND_RADIUS := 16.0
const SUNBOUND_SEAL_RADIUS := 2.38
const FOREST_HALF_WIDTH := 1.0

var sanctum: ENCOUNTER
var _source_to_world: Callable
var _ruins: Node3D
var _forest: Vector3
var _traveling := false


func build(source_to_world: Callable, sanctum_center: Vector2) -> void:
	_source_to_world = source_to_world
	_forest = _source_to_world.call(FOREST_OPENING)
	_build_sanctum(_source_to_world.call(sanctum_center))
	FOREST.add_gateway(self, _forest, 0.0)


func reset_sanctum() -> void:
	if sanctum != null:
		sanctum.queue_free()
		_ruins.remove_child(sanctum)
	sanctum = ENCOUNTER.new()
	sanctum.name = "Encounter"
	_ruins.add_child(sanctum)
	sanctum.build(SUNBOUND_RADIUS)


func check_forest(player: CharacterBody3D) -> void:
	var offset := player.global_position - _forest
	if not _traveling and absf(offset.x) < FOREST_HALF_WIDTH and absf(offset.z) < 0.35:
		_traveling = true
		var return_position: Vector3 = _source_to_world.call(FOREST_RETURN)
		TRAVEL.enter.call_deferred(get_tree(), TRAVEL.RAPTOR, return_position, PI, Vector3.ZERO, player.rotation.y)


func _build_sanctum(center: Vector3) -> void:
	_ruins = Node3D.new()
	_ruins.name = "SunboundSanctum"
	_ruins.position = center
	add_child(_ruins)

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
	var seal := CylinderMesh.new()
	seal.top_radius = SUNBOUND_SEAL_RADIUS
	seal.bottom_radius = SUNBOUND_SEAL_RADIUS
	seal.height = 0.08
	_mesh(_ruins, seal, dark_stone, Vector3.UP * 0.01)
	for radius: float in [1.15, SUNBOUND_SEAL_RADIUS - 0.10]:
		var rim := TorusMesh.new()
		rim.inner_radius = radius - 0.045
		rim.outer_radius = radius + 0.045
		rim.ring_segments = 40
		rim.rings = 8
		_mesh(_ruins, rim, bronze, Vector3.UP * 0.058)
	var segment := BoxMesh.new()
	segment.size = Vector3(0.064, 0.025, 0.83)
	for slot in 12:
		var angle := TAU * slot / 12.0
		var ray := Vector3.FORWARD.rotated(Vector3.UP, angle) * 1.71
		_mesh(_ruins, segment, bronze, ray + Vector3.UP * 0.06).rotation.y = angle

	var arch := Node3D.new()
	arch.position.x = -15.6
	arch.rotation.y = -PI * 0.5
	_ruins.add_child(arch)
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
