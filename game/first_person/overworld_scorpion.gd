extends RefCounted

const SOURCE := preload("res://game/enemies/behaviors/enemy_behavior_scorpion.gd")
const TERRAIN := preload("res://game/first_person/overworld_terrain.gd")
const POSES := preload("res://game/enemies/scorpion_pose_geometry.gd")
const STINGER_MASK := preload("res://assets/sprites/scorpion_tail_mask.png")
const BURROW_TRAIL := preload("res://assets/sprites/scorpion_burrow_trail.png")
const State = SOURCE.State
const SCALE := TERRAIN.PIXELS_PER_METER
# The east rig cell gives the forward extent on the ground plane. Project
# that reach along the locked heading so the target never depends on camera angle.
const TIP_REACH := (POSES.POSES[&"attack_e"][2].x - 64.0) / SCALE
const HIT_HEIGHT := 0.48
const MOVEMENT_EPSILON := 0.001
const TRAIL_GAP := 20.0 / SCALE
const TRAIL_LIFETIME := 0.60
const TRAIL_COUNT := 32
const SHELL_FACTOR := 0.20
const STINGER_DIRECTIONS := ["s", "se", "e", "ne", "n", "nw", "w", "sw"]

var state: int = State.BURIED
var _actor
var _tuning: EnemyBehaviorScorpion
var _time := 0.0
var _far := 0.0
var _sting_wait := 0.0
var _charge_wait := 0.0
var _pincer_wait := 0.0
var _aim := Vector3.BACK
var _remaining := 0.0
var _landed := false
var _charge_followup := false
var _initial_charge := false
var _pursue_after_bury := false
var _emerging_hop := false
var _extended_miss := false
var _warning: MeshInstance3D
var _stinger_ink: Sprite3D
var _trail: Array[Sprite3D] = []
var _trail_age := PackedFloat32Array()
var _trail_cursor := 0
var _trail_carry := 0.0


