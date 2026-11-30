extends Node3D

const TERRAIN := preload("res://game/first_person/overworld_terrain.gd")
const SIGN_FONT := preload("res://assets/fonts/m5x7/m5x7.ttf")
const VILLAGE_DOOR_HEIGHT := 1.42
const PALMS: Array[Texture2D] = [
	preload("res://assets/sprites/terrain/palm_1.png"),
	preload("res://assets/sprites/terrain/palm_2.png"),
]
const DRIFTWOOD: Array[Texture2D] = [
	preload("res://assets/sprites/terrain/driftwood_1.png"),
	preload("res://assets/sprites/terrain/driftwood_2.png"),
]
const WOOD := Color("#615044")
const DOOR := Color("#382c29")
const FOUNDATION := Color("#837a6a")
const PLASTER: Array[Color] = [Color("#c5ad83"), Color("#c5ae9c"), Color("#acb2a1")]
const ROOF: Array[Color] = [Color("#6f4840"), Color("#57625a"), Color("#785846")]
const HUB_STATIONS: Array[NodePath] = [^"BestiaryStation", ^"SpellDirectory", ^"ShopVendor"]
const HUB_TITLES: Array[String] = ["Bestiary", "Spell Directory", "Shop"]

var _ground_position: Callable
var _enemy_positions: Array[Vector3]
var _materials: Dictionary[Color, StandardMaterial3D] = {}
var _trunk_shape := CylinderShape3D.new()
var _solids := PackedVector3Array()
var hub_positions: Array[Vector3] = []


func build(source: Node2D, ground_position: Callable, enemy_positions: Array[Vector3]) -> void:
	_ground_position = ground_position
	_enemy_positions = enemy_positions
	_trunk_shape.radius = 0.15
	_trunk_shape.height = 2.0
	var ground := source.get_node("Ground") as OverworldGround
	_build_decor(ground)
	_build_hub(source.get_node("HubServices") as HubServices)
	_build_village(source.get_node("AbandonedVillage") as AbandonedVillage)


func _build_decor(ground: OverworldGround) -> void:
	var pieces: Dictionary[Vector2i, Array] = {}
	for item: Dictionary in ground.decor:
		var point: Vector2 = ground.tree_foot(item)
		if _near_enemy(_at(point), 1.4):
			continue
		var kind := Vector2i(TerrainPieces.Kind.BOULDER, clampi(int(float(item["r"]) - 8.0), 0, 7))
		var scale_factor := 1.0
		if item["kind"] == "tree":
			kind = ground.tree_piece(item)
			scale_factor = 1.55
			_trunk(_at(point), _trunk_shape)
		_place_piece(pieces, kind, point, scale_factor)
	for item: Dictionary in ground.scatter:
		_place_piece(pieces, Vector2i(item["kind"], item["v"]), item["foot"], 0.85)
	for patch: Dictionary in ground.grass_patches:
		var center: Vector2 = patch["at"]
		var radius: float = patch["r"]
		for index in 13:
			var angle := index * 2.39996323
			var point := center + Vector2.from_angle(angle) * radius * sqrt(float(index) / 13.0)
			_place_piece(pieces, Vector2i(TerrainPieces.Kind.TUFTS, index % 8), point, 1.45)
	var base := TerrainPieces.BASE.get_image()
	var top := TerrainPieces.TOP.get_image()
	for key: Vector2i in pieces:
		var rect := Rect2i(TerrainPieces.src(key.x, key.y))
		var image := base.get_region(rect)
		var overlay := top.get_region(rect)
		image.blend_rect(overlay, Rect2i(Vector2i.ZERO, rect.size), Vector2i.ZERO)
		_batch_piece(ImageTexture.create_from_image(image), pieces[key])

	for item: Dictionary in ground.beach_decor:
		var point: Vector2 = item["at"]
		var variation: int = item["v"]
		if item["kind"] == "palm":
			point.y += float(item["r"]) * 0.85
			_cutout(PALMS[variation], _at(point), 0.037)
			_trunk(_at(point), _trunk_shape)
		else:
			_cutout(DRIFTWOOD[variation], _at(point), 0.024)

	# The sand has fewer landmarks than the plains. Low rocks break the
	# horizon while leaving both northern approaches open.
	var rng := RandomNumberGenerator.new()
	rng.seed = 508
	var sanctuary := ground.get_parent().get_node("DesertStatueArena") as DesertStatueArena
	var forest_entry := ground.get_parent().get_node("ForestEntrance") as Node2D
	for index in 162:
		var point := Vector2(rng.randf_range(-1850.0, 2820.0), rng.randf_range(-1900.0, 70.0))
		if not ground.covers(point) or point.y > ground._desert_edge_y(point.x):
			continue
		if sanctuary.contains_footprint(point, 180.0) or point.distance_to(forest_entry.position) < 305.0:
			continue
		var radius := rng.randf_range(0.22, 1.50)
		var at := _at(point)
		if _near_enemy(at, radius + 0.9):
			continue
		var mesh := SphereMesh.new()
		mesh.radial_segments = 6
		mesh.rings = 2
		mesh.radius = radius
		mesh.height = radius * rng.randf_range(0.64, 1.44)
		var rock := _mesh(mesh, at, Color("#ae8f65").lerp(Color("#82634b"), rng.randf()))
		rock.rotation.y = rng.randf_range(0.0, TAU)
		rock.scale.z = rng.randf_range(0.64, 1.24)


