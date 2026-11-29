extends Node3D

const WALL_SECTIONS := 24
const STONE_COLORS := [
	Color("#9b694c"), Color("#ae7a55"), Color("#b9845d"), Color("#9f704d"),
	Color("#b17f60"), Color("#a97658"),
]

const FLOOR_SHADER := """
shader_type spatial;

uniform float arena_radius = 16.0;
uniform vec3 sand : source_color = vec3(0.70, 0.52, 0.37);
uniform vec3 paving : source_color = vec3(0.56, 0.46, 0.37);
uniform vec3 engraving : source_color = vec3(0.38, 0.30, 0.24);

varying vec2 point;

float hash(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

float noise2(vec2 p) {
	vec2 tile = floor(p);
	vec2 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	return mix(
		mix(hash(tile), hash(tile + vec2(1.0, 0.0)), t.x),
		mix(hash(tile + vec2(0.0, 1.0)), hash(tile + vec2(1.0, 1.0)), t.x),
		t.y
	);
}

float dunes(vec2 p) {
	float distance_from_center = length(p);
	float dune_mask = smoothstep(arena_radius + 4.0, arena_radius + 20.0, distance_from_center);
	float ridges = sin(p.x * 0.20 + p.y * 0.12 + 0.8 * sin(p.y * 0.104));
	float rise = ridges * ridges * smoothstep(-0.6, 0.25, ridges) * 3.5;
	return dune_mask * (rise + noise2(p * 0.047) * 6.8);
}

void vertex() {
	point = VERTEX.xz;
	float height = dunes(point);
	VERTEX.y += height;
	NORMAL = normalize(vec3(
		height - dunes(point + vec2(0.3, 0.0)),
		0.3,
		height - dunes(point + vec2(0.0, 0.3))
	));
}

void fragment() {
	float radius = length(point);
	float angle = atan(point.y, abs(point.x) + 0.00001);
	float patches = noise2(point * 0.38);
	float stone_grain = noise2(point * 8.2);
	float sand_ripples = sin(point.x * 4.0 + point.y * 2.7 + 3.4 * noise2(point * 0.18));
	float paving_mask = 1.0 - smoothstep(arena_radius - 0.35, arena_radius + 0.20, radius + patches * 0.22);

	vec2 tiles = point / vec2(2.05, 1.36);
	tiles.x += mod(floor(tiles.y), 2.0) * 0.5;
	vec2 tile = floor(tiles);
	vec2 tile_edge = min(fract(tiles), 1.0 - fract(tiles));
	float joint = 1.0 - smoothstep(0.006, 0.024, min(tile_edge.x, tile_edge.y));
	joint *= 1.0 - smoothstep(0.018, 0.14, length(fwidth(tiles)));
	float tile_tone = hash(tile) - 0.5;
	vec3 stone_color = paving * (0.96 + 0.13 * tile_tone + 0.11 * patches + 0.09 * stone_grain);
	stone_color = mix(stone_color, engraving, joint * (0.18 + 0.22 * stone_grain));

	float outer_border = 1.0 - smoothstep(0.033, 0.080, abs(radius - arena_radius + 0.62));
	float inner_border = 1.0 - smoothstep(0.025, 0.062, abs(radius - arena_radius + 0.92));
	float statue_ring = 1.0 - smoothstep(0.025, 0.075, abs(radius - arena_radius * 0.75));
	float seal_outer = 1.0 - smoothstep(0.035, 0.082, abs(radius - 2.38));
	float seal_inner = 1.0 - smoothstep(0.025, 0.070, abs(radius - 1.15));
	float rays = 1.0 - smoothstep(0.045, 0.15, abs(sin(angle * 6.0)));
	rays *= smoothstep(1.26, 1.48, radius) * (1.0 - smoothstep(1.85, 2.28, radius));
	float seal = max(max(seal_outer, seal_inner), rays);
	float inlay = max(max(outer_border * 0.84, inner_border * 0.43), max(statue_ring * 0.34, seal * 0.58));
	stone_color = mix(stone_color, engraving, inlay * (1.0 - smoothstep(0.08, 0.34, fwidth(radius))));

	vec3 sand_color = sand * (0.94 + 0.08 * patches + 0.045 * stone_grain + sand_ripples * 0.021);
	ALBEDO = mix(sand_color, stone_color, paving_mask);
	ROUGHNESS = 1.0;
}
"""

const STONE_SHADER := """
shader_type spatial;

uniform vec4 stone_color : source_color;
varying vec3 point;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float bands = sin(point.y * 32.0 + sin(point.x * 1.8 + point.z * 1.3) * 0.9);
	float grain = sin(point.x * 23.0 + point.y * 25.0) * sin(point.z * 19.0 - point.y * 31.0);
	float layers = 1.0 - smoothstep(0.02, 0.09, fwidth(point.y));
	ALBEDO = stone_color.rgb * (0.95 + (bands * 0.035 + grain * 0.055) * layers);
	ROUGHNESS = 0.96;
}
"""

var _box := BoxMesh.new()


func build(radius: float) -> void:
	_add_lighting()
	_add_ground(radius)
	_add_ruins(radius)


