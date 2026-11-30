extends Node3D

signal player_hit(amount: int, knockback: Vector3)
signal defeated

const ACTOR := preload("res://game/first_person/sandstone_actor.gd")
const MAX_HEALTH := 2400
const PHASE_TWO_THRESHOLD := MAX_HEALTH * 3 / 4
const METER := 40.0
const VOLLEY_INTERVAL := 1.5
const LANE_WARNING := 1.5
const LANE_GROWTH := 0.7
const TRANSFER_WINDUP := 0.35
const VISION_RANGE := 0.6
const BOMBARDMENT_DURATION := 48.0
const BOMBARDMENT_FINAL_RADIUS := 6.0
const SPEAR_SPEED := 29.0
const FAN_COUNT := 19
const FAN_SPREAD := 0.36
const SHOULDER := Vector3(0.0, 1.45, 0.0)
const MOVES: Array[StringName] = [&"projectile", &"triple_slash", &"charged_slash", &"ground_slam", &"shield_bash", &"spear_throw", &"shield_plant"]
const WINDUP := [0.8, 0.7, 0.95, 1.0, 0.75, 0.85, 0.75]
const RELEASE := [1.25, 2.05, 1.3, 1.55, 1.15, 1.25, 1.1]
const ATTACK_NAMES := ["Spear Fan", "Triple Dash", "Charged Sweep", "Skybreak Slam", "Shield Bash", "Great Spear", "Shield Plant"]
const SWEEP_RADIUS := 245.0 / METER
const SLAM_RADIUS := 145.0 / METER
const DASH_RADIUS := 56.0 / METER
const BASH_RADIUS := 66.0 / METER
const MUSIC := preload("res://assets/audio/music/statue_boss_pharaohs_wrath.ogg")
const SPEAR_SOUND := preload("res://assets/audio/sfx/statue_spear_throw_v2.ogg")
const POSSESS_SOUND := preload("res://assets/audio/sfx/statue_possession_v8d.ogg")

enum Phase { DORMANT, RING, GENERAL, VICTORY }

class Lane:
	var shooter: ACTOR
	var target: Vector3
	var start: Vector3
	var fires_at: float
	var volley_id: int
	var warning: MeshInstance3D
	var warning_from: float
	var animated := false

class Spear:
	var model: Node3D
	var direction: Vector3
	var distance: float
	var damage: int
	var knockback: float
	var radius: float
	var hit_player := false

class MagicHit:
	var distance: float
	var actor: ACTOR
	var star: MeshInstance3D

var phase := Phase.DORMANT
var health := MAX_HEALTH
var statues: Array[ACTOR] = []
var possessed: ACTOR
var attack_index := 0
var attack_time := 0.0
var attack_direction := Vector3.FORWARD
var attack_aim := Vector3.ZERO
var attack_locked := false
var spears: Array[Spear] = []

var _radius: float
var _ring_radius: float
var _lanes: Array[Lane] = []
var _next_volley: float
var _volley_id := 0
var _last_counted_volley := -1
var _clock: float
var _broken_count: int
var _host_volleys: int
var _host_stunned := false
var _can_stun := true
var _force_transfer := false
var _episode_host: ACTOR
var _transfer_target: ACTOR
var _transfer_warning: MeshInstance3D
var _transfer_at := INF
var _star: MeshInstance3D
var _star_origin: ACTOR
var _star_target: ACTOR
var _star_returned := false
var _star_touched := false
var _star_retarget_until := 0.0
var _attack_origin := Vector3.ZERO
var _next_other := 1
var _releases := 0
var _dash_origin := Vector3.ZERO
var _dash_hit := false
var _general_time: float
var _bombardment_clock := 2.0
var _bombardment_ring: MeshInstance3D
var _ring_barrier: MeshInstance3D
var _safe_radius: float
var _outside_safe_zone := false
var _shield: Node3D
var _shield_left: float
var _shield_healing: float
var _telegraph: Node3D
var _death_time: float
var _final_pose := false
var _music: AudioStreamPlayer
var _spear_material: StandardMaterial3D
var _warning_material: StandardMaterial3D
var _strike_material: StandardMaterial3D
var _star_material: StandardMaterial3D

