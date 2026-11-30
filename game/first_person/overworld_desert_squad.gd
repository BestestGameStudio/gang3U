extends Node3D

enum State { TRAVEL, SPREAD, THROW, WAIT_SMOKE, CHARGE, SMOKE_HOLD, SCATTER }

const ACTOR := preload("res://game/first_person/overworld_enemy.gd")
const METERS := 1.0 / preload("res://game/first_person/overworld_terrain.gd").PIXELS_PER_METER
const GRENADE_RANGE := 360.0 * METERS
const GRENADE_FLIGHT := 0.60
const GRENADE_ARC := 72.0 * METERS
const TRAVEL_SPEED := 65.0 * METERS
const CHARGE_PACE := 1.85
const FORMATION := [
	Vector2(-18, -12), Vector2(-74, 21), Vector2(35, 44), Vector2(-40, -60), Vector2(65, -28),
]
const WINDUP_COLOR := Color(1.0, 0.80, 0.52)


class Puff:
	var art: Sprite3D
	var start: Vector2
	var start_radius: float
	var start_velocity: Vector2
	var offset: Vector2
	var radius: float
	var velocity: Vector2


class Smoke:
	const LIFE := 14.0
	const SAMPLE_TIME := SmokeCloud.STEP
	const MAX_CLOUDS := SmokeCloud.MAX_CLOUDS
	const ATLAS := SmokeCloud.PUFF_ATLAS

	var origin: Vector3
	var time := LIFE
	var puffs: Array[Puff] = []
	var _clock := 0.0
	var _footprint := PackedVector2Array()
	var _dirty := true

	func _init(parent: Node3D) -> void:
		for y in range(-3, 4):
			for x in range(-4, 5):
				var index := x + 11 * y
				var point := Vector2(x * 48.0 + sin(index * 7.3) * 11.0, y * 44.0 + cos(index * 5.1) * 10.0)
				if (point / Vector2(230.0, 170.0)).length() > 1.0:
					continue
				var puff := Puff.new()
				puff.start = point * METERS
				puff.start_radius = (34.0 + fposmod(index * 7.1, 10.0)) * METERS
				puff.start_velocity = Vector2(sin(index) * 4.0, -3.0) * METERS
				puff.art = Sprite3D.new()
				puff.art.texture = ATLAS
				puff.art.region_enabled = true
				puff.art.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				puff.art.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				puff.art.hide()
				parent.add_child(puff.art)
				puffs.append(puff)

	func land(at: Vector3, ground: Callable) -> void:
		origin = at
		time = 0.0
		_clock = 0.0
		_dirty = true
		for puff in puffs:
			puff.offset = puff.start
			puff.radius = puff.start_radius
			puff.velocity = puff.start_velocity
		_draw(ground)

	func step(delta: float, ground: Callable) -> void:
		if time >= LIFE:
			return
		time += delta
		_clock += delta
		if _clock < SAMPLE_TIME and time < LIFE:
			return
		_clock = fmod(_clock, SAMPLE_TIME)
		_dirty = true
		for puff in puffs:
			puff.offset += puff.velocity * SAMPLE_TIME
			puff.radius = maxf(0.0, puff.radius - 0.06 * METERS)
		_draw(ground)

	func alive() -> bool:
		if time >= LIFE:
			return false
		for puff in puffs:
			if puff.radius >= 5.0 * METERS:
				return true
		return false

	func contains(at: Vector3) -> bool:
		if not alive():
			return false
		if _dirty:
			var points := PackedVector2Array()
			for puff in puffs:
				if puff.radius < 5.0 * METERS:
					continue
				for i in 8:
					points.append(puff.offset + Vector2.from_angle(float(i) * TAU / 8.0) * puff.radius)
			_footprint = Geometry2D.convex_hull(points) if not points.is_empty() else PackedVector2Array()
			_dirty = false
		return _footprint.size() >= 3 and Geometry2D.is_point_in_polygon(Vector2(at.x - origin.x, at.z - origin.z), _footprint)

	func refuge(index: int) -> Vector3:
		var live: Array[Puff] = []
		for puff in puffs:
			if puff.radius >= 5.0 * METERS:
				live.append(puff)
		if live.is_empty():
			return origin
		var point := live[(index * 11 + int(live.size() / 2.0)) % live.size()].offset
		return origin + Vector3(point.x, 0.0, point.y)

	func trace(start: Vector3, finish: Vector3, radius: float, heat: bool, ground: Callable) -> void:
		if not alive():
			return
		var changed := false
		for puff in puffs:
			if puff.radius < 5.0 * METERS:
				continue
			var at := puff.art.position
			var nearest := Geometry3D.get_closest_point_to_segment(at, start, finish) if not start.is_equal_approx(finish) else start
			if at.distance_to(nearest) < radius + puff.radius * 0.55:
				puff.radius = maxf(0.0, puff.radius - (24.0 if heat else 15.0) * METERS)
				var away := Vector2(at.x - nearest.x, at.z - nearest.z).normalized()
				puff.velocity = (puff.velocity + away * 35.0 * METERS).limit_length(120.0 * METERS)
				changed = true
		if changed:
			_dirty = true
			_draw(ground)

	func _draw(ground: Callable) -> void:
		var alpha := clampf((LIFE - time) / 2.0, 0.0, 1.0)
		var frame := int(time / 0.22) % 4
		for puff in puffs:
			puff.art.visible = time < LIFE and puff.radius >= 5.0 * METERS
			if puff.art.visible:
				var point := Vector2(origin.x, origin.z) + puff.offset
				puff.art.position = ground.call(point / METERS) + Vector3.UP * puff.radius * 0.81
				puff.art.pixel_size = puff.radius / 32.0
				puff.art.region_rect = Rect2(frame * 64.0, 0.0, 64.0, 64.0)
				puff.art.modulate.a = alpha


