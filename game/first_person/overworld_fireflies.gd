extends Node3D
## Presentation-only 3D counterpart to the overworld's 2D fireflies.
## Packs follow the same dusk response and slow, phase-shifted drift; each
## visible pack owns one OmniLight3D so actual terrain receives its glow.

const MAX_PACKS := 16
const FLIES_PER_PACK := 6
const MIN_SPACING := 4.5
const GLOW_COLOR := Color(0.77, 1.0, 0.36)

var terrain: Node3D
var grass_patches: Array[Dictionary] = []
var decor: Array[Dictionary] = []
var _anchors: Array[Vector3] = []
var _active: Array[int] = []
var _lights: Array[OmniLight3D] = []
var _flies: Array[Array] = []
var _time := 0.0
var _strength := 0.0
var _selection_time := 1.0
var _animation_time := 0.0
var _glow_texture: ImageTexture


func _ready() -> void:
	var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var radius := Vector2(x, y).distance_to(Vector2(15.5, 15.5)) / 15.5
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, pow(maxf(0.0, 1.0 - radius), 2.3)))
	_glow_texture = ImageTexture.create_from_image(image)
	for patch in grass_patches:
		_add_anchor(patch["at"])
	for item in decor:
		if item["kind"] == "tree":
			_add_anchor(item["at"] + Vector2(0, float(item["r"]) + 16.0))
	for _index in MAX_PACKS:
		var light := OmniLight3D.new()
		light.light_color = GLOW_COLOR
		light.light_energy = 0.0
		light.omni_range = 5.5
		light.omni_attenuation = 1.7
		light.shadow_enabled = false
		light.visible = false
		add_child(light)
		_lights.append(light)
		var pack: Array[Sprite3D] = []
		for _fly in FLIES_PER_PACK:
			var sprite := Sprite3D.new()
			sprite.texture = _glow_texture
			sprite.pixel_size = 0.008
			sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			sprite.shaded = false
			sprite.modulate = Color("efffb3")
			sprite.visible = false
			add_child(sprite)
			pack.append(sprite)
		_flies.append(pack)


func _add_anchor(point: Vector2) -> void:
	var world_point: Vector3 = terrain.ground_position(point)
	world_point.y += 0.65
	for existing in _anchors:
		if existing.distance_squared_to(world_point) < MIN_SPACING * MIN_SPACING:
			return
	_anchors.append(world_point)


func _process(delta: float) -> void:
	_time += delta
	_selection_time += delta
	_animation_time += delta
	if _animation_time < 1.0 / 30.0:
		return
	_animation_time = 0.0
	var clock := DayNightClock.find_clock(get_tree())
	_strength = 1.0 - smoothstep(0.30, 0.94, clock.tint_color().r) if clock != null else 0.0
	if not is_visible_in_tree() or _strength <= 0.001:
		_hide_all()
		_selection_time = 1.0
		return
	if _selection_time >= 0.2:
		_selection_time = 0.0
		_select_visible_packs()
	for i in _lights.size():
		var enabled := i < _active.size()
		var light := _lights[i]
		light.visible = enabled
		for sprite: Sprite3D in _flies[i]:
			sprite.visible = enabled
		if not enabled:
			continue
		var index := _active[i]
		light.position = _pack_position(index)
		light.light_energy = _strength * (0.65 + 0.3 * sin(_time * 1.4 + index))
		for fly in FLIES_PER_PACK:
			var pulse := 0.55 + 0.45 * sin(_time * 1.8 + float(index + fly) * 2.4)
			var sprite: Sprite3D = _flies[i][fly]
			sprite.position = _fly_position(index, fly)
			sprite.modulate.a = _strength * (0.35 + pulse * 0.65)
			sprite.scale = Vector3.ONE * (0.65 if fly % 3 == 0 else 0.42)


func _hide_all() -> void:
	_active.clear()
	for light in _lights:
		light.visible = false
	for pack in _flies:
		for sprite: Sprite3D in pack:
			sprite.visible = false


func _select_visible_packs() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		_active.clear()
		return
	var candidates: Array[int] = []
	for i in _anchors.size():
		var point := _anchors[i]
		if camera.is_position_behind(point) or camera.global_position.distance_squared_to(point) > 24.0 * 24.0:
			continue
		var screen := camera.unproject_position(point)
		if get_viewport().get_visible_rect().has_point(screen):
			candidates.append(i)
	candidates.sort_custom(func(a: int, b: int) -> bool:
		return camera.global_position.distance_squared_to(_anchors[a]) < camera.global_position.distance_squared_to(_anchors[b]))
	_active.assign(candidates.slice(0, MAX_PACKS))


func _pack_position(index: int) -> Vector3:
	var phase := float(index) * 2.39996
	return _anchors[index] + Vector3(sin(_time * 0.23 + phase) * 0.6, cos(_time * 0.19 + phase) * 0.4, 0.0)


func _fly_position(index: int, fly: int) -> Vector3:
	var phase := float(index) * 2.39996 + float(fly) * 1.618
	var center := _pack_position(index)
	return center + Vector3(sin(_time * 0.65 + phase) * 0.88,
		cos(_time * 0.31 + phase) * 0.12,
		cos(_time * 0.49 + phase * 1.7) * 0.65)
