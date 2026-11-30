extends RefCounted

enum State { IDLE, SEEK, DASH, HOLD, CHARGE, CHASE, FLANK, SEARCH }

const METERS := 1.0 / preload("res://game/first_person/overworld_terrain.gd").PIXELS_PER_METER
const SOURCE_COVER := preload("res://game/enemies/behaviors/enemy_behavior_cover.gd")
const ARRIVAL := 10.0 * METERS

var state := State.IDLE
var _actor
var _blue: bool
var _migrant: EnemyBehaviorMigrate
var _red: EnemyBehaviorIdleChase
var _contact_left := 0.0
var _action_left := 0.0
var _action := &"attack"
var _route_index := 0
var _route_direction := 1
var _rest_left := 0.0
var _engagement_origin: Vector3
var _cover := Vector3.INF
var _shelter := Vector3.INF
var _cover_left := 0.0
var _held_time := 0.0
var _unobserved_time := 0.0
var _stalled_time := 0.0
var _rock_left := 0.0
var _engaged_sticky := false
var _wander := Vector3.INF
var _wander_left := 0.0
var _travel_left := 0.0
var _last_seen := Vector3.INF
var _search_left := 0.0
var _flank := Vector3.INF
var _rng := RandomNumberGenerator.new()


func _init(actor, blue: bool) -> void:
	_actor = actor
	_blue = blue
	_migrant = actor.definition.behavior as EnemyBehaviorMigrate
	_red = actor.definition.behavior as EnemyBehaviorIdleChase
	_rng.seed = hash(actor.home)


func step(player: CharacterBody3D, camera: Camera3D, delta: float) -> void:
	_contact_left = maxf(0.0, _contact_left - delta)
	_action_left = maxf(0.0, _action_left - delta)
	var motion := _blue_step(player, camera, delta) if _blue else _red_step(player, delta)
	if not motion.is_zero_approx() and _action_left <= 0.0:
		_actor.face(motion)
	var moved: Vector3 = _actor.move_horizontal(motion, delta)
	if state in [State.SEEK, State.DASH] and not motion.is_zero_approx():
		_stalled_time = _stalled_time + delta if moved.length() < motion.length() * delta * 0.20 else 0.0
	var pose := &"idle" if moved.length_squared() < 0.000001 else &"walk"
	_actor.pose(_action if _action_left > 0.0 else pose, camera)


func alert(at: Vector3) -> void:
	if not _blue or state != State.IDLE:
		return
	_engagement_origin = _actor.global_position
	_cover = Vector3.INF
	_unobserved_time = 0.0
	_cover_left = 0.0
	_engaged_sticky = false
	state = State.SEEK
	_actor.face(at - _actor.global_position)


func rally(at: Vector3) -> void:
	if _blue:
		alert(at)


func peer_alert(at: Vector3) -> void:
	if _blue or state == State.CHASE:
		return
	var bearing := _offset(at, _actor.global_position)
	if bearing.length_squared() < 0.001:
		bearing = Vector3.RIGHT.rotated(Vector3.UP, _rng.randf() * TAU)
	_flank = _actor.ground_position(at + bearing.normalized() * _red.flank_ring * METERS)
	_travel_left = _distance(_flank) / _actor.speed * 2.0 + 1.0
	_wander = Vector3.INF
	state = State.FLANK


func is_engaged() -> bool:
	return state != State.IDLE


func is_targetable() -> bool:
	return true


func modify_damage(amount: int, _area: bool) -> int:
	return amount


func _blue_step(player: CharacterBody3D, camera: Camera3D, delta: float) -> Vector3:
	var at := player.global_position
	var sees: bool = _actor.sees_player(player)
	if state == State.IDLE and sees and _distance(at) <= _migrant.aggro_radius * METERS:
		alert(at)
	if state != State.IDLE and (not sees or _offset(_engagement_origin, at).length() > _migrant.leash_radius * METERS):
		state = State.IDLE
	if state == State.IDLE:
		return _migrate(delta)
	_cover_left = maxf(0.0, _cover_left - delta)
	var aimed := _offset(camera.global_position, _actor.global_position).normalized().dot((-camera.global_basis.z).slide(Vector3.UP).normalized()) >= SOURCE_COVER.AIM_CONE_COS
	if state in [State.SEEK, State.DASH, State.HOLD]:
		_unobserved_time = 0.0 if aimed else _unobserved_time + delta
		if _unobserved_time >= SOURCE_COVER.AWAY_CHARGE_TIME:
			state = State.CHARGE
	match state:
		State.CHARGE:
			if _swipe(player):
				state = State.CHASE
				_engaged_sticky = true
			return _toward(at, _actor.speed * SOURCE_COVER.FAST_MULT, delta)
		State.CHASE:
			if _cover_left <= 0.0 and (not _engaged_sticky or _distance(at) > SOURCE_COVER.RE_ENGAGE_DIST * METERS) and _pick_cover(at):
				state = State.SEEK
			else:
				return _chase(player, delta)
		State.HOLD:
			return _hold_cover(player, delta)
	if _cover == Vector3.INF and not _pick_cover(at):
		state = State.CHASE
		return _chase(player, delta)
	if _stalled_time >= SOURCE_COVER.STALL_TIME:
		state = State.CHASE
		_engaged_sticky = true
		_stalled_time = 0.0
		return _chase(player, delta)
	if _distance(_shelter) <= ARRIVAL:
		state = State.HOLD
		_held_time = 0.0
		_rock_left = SOURCE_COVER.ROCK_FIRST_DELAY
		_actor.face(at - _actor.global_position)
		return Vector3.ZERO
	var speed: float = _actor.speed * (SOURCE_COVER.FAST_MULT if state == State.DASH else 1.0)
	return _toward(_shelter, speed, delta)