func build(radius: float) -> void:
	_radius = radius
	_ring_radius = radius * 0.75
	_safe_radius = radius
	_spear_material = _ink(Color("#ffb856"))
	_warning_material = _ink(Color(0.95, 0.21, 0.09, 0.76))
	_strike_material = _ink(Color(1.0, 0.72, 0.26, 0.62))
	_star_material = _ink(Color("#db80ff"))
	for slot in 12:
		var actor := ACTOR.new()
		actor.name = "Statue%02d" % (slot + 1)
		actor.position = Vector3.FORWARD.rotated(Vector3.UP, TAU * slot / 12.0) * _ring_radius
		actor.rotation.y = TAU * slot / 12.0
		add_child(actor)
		statues.append(actor)
	_music = AudioStreamPlayer.new()
	var fill := DirectionalLight3D.new()
	fill.light_color = Color("#faf0e8")
	fill.light_energy = 0.38
	fill.light_cull_mask = ACTOR.RIG_LIGHT_LAYER
	fill.rotation_degrees = Vector3(-28.0, 112.0, 0.0)
	add_child(fill)

	var theme := MUSIC.duplicate() as AudioStreamOggVorbis
	theme.loop = true
	_music.stream = theme
	_music.volume_db = -14.0
	add_child(_music)

func start(_player: Vector3) -> void:
	if phase != Phase.DORMANT:
		return
	phase = Phase.RING
	_assign_host(statues.pick_random())
	_ring_barrier = _circle(_ring_radius - 0.56, _strike_material)
	add_child(_ring_barrier)
	_music.play()

func step(player: Vector3, delta: float) -> void:
	_clock += delta
	if phase == Phase.RING:
		_update_ring(player, delta)
	elif phase == Phase.GENERAL:
		_update_general(player, delta)
	elif phase == Phase.VICTORY:
		_update_death(delta)
	_update_spears(player, delta)

func boss_title() -> String:
	return "Sunbound Sovereign" if phase < Phase.GENERAL else "The Sand General"

func combat_hint() -> String:
	if phase == Phase.RING:
		if _star != null:
			return "Shoot the possession star"
		if _transfer_target != null:
			return "Possession transfer incoming"
		return "Aim at the glowing host  |  Dodge the spear lanes"
	if phase == Phase.GENERAL:
		if _outside_safe_zone:
			return "Get inside the circle to avoid bombardment"
		if _shield != null:
			return "Shield planted  |  Flank the healing general"
		return ATTACK_NAMES[attack_index] if attack_time >= 0.0 else "Recovering"
	return ""

func constrain_player(previous: Vector3, destination: Vector3) -> Vector3:
	if phase <= Phase.RING:
		destination = destination.limit_length(_ring_radius - 0.56)
	if _shield != null:
		var local := _shield.transform.affine_inverse() * destination
		if absf(local.x) < 1.50 and absf(local.z) < 0.72:
			return previous
	if phase == Phase.GENERAL and possessed.position.y <= 0.4:
		if destination.distance_to(possessed.position) < 1.0 and destination.distance_to(possessed.position) < previous.distance_to(possessed.position):
			return previous
	return destination

func apply_magic(origin: Vector3, direction: Vector3, distance: float, amount: int, radius: float) -> float:
	var hit := trace_magic(origin, direction, distance, radius)
	if hit == null:
		return -1.0
	resolve_magic(hit, amount)
	return hit.distance

func trace_magic(origin: Vector3, direction: Vector3, distance: float, radius: float) -> MagicHit:
	if phase != Phase.RING and phase != Phase.GENERAL:
		return null
	var nearest := distance
	var actor: ACTOR
	var star: MeshInstance3D
	var shield_hit := false
	if _star != null and not _star_returned:
		var crossing := _crossing(origin, direction, _star.position, 0.30 + radius)
		if crossing >= 0.0 and crossing <= nearest:
			nearest = crossing
			star = _star
	if _shield != null:
		var box := AABB(Vector3(-1.1, 0.0, -0.3), Vector3(2.2, 1.85, 0.6)).grow(radius)
		var inverse := _shield.transform.affine_inverse()
		var local := inverse * origin
		var impact: Variant = box.intersects_ray(local, inverse.basis * direction)
		var crossing := 0.0 if box.has_point(local) else INF
		if impact is Vector3:
			crossing = local.distance_to(impact)
		if crossing <= nearest:
			nearest = crossing
			shield_hit = true
			star = null
	for candidate in statues:
		if not candidate.visible or candidate.broken or (phase == Phase.GENERAL and candidate.position.y > 3.0):
			continue
		var crossing := _body_crossing(origin, direction, candidate, radius)
		if crossing >= 0.0 and crossing <= nearest:
			nearest = crossing
			actor = candidate
			star = null
			shield_hit = false
	if actor == null and star == null and not shield_hit:
		return null
	var hit := MagicHit.new()
	hit.distance = nearest
	hit.actor = actor
	hit.star = star
	return hit

