extends Node3D

const GRASS := preload("res://assets/sprites/terrain/dualgrid_variants_grass.png")
const FOREST_WALL := preload("res://assets/sprites/forest/forest-wall.png")
const FOREST_CANOPY := preload("res://assets/sprites/forest/back-row.png")
const SIGN_FONT := preload("res://assets/fonts/m5x7/m5x7.ttf")
const UNDERGROWTH: Array[Texture2D] = [
	preload("res://assets/sprites/terrain/tallgrass_1.png"),
	preload("res://assets/sprites/terrain/tallgrass_2.png"),
	preload("res://assets/sprites/terrain/tallgrass_3.png"),
	preload("res://assets/sprites/terrain/tallgrass_4.png"),
	preload("res://assets/sprites/terrain/tallgrass_5.png"),
]

var _environment: Environment
var _lantern: OmniLight3D
var _light_energy := 1.35

func build(radius: float, camera: Camera3D) -> void:
	var sky_colors := ProceduralSkyMaterial.new()
	sky_colors.sky_top_color = Color("#060d22")
	sky_colors.sky_horizon_color = Color("#303d60")
	sky_colors.ground_horizon_color = sky_colors.sky_horizon_color
	sky_colors.ground_bottom_color = Color("#0b1225")
	sky_colors.sun_angle_max = 0.0
	var sky := Sky.new()
	sky.sky_material = sky_colors
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_SKY
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_color = Color("#748bbd")
	_environment.ambient_light_energy = 0.56
	_environment.fog_enabled = true
	_environment.fog_light_color = Color("#1a253e")
	_environment.fog_density = 0.024
	_environment.fog_height = 2.0
	_environment.fog_height_density = 0.055
	var world := WorldEnvironment.new()
	world.environment = _environment
	add_child(world)

	var moonlight := DirectionalLight3D.new()
	moonlight.light_color = Color("#9eb5ef")
	moonlight.light_energy = 0.38
	moonlight.rotation_degrees = Vector3(-43.0, -28.0, 0.0)
	add_child(moonlight)

	_lantern = OmniLight3D.new()
	_lantern.light_color = Color("#ffd69a")
	_lantern.light_energy = _light_energy
	_lantern.omni_range = 8.5
	_lantern.omni_attenuation = 1.35
	camera.add_child(_lantern)
	_lantern.position = Vector3(0.0, 0.30, 0.15)

	var ground := PlaneMesh.new()
	ground.size = Vector2(132.0, 132.0)
	var grass := StandardMaterial3D.new()
	var grass_image := GRASS.get_image()
	grass_image.generate_mipmaps()
	grass.albedo_texture = ImageTexture.create_from_image(grass_image)
	grass.albedo_color = Color("#739174")
	grass.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS_ANISOTROPIC
	grass.uv1_scale = Vector3(8.0, 64.0, 1.0)
	grass.roughness = 1.0
	_mesh(ground, grass, Vector3.ZERO)

	var rng := RandomNumberGenerator.new()
	rng.seed = 4312
	for row in 3:
		var distance := radius + 1.3 + row * 4.4
		var count := 16 + row * 4
		for index in count:
			var angle := TAU * (index + row * 0.38) / count
			var point := Vector3(sin(angle), 0.0, cos(angle)) * (distance + rng.randf_range(-0.45, 0.85))
			var band := _forest_band(row, index)
			band.position = point + Vector3.UP * (0.31 if row == 0 else 0.8 + (row - 1) * 1.35)
			band.rotation.y = angle + PI + rng.randf_range(-0.18, 0.18)
			var height := rng.randf_range(0.94, 1.22)
			band.scale = Vector3(1.44 if row == 0 else 1.10, height, 1.0)
			add_child(band)
	for index in 112:
		var angle := rng.randf_range(0.0, TAU)
		var distance := sqrt(rng.randf()) * radius
		var grass_tuft := Sprite3D.new()
		grass_tuft.texture = UNDERGROWTH[index % UNDERGROWTH.size()]
		grass_tuft.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		grass_tuft.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		grass_tuft.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		grass_tuft.pixel_size = rng.randf_range(0.017, 0.028)
		grass_tuft.shaded = true
		grass_tuft.position = Vector3(sin(angle) * distance, 0.10, cos(angle) * distance)
		add_child(grass_tuft)

	var moon := SphereMesh.new()
	moon.radius = 2.6
	moon.height = 5.2
	var moon_material := StandardMaterial3D.new()
	moon_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	moon_material.disable_fog = true
	moon_material.albedo_color = Color("#c7d6f0")
	_mesh(moon, moon_material, Vector3(-22.0, 15.0, -54.0))

	var star := QuadMesh.new()
	star.size = Vector2(0.15, 0.15)
	var star_material := StandardMaterial3D.new()
	star_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_material.disable_fog = true
	star_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	star_material.albedo_color = Color("#869abd")
	for index in 95:
		var angle := rng.randf_range(0.0, TAU)
		var point := Vector3(sin(angle) * 72.0, rng.randf_range(10.0, 66.0), cos(angle) * 72.0)
		var fleck := _mesh(star, star_material, point)
		fleck.scale *= rng.randf_range(0.45, 1.25)