func _init(actor) -> void:
	_actor = actor
	_tuning = actor.definition.behavior as EnemyBehaviorScorpion
	var bar := BoxMesh.new()
	bar.size = Vector3(_charge_radius() * 2.0, 0.036, 1.0)
	_warning = actor.make_marker(bar, Color(0.94, 0.27, 0.29))
	_warning.name = "ChargeWarning"
	(_warning.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_stinger_ink = Sprite3D.new()
	_stinger_ink.name = "StingerWarning"
	_stinger_ink.texture = STINGER_MASK
	_stinger_ink.region_enabled = true
	_stinger_ink.pixel_size = actor.sprite.pixel_size
	_stinger_ink.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_stinger_ink.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_stinger_ink.hide()
	actor.sprite.add_child(_stinger_ink)

	_trail_age.resize(TRAIL_COUNT)
	for index in TRAIL_COUNT:
		var stamp := Sprite3D.new()
		stamp.texture = BURROW_TRAIL
		stamp.region_enabled = true
		stamp.pixel_size = 1.0 / SCALE
		stamp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		stamp.shaded = true
		stamp.top_level = true
		stamp.hide()
		actor.add_child(stamp)
		_trail.append(stamp)
		_trail_age[index] = TRAIL_LIFETIME
	_set_buried(true)


func alert(_at: Vector3) -> void:
	pass


func rally(_at: Vector3) -> void:
	pass


func is_engaged() -> bool:
	return state != State.BURIED


func is_targetable() -> bool:
	return state not in [State.BURIED, State.BURROW_RUSH, State.BURROW_PURSUIT]


func modify_damage(amount: int, area: bool) -> int:
	if not is_targetable():
		return 0
	if area or _stinger_grounded():
		return amount
	return maxi(1, roundi(amount * SHELL_FACTOR))


func on_damaged() -> void:
	if state == State.MISS_STUN:
		_extended_miss = true


func on_defeated() -> void:
	_warning.hide()
	_stinger_ink.hide()
	for stamp in _trail:
		stamp.hide()


func step(player: CharacterBody3D, camera: Camera3D, delta: float) -> void:
	_time += delta
	_sting_wait = maxf(0.0, _sting_wait - delta)
	_charge_wait = maxf(0.0, _charge_wait - delta)
	_pincer_wait = maxf(0.0, _pincer_wait - delta)

	var before: Vector3 = _actor.global_position
	var offset := (player.global_position - before).slide(Vector3.UP)
	var distance := offset.length() if absf(player.global_position.y - before.y) < 2.2 else INF
	var was_underground := state in [State.BURROW_RUSH, State.BURROW_PURSUIT]
	var moves_straight := state in [State.CHARGE, State.STING_HOP]
	var motion := _advance(player, offset, distance, delta)
	if not moves_straight:
		_actor.move_horizontal(motion, delta, state != State.BURROW_RUSH)
	_draw_trail(before, was_underground, delta)
	_draw_pose(camera, motion != Vector3.ZERO)


func _advance(player: CharacterBody3D, offset: Vector3, distance: float, delta: float) -> Vector3:
	match state:
		State.BURIED:
			if distance <= _tuning.wake_range / SCALE:
				_face(offset)
				_enter(State.BURROW_RUSH)
		State.BURROW_RUSH:
			var remain := distance - 180.0 / SCALE
			if remain <= MOVEMENT_EPSILON or _remaining <= MOVEMENT_EPSILON or distance == INF:
				_face(offset)
				_enter(State.EMERGE)
			else:
				var step_distance := minf(_tuning.dash_speed / SCALE * delta, minf(_remaining, remain))
				_remaining -= step_distance
				return _aim * step_distance / delta
		State.EMERGE:
			if _elapsed(_tuning.transition_time):
				if distance <= _tuning.sting_range / SCALE:
					_face(offset)
					_enter(State.STING_WINDUP)
				else:
					_enter(State.CHARGE_WINDUP)
		State.CHARGE_WINDUP:
			if _elapsed(_charge_windup_time()):
				if distance <= _tuning.sting_range / SCALE:
					_face(offset)
					_enter(State.STING_WINDUP)
				else:
					_enter(State.CHARGE)
		State.CHARGE:
			_charge(player, delta)
		State.STING_WINDUP:
			if _elapsed(SOURCE.STING_WINDUP):
				_begin_sting_hop(offset, distance, false)
		State.STING_HOP:
			var budget := minf(SOURCE.HOP_DISTANCE / SCALE / SOURCE.HOP_TIME * delta, _remaining)
			var traveled := _move_straight(budget)
			_remaining = maxf(0.0, _remaining - traveled)
			if _elapsed(SOURCE.HOP_TIME):
				_enter(State.STING_STRIKE)
		State.STING_STRIKE:
			var tip: Vector3 = _actor.global_position + _aim * TIP_REACH
			if not _landed and distance <= _tuning.sting_range / SCALE and _within_hit(player, tip, SOURCE.CHARGE_HIT_RADIUS / SCALE):
				_landed = _actor.damage_player(_tuning.sting_damage)
			if _elapsed(SOURCE.STRIKE_TIME):
				_enter(State.RECOVER if _landed else State.MISS_STUN)
		State.MISS_STUN:
			var duration := SOURCE.MISS_STUN_TIME + (SOURCE.MISS_HIT_BONUS if _extended_miss else 0.0)
			if _elapsed(duration):
				_enter(State.CHASE)
		State.RECOVER:
			if _elapsed(0.36):
				_enter(State.CHASE)
		State.CHASE:
			return _chase(offset, distance, delta)
		State.PINCER_WINDUP:
			if _elapsed(SOURCE.PINCER_WINDUP):
				_enter(State.PINCER_STRIKE)
		State.PINCER_STRIKE:
			if not _landed and distance <= _tuning.pincer_range / SCALE and offset.normalized().dot(_aim) >= 0.25:
				var origin: Vector3 = _actor.global_position + Vector3.UP * HIT_HEIGHT
				if _actor.clear(origin, player.global_position + Vector3.UP * HIT_HEIGHT):
					_landed = _actor.damage_player(_tuning.pincer_damage, _charge_followup)
			if _elapsed(SOURCE.STRIKE_TIME):
				_enter(State.PINCER_RECOVER)
		State.PINCER_RECOVER:
			if _elapsed(0.32):
				_enter(State.CHASE)
		State.BURY:
			if _elapsed(_tuning.transition_time):
				var pursue := _pursue_after_bury and distance <= _tuning.hide_range / SCALE
				_enter(State.BURROW_PURSUIT if pursue else State.BURIED)
		State.BURROW_PURSUIT:
			_far = _far + delta if distance > _tuning.hide_range / SCALE else 0.0
			if _far >= _tuning.hide_delay:
				_enter(State.BURIED)
			elif distance - _tuning.sting_range / SCALE <= MOVEMENT_EPSILON:
				_begin_sting_hop(offset, distance, true)
			elif distance <= _tuning.hide_range / SCALE:
				_face(offset)
				return _aim * minf(_tuning.burrow_speed / SCALE, (distance - _tuning.sting_range / SCALE) / delta)
	return Vector3.ZERO


func _chase(offset: Vector3, distance: float, delta: float) -> Vector3:
	_far = _far + delta if distance > _tuning.hide_range / SCALE else 0.0
	_face(offset)
	if _far >= _tuning.hide_delay:
		_pursue_after_bury = false
		_enter(State.BURY)
	elif distance > _tuning.charge_range / SCALE and distance <= _tuning.hide_range / SCALE:
		_pursue_after_bury = true
		_enter(State.BURY)
	elif distance <= _tuning.sting_range / SCALE and _sting_wait <= 0.0:
		_enter(State.STING_WINDUP)
	elif distance > _tuning.sting_range / SCALE and distance <= _tuning.charge_range / SCALE and _charge_wait <= 0.0:
		_enter(State.CHARGE_WINDUP)
	elif distance <= _tuning.pincer_range / SCALE and _pincer_wait <= 0.0:
		_charge_followup = false
		_enter(State.PINCER_WINDUP)
	elif distance > _tuning.pincer_range / SCALE and distance != INF:
		return _aim * float(_actor.speed)
	return Vector3.ZERO


func _charge(player: CharacterBody3D, delta: float) -> void:
	var origin: Vector3 = _actor.global_position
	var budget := minf(_tuning.dash_speed / SCALE * delta, _remaining)
	var moved := _move_straight(budget)
	_remaining = maxf(0.0, _remaining - moved)

	var point := origin
	if moved > 0.001:
		point = Geometry3D.get_closest_point_to_segment(player.global_position, origin, _actor.global_position)
	if not _landed and _within_hit(player, point, _charge_radius()):
		_landed = _actor.damage_player(_tuning.sting_damage)
	if _remaining <= 0.001 or moved < budget - 0.001:
		_charge_followup = _landed
		_face(player.global_position - _actor.global_position)
		_enter(State.PINCER_STRIKE)


func _move_straight(budget: float) -> float:
	var start: Vector3 = _actor.global_position
	var travel: float = _actor.clip_travel(_aim, budget)
	if travel <= 0.001:
		return 0.0
	_actor.move_and_collide(_aim * travel)
	_actor.apply_floor_snap()
	var end: Vector3 = _actor.global_position
	return maxf(0.0, (end - start).dot(_aim))


func _begin_sting_hop(offset: Vector3, distance: float, from_burrow: bool) -> void:
	_face(offset)
	_remaining = minf(SOURCE.HOP_DISTANCE / SCALE, maxf(0.0, distance - SOURCE.HOP_STOP_DISTANCE / SCALE))
	_emerging_hop = from_burrow
	_enter(State.STING_HOP)


func _enter(next: int) -> void:
	var was_targetable := is_targetable()
	state = next
	_time = 0.0
	_warning.hide()
	if was_targetable != is_targetable():
		_set_buried(not is_targetable())
	match state:
		State.BURIED, State.BURROW_PURSUIT:
			_far = 0.0
			_trail_carry = 0.0
		State.BURROW_RUSH:
			_remaining = _tuning.dash_distance / SCALE
			_trail_carry = 0.0
		State.EMERGE:
			_initial_charge = true
		State.CHARGE:
			_remaining = _actor.clip_travel(_aim, _tuning.dash_distance / SCALE)
			_charge_wait = _tuning.sting_gap
			_initial_charge = false
			_landed = false
		State.STING_WINDUP:
			_initial_charge = false
		State.STING_STRIKE:
			_sting_wait = _tuning.sting_gap
			_landed = false
		State.MISS_STUN:
			_extended_miss = false
		State.PINCER_STRIKE:
			_pincer_wait = _tuning.pincer_gap
			_landed = false


func _set_buried(buried: bool) -> void:
	_actor.set_body_active(not buried)
	_actor.sprite.visible = not buried


func _face(direction: Vector3) -> void:
	var flat := direction.slide(Vector3.UP)
	if flat.length_squared() > 0.001:
		_aim = flat.normalized()
		_actor.face(_aim)


func _elapsed(seconds: float) -> bool:
	return _time + 0.000001 >= seconds


func _charge_radius() -> float:
	# The first-person bodies use wider physical capsules than the source's
	# point-target query. Include that contact boundary in the warning and hit.
	return maxf(SOURCE.CHARGE_HIT_RADIUS / SCALE, float(_actor.radius) + 0.36)


func _charge_windup_time() -> float:
	return SOURCE.INITIAL_CHARGE_WINDUP if _initial_charge else SOURCE.CHARGE_WINDUP_TIME


func _stinger_grounded() -> bool:
	return state in [State.STING_STRIKE, State.MISS_STUN]


func _within_hit(player: CharacterBody3D, point: Vector3, radius: float) -> bool:
	var offset := player.global_position - point
	return absf(offset.y) <= 0.8 and offset.slide(Vector3.UP).length_squared() <= radius * radius \
		and _actor.clear(point + Vector3.UP * HIT_HEIGHT, player.global_position + Vector3.UP * HIT_HEIGHT)


func _draw_pose(camera: Camera3D, moving: bool) -> void:
	if not is_targetable():
		return
	var animation: StringName = &"walk" if moving else &"idle"
	var frame := -1
	var lift := 0.0
	var tint := Color.WHITE
	_stinger_ink.hide()
	match state:
		State.CHARGE_WINDUP, State.CHARGE:
			animation = &"pincer"
			frame = 1
			if state == State.CHARGE_WINDUP:
				_draw_charge_warning()
		State.EMERGE:
			animation = &"emerge"
		State.BURY:
			animation = &"bury"
		State.STING_WINDUP:
			animation = &"attack"
			frame = 0 if _time < 0.1 else 1
		State.STING_HOP:
			animation = &"attack"
			frame = 1
			lift = 12.0 / SCALE * sin(PI * clampf(_time / SOURCE.HOP_TIME, 0.0, 1.0))
		State.STING_STRIKE, State.MISS_STUN:
			animation = &"attack"
			frame = 2
			tint = Color(0.72, 1.0, 0.93)
		State.RECOVER:
			animation = &"attack"
			frame = 3 if _time < 0.18 else 4
		State.PINCER_WINDUP:
			animation = &"pincer"
			frame = 0 if _time < 0.1 else 1
		State.PINCER_STRIKE:
			animation = &"pincer"
			frame = 2
		State.PINCER_RECOVER:
			animation = &"pincer"
			frame = 3 if _time < 0.16 else 4
	_actor.pose(animation, camera, frame >= 0, frame, tint)
	_actor.sprite.position.y = lift
	if state == State.STING_WINDUP or (state == State.STING_HOP and _emerging_hop):
		_draw_stinger_warning(camera, frame)


func _draw_charge_warning() -> void:
	var origin: Vector3 = _actor.global_position + Vector3.UP * 0.06
	var reach: float = _actor.clip_travel(_aim, _tuning.dash_distance / SCALE)
	var start: Vector3 = _actor.wall_point(origin, origin - _aim * _charge_radius())
	var finish: Vector3 = _actor.wall_point(origin, origin + _aim * (reach + _charge_radius()))
	var ink := _warning.material_override as StandardMaterial3D
	ink.albedo_color.a = lerpf(0.22, 0.56, clampf(_time / _charge_windup_time(), 0.0, 1.0))
	_actor.place_line(_warning, start, finish)


func _draw_stinger_warning(camera: Camera3D, frame: int) -> void:
	var suffix := String(_actor.sprite.animation).trim_prefix("attack_")
	var direction := STINGER_DIRECTIONS.find(suffix)
	_stinger_ink.region_rect = Rect2(direction * 128, frame * 128, 128, 128)
	_stinger_ink.offset = _actor.sprite.offset
	var sprite_position: Vector3 = _actor.sprite.global_position
	var view := (camera.global_position - sprite_position).slide(Vector3.UP)
	_stinger_ink.position = view.normalized() * 0.012
	_stinger_ink.modulate = Color(1.0, 0.14, 0.08, 0.55 + 0.45 * (0.5 + 0.5 * sin(TAU * 5.0 * _time)))
	_stinger_ink.show()


func _draw_trail(previous: Vector3, moving_underground: bool, delta: float) -> void:
	for index in TRAIL_COUNT:
		if _trail_age[index] >= TRAIL_LIFETIME:
			continue
		_trail_age[index] += delta
		if _trail_age[index] >= TRAIL_LIFETIME:
			_trail[index].hide()
		else:
			_age_stamp(index)
	if not moving_underground:
		return
	var travel: Vector3 = (_actor.global_position - previous).slide(Vector3.UP)
	var distance := travel.length()
	if distance < 0.001 or distance > 64.0 / SCALE:
		return
	var direction := travel / distance
	var along := TRAIL_GAP - _trail_carry
	while along <= distance:
		var ground: Vector3 = _actor.ground_position(previous + direction * along)
		var basis := Basis(Vector3.UP, atan2(direction.x, direction.z) + PI * 0.5) * Basis(Vector3.RIGHT, -PI * 0.5)
		var stamp := _trail[_trail_cursor]
		stamp.global_transform = Transform3D(basis, ground + Vector3.UP * 0.035)
		_trail_age[_trail_cursor] = 0.0
		_age_stamp(_trail_cursor)
		stamp.show()
		_trail_cursor = (_trail_cursor + 1) % TRAIL_COUNT
		along += TRAIL_GAP
	_trail_carry = fmod(_trail_carry + distance, TRAIL_GAP)


func _age_stamp(index: int) -> void:
	var age := _trail_age[index]
	var frame := 0
	if age >= 0.45:
		frame = 3
	elif age >= 0.27:
		frame = 2
	elif age >= 0.12:
		frame = 1
	_trail[index].region_rect = Rect2(frame * 48, 0, 48, 32)
	_trail[index].modulate.a = 1.0 - age / TRAIL_LIFETIME