func resolve_magic(hit: MagicHit, amount: int) -> void:
	if hit.actor != null:
		damage_actor(hit.actor, amount)
	elif hit.star != null and hit.star == _star:
		_star_returned = true
		_star_retarget_until = 0.0

func _body_crossing(origin: Vector3, direction: Vector3, actor: ACTOR, radius: float) -> float:
	var nearest := INF
	for height in [0.55, 1.42, 2.25]:
		var center: Vector3 = actor.position + Vector3.UP * height
		var crossing := _crossing(origin, direction, center, 0.70 + radius)
		if crossing >= 0.0:
			nearest = minf(nearest, crossing)
	return nearest

func damage_actor(actor: ACTOR, amount: int) -> void:
	if amount <= 0 or actor.broken or phase == Phase.VICTORY:
		return
	if actor == possessed:
		health = maxi(0, health - amount)
		if phase == Phase.RING:
			actor.hurt()
			if health <= PHASE_TWO_THRESHOLD:
				_begin_general()
			elif _can_stun:
				_can_stun = false
				_host_stunned = true
				_force_transfer = true
				_clear_transfer_warning()
				_transfer_at = _clock + 1.0
		elif health == 0:
			phase = Phase.VICTORY
			_clear_hazards()
			possessed.position.y = 0.0
		return
	if phase == Phase.RING:
		actor.health = maxi(0, actor.health - amount)
		if actor.health == 0:
			actor.crumble()
			if not actor.destroyed_once:
				actor.destroyed_once = true
				_broken_count += 1
		else:
			actor.hurt()

func _assign_host(actor: ACTOR, returned := false) -> void:
	if possessed != null:
		possessed.possess(false)
	if actor.broken:
		actor.rebuild()
	possessed = actor
	possessed.possess(true)
	_host_volleys = randi_range(1, 5)
	_host_stunned = returned
	_force_transfer = false
	if actor != _episode_host:
		_can_stun = true
		_episode_host = actor
	_transfer_at = _clock + 1.0 if returned else INF
	_sound(POSSESS_SOUND, actor.position)

func _update_ring(player: Vector3, delta: float) -> void:
	for actor in statues:
		if actor.broken and actor.visible and not actor.animation_player.is_playing():
			actor.position = actor.position.move_toward(Vector3.ZERO, delta * 6.25)
			actor.scale = actor.scale.move_toward(Vector3.ONE * 0.12, delta * 0.9)
			if actor.position.length() < 0.2:
				actor.hide()
	if _star != null:
		_step_star(player, delta)
	elif _clock >= _transfer_at:
		if _host_stunned:
			_host_stunned = false
			_transfer_at = INF
			if _force_transfer:
				_force_transfer = false
				_prepare_transfer()
		elif _transfer_target != null and not _transfer_target.broken:
			_launch_star()
		else:
			_prepare_transfer()
	if _clock >= _next_volley:
		_plan_volley(player)
		_next_volley += VOLLEY_INTERVAL
	var speed := ACTOR.THROW_LENGTH / (VOLLEY_INTERVAL * 0.9)
	for index in range(_lanes.size() - 1, -1, -1):
		var lane := _lanes[index]
		if lane.shooter.broken or _clock >= lane.fires_at:
			if not lane.shooter.broken:
				_launch_spear(lane.start + SHOULDER, lane.start.direction_to(lane.target), lane.start.distance_to(lane.target), 10, 0.08)
				_count_volley(lane.volley_id, player)
			lane.warning.queue_free()
			_lanes.remove_at(index)
		else:
			var growth := clampf((_clock - lane.warning_from) / LANE_GROWTH, 0.0, 1.0)
			lane.warning.scale.z = maxf(growth, 0.001)
			lane.warning.position = lane.start.lerp(lane.target, growth * 0.5) + Vector3.UP * 0.056
			if not lane.animated and lane.fires_at - _clock <= ACTOR.THROW_RELEASE / speed:
				lane.animated = true
				lane.shooter.throw_spear(lane.start.direction_to(lane.target), lane.fires_at - _clock, speed)

