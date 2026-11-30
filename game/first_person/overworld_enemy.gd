extends CharacterBody3D

signal defeated

enum Kind { ROAMER, RED_MUSTACHE, FISHY, SCORPION, DESERT_MUSTACHE }
enum State { ROAM, PURSUE, DEFEATED }

const TERRAIN := preload("res://game/first_person/overworld_terrain.gd")
const MUSTACHE := preload("res://game/first_person/overworld_mustache.gd")
const FISHY := preload("res://game/first_person/overworld_fishy.gd")
const SCORPION := preload("res://game/first_person/overworld_scorpion.gd")
const BESTIARY := preload("res://game/first_person/overworld_bestiary.gd")
const SCORPION_DIRECTIONS := [&"s", &"se", &"e", &"ne", &"n", &"nw", &"w", &"sw"]
const BESTIARY_IDS: Array[StringName] = [BESTIARY.MUSTACHE, BESTIARY.RED_MUSTACHE, BESTIARY.FISHY, BESTIARY.SCORPION, BESTIARY.DESERT_MUSTACHE]
const ENCOUNTER_RANGE := 9.0
const GRAVITY := 17.0
const WORLD_MASK := 1
const PLAYER_LAYER := 2
const ENEMY_LAYER := 4
const HURT_COLOR := Color(1.0, 0.52, 0.43)

var kind: Kind
var health: int
var state := State.ROAM
var home: Vector3
var definition: EnemyDefinition
var route: PackedVector3Array
var speed: float
var radius: float
var height: float
var slot: int
var sprite: AnimatedSprite3D
var behavior
var _world
var _player_chest: float
var _body_active := true
var _frame_offsets: Dictionary
var _facing := Vector3.BACK
var _pose_held := false
var _hurt_left := 0.0
var _blocked_left := 0.0
var _detour_left := 0.0
var _detour_angle := 0.0
var _rallied_left := 0.0
var _recorded_encounter := false
var _spell_hold := 0.0
var _reveal_left := 0.0
var _spell_reveal: MeshInstance3D


func configure(type: Kind, stats: EnemyDefinition, art: AnimatedSprite2D, at: Vector3, art_height: float, travel_route: PackedVector3Array, index: int, frame_offsets: Dictionary, world: Node3D, player_chest: float) -> void:
	kind = type
	definition = stats
	health = definition.max_hp
	speed = definition.speed / TERRAIN.PIXELS_PER_METER
	height = art_height
	radius = clampf(height * 0.20, 0.34, 0.86)
	route = travel_route
	slot = index
	_frame_offsets = frame_offsets
	_world = world
	_player_chest = player_chest
	home = at
	position = home
	collision_layer = ENEMY_LAYER
	collision_mask = WORLD_MASK | PLAYER_LAYER | ENEMY_LAYER
	floor_snap_length = 0.33
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = height * 0.79
	var shape := CollisionShape3D.new()
	shape.shape = capsule
	shape.position.y = capsule.height * 0.5
	add_child(shape)
	_build_art(art)
	match kind:
		Kind.FISHY:
			behavior = FISHY.new(self)
		Kind.SCORPION:
			behavior = SCORPION.new(self)
			var marker := SphereMesh.new()
			marker.radius = 0.16
			marker.height = 0.32
			_spell_reveal = make_marker(marker, Color(1.0, 0.78, 0.42))
			_spell_reveal.top_level = false
			_spell_reveal.position.y = 0.22
			(_spell_reveal.material_override as StandardMaterial3D).no_depth_test = true
		Kind.ROAMER, Kind.RED_MUSTACHE:
			behavior = MUSTACHE.new(self, kind == Kind.ROAMER)


