extends Node3D

signal bite_landed(damage: int)
signal spell_countered(boss: bool)
signal defeated(raptor: Node3D)

const MODEL := preload("res://assets/models/raptor.glb")
const BEHAVIOR := preload("res://game/enemies/behaviors/enemy_behavior_raptor.gd")
const ROAR := preload("res://assets/audio/sfx/raptor_roar.wav")
const PIXELS_PER_METER := 80.0
const BOSS_STANDING_HEIGHT := 1.333
const PACK_STANDING_HEIGHT := 0.774
const MODEL_STANDING_HEIGHT := 0.873
const MODEL_TINT := Color(1.32, 1.35, 1.55)
const BITE_CONTACT_TIME := 0.25
const TAIL_STRIKE_TIME := 0.33

enum State { ORBIT, CHARGE, ROAR, BRAWL, DEFEATED }

var definition: EnemyDefinition
var boss: bool
var health: int
var state := State.ORBIT
var counter_open: bool:
	get:
		return state == State.CHARGE and _counter_window_left() > 0.0
var counter_approaching: bool:
	get:
		return state == State.CHARGE and not _bitten and _charge_progress() < BEHAVIOR.COUNTER_START
var hit_center: Vector3:
	get:
		return position + Vector3.UP * (1.02 if boss else 0.60)
var hit_radius: float:
	get:
		return 0.86 if boss else 0.53

var _model: Node3D
var _model_material: StandardMaterial3D
var _animations: AnimationPlayer
var _behavior: BEHAVIOR
var _cue: MeshInstance3D
var _cue_material: StandardMaterial3D
var _roar_audio: AudioStreamPlayer3D
var _orbit_sign: float
var _orbit_left: float
var _charge_direction := Vector3.ZERO
var _charge_target_distance: float
var _charge_left: float
var _bitten: bool
var _roar_left: float
var _brawl_attacks: int
var _brawl_beat_left: float
var _brawl_hit_pending: bool
var _feint_left: float
var _feint_sign := 1.0
var _sidestep_left: float
var _sidestep_direction := Vector3.ZERO
var _last_dodged_shot: int
var _facing := Vector3.BACK
var _action := &"idle"
var _played_action := &"idle"
var _flash_left: float
var _confirmed_left: float

func configure(enemy_definition: EnemyDefinition) -> void:
	definition = enemy_definition
	_behavior = definition.behavior as BEHAVIOR
	boss = _behavior.boss
	health = definition.max_hp
	_orbit_sign = -1.0 if randf() < 0.5 else 1.0
	_begin_orbit()
	_model = MODEL.instantiate() as Node3D
	_model.name = "Model"
	var standing_height := BOSS_STANDING_HEIGHT if boss else PACK_STANDING_HEIGHT
	_model.scale = Vector3.ONE * (standing_height / MODEL_STANDING_HEIGHT)
	_model.rotation.y = PI
	var mesh := _model.get_node("RaptorRig/Skeleton3D/Raptor") as MeshInstance3D
	_model_material = mesh.get_active_material(0).duplicate() as StandardMaterial3D
	_model_material.albedo_color = MODEL_TINT
	mesh.set_surface_override_material(0, _model_material)
	_animations = _model.get_node("AnimationPlayer") as AnimationPlayer
	add_child(_model)
	_animations.play(&"idle")

	var ring := TorusMesh.new()
	ring.inner_radius = hit_radius + 0.08
	ring.outer_radius = hit_radius + 0.125
	ring.rings = 24
	ring.ring_segments = 4
	_cue = MeshInstance3D.new()
	_cue.mesh = ring
	_cue.position.y = 0.04
	_cue_material = StandardMaterial3D.new()
	_cue_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_cue.material_override = _cue_material
	_cue.hide()
	add_child(_cue)

	if boss:
		_roar_audio = AudioStreamPlayer3D.new()
		_roar_audio.stream = ROAR
		_roar_audio.volume_db = -2.0
		_roar_audio.unit_size = 6.0
		add_child(_roar_audio)

func step(target: Vector3, delta: float, arena_radius: float, player_speed: float) -> void:
	_flash_left = maxf(0.0, _flash_left - delta)
	_confirmed_left = maxf(0.0, _confirmed_left - delta)
	if state == State.DEFEATED:
		return
	if _sidestep_left > 0.0:
		_sidestep_left -= delta
		_move(_sidestep_direction * _behavior.sidestep_speed / PIXELS_PER_METER, delta, arena_radius)
		return
	match state:
		State.ORBIT:
			_orbit(target, delta, arena_radius)
		State.CHARGE:
			_charge(target, delta, arena_radius)
		State.ROAR:
			_roar_left -= delta
			if _roar_left <= 0.0:
				state = State.BRAWL
				_brawl_attacks = 0
				_brawl_beat_left = 0.0
				_brawl_hit_pending = false
				_feint_left = 0.0
				_action = &"run"
		State.BRAWL:
			_brawl(target, delta, arena_radius, player_speed)