func _count_volley(id: int, player: Vector3) -> void:
	if id <= _last_counted_volley:
		return
	_last_counted_volley = id
	_sound(SPEAR_SOUND, player)
	if possessed != null and not _host_stunned and _transfer_target == null:
		_host_volleys -= 1
		if _host_volleys == 0:
			_prepare_transfer()

func _plan_volley(player: Vector3) -> void:
	_volley_id += 1
	var watched := false
	for actor in statues:
		var to_player := player - actor.ring_position
		if not actor.broken and to_player.length() < _ring_radius * VISION_RANGE and -actor.ring_position.normalized().dot(to_player.normalized()) > cos(deg_to_rad(75.0)):
			watched = true
			break
	for shooter in statues:
		if shooter.broken:
			continue
		var lane := Lane.new()
		lane.shooter = shooter
		lane.volley_id = _volley_id
		lane.start = shooter.position
		if watched:
			var direction := lane.start.direction_to(player)
			var projection := -lane.start.dot(direction)
			lane.target = lane.start + direction * (projection + sqrt(maxf(0.0, projection * projection + pow(_radius, 2) - lane.start.length_squared())))
		else:
			var opposite := (statues.find(shooter) + randi_range(4, 8)) % statues.size()
			lane.target = statues[opposite].ring_position
		lane.warning_from = _clock + randf_range(0.0, 0.2)
		lane.fires_at = lane.warning_from + LANE_WARNING
		lane.warning = _line(lane.start, lane.target, 0.095, _warning_material)
		add_child(lane.warning)
		_lanes.append(lane)

func _prepare_transfer() -> void:
	_clear_transfer_warning()
	var candidates: Array[ACTOR] = []
	for actor in statues:
		if actor != possessed and not actor.broken:
			candidates.append(actor)
	if candidates.is_empty():
		_assign_host(possessed)
		return
	_transfer_target = candidates.pick_random()
	_transfer_at = _clock + TRANSFER_WINDUP
	_transfer_warning = _line(possessed.position, _transfer_target.position, 0.13, _star_material)
	add_child(_transfer_warning)

func _clear_transfer_warning() -> void:
	_transfer_target = null
	if _transfer_warning != null:
		_transfer_warning.queue_free()
		_transfer_warning = null

func _launch_star() -> void:
	_star_origin = possessed
	_star_target = _transfer_target
	_clear_transfer_warning()
	_transfer_at = INF
	_star_returned = false
	_star_touched = false
	_star_retarget_until = 0.0
	possessed.possess(false)
	possessed = null
	_star = _sphere(0.23, _star_material)
	_star.position = _star_origin.position + SHOULDER
	add_child(_star)

func _step_star(player: Vector3, delta: float) -> void:
	if not _star_returned and _star_target.broken:
		var nearest: ACTOR
		for actor in statues:
			if actor != _star_origin and not actor.broken:
				if nearest == null or actor.position.distance_squared_to(_star.position) < nearest.position.distance_squared_to(_star.position):
					nearest = actor
		if nearest == null:
			_star_returned = true
		else:
			_star_target = nearest
			_star_retarget_until = _clock + TRANSFER_WINDUP
	var host := _star_origin if _star_returned else _star_target
	var target := host.ring_position + SHOULDER
	var start := _star.position
	if _star_returned or _clock >= _star_retarget_until:
		_star.position = start.move_toward(target, 9.5 * delta)
	var nearest_point := Geometry3D.get_closest_point_to_segment(player + SHOULDER, start, _star.position)
	if not _star_touched and nearest_point.distance_to(player + SHOULDER) < 0.73:
		player_hit.emit(16, Vector3.ZERO)
		_star_touched = true
		_star_returned = true
		return
	if _star.position.distance_to(target) < 0.05:
		_star.queue_free()
		_star = null
		_assign_host(host, _star_returned)

func _begin_general() -> void:
	phase = Phase.GENERAL
	_ring_barrier.queue_free()
	_ring_barrier = null
	_clear_transfer_warning()
	_clear_hazards()
	for actor in statues:
		if actor != possessed:
			actor.hide()
			actor.animation_player.active = false
	possessed.become_general()
	possessed.position = Vector3.FORWARD * (_radius - 3.0)
	possessed.face(Vector3.BACK)
	health = mini(MAX_HEALTH, health + _broken_count * 16)
	_bombardment_ring = _circle(_radius, _warning_material)
	add_child(_bombardment_ring)

