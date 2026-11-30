extends Node3D

const TERRACES := preload("res://game/world/overworld_terraces.gd")
const PIXELS_PER_METER := 40.0
const CELL := 32
const TERRACE_HEIGHT := 1.65
const SEA_LEVEL := -2.75
const SAND_LEVEL := -2.50
const GROUND_SHADER := preload("res://game/first_person/overworld_ground.gdshader")
const WATER_SHADER := preload("res://game/first_person/overworld_water.gdshader")

var _terraces: TERRACES
var _shore: PackedVector2Array
var _grass: Array[Dictionary]
var _grass_cell_size: float


func build(source: Node2D) -> void:
	var ground := source.get_node("Ground") as OverworldGround
	var arena := source.get_node("DesertStatueArena") as DesertStatueArena
	# Match the 16 metre footprint used by the first-person Sanctum. The
	# source arena normally derives these values from the live Camera2D.
	arena.arena_radius = DesertStatueArena.MAX_LAYOUT_RADIUS
	arena.statue_radius = arena.arena_radius * 0.75
	arena.barrier_radius = arena.statue_radius - DesertStatue.BODY_RADIUS
	arena._sized = true

	ground.spawn = (source.get_node("PlayerSpawn") as Marker2D).position
	ground._collect_patrols(source)
	ground._build_patches()
	ground._build_decor()
	ground._build_beach_decor()
	(source.get_node("AbandonedVillage") as AbandonedVillage).shape_decor(ground)
	arena.shape_decor(ground)
	ground._build_tall_grass()
	_grass = ground.grass_patches
	_grass_cell_size = float((source.get_node("Terrain") as TerrainMap).cell_size)
	ground._build_scatter(source)
	_terraces = ground.terraces
	var beach := ground._blob(OverworldGround.BEACH_OUT)
	var south := PackedVector2Array([
		Vector2(-3000, 1700), Vector2(4000, 1700), Vector2(4000, 4000), Vector2(-3000, 4000),
	])
	var apron := Geometry2D.intersect_polygons(beach, south)
	_shore = Geometry2D.merge_polygons(ground.outline, apron[0])[0]
	_build_mesh(ground)
	_build_ocean()


func ground_position(point: Vector2) -> Vector3:
	return _point(point, Vector2i((point / float(CELL)).floor()))


