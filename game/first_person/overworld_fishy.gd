extends RefCounted

enum State { APPROACH, WINDUP, CAST, HOOKED, RECOVER }

const PIXELS_PER_METER := preload("res://game/first_person/overworld_terrain.gd").PIXELS_PER_METER
const CAST_CUE := preload("res://assets/audio/sfx/fishy_cast_v3.ogg")
const REEL_CUE := preload("res://assets/audio/sfx/fishy_reeling_v1.ogg")
const WINDUP_TINT := Color(0.86, 0.96, 1.0)

var state := State.APPROACH
var _actor
var _definition: EnemyDefinition
var _tuning: EnemyBehaviorFishy
var _engaged := false
var _elapsed := 0.0
var _cooldown := 0.6
var _club_cooldown := 0.0
var _tick_left := 0.0
var _rally_left := 0.0
var _stall_time := 0.0
var _reel_sound_left := 0.0
var _aim := Vector3.FORWARD
var _hook_head := Vector3.ZERO
var _flight_left := 0.0
var _warning: MeshInstance3D
var _line: MeshInstance3D
var _hook: AnimatedSprite3D
var _cast_sound: AudioStreamPlayer3D
var _reel_sound: AudioStreamPlayer3D


func _init(actor) -> void:
	_actor = actor
	_definition = actor.definition
	_tuning = _definition.behavior as EnemyBehaviorFishy
	var warning_mesh := BoxMesh.new()
	warning_mesh.size = Vector3(0.125, 0.045, 1.0)
	_warning = actor.make_marker(warning_mesh, WINDUP_TINT)
	var line_mesh := BoxMesh.new()
	line_mesh.size = Vector3(0.035, 0.035, 1.0)
	_line = actor.make_marker(line_mesh, Color(0.91, 0.83, 0.61))
	_hook = AnimatedSprite3D.new()
	_hook.sprite_frames = actor.sprite.sprite_frames
	_hook.pixel_size = 0.035
	_hook.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hook.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_hook.top_level = true
	_hook.hide()
	_hook.play(&"hook")
	actor.add_child(_hook)
	_cast_sound = _make_sound(CAST_CUE)
	_reel_sound = _make_sound(REEL_CUE)


func alert(_at: Vector3) -> void:
	_engaged = true


func rally(_at: Vector3) -> void:
	pass


func is_engaged() -> bool:
	return _engaged or state != State.APPROACH


func is_targetable() -> bool:
	return true


func modify_damage(amount: int, _area: bool) -> int:
	return amount


func on_defeated() -> void:
	_warning.hide()
	_hide_hook()
	_cast_sound.stop()
	_reel_sound.stop()