func _update_general(player: Vector3, delta: float) -> void:
	_general_time += delta
	var progress := minf(_general_time / BOMBARDMENT_DURATION, 1.0)
	_safe_radius = lerpf(_radius, BOMBARDMENT_FINAL_RADIUS, progress)
	_outside_safe_zone = player.length() > _safe_radius
	_bombardment_ring.scale = Vector3(_safe_radius / _radius, 1.0, _safe_radius / _radius)
	_bombardment_clock -= delta
	if _bombardment_clock <= 0.0:
		_bombardment_clock += 2.0 * lerpf(1.0, 0.35, progress)
		if _outside_safe_zone:
			player_hit.emit(maxi(roundi(_attack_damage() * 0.55), 1), Vector3.ZERO)
	if possessed.position.y == 0.0:
		possessed.position = possessed.position.limit_length(_safe_radius - 1.0)
	if _shield != null:
		_shield_left -= delta
		_shield_healing += delta * 12.0
		var healed := floori(_shield_healing)
		health = mini(MAX_HEALTH, health + healed)
		_shield_healing -= healed
		if _shield_left <= 0.0:
			_shield.queue_free()
			_shield = null

	attack_time += delta * (1.0 + _broken_count * 0.06)
	if attack_time < 0.0:
		possessed.face(player - possessed.position)
		possessed.sample(&"idle", fposmod(_general_time, 1.52))
		return
	var windup: float = WINDUP[attack_index]
	if not attack_locked:
		_attack_origin = _ground(possessed.position)
		attack_aim = player.limit_length(_safe_radius - 1.0)
		attack_direction = _attack_origin.direction_to(attack_aim)
		if attack_direction.is_zero_approx():
			attack_direction = Vector3.BACK
		attack_locked = attack_time >= windup * 0.65
		_show_warning()
	if attack_index == 3:
		_jump()
	if attack_time >= windup:
		_execute_general(attack_time - windup, player)
	possessed.face(attack_direction)
	possessed.sample(MOVES[attack_index], attack_time)
	if attack_time >= windup + RELEASE[attack_index]:
		_next_attack()

func _attack_damage() -> int:
	return roundi(18 * (1.0 + _broken_count * 0.08))

func _jump() -> void:
	var height := 0.0
	if attack_time >= 0.25 and attack_time < 0.6:
		height = 5.0 * ease((attack_time - 0.25) / 0.35, 0.5)
	elif attack_time >= 0.6 and attack_time < 1.18:
		height = 5.0
		if attack_locked:
			possessed.position = attack_aim
	elif attack_time >= 1.18 and attack_time < 1.4:
		height = 5.0 * (1.0 - pow((attack_time - 1.18) / 0.22, 2))
	possessed.position.y = height

func _execute_general(time: float, player: Vector3) -> void:
	var damage := _attack_damage()
	match attack_index:
		0:
			while _releases < FAN_COUNT and time >= _releases * FAN_SPREAD / (FAN_COUNT - 1):
				var angle := lerpf(-PI * 0.5, PI * 0.5, float(_releases) / (FAN_COUNT - 1))
				var direction := attack_direction.rotated(Vector3.UP, angle)
				_launch_spear(_attack_origin + direction * 0.8 + SHOULDER, direction, _radius * 1.6, damage, 0.13)
				_releases += 1
		1:
			_triple_dash(time, player, damage)
		2:
			if _releases == 0 and time >= 0.12:
				_releases = 1
				var offset := player - _attack_origin
				if offset.length() < SWEEP_RADIUS and attack_direction.dot(offset.normalized()) > 0.35:
					player_hit.emit(damage, Vector3.ZERO)
		3:
			if _releases == 0 and time >= 0.4:
				_releases = 1
				possessed.position = attack_aim
				if player.distance_to(attack_aim) < SLAM_RADIUS:
					player_hit.emit(damage + 5, Vector3.ZERO)
		4:
			_shield_bash(time, player, damage)
		5:
			if _releases == 0:
				_releases = 1
				_launch_spear(_attack_origin + attack_direction * 0.8 + SHOULDER, attack_direction, _radius * 1.8, damage + 4, 0.2, 3.0)
				_sound(SPEAR_SOUND, _attack_origin)
		6:
			if _releases == 0:
				_releases = 1
				_plant_shield()