func animate() -> void:
	if state == State.DEFEATED:
		return
	_model.rotation.y = atan2(-_facing.x, -_facing.z)
	if _action != _played_action:
		_played_action = _action
		match _action:
			&"snap":
				_animations.play(&"bite")
				_animations.seek(BITE_CONTACT_TIME, true)
			&"roar":
				var speed := _animations.get_animation(&"roar").length / BEHAVIOR.ROAR_DURATION
				_animations.play(&"roar", 0.0, speed)
			&"bite", &"tail-whip":
				_animations.play(_action, 0.0, 0.0)
			_:
				_animations.play(_action, 0.06)
	if _action == &"bite" or _action == &"tail-whip":
		_animate_brawl_attack()
	var tint := Color.WHITE
	_cue.visible = _confirmed_left > 0.0 or counter_open or counter_approaching
	if _confirmed_left > 0.0:
		_cue.scale = Vector3.ONE * lerpf(1.2, 0.85, _confirmed_left / 0.42)
		_cue_material.albedo_color = Color("#75ff87")
		tint = Color(0.85, 1.30, 0.85)
	elif counter_open:
		var remaining := _counter_window_left()
		_cue.scale = Vector3.ONE * lerpf(0.58, 1.0, remaining)
		_cue_material.albedo_color = Color("#5bf6ff")
		tint = Color(0.52, 1.55, 1.8)
	elif counter_approaching:
		_cue.scale = Vector3.ONE
		_cue_material.albedo_color = Color("#ffae57")
		tint = Color(1.25, 0.9, 0.62)
	if _flash_left > 0.0 and _confirmed_left <= 0.0:
		tint = Color(1.75, 1.5, 1.25)
	_model_material.albedo_color = MODEL_TINT * tint

func _animate_brawl_attack() -> void:
	# Map the authored strike pose to the existing combat impact.
	var impact := BITE_CONTACT_TIME if _action == &"bite" else TAIL_STRIKE_TIME
	var duration := _animations.get_animation(_action).length
	var elapsed := clampf(BEHAVIOR.BRAWL_BEAT - _brawl_beat_left, 0.0, BEHAVIOR.BRAWL_BEAT)
	var sample := remap(elapsed, 0.0, BEHAVIOR.BRAWL_IMPACT, 0.0, impact)
	if elapsed > BEHAVIOR.BRAWL_IMPACT:
		sample = remap(elapsed, BEHAVIOR.BRAWL_IMPACT, BEHAVIOR.BRAWL_BEAT, impact, duration)
	_animations.seek(sample, true)

func apply_damage(damage: int) -> void:
	if state == State.DEFEATED:
		return
	health = maxi(health - damage, 0)
	_flash_left = 0.12
	if health == 0:
		state = State.DEFEATED
		_animations.pause()
		_cue.hide()
		defeated.emit(self)
		var fall := create_tween().set_parallel()
		fall.tween_property(_model, "position:y", -0.1, 0.25)
		fall.tween_property(_model, "scale", _model.scale * Vector3(1.05, 0.05, 1.05), 0.25)
		fall.chain().tween_callback(hide)
		return
	if not counter_open:
		return
	_bitten = true
	_confirmed_left = 0.42
	spell_countered.emit(boss)
	if boss:
		state = State.ROAR
		_roar_left = BEHAVIOR.ROAR_DURATION
		_action = &"roar"
		_roar_audio.play()

func consider_projectile(shot_id: int, origin: Vector3, direction: Vector3, spell: Spell) -> void:
	if state != State.ORBIT and state != State.BRAWL:
		return
	if _sidestep_left > 0.0 or shot_id == _last_dodged_shot or spell.projectile_speed < BEHAVIOR.FAST_PROJECTILE_SPEED:
		return
	var offset := hit_center - origin
	var ahead := offset.dot(direction)
	if ahead <= 0.0 or offset.length() >= _behavior.perception_radius / PIXELS_PER_METER:
		return
	if (offset - direction * ahead).length() >= hit_radius + spell.radius / PIXELS_PER_METER:
		return
	var side := Vector3.UP.cross(direction).normalized()
	if side.is_zero_approx():
		return
	_last_dodged_shot = shot_id
	_sidestep_left = BEHAVIOR.SIDESTEP_DURATION
	_sidestep_direction = side * (-1.0 if offset.dot(side) < 0.0 else 1.0)

func _begin_orbit() -> void:
	state = State.ORBIT
	_orbit_left = randf_range(0.45, 1.25)
	_action = &"run"