func _near_enemy(at: Vector3, margin: float) -> bool:
	for enemy in _enemy_positions:
		if at.distance_squared_to(enemy) < margin * margin:
			return true
	return false


func _place_piece(pieces: Dictionary[Vector2i, Array], key: Vector2i, point: Vector2, scale_factor: float) -> void:
	if not pieces.has(key):
		pieces[key] = []
	var scale_vector := Vector3.ONE * scale_factor
	var placement := Transform3D(Basis.from_scale(scale_vector), _at(point))
	pieces[key].append(placement)


func _batch_piece(texture: Texture2D, instances: Array) -> void:
	var art_scale := TerrainPieces.ART_SCALE / TERRAIN.PIXELS_PER_METER
	var mesh := QuadMesh.new()
	mesh.size = TerrainPieces.CELL * art_scale
	mesh.center_offset.y = (TerrainPieces.FOOT.y - TerrainPieces.CELL.y * 0.5) * art_scale
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	material.billboard_keep_scale = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	material.alpha_scissor_threshold = 0.40
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material = material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = instances.size()
	for index in instances.size():
		batch.set_instance_transform(index, instances[index])
	var geometry := MultiMeshInstance3D.new()
	geometry.multimesh = batch
	geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(geometry)


func _cutout(texture: Texture2D, at: Vector3, pixel_size: float) -> void:
	var sprite := Sprite3D.new()
	sprite.texture = texture
	sprite.position = at + Vector3.UP * (texture.get_height() * pixel_size * 0.5)
	sprite.pixel_size = pixel_size
	sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.shaded = true
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sprite)


func _build_hub(hub: HubServices) -> void:
	var colors: Array[Color] = [Color("#667e5a"), Color("#486779"), Color("#a36b47")]
	for index in HUB_STATIONS.size():
		var station := hub.get_node(HUB_STATIONS[index]) as Node2D
		var at := _at(hub.position + station.position)
		hub_positions.append(at)
		_box(Vector3(2.5, 0.18, 1.75), at + Vector3.DOWN * 0.05, FOUNDATION)
		for x: float in [-1.02, 1.02]:
			for z: float in [-0.66, 0.66]:
				_box(Vector3(0.12, 2.35, 0.12), at + Vector3(x, 1.175, z), WOOD)
		_box(Vector3(2.65, 0.17, 2.0), at + Vector3.UP * 2.38, colors[index])
		_box(Vector3(2.48, 0.24, 0.12), at + Vector3(0.0, 2.22, 0.95), colors[index])
		_box(Vector3(2.15, 0.16, 0.55), at + Vector3(0.0, 0.91, 0.50), WOOD, true)
		_box(Vector3(2.09, 0.74, 0.11), at + Vector3(0.0, 0.45, 0.68), WOOD)
		_sign_text(HUB_TITLES[index], at + Vector3(0.0, 1.93, 0.71), 0.009)
	var arrival := _at((hub.get_parent().get_node("PlayerSpawn") as Marker2D).position)
	_wayfinding("NORTH  /  SUNBOUND & FOREST", arrival + Vector3(2.4, 0.0, -0.1))
	_wayfinding("WEST  /  ABANDONED VILLAGE", _at(hub.position + Vector2(-280, -55)))