func _triple_dash(time: float, player: Vector3, damage: int) -> void:
	var beat := mini(floori(time / 0.56), 2)
	var elapsed := time - beat * 0.56
	if _releases <= beat:
		_releases = beat + 1
		_dash_origin = _ground(possessed.position)
		_dash_hit = false
		if beat > 0:
			_attack_origin = _dash_origin
			attack_aim = player.limit_length(_safe_radius - 1.0)
			var direction := _dash_origin.direction_to(attack_aim)
			if not direction.is_zero_approx():
				attack_direction = direction
			_show_warning()
	if elapsed >= 0.22 and elapsed < 0.46:
		var advance := (81.6 / METER) * clampf((elapsed - 0.22) / 0.24, 0.0, 1.0)
		possessed.position = _dash_origin.move_toward(attack_aim, advance).limit_length(_safe_radius - 1.0)
		if not _dash_hit and possessed.position.distance_to(player) < DASH_RADIUS:
			_dash_hit = true
			player_hit.emit(damage, Vector3.ZERO)

func _shield_bash(time: float, player: Vector3, damage: int) -> void:
	var distance := 175.0 / METER
	var progress := 1.0 - pow(1.0 - clampf(time / 0.42, 0.0, 1.0), 3.0)
	if time > 0.42:
		progress = 1.0 - clampf((time - 0.42) / 0.24, 0.0, 1.0)
	possessed.position = (_attack_origin + attack_direction * distance * progress).limit_length(_safe_radius - 1.0)
	if not _dash_hit and time <= 0.42 and possessed.position.distance_to(player) < BASH_RADIUS:
		_dash_hit = true
		player_hit.emit(damage, attack_direction * 3.4)

func _next_attack() -> void:
	if _telegraph != null:
		_telegraph.queue_free()
		_telegraph = null
	if attack_index != 0 and randf() < 0.4:
		attack_index = 0
	else:
		attack_index = _next_other
		_next_other = _next_other % 6 + 1
	attack_time = -0.65
	attack_locked = false
	_releases = 0
	_dash_hit = false

func _update_death(delta: float) -> void:
	if _final_pose:
		return
	_death_time = minf(_death_time + delta, ACTOR.DEATH_HOLD)
	possessed.sample(&"death", _death_time)
	if _death_time >= ACTOR.DEATH_HOLD:
		_final_pose = true
		_music.stop()
		defeated.emit()

func _launch_spear(origin: Vector3, direction: Vector3, distance: float, damage: int, radius: float, knockback := 0.0) -> void:
	if direction.is_zero_approx():
		return
	var spear := Spear.new()
	spear.direction = direction
	spear.distance = distance
	spear.damage = damage
	spear.radius = radius
	spear.knockback = knockback
	var shaft := BoxMesh.new()
	shaft.size = Vector3(0.065, 0.065, 0.88)
	var mesh := MeshInstance3D.new()
	mesh.mesh = shaft
	mesh.material_override = _spear_material
	add_child(mesh)
	mesh.position = origin
	mesh.look_at(to_global(origin + direction), global_basis.y)
	var head_mesh := CylinderMesh.new()
	head_mesh.top_radius = 0.0
	head_mesh.bottom_radius = 0.12
	head_mesh.height = 0.32
	head_mesh.radial_segments = 4
	var tip := MeshInstance3D.new()
	tip.mesh = head_mesh
	tip.material_override = _spear_material
	tip.rotation.x = -PI * 0.5
	tip.position.z = -0.56
	mesh.add_child(tip)
	spear.model = mesh
	spears.append(spear)

func _update_spears(player: Vector3, delta: float) -> void:
	for index in range(spears.size() - 1, -1, -1):
		var spear := spears[index]
		var distance := minf(SPEAR_SPEED * delta, spear.distance)
		var crossing := _crossing(spear.model.position, spear.direction, player + Vector3.UP * 1.08, 0.56 + spear.radius)
		if not spear.hit_player and crossing >= 0.0 and crossing <= distance:
			spear.hit_player = true
			player_hit.emit(spear.damage, spear.direction * spear.knockback)
		spear.model.position += spear.direction * distance
		spear.distance -= distance
		if spear.distance <= 0.0:
			spear.model.queue_free()
			spears.remove_at(index)