class Member:
	var index: int
	var contact_left := 0.0
	var action_left := 0.0
	var action := &"attack"
	var shift_left := 0.0
	var shift := Vector3.ZERO
	var pace := 1.0
	var rng := RandomNumberGenerator.new()


var members: Array[ACTOR] = []
var effects := Node3D.new()
var state := State.TRAVEL
var thrower: ACTOR
var _member_state: Dictionary[ACTOR, Member] = {}
var _ground: Callable
var _route := PackedVector3Array()
var _travel_center: Vector3
var _route_index := 1
var _approach: float
var _disengage: float
var _standoff: float
var _spread_time: float
var _throw_time: float
var _outside_time: float
var _rearm_time: float
var _scatter_time: float
var _spread_angle: float
var _clock := 0.0
var _age := 0.0
var _rearm := 0.0
var _outside := 0.0
var _next_slot := 0
var _grenade := Sprite3D.new()
var _grenade_from: Vector3
var _grenade_target: Vector3
var _flight_left := 0.0
var _clouds: Array[Smoke] = []
var _next_cloud := 0
var _active_smoke: Smoke
var _scatter_origin: Vector3


func _init(source: DesertMustacheGroup, origin: Vector2, ground: Callable) -> void:
	name = "DesertSquad"
	_ground = ground
	_travel_center = ground.call(origin)
	for point in source.travel_points:
		_route.append(ground.call(origin + point))
	_approach = source.approach_range * METERS
	_disengage = source.disengage_range * METERS
	_standoff = source.keep_distance * METERS
	_spread_time = source.spread_seconds
	_throw_time = source.throw_windup
	_outside_time = source.outside_seconds
	_rearm_time = source.launch_cooldown
	_scatter_time = source.scatter_seconds
	_grenade.texture = Smoke.ATLAS
	_grenade.region_enabled = true
	_grenade.region_rect = Rect2(0.0, 0.0, 64.0, 64.0)
	_grenade.pixel_size = 0.35 / 64.0
	_grenade.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_grenade.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_grenade.name = "Grenade"
	_grenade.hide()
	effects.name = "DesertSmoke"
	effects.add_child(_grenade)
	for i in Smoke.MAX_CLOUDS:
		_clouds.append(Smoke.new(effects))


func register(actor: ACTOR) -> void:
	var member := Member.new()
	member.index = members.size()
	member.rng.seed = 2909 + member.index * 7919
	_member_state[actor] = member
	members.append(actor)
	actor.tree_exiting.connect(_forget.bind(actor, member.index), CONNECT_ONE_SHOT)


func _forget(actor: ACTOR, slot: int) -> void:
	_member_state.erase(actor)
	members[slot] = null
	if thrower == actor:
		thrower = null


func step(player: CharacterBody3D, camera: Camera3D, delta: float) -> void:
	_age += delta
	_clock += delta
	_rearm = maxf(0.0, _rearm - delta)
	for cloud in _clouds:
		cloud.step(delta, _ground)
	var landed := _step_grenade(delta)
	var nearest := INF
	var leader: ACTOR
	for member in members:
		if not _alive(member):
			continue
		if leader == null:
			leader = member
		if member.sees_player(player, false):
			nearest = minf(nearest, _distance(member.global_position, player.global_position))
	if leader == null:
		return
	var target := player if nearest < INF else null
	_decide(target, leader, nearest, landed, delta)
	for member in members:
		if _alive(member):
			_move_member(member, target, camera, delta)
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return