func tick(delta: float, in_combat: bool) -> void:
	_light_energy = move_toward(_light_energy, 1.74 if in_combat else 1.35, delta * 0.85)
	_lantern.light_energy = _light_energy
	_environment.fog_density = move_toward(_environment.fog_density, 0.039 if in_combat else 0.024, delta * 0.03)

static func add_gateway(parent: Node3D, point: Vector3, yaw: float, is_exit := false) -> void:
	var gateway := Node3D.new()
	gateway.name = "ForestGateway"
	gateway.position = point
	gateway.rotation.y = yaw
	parent.add_child(gateway)

	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("#453b2c")
	var foliage := StandardMaterial3D.new()
	foliage.albedo_color = Color("#233e32")
	var crown := CylinderMesh.new()
	crown.top_radius = 0.15
	crown.bottom_radius = 1.22
	crown.height = 3.1
	crown.radial_segments = 7
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.19
	trunk.bottom_radius = 0.29
	trunk.height = 3.2
	trunk.radial_segments = 7
	for side: float in [-1.0, 1.0]:
		for index in 6:
			var position := Vector3(side * (1.8 + index * 1.2), 0.0, -0.37 * (index % 3))
			var height := 0.86 + 0.08 * (index % 4)
			_gateway_mesh(gateway, trunk, wood, position + Vector3.UP * 1.6 * height).scale.y = height
			_gateway_mesh(gateway, crown, foliage, position + Vector3.UP * 2.68 * height).scale.y = height
			_gateway_mesh(gateway, crown, foliage, position + Vector3.UP * 3.77 * height).scale = Vector3(0.78, height, 0.78)

	var sign_back := BoxMesh.new()
	sign_back.size = Vector3(2.93, 0.50, 0.18)
	_gateway_mesh(gateway, sign_back, wood, Vector3(0.0, 2.68, 0.0))
	var sign := Label3D.new()
	sign.text = "To the Overworld" if is_exit else "Forest Entrance"
	sign.font = SIGN_FONT
	sign.font_size = 72
	sign.outline_size = 10
	sign.pixel_size = 0.0029
	sign.modulate = Color("#ecdfb6")
	sign.position = Vector3(0.0, 2.68, 0.102)
	gateway.add_child(sign)

	if not is_exit:
		for side: float in [-1.0, 1.0]:
			var wall := StaticBody3D.new()
			wall.position = Vector3(side * 4.96, 1.46, -0.47)
			var barrier := BoxShape3D.new()
			barrier.size = Vector3(7.3, 3.2, 1.04)
			var collision := CollisionShape3D.new()
			collision.shape = barrier
			wall.add_child(collision)
			gateway.add_child(wall)

static func _gateway_mesh(parent: Node3D, shape: Mesh, material: Material, point: Vector3) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = point
	parent.add_child(mesh)
	return mesh

func _forest_band(row: int, index: int) -> Sprite3D:
	var trees := Sprite3D.new()
	if row == 0:
		trees.texture = FOREST_WALL
		trees.region_enabled = true
		trees.region_rect = Rect2(0 if index % 2 == 0 else 240, 4, 208, 60)
		trees.pixel_size = 0.043
	else:
		trees.texture = FOREST_CANOPY
		trees.pixel_size = 0.033
	trees.offset.y = trees.get_item_rect().size.y * 0.5 - 6.0
	trees.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	trees.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	trees.shaded = true
	trees.modulate = Color("#9ba8be") if row == 0 else Color("#7084a2")
	return trees

func _mesh(shape: Mesh, material: Material, point: Vector3) -> MeshInstance3D:
	var body := MeshInstance3D.new()
	body.mesh = shape
	body.material_override = material
	body.position = point
	add_child(body)
	return body