func _build_village(village: AbandonedVillage) -> void:
	var footprints := village.footprints()
	for index in 6:
		var bounds := footprints[index]
		var point := _at(bounds.get_center())
		var variant := posmod(index + (1 if index >= 3 else 0), PLASTER.size())
		_house(point, bounds.size / TERRAIN.PIXELS_PER_METER, variant)

	var well := _at(footprints[6].get_center())
	_cylinder(0.73, 0.78, 0.87, well + Vector3.UP * 0.43, FOUNDATION)
	_cylinder(0.82, 0.82, 0.16, well + Vector3.UP * 0.89, Color("#ada892"))
	_cylinder(0.59, 0.59, 0.03, well + Vector3.UP * 0.98, Color("#314045"))
	_solid(well + Vector3.UP * 0.5, Vector3(1.4, 1.0, 1.4))
	for x: float in [-0.66, 0.66]:
		_box(Vector3(0.12, 1.58, 0.12), well + Vector3(x, 1.65, 0.0), WOOD)
	_gable(well, Vector2(1.84, 1.28), 2.37, 0.48, ROOF[0])

	var tower := _at(footprints[7].get_center())
	_box(Vector3(1.3, 2.8, 1.15), tower + Vector3.UP * 1.4, FOUNDATION, true)
	_box(Vector3(1.49, 0.16, 1.34), tower + Vector3.UP * 2.83, WOOD)
	for x: float in [-0.54, 0.54]:
		for z: float in [-0.48, 0.48]:
			_box(Vector3(0.14, 1.25, 0.14), tower + Vector3(x, 3.43, z), WOOD)
	_cylinder(0.19, 0.34, 0.45, tower + Vector3.UP * 3.60, Color("#b68b50"))
	_gable(tower, Vector2(1.58, 1.40), 4.0, 0.8, ROOF[1])

	for prop: Array in AbandonedVillage.prop_list():
		var texture := load("res://assets/sprites/village/prop_%s.png" % prop[0]) as Texture2D
		var point: Vector2 = village.position + (prop[1] as Vector2)
		if texture != null:
			_cutout(texture, _at(point), 0.023)
	_wayfinding("ABANDONED VILLAGE", _at(village.position + Vector2(338, 27)))


func _house(at: Vector3, footprint: Vector2, variant: int) -> void:
	var width := footprint.x
	var depth := footprint.y
	var eaves := 1.85 + float(variant) * 0.18
	var facade_z := depth * 0.5 + 0.022
	_box(Vector3(width, 0.32, depth), at + Vector3.UP * 0.16, FOUNDATION, true)
	_box(Vector3(width * 0.95, eaves - 0.29, depth * 0.94), at + Vector3.UP * (eaves + 0.29) * 0.5, PLASTER[variant], true)
	_box(Vector3(width + 0.10, 0.16, depth + 0.14), at + Vector3.UP * (eaves - 0.05), WOOD)
	for x: float in [-width * 0.47, width * 0.47]:
		_box(Vector3(0.12, eaves, 0.12), at + Vector3(x, eaves * 0.5, facade_z - 0.03), WOOD)
	_gable(at, Vector2(width + 0.28, depth + 0.26), eaves, 0.84 + float(variant) * 0.10, ROOF[variant])
	_box(Vector3(0.62, 1.25, 0.086), at + Vector3(0.0, 0.79, facade_z), DOOR)
	_box(Vector3(0.73, 0.14, 0.28), at + Vector3(0.0, 0.07, facade_z + 0.13), FOUNDATION)
	_box(Vector3(0.77, 0.10, 0.12), at + Vector3(0.0, VILLAGE_DOOR_HEIGHT + 0.05, facade_z), WOOD)
	for x: float in [-0.71, 0.71]:
		_box(Vector3(0.38, 0.48, 0.065), at + Vector3(x, 1.13, facade_z), DOOR)
		_box(Vector3(0.42, 0.075, 0.10), at + Vector3(x, 0.89, facade_z + 0.02), WOOD)
		_box(Vector3(0.40, 0.075, 0.08), at + Vector3(x, 1.12, facade_z + 0.035), WOOD).rotation.z = x * 0.46
	if variant != 1:
		_box(Vector3(0.27, 0.68, 0.38), at + Vector3(width * 0.27, eaves + 0.52, -0.30), FOUNDATION)