func step(player: CharacterBody3D, camera: Camera3D, delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	_club_cooldown = maxf(0.0, _club_cooldown - delta)
	_elapsed += delta
	if state == State.APPROACH:
		_approach(player, camera, delta)
		return
	_actor.move_horizontal(Vector3.ZERO, delta)
	match state:
		State.WINDUP:
			_windup(player, camera)
		State.CAST:
			_cast(player, camera, delta)
		State.HOOKED:
			_reel(player, camera, delta)
		State.RECOVER:
			_recover(camera, delta)


func _approach(player: CharacterBody3D, camera: Camera3D, delta: float) -> void:
	var offset: Vector3 = _flat(player.global_position - _actor.global_position)
	var distance := offset.length()
	var direction := offset.normalized()
	if distance <= _tuning.notice_radius / PIXELS_PER_METER:
		_engaged = true
	var home_offset: Vector3 = _flat(_actor.home - _actor.global_position)
	if _flat(player.global_position - _actor.home).length() > _tuning.leash_radius / PIXELS_PER_METER:
		_engaged = false
	var motion := Vector3.ZERO
	var used_club := false
	if _engaged:
		var reach := _tuning.hook_range / PIXELS_PER_METER
		var clear: bool = _actor.clear(_actor.ranged_origin(), _actor.player_center(player))
		if distance > reach * _tuning.engage_fraction or not clear:
			motion = direction * _actor.speed
		elif distance < _tuning.keep_away / PIXELS_PER_METER:
			motion = -direction * _actor.speed * 0.8
		if _club_cooldown <= 0.0:
			used_club = _actor.contact(player, _definition.contact_range / PIXELS_PER_METER, _definition.contact_damage)
			if used_club:
				_club_cooldown = _definition.contact_cooldown
		if _cooldown <= 0.0 and clear and distance <= reach * 0.95:
			state = State.WINDUP
			_elapsed = 0.0
			_windup(player, camera)
			return
	elif home_offset.length() > 6.0 / PIXELS_PER_METER:
		motion = home_offset.limit_length(_actor.speed * delta) / delta
	_actor.move_horizontal(motion, delta)
	if used_club or (_actor.sprite.animation == &"attack" and _actor.sprite.is_playing()):
		_actor.face(direction)
		_actor.pose(&"attack", camera)
	elif not motion.is_zero_approx():
		_actor.face(motion.normalized())
		_actor.pose(&"walk", camera)
	else:
		if _engaged:
			_actor.face(direction)
		_actor.pose(&"idle", camera)


func _windup(player: CharacterBody3D, camera: Camera3D) -> void:
	var origin: Vector3 = _actor.ranged_origin()
	if _elapsed < _tuning.aim_lock_at:
		var target: Vector3 = _actor.player_center(player)
		if not origin.is_equal_approx(target):
			_aim = origin.direction_to(target)
	if _elapsed < _tuning.windup_time:
		var end := origin + _aim * (_tuning.hook_range / PIXELS_PER_METER)
		_actor.place_line(_warning, origin, _actor.wall_point(origin, end))
		_cast_pose(&"cast", camera, WINDUP_TINT)
		return
	_warning.hide()
	state = State.CAST
	_hook_head = origin
	_flight_left = _tuning.hook_range / PIXELS_PER_METER
	_cast_sound.play()
	_cast_pose(&"cast_hold", camera)


func _cast(player: CharacterBody3D, camera: Camera3D, delta: float) -> void:
	var travel := minf(_flight_left, _tuning.hook_speed * delta / PIXELS_PER_METER)
	var next := _hook_head + _aim * travel
	var end: Vector3 = _actor.wall_point(_hook_head, next)
	var target: Vector3 = _actor.player_center(player)
	var nearest := end
	if not _hook_head.is_equal_approx(end):
		nearest = Geometry3D.get_closest_point_to_segment(target, _hook_head, end)
	_hook_head = end
	if nearest.distance_to(target) <= _tuning.hook_hit_radius / PIXELS_PER_METER and _actor.player_can_be_hooked() and _actor.clear(nearest, target):
		state = State.HOOKED
		_elapsed = 0.0
		_tick_left = 0.0
		_rally_left = 0.0
		_stall_time = 0.0
		_reel_sound_left = 0.0
		_draw_hook(target)
		_cast_pose(&"reel", camera)
		return
	_flight_left -= travel
	if not end.is_equal_approx(next) or _flight_left <= 0.001:
		_end_cast(camera)
	else:
		_draw_hook(end)
		_cast_pose(&"cast_hold", camera)


func _reel(player: CharacterBody3D, camera: Camera3D, delta: float) -> void:
	var stop_distance := _tuning.reel_stop / PIXELS_PER_METER
	var to_actor: Vector3 = _actor.global_position - player.global_position
	var distance := _flat(to_actor).length()
	var target: Vector3 = _actor.player_center(player)
	if distance <= stop_distance or _elapsed >= _tuning.hook_max_time or not _actor.clear(_actor.ranged_origin(), target):
		_end_cast(camera)
		return
	var speed := minf(_tuning.reel_speed / PIXELS_PER_METER, (distance - stop_distance) / delta)
	var moved: float = _actor.pull_player(_actor.global_position, speed, delta)
	if moved < 0.0:
		_end_cast(camera)
		return
	_stall_time = _stall_time + delta if moved < speed * delta * 0.2 else 0.0
	_draw_hook(_actor.player_center(player))
	_cast_pose(&"reel", camera)
	_tick_left -= delta
	if _tick_left <= 0.0:
		_tick_left = _tuning.tick_interval
		_actor.damage_player(_tuning.tick_damage, true)
		if not _actor.player_can_act():
			_end_cast(camera)
			return
	_rally_left -= delta
	if _rally_left <= 0.0:
		_rally_left = _tuning.rally_interval
		_actor.rally_nearby(player.global_position, _tuning.ally_radius / PIXELS_PER_METER, _tuning.rally_time)
	_reel_sound_left -= delta
	if _reel_sound_left <= 0.0:
		_reel_sound_left = REEL_CUE.get_length() + 0.25
		_reel_sound.play()
	if _stall_time >= _tuning.stall_time:
		_end_cast(camera)


func _end_cast(camera: Camera3D) -> void:
	state = State.RECOVER
	_elapsed = 0.0
	_cooldown = _tuning.cast_cooldown
	_reel_sound.stop()
	_draw_hook(_hook_head)
	_cast_pose(&"retract", camera)


func _recover(camera: Camera3D, delta: float) -> void:
	var origin: Vector3 = _actor.ranged_origin()
	_hook_head = _hook_head.move_toward(origin, _tuning.retract_speed * delta / PIXELS_PER_METER)
	if _hook_head.distance_to(origin) <= 1.0 / PIXELS_PER_METER:
		_hide_hook()
		if _elapsed >= _tuning.recover_time:
			state = State.APPROACH
	else:
		_draw_hook(_hook_head)
	_cast_pose(&"retract", camera)


func _cast_pose(animation: StringName, camera: Camera3D, tint := Color.WHITE) -> void:
	var facing := _flat(_aim).normalized()
	var viewer_direction := _flat(camera.global_position - _actor.global_position).normalized()
	var side := facing.dot(camera.global_basis.x)
	var front := facing.dot(viewer_direction)
	var suffix := ""
	if absf(front) >= absf(side):
		suffix = "_down" if front >= 0.0 else "_up"
	elif side < 0.0:
		suffix = "_left"
	_actor.face(facing)
	_actor.pose(StringName(String(animation) + suffix), camera, false, -1, tint)
	_actor.sprite.flip_h = false


func _draw_hook(at: Vector3) -> void:
	_hook_head = at
	_hook.global_position = at
	_hook.show()
	_actor.place_line(_line, _actor.ranged_origin(), at)


func _hide_hook() -> void:
	_hook.hide()
	_line.hide()


func _make_sound(stream: AudioStream) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.stream = stream
	voice.max_distance = 22.5
	voice.volume_db = -5.0
	_actor.add_child(voice)
	return voice


func _flat(value: Vector3) -> Vector3:
	return value.slide(Vector3.UP)