func _migrate(delta: float) -> Vector3:
	if _actor.route.is_empty():
		return _toward(_actor.home, _actor.speed, delta)
	if _rest_left > 0.0:
		_rest_left -= delta
		return Vector3.ZERO
	var target: Vector3 = _actor.route[_route_index]
	if _distance(target) > _migrant.home_epsilon * METERS:
		return _toward(target, _actor.speed * _migrant.travel_fraction, delta)
	var next := _route_index + _route_direction
	if next < 0 or next >= _actor.route.size():
		_route_direction *= -1
		_rest_left = _migrant.rest_time
		next = _route_index + _route_direction
	_route_index = clampi(next, 0, _actor.route.size() - 1)
	return Vector3.ZERO


func _hold_cover(player: CharacterBody3D, delta: float) -> Vector3:
	var at := player.global_position
	_actor.face(at - _actor.global_position)
	if _cover_left <= 0.0:
		_cover_left = SOURCE_COVER.REPICK_INTERVAL
		if not _shielded(_actor.global_position, at):
			if _pick_cover(at):
				state = State.DASH
			else:
				state = State.CHASE
				return _chase(player, delta)
	_held_time += delta
	if state == State.HOLD and _held_time >= SOURCE_COVER.HOLD_RELOCATE_TIME:
		_held_time = 0.0
		if _pick_cover(at, true):
			state = State.DASH
	if state == State.DASH:
		return _toward(_shelter, _actor.speed * SOURCE_COVER.FAST_MULT, delta)
	_rock_left -= delta
	if _rock_left <= 0.0 and _distance(at) <= SOURCE_COVER.ROCK_RANGE * METERS:
		_rock_left = SOURCE_COVER.REPICK_INTERVAL
		if _actor.throw_rock(_actor.ranged_origin(), _actor.player_center(player)):
			_rock_left = SOURCE_COVER.ROCK_INTERVAL
			_play(&"ranged")
	return Vector3.ZERO


func _pick_cover(at: Vector3, other: bool = false) -> bool:
	_cover_left = SOURCE_COVER.REPICK_INTERVAL
	var origin: Vector3 = _actor.global_position
	var toward := _offset(origin, at)
	var best := Vector3.INF
	var best_shelter := Vector3.INF
	var best_score := INF
	var candidates: Array[Vector3] = _actor.cover_spots(origin, SOURCE_COVER.COVER_SEARCH_RADIUS * METERS)
	for candidate in candidates:
		if other and candidate.distance_squared_to(_cover) < 0.1:
			continue
		var distance := _distance(candidate)
		var direct := distance < toward.length() and _offset(origin, candidate).normalized().dot(toward.normalized()) >= SOURCE_COVER.COVER_CONE_COS
		if not direct and toward.length() > SOURCE_COVER.CLOSE_COVER_DIST * METERS:
			continue
		var away := _offset(at, candidate).normalized()
		for gap: float in [0.75, 1.2, 1.9]:
			var hold: Vector3 = _actor.ground_position(candidate + away * gap)
			if not _actor.has_ground(hold) or absf(hold.y - origin.y) > 0.7 or not _shielded(hold, at):
				continue
			# A hold point must be clear of the same obstacle that hides it.
			if not _actor.clear(hold + Vector3.UP * 0.45, hold + away * 0.38 + Vector3.UP * 0.45):
				continue
			var score := _distance(hold) + (0.0 if direct else 12.0)
			if score < best_score:
				best = candidate
				best_shelter = hold
				best_score = score
			break
	if best == Vector3.INF:
		return false
	_cover = best
	_shelter = best_shelter
	_stalled_time = 0.0
	return true