func _decide(player: CharacterBody3D, leader: ACTOR, distance: float, landed: bool, delta: float) -> void:
	var shared := _containing_cloud(player.global_position) if player != null else null
	if shared != null:
		_active_smoke = shared
		_scatter_origin = shared.origin
		_outside = 0.0
		_enter(State.CHARGE)
		return
	if landed and state == State.WAIT_SMOKE:
		_active_smoke = _clouds[posmod(_next_cloud - 1, _clouds.size())]
		_scatter_origin = _active_smoke.origin
		_enter(State.SMOKE_HOLD)
	if state in [State.CHARGE, State.SMOKE_HOLD]:
		if _active_smoke == null or not _active_smoke.alive():
			_active_smoke = _last_cloud()
		if _active_smoke == null:
			_enter(State.SCATTER)
			return
		_enter(State.SMOKE_HOLD)
		_outside = _outside + delta if distance <= _disengage else 0.0
		if _outside >= _outside_time and _rearm <= 0.0:
			_prepare_spread(player, leader)
		return
	if state == State.SCATTER:
		if _clock >= _scatter_time:
			if distance <= _disengage and _rearm <= 0.0:
				_prepare_spread(player, leader)
			else:
				_enter(State.TRAVEL)
		return
	if distance > _disengage:
		_enter(State.TRAVEL)
	match state:
		State.TRAVEL:
			if not _route.is_empty():
				var goal := _route[_route_index % _route.size()]
				_travel_center = _travel_center.move_toward(goal, TRAVEL_SPEED * delta)
				if _travel_center.distance_to(goal) < 4.0 * METERS:
					_route_index = (_route_index + 1) % _route.size()
			if distance <= _approach and _rearm <= 0.0:
				_prepare_spread(player, leader)
		State.SPREAD:
			if _clock >= _spread_time and _rearm <= 0.0:
				_enter(State.THROW)
		State.THROW:
			if not _alive(thrower):
				thrower = _pick_thrower()
				_clock = 0.0
				if thrower == null:
					_enter(State.SPREAD)
			elif _clock >= _throw_time:
				_release(player)
		State.WAIT_SMOKE:
			if _clock > 3.0:
				_enter(State.TRAVEL)


func _prepare_spread(player: CharacterBody3D, leader: ACTOR) -> void:
	var bearing := leader.global_position - player.global_position
	_spread_angle = atan2(bearing.z, bearing.x)
	_enter(State.SPREAD)


func _enter(next: State) -> void:
	if next == state:
		return
	var candidate: ACTOR
	if next == State.THROW:
		candidate = _pick_thrower()
		if candidate == null:
			return
	state = next
	thrower = candidate
	_clock = 0.0
	if next in [State.TRAVEL, State.SPREAD]:
		_outside = 0.0


func _release(player: CharacterBody3D) -> void:
	var member := _member_state[thrower]
	_next_slot = (member.index + 1) % members.size()
	member.action = &"ranged"
	member.action_left = 0.40
	_grenade_from = thrower.ranged_origin()
	var target := _grenade_from + (player.global_position - _grenade_from).slide(Vector3.UP).limit_length(GRENADE_RANGE)
	_grenade_target = _ground.call(Vector2(target.x, target.z) / METERS)
	_grenade.position = _grenade_from
	_grenade.show()
	_flight_left = GRENADE_FLIGHT
	_rearm = _rearm_time
	_enter(State.WAIT_SMOKE)


func _step_grenade(delta: float) -> bool:
	if _flight_left <= 0.0:
		return false
	_flight_left = maxf(0.0, _flight_left - delta)
	var fraction := 1.0 - _flight_left / GRENADE_FLIGHT
	_grenade.position = _grenade_from.lerp(_grenade_target, fraction) + Vector3.UP * sin(fraction * PI) * GRENADE_ARC
	if _flight_left > 0.0:
		return false
	_grenade.hide()
	_clouds[_next_cloud].land(_grenade_target, _ground)
	_next_cloud = (_next_cloud + 1) % _clouds.size()
	return true