func _clear_hazards() -> void:
	for lane in _lanes:
		lane.warning.queue_free()
	_lanes.clear()
	for spear in spears:
		spear.model.queue_free()
	spears.clear()
	if _telegraph != null:
		_telegraph.queue_free()
		_telegraph = null
	if _shield != null:
		_shield.queue_free()
		_shield = null
	if _bombardment_ring != null:
		_bombardment_ring.queue_free()
		_bombardment_ring = null

func _plant_shield() -> void:
	if _shield != null:
		_shield.queue_free()
	_shield = Node3D.new()
	_shield.position = _attack_origin.lerp(attack_aim, 0.56)
	add_child(_shield)
	_shield.rotation.y = atan2(attack_direction.x, attack_direction.z)
	var body := BoxMesh.new()
	body.size = Vector3(2.2, 1.85, 0.28)
	var mesh := MeshInstance3D.new()
	mesh.mesh = body
	mesh.material_override = _ink(Color("#bd7c2f"))
	mesh.position.y = 0.925
	_shield.add_child(mesh)
	var face := _sphere(0.42, _ink(Color("#403281")))
	face.scale = Vector3(1.0, 1.35, 0.25)
	face.position = Vector3(0.0, 1.0, 0.155)
	_shield.add_child(face)
	_shield_left = 5.0
	_shield_healing = 0.0

func _show_warning() -> void:
	if _telegraph == null:
		_telegraph = Node3D.new()
		add_child(_telegraph)
		_build_warning(attack_index)
	_telegraph.position = _attack_origin
	_telegraph.rotation.y = atan2(attack_direction.x, attack_direction.z)
	if attack_index == 3:
		_telegraph.position = attack_aim
	elif attack_index == 6:
		_telegraph.position = _attack_origin.lerp(attack_aim, 0.56)

func _build_warning(move: int) -> void:
	match move:
		0, 2:
			var half_angle := PI * 0.5 if move == 0 else acos(0.35)
			var reach := _radius * 1.2 if move == 0 else SWEEP_RADIUS
			for index in 9:
				var direction := Vector3.BACK.rotated(Vector3.UP, lerpf(-half_angle, half_angle, index / 8.0))
				_telegraph.add_child(_line(Vector3.ZERO, direction * reach, 0.075, _strike_material))
		1, 4, 5:
			var reach := 2.2 if move == 1 else 4.4
			if move == 5:
				reach = _radius * 1.8
			_telegraph.add_child(_line(Vector3.ZERO, Vector3.BACK * reach, 0.36, _strike_material))
		3, 6:
			_telegraph.add_child(_circle(SLAM_RADIUS if move == 3 else 0.85, _strike_material))

func _ink(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material

func _line(start: Vector3, end: Vector3, width: float, material: StandardMaterial3D) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(width, 0.014, start.distance_to(end))
	var result := MeshInstance3D.new()
	result.mesh = mesh
	result.material_override = material
	result.position = start.lerp(end, 0.5) + Vector3.UP * 0.056
	var direction := start.direction_to(end)
	result.rotation.y = atan2(direction.x, direction.z)
	return result

func _circle(radius: float, material: StandardMaterial3D) -> MeshInstance3D:
	var ring := TorusMesh.new()
	ring.inner_radius = radius - 0.095
	ring.outer_radius = radius
	ring.rings = 48
	ring.ring_segments = 8
	var result := MeshInstance3D.new()
	result.mesh = ring
	result.material_override = material
	result.position.y = 0.085
	return result

func _sphere(radius: float, material: StandardMaterial3D) -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	var result := MeshInstance3D.new()
	result.mesh = sphere
	result.material_override = material
	return result

func _ground(at: Vector3) -> Vector3:
	return Vector3(at.x, 0.0, at.z)

func _crossing(origin: Vector3, direction: Vector3, center: Vector3, radius: float) -> float:
	var offset := center - origin
	var front := offset.dot(direction)
	var gap := radius * radius - (offset - direction * front).length_squared()
	if gap < 0.0:
		return -1.0
	var width := sqrt(gap)
	if front + width < 0.0:
		return -1.0
	return maxf(0.0, front - width)

func _sound(stream: AudioStream, at: Vector3) -> void:
	var sound := AudioStreamPlayer3D.new()
	sound.stream = stream
	sound.volume_db = -10.0
	sound.position = at + SHOULDER
	add_child(sound)
	sound.finished.connect(sound.queue_free)
	sound.play()