func _shielded(hold: Vector3, target: Vector3) -> bool:
	return not _actor.clear(hold + Vector3.UP * 0.56, target + Vector3.UP * 0.70)


func _red_step(player: CharacterBody3D, delta: float) -> Vector3:
	var at := player.global_position
	var distance := _distance(at)
	var sees: bool = _actor.sees_player(player)
	if state != State.CHASE and sees and distance <= _red.chase_enter_range * METERS:
		state = State.CHASE
		_actor.alert_reds(at, _red.alert_radius * METERS)
	if state == State.CHASE:
		if distance > _red.chase_exit_range * METERS and sees:
			state = State.IDLE
			_wander = Vector3.INF
		elif sees:
			_last_seen = at
			_travel_left = distance / _actor.speed * 2.0 + 1.0
			return _chase(player, delta)
		else:
			_travel_left -= delta
			if _last_seen != Vector3.INF and _distance(_last_seen) > ARRIVAL and _travel_left > 0.0:
				return _toward(_last_seen, _actor.speed, delta)
			_start_search(_last_seen if _last_seen != Vector3.INF and _travel_left > 0.0 else _actor.global_position)
	if state == State.FLANK:
		_travel_left -= delta
		if _distance(_flank) > ARRIVAL and _travel_left > 0.0:
			return _toward(_flank, _actor.speed, delta)
		_start_search(_actor.global_position)
	if state == State.SEARCH:
		_search_left -= delta
		if _search_left <= 0.0:
			state = State.IDLE
			_wander = Vector3.INF
		elif _wander == Vector3.INF:
			_wander = _pick_wander(_last_seen, _red.search_radius * METERS, false)
			_travel_left = _search_left
	if state == State.IDLE and _wander == Vector3.INF:
		_wander_left -= delta
		if _wander_left <= 0.0:
			_wander_left = _rng.randf_range(_red.idle_pick_min, _red.idle_pick_max)
			_wander = _pick_wander(_actor.global_position, _red.wander_radius * METERS, true)
			_travel_left = 1.0 + 2.0 * _red.wander_radius * METERS / _actor.speed
	if _wander != Vector3.INF:
		_travel_left -= delta
		if _distance(_wander) > ARRIVAL and _travel_left > 0.0:
			return _toward(_wander, _actor.speed * _red.stroll_fraction, delta)
		_wander = Vector3.INF
	return Vector3.ZERO


func _start_search(at: Vector3) -> void:
	state = State.SEARCH
	_last_seen = at
	_wander = Vector3.INF
	_search_left = _red.search_duration


func _pick_wander(center: Vector3, radius: float, cover_only: bool) -> Vector3:
	var cover: Array[Vector3] = []
	if cover_only:
		cover = _actor.cover_spots(center, radius)
	for i in _red.pick_attempts:
		var offset := Vector3.RIGHT.rotated(Vector3.UP, _rng.randf_range(0.0, TAU))
		var point := center + offset * _rng.randf_range(0.0, radius)
		if not cover.is_empty() and i % 2 == 0:
			point = cover[_rng.randi_range(0, cover.size() - 1)] + offset
		var goal: Vector3 = _actor.ground_position(point)
		if _offset(center, goal).length() <= radius and _actor.has_ground(goal) and (not cover_only or _actor.in_grass(goal) or (not cover.is_empty() and i % 2 == 0)):
			return goal
	return Vector3.INF


func _chase(player: CharacterBody3D, delta: float) -> Vector3:
	_swipe(player)
	return _toward(player.global_position, _actor.speed, delta, 0.20)


func _swipe(player: CharacterBody3D) -> bool:
	if _contact_left > 0.0:
		return false
	if not _actor.contact(player, _actor.definition.contact_range * METERS, _actor.definition.contact_damage):
		return false
	_actor.face(player.global_position - _actor.global_position)
	_contact_left = _actor.definition.contact_cooldown
	_play(&"attack")
	return true


func _play(animation: StringName) -> void:
	_action = animation
	_action_left = 0.34


func _toward(target: Vector3, speed: float, delta: float, stop: float = 0.0) -> Vector3:
	var offset := _offset(_actor.global_position, target)
	var travel := maxf(0.0, offset.length() - stop)
	return offset.normalized() * minf(speed, travel / maxf(delta, 0.001))


func _distance(to: Vector3) -> float:
	return _offset(_actor.global_position, to).length()


func _offset(from: Vector3, to: Vector3) -> Vector3:
	return (to - from).slide(Vector3.UP)