func _move_member(actor: ACTOR, player: CharacterBody3D, camera: Camera3D, delta: float) -> void:
	if actor.spells_hold_movement():
		return
	var member := _member_state[actor]
	var speed := actor.speed * (CHARGE_PACE if state == State.CHARGE else 1.0)
	var destination := _destination(member.index, player)
	var spread := state in [State.SPREAD, State.THROW, State.WAIT_SMOKE]
	if (state == State.TRAVEL or spread) and actor != thrower:
		member.shift_left -= delta
		if member.shift_left <= 0.0:
			member.shift_left = member.rng.randf_range(0.16, 0.52)
			var length := member.rng.randf_range(16.0, 58.0) * METERS
			member.shift = Vector3.RIGHT.rotated(Vector3.UP, member.rng.randf_range(-PI, PI)) * length
			member.pace = 0.0 if member.rng.randf() < 0.24 else member.rng.randf_range(0.6, 1.55)
		destination += member.shift
		speed *= member.pace
	var offset := (destination - actor.global_position).slide(Vector3.UP)
	var desired := offset.normalized() * minf(speed, offset.length() / delta) if offset.length() > 0.25 else Vector3.ZERO
	var holding_throw := actor == thrower and state == State.THROW
	if spread and player != null:
		var away := (actor.global_position - player.global_position).slide(Vector3.UP)
		if away.length() < _standoff - 35.0 * METERS:
			desired = away.normalized() * maxf(speed, actor.speed)
		elif holding_throw:
			desired = Vector3.ZERO
	if not holding_throw:
		for peer in members:
			if peer != actor and _alive(peer):
				var away := (actor.global_position - peer.global_position).slide(Vector3.UP)
				if away.length_squared() > 0.001 and away.length() < 42.0 * METERS:
					desired += away.normalized() * speed * 0.65
	var moved := actor.move_horizontal(desired.limit_length(speed), delta)
	member.contact_left = maxf(0.0, member.contact_left - delta)
	member.action_left = maxf(0.0, member.action_left - delta)
	if state == State.CHARGE and player != null and member.contact_left <= 0.0 and actor.contact(player, actor.definition.contact_range * METERS, actor.definition.contact_damage, true):
		member.contact_left = actor.definition.contact_cooldown
		member.action = &"attack"
		member.action_left = 0.34
	if player != null and (holding_throw or member.action_left > 0.0):
		actor.face(player.global_position - actor.global_position)
	else:
		actor.face(moved)
	var animation := &"walk" if moved.length_squared() > 0.000001 else &"idle"
	if member.action_left > 0.0:
		animation = member.action
	if holding_throw:
		animation = &"windup_ranged"
	actor.pose(animation, camera, holding_throw, 0, WINDUP_COLOR if holding_throw else Color.WHITE)
	actor.state = ACTOR.State.ROAM if state == State.TRAVEL else ACTOR.State.PURSUE


func _destination(index: int, player: CharacterBody3D) -> Vector3:
	if state == State.SCATTER:
		return _scatter_origin + _bearing(float(index) * TAU / maxf(1.0, members.size()) + 0.35) * 260.0 * METERS
	if state == State.CHARGE and player != null:
		return player.global_position
	if state == State.SMOKE_HOLD and _active_smoke != null:
		return _active_smoke.refuge(index)
	if state == State.TRAVEL or player == null:
		var offset: Vector2 = FORMATION[index]
		offset += Vector2(sin(_age * 0.7 + index * 2.1), cos(_age * 0.53 + index * 1.7)) * 12.0
		return _travel_center + Vector3(offset.x, 0.0, offset.y) * METERS
	return player.global_position + _bearing(_spread_angle + (float(index) - 2.0) * 0.48) * _standoff


func _pick_thrower() -> ACTOR:
	for offset in members.size():
		var actor := members[(_next_slot + offset) % members.size()]
		if _alive(actor):
			return actor
	return null


func _alive(actor: ACTOR) -> bool:
	return is_instance_valid(actor) and actor.health > 0


func _containing_cloud(at: Vector3) -> Smoke:
	for cloud in _clouds:
		if cloud.contains(at):
			return cloud
	return null


func _last_cloud() -> Smoke:
	for i in _clouds.size():
		var cloud := _clouds[posmod(_next_cloud - 1 - i, _clouds.size())]
		if cloud.alive():
			return cloud
	return null


func trace_smoke(start: Vector3, finish: Vector3, radius: float, heat: bool) -> void:
	for cloud in _clouds:
		cloud.trace(start, finish, radius, heat, _ground)


func _bearing(angle: float) -> Vector3:
	return Vector3(cos(angle), 0.0, sin(angle))


func _distance(from: Vector3, to: Vector3) -> float:
	return (to - from).slide(Vector3.UP).length()