func _orbit(target: Vector3, delta: float, arena_radius: float) -> void:
	var radius := _behavior.orbit_radius / PIXELS_PER_METER
	var radial := position - target
	var outward := radial.normalized() if not radial.is_zero_approx() else Vector3.RIGHT
	var waypoint := target + outward.rotated(Vector3.UP, _orbit_sign * 0.24) * radius
	var playable_waypoint := _inside_arena(waypoint, arena_radius)
	var edge_clips_orbit := playable_waypoint.distance_squared_to(waypoint) > 0.0025
	var on_ring := absf(radial.length() - radius) < 0.50
	var orbit_reached := on_ring or (edge_clips_orbit and radial.length() > radius * 0.65)
	if orbit_reached and _orbit_left <= 0.0:
		_charge_direction = -outward
		_charge_target_distance = radial.length()
		_charge_left = _charge_target_distance + BEHAVIOR.CHARGE_RUNOUT / PIXELS_PER_METER
		_bitten = false
		state = State.CHARGE
		_charge(target, delta, arena_radius)
		return
	var motion := position.direction_to(playable_waypoint) * minf(definition.speed / PIXELS_PER_METER, position.distance_to(playable_waypoint) / delta)
	_move(motion, delta, arena_radius)
	if on_ring:
		_orbit_left -= maxf(0.0, radial.signed_angle_to(position - target, Vector3.UP) * _orbit_sign)
	elif edge_clips_orbit:
		_orbit_left -= delta
		if motion.length_squared() < 0.01:
			_orbit_sign *= -1.0

func _charge(target: Vector3, delta: float, arena_radius: float) -> void:
	var start := position
	_move(_charge_direction * minf(_behavior.charge_speed / PIXELS_PER_METER, _charge_left / delta), delta, arena_radius)
	var traveled := start.distance_to(position)
	_charge_left -= traveled
	var nearest := Geometry3D.get_closest_point_to_segment(target, start, position) if traveled > 0.001 else start
	if not _bitten and nearest.distance_to(target) <= definition.contact_range / PIXELS_PER_METER:
		_bitten = true
		_action = &"snap"
		bite_landed.emit(definition.contact_damage)
	if _charge_left <= 0.01 or traveled < 0.001:
		_begin_orbit()

func _charge_progress() -> float:
	return (_charge_target_distance + BEHAVIOR.CHARGE_RUNOUT / PIXELS_PER_METER - _charge_left) / _charge_target_distance

func _counter_window_left() -> float:
	var progress := _charge_progress()
	if _bitten or progress < BEHAVIOR.COUNTER_START or progress >= BEHAVIOR.COUNTER_END:
		return 0.0
	return (BEHAVIOR.COUNTER_END - progress) / (BEHAVIOR.COUNTER_END - BEHAVIOR.COUNTER_START)

func _brawl(target: Vector3, delta: float, arena_radius: float, player_speed: float) -> void:
	_brawl_beat_left -= delta
	if _brawl_attacks == BEHAVIOR.BRAWL_ATTACKS and _brawl_beat_left <= 0.0:
		_begin_orbit()
		return
	var to_player := target - position
	var direction := to_player.normalized()
	var tail := _brawl_attacks % 2 == 1
	var reach := (definition.contact_range + (18.0 if tail else 0.0)) / PIXELS_PER_METER
	if to_player.length() > reach * 0.78:
		var pursuit_speed := maxf(definition.speed / PIXELS_PER_METER, player_speed * BEHAVIOR.BRAWL_PURSUIT_RATIO)
		_move(direction * pursuit_speed, delta, arena_radius)
	else:
		_feint_left -= delta
		if _feint_left <= 0.0:
			_feint_left = randf_range(0.1, 0.2)
			_feint_sign *= -1.0
		_move(Vector3.UP.cross(direction) * _feint_sign * BEHAVIOR.BRAWL_FEINT_SPEED / PIXELS_PER_METER, delta, arena_radius)
	_facing = direction if not direction.is_zero_approx() else _facing
	var in_reach := position.distance_to(target) <= reach
	if _brawl_hit_pending and _brawl_beat_left <= BEHAVIOR.BRAWL_BEAT - BEHAVIOR.BRAWL_IMPACT:
		_brawl_hit_pending = false
		if in_reach:
			bite_landed.emit(definition.contact_damage)
		_brawl_attacks += 1
	elif _brawl_beat_left <= 0.0 and in_reach and _brawl_attacks < BEHAVIOR.BRAWL_ATTACKS:
		_action = &"tail-whip" if tail else &"bite"
		_brawl_hit_pending = true
		_brawl_beat_left = BEHAVIOR.BRAWL_BEAT
	elif _brawl_beat_left <= 0.0:
		_action = &"run"

func _move(motion: Vector3, delta: float, arena_radius: float) -> void:
	if not motion.is_zero_approx():
		_facing = motion.normalized()
	position = _inside_arena(position + motion * delta, arena_radius)

func _inside_arena(point: Vector3, arena_radius: float) -> Vector3:
	return point.limit_length(arena_radius - hit_radius * 0.35)