func has_ground(point: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(point, _shore)


func in_grass(point: Vector2) -> bool:
	var cell := Vector2i((point / _grass_cell_size).floor())
	if _terraces.clear_ground.has(cell):
		return false
	var center := (Vector2(cell) + Vector2.ONE * 0.5) * _grass_cell_size
	for patch in _grass:
		var distance := center.distance_to(patch["at"])
		var radius: float = patch["r"]
		if distance <= radius and (distance <= radius * 0.75 or OverworldGround._hash01(cell.x, cell.y, 45) <= 0.60):
			return true
	return false


func _height(point: Vector2, cell: Vector2i) -> float:
	var path: Vector3 = _terraces.paths.get(cell, Vector3.ZERO)
	var base := lerpf(0.0, SAND_LEVEL, smoothstep(1810.0, 2230.0, point.y))
	if path == Vector3.ZERO:
		return base + float(_terraces.tops.get(cell, 0)) * TERRACE_HEIGHT
	var progress := path.y + path.z * (point.y / float(CELL) - cell.y)
	return base + (path.x - progress) * TERRACE_HEIGHT


func _point(point: Vector2, cell: Vector2i) -> Vector3:
	return Vector3(point.x / PIXELS_PER_METER, _height(point, cell), point.y / PIXELS_PER_METER)


func _build_mesh(ground: OverworldGround) -> void:
	var bounds := Rect2(_shore[0], Vector2.ZERO)
	var edge_cells: Dictionary[Vector2i, bool] = {}
	for index in _shore.size():
		var a := _shore[index]
		var b := _shore[(index + 1) % _shore.size()]
		bounds = bounds.expand(a)
		# The exact shoreline cuts the cells it crosses. Interior cells keep
		# their original grid so the terrace paths and rises align exactly.
		var first := Vector2i((a.min(b) / float(CELL)).floor())
		var last := Vector2i((a.max(b) / float(CELL)).floor())
		for y in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				edge_cells[Vector2i(x, y)] = true

	var floor := SurfaceTool.new()
	floor.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cliffs := SurfaceTool.new()
	cliffs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var color_cache: Dictionary[Vector2, Color] = {}
	var start := Vector2i((bounds.position / float(CELL)).floor())
	var end := Vector2i((bounds.end / float(CELL)).ceil())
	for y in range(start.y, end.y):
		for x in range(start.x, end.x):
			var cell := Vector2i(x, y)
			var a := Vector2(cell) * CELL
			var b := a + Vector2(CELL, 0)
			var c := a + Vector2(CELL, CELL)
			var d := a + Vector2(0, CELL)
			var corners := PackedVector2Array([a, b, c, d])
			if edge_cells.has(cell):
				for region in Geometry2D.intersect_polygons(corners, _shore):
					_ground_polygon(floor, ground, cell, region, color_cache)
			elif Geometry2D.is_point_in_polygon(a + Vector2.ONE * CELL * 0.5, _shore):
				_ground_polygon(floor, ground, cell, corners, color_cache)
				_terrace_side(cliffs, cell, cell + Vector2i.RIGHT, b, c)
				_terrace_side(cliffs, cell, cell + Vector2i.DOWN, c, d)

	var coast_barriers := PackedVector3Array()
	for index in _shore.size():
		var start_point := _shore[index]
		var end_point := _shore[(index + 1) % _shore.size()]
		var slices := maxi(1, ceili(start_point.distance_to(end_point) / CELL))
		for part in slices:
			var a := ground_position(start_point.lerp(end_point, float(part) / slices))
			var b := ground_position(start_point.lerp(end_point, float(part + 1) / slices))
			var c := Vector3(b.x, SEA_LEVEL - 0.35, b.z)
			var d := Vector3(a.x, SEA_LEVEL - 0.35, a.z)
			var stone := Color("#846753").srgb_to_linear()
			var sand := Color("#b2945d").srgb_to_linear()
			_quad(cliffs, a, b, c, d, stone.lerp(sand, 1.0 - smoothstep(-2.4, -1.0, (a.y + b.y) * 0.5)))
			coast_barriers.append_array(PackedVector3Array([
				a, b, b + Vector3.UP * 3.5, a, b + Vector3.UP * 3.5, a + Vector3.UP * 3.5,
			]))

	_add_surface("IslandGround", floor)
	_add_surface("CliffsAndTerraces", cliffs)
	_add_collision("ShoreBoundary", coast_barriers)


func _ground_polygon(surface: SurfaceTool, ground: OverworldGround, cell: Vector2i, polygon: PackedVector2Array, color_cache: Dictionary[Vector2, Color]) -> void:
	var indices := Geometry2D.triangulate_polygon(polygon)
	for index in indices:
		var point := polygon[index]
		if not color_cache.has(point):
			color_cache[point] = _ground_color(ground, point)
		surface.set_color(color_cache[point])
		surface.add_vertex(_point(point, cell))


func _ground_color(ground: OverworldGround, point: Vector2) -> Color:
	var lattice := point / float(DualGrid.CELL)
	var cell := Vector2i(lattice.floor())
	var fraction := lattice - Vector2(cell)
	var colors: Array[Color] = []
	for offset: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
		var tile := ground._lattice_type(cell.x + offset.x, cell.y + offset.y)
		if tile == DualGrid.T.WATER or tile == DualGrid.T.CLIFF:
			var is_sand := point.y >= ground._beach_edge_y(point.x) or point.y < ground._desert_edge_y(point.x)
			tile = DualGrid.T.SAND if is_sand else DualGrid.T.GRASS
		colors.append(OverworldGround.MAP_COLORS.get(tile, OverworldGround.GRASS))
	return colors[0].lerp(colors[1], fraction.x).lerp(colors[2].lerp(colors[3], fraction.x), fraction.y).srgb_to_linear()


func _terrace_side(surface: SurfaceTool, cell: Vector2i, other: Vector2i, a: Vector2, b: Vector2) -> void:
	var start := _point(a, cell)
	var finish := _point(b, cell)
	var next_finish := _point(b, other)
	var next_start := _point(a, other)
	if is_equal_approx(start.y, next_start.y) and is_equal_approx(finish.y, next_finish.y):
		return
	_quad(surface, start, finish, next_finish, next_start, Color("#796052").srgb_to_linear())


func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	for point: Vector3 in [a, b, c, a, c, d]:
		surface.set_color(color)
		surface.add_vertex(point)


func _add_surface(surface_name: String, surface: SurfaceTool) -> void:
	surface.generate_normals()
	var mesh := surface.commit()
	if mesh == null:
		return
	var material := ShaderMaterial.new()
	material.shader = GROUND_SHADER
	var geometry := MeshInstance3D.new()
	geometry.name = surface_name
	geometry.mesh = mesh
	geometry.material_override = material
	geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(geometry)
	_add_collision(surface_name + "Collision", mesh.get_faces())


func _add_collision(body_name: String, faces: PackedVector3Array) -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var body := StaticBody3D.new()
	body.name = body_name
	body.add_child(collision)
	add_child(body)


func _build_ocean() -> void:
	var water := PlaneMesh.new()
	water.size = Vector2(800.0, 800.0)
	var material := ShaderMaterial.new()
	material.shader = WATER_SHADER
	water.material = material
	var ocean := MeshInstance3D.new()
	ocean.name = "Ocean"
	ocean.mesh = water
	ocean.position.y = SEA_LEVEL
	ocean.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ocean)