func _wayfinding(text: String, at: Vector3) -> void:
	_box(Vector3(0.12, 1.56, 0.12), at + Vector3.UP * 0.78, WOOD)
	_box(Vector3(2.24, 0.34, 0.11), at + Vector3.UP * 1.48, WOOD)
	_sign_text(text, at + Vector3(0.0, 1.49, 0.065), 0.0055)


func _sign_text(text: String, at: Vector3, pixel_size: float) -> void:
	var label := Label3D.new()
	label.text = text
	label.font = SIGN_FONT
	label.font_size = 30
	label.outline_size = 0
	label.pixel_size = pixel_size
	label.modulate = Color("#eee3bd")
	label.position = at
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	add_child(label)


func _gable(at: Vector3, footprint: Vector2, base_height: float, rise: float, color: Color) -> void:
	var width := footprint.x * 0.5
	var depth := footprint.y * 0.5
	var edge := Vector3(0, base_height, 0)
	var front_left := edge + Vector3(-width, 0.0, depth)
	var front_right := edge + Vector3(width, 0.0, depth)
	var back_left := edge + Vector3(-width, 0.0, -depth)
	var back_right := edge + Vector3(width, 0.0, -depth)
	var front_ridge := edge + Vector3(0.0, rise, depth)
	var back_ridge := edge + Vector3(0.0, rise, -depth)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for point: Vector3 in [
		front_left, front_ridge, front_right, back_right, back_ridge, back_left,
		back_left, back_ridge, front_ridge, back_left, front_ridge, front_left,
		front_right, front_ridge, back_ridge, front_right, back_ridge, back_right,
	]:
		surface.add_vertex(point)
	surface.generate_normals()
	_mesh(surface.commit(), at, color)


func _at(point: Vector2) -> Vector3:
	return _ground_position.call(point)


func _box(size: Vector3, at: Vector3, color: Color, solid := false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	if solid:
		_solid(at, size)
	return _mesh(mesh, at, color)


func _cylinder(top: float, bottom: float, height: float, at: Vector3, color: Color) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 0
	_mesh(mesh, at, color)


func _mesh(mesh: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
	if not _materials.has(color):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.9
		_materials[color] = material
	var prop := MeshInstance3D.new()
	prop.mesh = mesh
	prop.material_override = _materials[color]
	prop.position = at
	add_child(prop)
	return prop


func _solid(at: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	_body(at, shape)


func _trunk(at: Vector3, shape: CylinderShape3D) -> void:
	_body(at + Vector3.UP * shape.height * 0.5, shape)


func cover_spots(near: Vector3, reach: float) -> Array[Vector3]:
	var candidates: Array[Vector3] = []
	for at in _solids:
		if (at - near).slide(Vector3.UP).length_squared() <= reach * reach:
			candidates.append(at)
	return candidates


func _body(at: Vector3, shape: Shape3D) -> void:
	_solids.append(at)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var body := StaticBody3D.new()
	body.position = at
	body.add_child(collision)
	add_child(body)