func step(player: CharacterBody3D, camera: Camera3D, delta: float) -> void:
	if state == State.DEFEATED:
		return
	_spell_hold = maxf(_spell_hold - delta, 0.0)
	_reveal_left = maxf(_reveal_left - delta, 0.0)
	sprite.no_depth_test = _reveal_left > 0.0
	if _spell_reveal != null:
		_spell_reveal.visible = _reveal_left > 0.0 and not sprite.visible
	sprite.speed_scale = 0.0 if spells_hold_movement() else 1.0
	if spells_hold_movement():
		return
	if not _recorded_encounter and global_position.distance_squared_to(player.global_position) <= ENCOUNTER_RANGE ** 2:
		if clear(player_center(player), hit_center()):
			_record_encounter()
	_hurt_left = maxf(0.0, _hurt_left - delta)
	_rallied_left = maxf(0.0, _rallied_left - delta)
	_detour_left = maxf(0.0, _detour_left - delta)
	if behavior != null:
		var target: CharacterBody3D = _world.summon_target(self) if kind in [Kind.ROAMER, Kind.RED_MUSTACHE] else null
		behavior.step(target if target != null else player, camera, delta)
		state = State.PURSUE if behavior.is_engaged() else State.ROAM
	if _body_active and global_position.y < TERRAIN.SEA_LEVEL - 2.0:
		global_position = home
		velocity = Vector3.ZERO


func rally(at: Vector3, duration: float = 2.5) -> void:
	if state == State.DEFEATED:
		return
	_rallied_left = maxf(_rallied_left, duration)
	if behavior != null:
		behavior.rally(at)


func sees_player(player: CharacterBody3D, allow_rally: bool = true) -> bool:
	return (allow_rally and _rallied_left > 0.0) or _world.grass_can_see(global_position, player.global_position)


func is_engaged() -> bool:
	return state != State.DEFEATED and (behavior.is_engaged() if behavior != null else state == State.PURSUE)


func rally_nearby(at: Vector3, reach: float, duration: float = 2.5) -> void:
	_world.rally_enemies(self, at, reach, duration)


func alert_reds(at: Vector3, reach: float) -> void:
	_world.alert_reds(self, at, reach)


func cover_spots(at: Vector3, reach: float) -> Array[Vector3]:
	return _world.cover_spots(at, reach)


func in_grass(at: Vector3) -> bool:
	return _world.in_grass(at)


func throw_rock(from: Vector3, target: Vector3) -> bool:
	return _world.throw_enemy_rock(from, target)


func damage_player(amount: int, repeated: bool = false) -> bool:
	if _world.intercept_summon_attack(self, amount):
		return true
	return _world.apply_damage(amount, repeated)


func hold_for(seconds: float) -> void:
	_spell_hold = maxf(_spell_hold, seconds)


func reveal_for(seconds: float) -> void:
	_reveal_left = maxf(_reveal_left, seconds)


func spells_hold_movement() -> bool:
	return _spell_hold > 0.0 or _world.enemy_spells_held(global_position)


func is_spell_targetable() -> bool:
	return _is_targetable()


func player_can_be_hooked() -> bool:
	return _world.player_can_be_hooked()


func player_can_act() -> bool:
	return _world.player_can_act()


func pull_player(point: Vector3, pull_speed: float, delta: float) -> float:
	return _world.reel_toward(point, pull_speed, delta)


func ground_position(point: Vector3) -> Vector3:
	return _world.source_to_world(_world.world_to_source(point))


func has_ground(point: Vector3) -> bool:
	return _world.has_ground(point)


func set_body_active(active: bool) -> void:
	_body_active = active
	collision_layer = ENEMY_LAYER if active else 0
	collision_mask = WORLD_MASK | PLAYER_LAYER | ENEMY_LAYER if active else WORLD_MASK