func _add_lighting() -> void:
	var colors := ProceduralSkyMaterial.new()
	colors.sky_top_color = Color("#62859a")
	colors.sky_horizon_color = Color("#ddba91")
	colors.ground_horizon_color = colors.sky_horizon_color
	colors.ground_bottom_color = Color("#947457")
	colors.sky_curve = 0.22
	colors.sun_angle_max = 8.0
	colors.sun_curve = 0.18
	var sky := Sky.new()
	sky.sky_material = colors

	var atmosphere := Environment.new()
	atmosphere.background_mode = Environment.BG_SKY
	atmosphere.sky = sky
	atmosphere.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	atmosphere.ambient_light_color = Color("#d9d5cf")
	atmosphere.ambient_light_energy = 0.61
	atmosphere.fog_enabled = true
	atmosphere.fog_light_color = Color("#c89e75")
	atmosphere.fog_density = 0.009
	atmosphere.fog_sky_affect = 0.22
	var world := WorldEnvironment.new()
	world.environment = atmosphere
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#ffe5ca")
	sun.light_energy = 0.77
	sun.rotation_degrees = Vector3(-37.0, -37.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 46.0
	add_child(sun)


func _add_ground(radius: float) -> void:
	var ground := PlaneMesh.new()
	ground.size = Vector2.ONE * (radius + 73.0) * 2.0
	ground.subdivide_width = 100
	ground.subdivide_depth = 100
	var shader := Shader.new()
	shader.code = FLOOR_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("arena_radius", radius)

	var mesh := MeshInstance3D.new()
	mesh.name = "SandstoneFloor"
	mesh.mesh = ground
	mesh.material_override = material
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)


func _add_ruins(radius: float) -> void:
	var properties := Shader.new()
	properties.code = STONE_SHADER
	var stone: Array[ShaderMaterial] = []
	for color in STONE_COLORS:
		var material := ShaderMaterial.new()
		material.shader = properties
		material.set_shader_parameter("stone_color", color)
		stone.append(material)

	var rng := RandomNumberGenerator.new()
	rng.seed = 4139
	var wall_radius := radius + 1.45
	var section_width := wall_radius * 2.0 * tan(PI / WALL_SECTIONS)
	for section in WALL_SECTIONS:
		var angle := TAU * section / WALL_SECTIONS
		if absi(section - WALL_SECTIONS / 2) <= 1:
			continue
		var wall := Node3D.new()
		wall.position = Vector3(sin(angle), 0.0, cos(angle)) * wall_radius
		wall.rotation.y = angle
		add_child(wall)

		_block(wall, stone[0], Vector3(section_width, 0.29, 1.45), Vector3(0.0, 0.11, 0.0))
		var courses := rng.randi_range(1, 3)
		for course in courses:
			var width := section_width / 3.0
			var offset := 0.13 if course % 2 == 1 else 0.0
			for block in 3:
				var height := 0.46 + rng.randf_range(-0.025, 0.025)
				var center := Vector3(width * (block - 1) + offset, 0.46 + 0.48 * course, 0.0)
				_block(wall, stone[rng.randi_range(0, stone.size() - 1)], Vector3(width - 0.045, height, 1.1), center)
		if section % 3 == 1:
			_add_pier(wall, stone, 0.0, -0.03, 2.05 + rng.randf_range(0.15, 0.92))
		if section % 2 == 0:
			var debris := _block(wall, stone[0], Vector3(0.48, 0.29, 0.41), Vector3(-1.12, 0.13, -0.91))
			debris.rotation = Vector3(0.08, rng.randf_range(-0.8, 0.8), -0.23)

	_add_gate(stone, wall_radius)


func _add_gate(stone: Array[ShaderMaterial], wall_radius: float) -> void:
	var gate := Node3D.new()
	gate.name = "RuinedGate"
	gate.position = Vector3(0.0, 0.0, -wall_radius)
	add_child(gate)

	for side in [-1.0, 1.0]:
		_add_pier(gate, stone, side * 2.05, 0.0, 3.35)
		_add_pier(gate, stone, side * 4.72, 0.72, 2.26)
		_block(gate, stone[0], Vector3(2.4, 0.4, 1.45), Vector3(side * 3.91, 0.18, 0.0))
		var rubble := _block(gate, stone[3], Vector3(1.16, 0.54, 0.77), Vector3(side * 3.86, 0.28, 0.9))
		rubble.rotation = Vector3(0.20, side * -0.42, side * 0.15)

	for block in 9:
		var angle := (float(block) + 0.5) * PI / 9.0
		var arch_position := Vector3(cos(angle) * 2.05, 3.27 + sin(angle) * 2.05, 0.0)
		var arch_stone := _block(gate, stone[(block + 1) % stone.size()], Vector3(0.70, 0.67, 1.32), arch_position)
		arch_stone.rotation.z = angle - PI * 0.5


func _add_pier(
	parent: Node3D,
	stone: Array[ShaderMaterial],
	x: float,
	z: float,
	height: float,
) -> void:
	_block(parent, stone[0], Vector3(1.39, 0.34, 1.49), Vector3(x, 0.15, z))
	_block(parent, stone[1], Vector3(1.20, 0.21, 1.28), Vector3(x, 0.42, z))
	var shaft_height := height - 0.81
	for course in 4:
		var middle := 0.53 + (course + 0.5) * shaft_height / 4.0
		var taper := 1.0 - course * 0.047
		var size := Vector3(1.06 * taper, shaft_height / 4.0 - 0.018, 1.12 * taper)
		_block(parent, stone[course + 1], size, Vector3(x, middle, z))
	_block(parent, stone[0], Vector3(1.01, 0.10, 1.08), Vector3(x, height - 0.23, z))
	_block(parent, stone[2], Vector3(1.21, 0.18, 1.22), Vector3(x, height - 0.09, z))


func _block(parent: Node3D, material: Material, size: Vector3, at: Vector3) -> MeshInstance3D:
	var block := MeshInstance3D.new()
	block.mesh = _box
	block.material_override = material
	block.scale = size
	block.position = at
	parent.add_child(block)
	return block
