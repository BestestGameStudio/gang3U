extends Node3D

const TERRAIN := preload("res://game/first_person/overworld_terrain.gd")
const ENEMY := preload("res://game/first_person/overworld_enemy.gd")
const SANCTUM := preload("res://game/first_person/sandstone_encounter.gd")
const FIRE_CAST := preload("res://assets/audio/sfx/fireball_cast_soft.ogg")
const IMPACT := preload("res://assets/audio/sfx/fireball_impact.ogg")
const LOADOUT: Array[Spell] = [
	preload("res://data/spells/fire_ball.tres"),
	preload("res://data/spells/mana_shot.tres"),
	preload("res://data/spells/water_shot.tres"),
]

class Shot:
	var sprite: AnimatedSprite3D
	var spell: Spell
	var direction: Vector3
	var turn_from: Vector3
	var turn_to: Vector3
	var turn_left: float
	var redirected := false
	var distance_left: float

var cooldowns := PackedFloat32Array([0.0, 0.0, 0.0])
var selected_slot := 0
var cast_flash := 0.0
var hit_flash := 0.0
var _held := PackedByteArray([0, 0])
var _repeat_held := false
var _shots: Array[Shot] = []
var _camera: Camera3D
var _caster_sound := AudioStreamPlayer.new()
var _impact_sound := AudioStreamPlayer.new()


func _init(camera: Camera3D) -> void:
	name = "Spells"
	_camera = camera
	_caster_sound.stream = FIRE_CAST
	_caster_sound.volume_db = -9.0
	_impact_sound.stream = IMPACT
	_impact_sound.volume_db = -12.0
	add_child(_caster_sound)
	add_child(_impact_sound)


func handle_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var slot := -1
		if event.button_index == MOUSE_BUTTON_LEFT:
			slot = 0
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			slot = 1
		if slot >= 0:
			_held[slot] = int(event.pressed)
			if event.pressed:
				_cast(slot)
	elif event is InputEventKey and not event.echo:
		if event.physical_keycode == KEY_Q and event.pressed:
			_cast(2)
		elif event.is_action(&"cast"):
			_repeat_held = event.pressed
			if _repeat_held:
				_cast(selected_slot)


func release_input() -> void:
	_held.fill(0)
	_repeat_held = false


func clear_shots() -> void:
	for shot in _shots:
		shot.sprite.queue_free()
	_shots.clear()


func reset() -> void:
	clear_shots()
	cooldowns.fill(0.0)
	cast_flash = 0.0
	hit_flash = 0.0
	selected_slot = 0


func step(player: CharacterBody3D, actors: Array[ENEMY], delta: float, trace_smoke: Callable, sanctum: SANCTUM = null) -> void:
	cast_flash = maxf(0.0, cast_flash - delta)
	hit_flash = maxf(0.0, hit_flash - delta)
	for slot in cooldowns.size():
		cooldowns[slot] = maxf(0.0, cooldowns[slot] - delta)
	for slot in _held.size():
		if _held[slot] != 0:
			_cast(slot)
	if _repeat_held and selected_slot != 2:
		_cast(selected_slot)

	for index in range(_shots.size() - 1, -1, -1):
		var shot := _shots[index]
		if shot.turn_left > 0.0:
			shot.turn_left = maxf(0.0, shot.turn_left - delta)
			var turn := 1.0 - shot.turn_left / shot.spell.redirect_curve_duration
			shot.direction = shot.turn_from.slerp(shot.turn_to, smoothstep(0.0, 1.0, turn)).normalized()
		var start := shot.sprite.position
		var travel := minf(shot.distance_left, shot.spell.projectile_speed * delta / TERRAIN.PIXELS_PER_METER)
		var block := PhysicsRayQueryParameters3D.create(start, start + shot.direction * travel, ENEMY.WORLD_MASK)
		block.hit_from_inside = true
		var wall := get_world_3d().direct_space_state.intersect_ray(block)
		var nearest := travel if wall.is_empty() else start.distance_to(wall["position"])
		var target: ENEMY
		var radius := shot.spell.radius / TERRAIN.PIXELS_PER_METER
		var landed := false
		if sanctum != null:
			var local_direction := sanctum.global_basis.inverse() * shot.direction
			var hit := sanctum.trace_magic(sanctum.to_local(start), local_direction, nearest, radius)
			if hit != null:
				nearest = hit.distance
				landed = true
				sanctum.resolve_magic.call_deferred(hit, roundi(shot.spell.damage))
		else:
			for actor in actors:
				if not is_instance_valid(actor):
					continue
				var hit := actor.spell_distance(start, shot.direction, radius)
				if hit < nearest:
					target = actor
					nearest = hit
		shot.sprite.position += shot.direction * nearest
		if sanctum == null:
			trace_smoke.call(start, shot.sprite.position, radius, shot.spell == LOADOUT[0])
		if target != null:
			landed = target.apply_damage(roundi(shot.spell.damage), player, _camera)
		_size_projectile(shot.sprite)
		shot.distance_left -= nearest
		if landed:
			_impact_sound.play()
			hit_flash = 0.14
		if landed or target != null or not wall.is_empty() or shot.distance_left <= 0.001:
			shot.sprite.queue_free()
			_shots.remove_at(index)


func _cast(slot: int) -> void:
	selected_slot = slot
	var spell := LOADOUT[slot]
	var origin := _camera.global_position
	var direction := -_camera.global_basis.z
	var reach := spell.range / TERRAIN.PIXELS_PER_METER
	if spell.recast_redirect:
		for index in range(_shots.size() - 1, -1, -1):
			var live := _shots[index]
			if live.spell == spell and not live.redirected:
				live.turn_from = live.direction
				live.turn_to = live.sprite.position.direction_to(origin + direction * reach)
				live.turn_left = spell.redirect_curve_duration
				live.redirected = true
				cast_flash = 0.18
				return
	if cooldowns[slot] > 0.0:
		return
	cooldowns[slot] = spell.cooldown
	cast_flash = 0.18
	if slot == 0:
		_caster_sound.play()
	var shot := Shot.new()
	shot.spell = spell
	shot.direction = direction
	shot.distance_left = reach
	shot.sprite = AnimatedSprite3D.new()
	shot.sprite.sprite_frames = spell.projectile_frames if spell.projectile_frames != null else Projectile.PROJECTILE_SPRITES
	shot.sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	shot.sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	shot.sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	shot.sprite.pixel_size = 1.0 / TERRAIN.PIXELS_PER_METER
	var animation := &"spin"
	if spell.projectile_frames == null:
		var size_factor := clampf(spell.radius / Projectile.SPRITE_RADIUS_DIVISOR, Projectile.SPRITE_SCALE_MIN, Projectile.SPRITE_SCALE_MAX)
		shot.sprite.pixel_size *= size_factor
		shot.sprite.offset = Projectile.SPRITE_HEAD_OFFSET
		animation = Projectile.sprite_anim_for(spell)
	shot.sprite.position = origin
	_size_projectile(shot.sprite)
	var cast_animation := StringName(String(animation) + "_start")
	if shot.sprite.sprite_frames.has_animation(cast_animation):
		shot.sprite.animation_finished.connect(shot.sprite.play.bind(animation), CONNECT_ONE_SHOT)
		shot.sprite.play(cast_animation)
	else:
		shot.sprite.play(animation)
	add_child.call_deferred(shot.sprite)
	_shots.append(shot)


func _size_projectile(sprite: AnimatedSprite3D) -> void:
	var distance := _camera.global_position.distance_to(sprite.position)
	sprite.scale = Vector3.ONE * clampf(distance / 1.25, 0.12, 1.0)