func move_horizontal(motion: Vector3, delta: float, detour: bool = true) -> Vector3:
	var previous := global_position
	var desired := motion
	if detour and _detour_left > 0.0:
		desired = desired.rotated(Vector3.UP, _detour_angle)
	if detour and not desired.is_zero_approx() and not has_ground(previous + desired.normalized() * 0.45):
		desired = Vector3.ZERO
	velocity.x = desired.x
	velocity.z = desired.z
	velocity.y -= GRAVITY * delta
	move_and_slide()
	var moved := (global_position - previous).slide(Vector3.UP)
	if detour and motion.length_squared() > 0.01 and moved.length() < motion.length() * delta * 0.3:
		_blocked_left += delta
		if _blocked_left >= 0.22:
			_choose_detour(motion.normalized())
	else:
		_blocked_left = 0.0
	return moved


func _choose_detour(direction: Vector3) -> void:
	_blocked_left = 0.0
	_detour_left = 0.60
	var side := 1.0 if slot % 2 == 0 else -1.0
	for angle: float in [0.65 * side, -0.65 * side, 1.3 * side, -1.3 * side, 1.9 * side, -1.9 * side]:
		var try_direction := direction.rotated(Vector3.UP, angle)
		if clip_travel(try_direction, 0.8) >= 0.75 and has_ground(global_position + try_direction * 0.8):
			_detour_angle = angle
			return
	_detour_angle = 1.9 * side


func clip_travel(direction: Vector3, reach: float) -> float:
	var collision := KinematicCollision3D.new()
	var saved_mask := collision_mask
	collision_mask = WORLD_MASK
	var blocked := test_move(global_transform, direction * reach, collision)
	collision_mask = saved_mask
	return clampf(collision.get_travel().dot(direction), 0.0, reach) if blocked else reach


func contact(player: CharacterBody3D, reach: float, damage: int, repeated: bool = false) -> bool:
	var offset := player.global_position - global_position
	if offset.slide(Vector3.UP).length() > reach or absf(offset.y) > 0.85:
		return false
	if not clear(global_position + Vector3.UP * 0.48, player.global_position + Vector3.UP * 0.48):
		return false
	damage_player(damage, repeated)
	return true


func face(direction: Vector3) -> void:
	var planar := direction.slide(Vector3.UP)
	if not planar.is_zero_approx():
		_facing = planar.normalized()


func _build_art(art: AnimatedSprite2D) -> void:
	sprite = AnimatedSprite3D.new()
	sprite.sprite_frames = art.sprite_frames
	var idle := art.animation
	var visible_height := 1
	for frame in art.sprite_frames.get_frame_count(idle):
		var texture := art.sprite_frames.get_frame_texture(idle, frame)
		visible_height = maxi(visible_height, _frame_rect(texture).size.y)
	sprite.pixel_size = height / visible_height
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.shaded = true
	add_child(sprite)
	sprite.frame_changed.connect(_align_feet)
	sprite.animation_changed.connect(_align_feet)
	sprite.play(idle)
	var phase := absi(hash(home)) % art.sprite_frames.get_frame_count(idle)
	sprite.set_frame_and_progress(phase, 0.0)
	_align_feet()


func _frame_rect(texture: Texture2D) -> Rect2i:
	if not _frame_offsets.has(texture):
		_frame_offsets[texture] = texture.get_image().get_used_rect()
	return _frame_offsets[texture]


func _align_feet() -> void:
	var texture := sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame)
	var bounds := _frame_rect(texture)
	sprite.offset.y = bounds.end.y - texture.get_height() * 0.5


func pose(animation: StringName, camera: Camera3D, hold: bool = false, frame: int = -1, tint: Color = Color.WHITE) -> void:
	var anim := animation
	if _hurt_left > 0.10 and animation in [&"idle", &"walk"]:
		anim = &"hurt"
	sprite.modulate = HURT_COLOR if _hurt_left > 0.0 else tint
	if kind == Kind.SCORPION:
		var cameraward := (camera.global_position - global_position).slide(Vector3.UP).normalized()
		var angle := atan2(_facing.dot(cameraward.cross(Vector3.UP) * -1.0), _facing.dot(cameraward))
		var direction := posmod(roundi(angle / (TAU / 8.0)), 8)
		anim = StringName("%s_%s" % [anim, SCORPION_DIRECTIONS[direction]])
	else:
		var facing_side := _facing.dot(camera.global_basis.x)
		if absf(facing_side) > 0.09:
			sprite.flip_h = facing_side < 0.0
	if not sprite.sprite_frames.has_animation(anim):
		return
	if sprite.animation != anim or _pose_held != hold:
		sprite.play(anim)
		_pose_held = hold
		if hold:
			sprite.pause()
		else:
			sprite.set_frame_and_progress(0, 0.0)
	if hold:
		sprite.frame = maxi(0, frame)


func make_marker(mesh: Mesh, color: Color) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	var marker := MeshInstance3D.new()
	marker.mesh = mesh
	marker.material_override = material
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.top_level = true
	marker.hide()
	add_child(marker)
	return marker


func place_line(line: MeshInstance3D, from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 0.03:
		line.hide()
		return
	var forward := from.direction_to(to)
	var up := Vector3.UP if absf(forward.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	line.global_transform = Transform3D(Basis.looking_at(forward, up).scaled_local(Vector3(1.0, 1.0, length)), from.lerp(to, 0.5))
	line.show()


func hit_center() -> Vector3:
	return global_position + Vector3.UP * height * 0.5


func spell_distance(origin: Vector3, direction: Vector3, spell_radius: float) -> float:
	if not _is_targetable():
		return INF
	var closest := INF
	var hit_radius := maxf(radius, height * 0.26) + spell_radius
	for elevation: float in [0.31, 0.67]:
		var offset := global_position + Vector3.UP * height * elevation - origin
		var front := offset.dot(direction)
		var gap := hit_radius * hit_radius - (offset - direction * front).length_squared()
		if gap >= 0.0 and front + sqrt(gap) >= 0.0:
			closest = minf(closest, maxf(0.0, front - sqrt(gap)))
	return closest


func _is_targetable() -> bool:
	return state != State.DEFEATED and (behavior == null or behavior.is_targetable())


func apply_damage(amount: int, player: CharacterBody3D, camera: Camera3D, area: bool = false) -> bool:
	if not _is_targetable() or amount <= 0:
		return false
	_record_encounter()
	if behavior != null:
		amount = behavior.modify_damage(amount, area)
	health = maxi(0, health - amount)
	if health > 0:
		_hurt_left = 0.17
		if behavior != null:
			behavior.alert(player.global_position)
			if behavior.has_method("on_damaged"):
				behavior.on_damaged()
	else:
		state = State.DEFEATED
		sprite.speed_scale = 1.0
		sprite.no_depth_test = false
		if _spell_reveal != null:
			_spell_reveal.hide()
		if behavior != null and behavior.has_method("on_defeated"):
			behavior.on_defeated()
		set_deferred("collision_layer", 0)
		_hurt_left = 0.0
		sprite.show()
		pose(&"death", camera)
		sprite.animation_finished.connect(_fade_defeated, CONNECT_ONE_SHOT)
		defeated.emit()
	return true


func _record_encounter() -> void:
	if not _recorded_encounter:
		_recorded_encounter = true
		BESTIARY.record(BESTIARY_IDS[kind])


func _fade_defeated() -> void:
	var fade := create_tween()
	fade.tween_property(sprite, "modulate:a", 0.0, 0.6).set_delay(0.35)
	fade.tween_callback(queue_free)


func ranged_origin() -> Vector3:
	return global_position + Vector3.UP * height * 0.66


func player_center(player: CharacterBody3D) -> Vector3:
	return player.global_position + Vector3.UP * _player_chest


func clear(from: Vector3, to: Vector3) -> bool:
	return wall_point(from, to).is_equal_approx(to)


func wall_point(from: Vector3, to: Vector3) -> Vector3:
	if from.is_equal_approx(to):
		return to
	var query := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK)
	query.hit_from_inside = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.get("position", to)
