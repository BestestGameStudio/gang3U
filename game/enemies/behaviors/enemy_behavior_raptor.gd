extends EnemyBehavior

const CounterCue = preload("res://game/enemies/raptor_counter_cue.gd")
const CombatEffects = preload("res://game/combat/combat_effects.gd")

enum State { ORBIT, CHARGE, ROAR, BRAWL }

# Placeholder combat tuning.
const FAST_PROJECTILE_SPEED := 650.0
const CHARGE_RUNOUT := 300.0
const COUNTER_START := 0.10
const COUNTER_END := 0.80
const COUNTER_INVULNERABILITY := 0.18
const SIDESTEP_DURATION := 0.14
const ROAR_DURATION := 1.0
const ROAR_PLAYER_SPEED_SCALE := 0.55
const BRAWL_ATTACKS := 4
const BRAWL_PURSUIT_RATIO := 1.15
const BRAWL_FEINT_SPEED := 90.0
const BRAWL_BEAT := 0.55
const BRAWL_IMPACT := 0.12

@export var boss := false
@export var orbit_radius := 280.0
@export var charge_speed := 1200.0
@export var perception_radius := 150.0
@export var sidestep_speed := 520.0

var state := State.ORBIT
var _orbit_sign := 0.0
var _orbit_left := 0.0
var _charge_direction := Vector2.ZERO
var _charge_left := 0.0
var _charge_target_distance := 0.0
var _bitten := false
var _counter_cue: CounterCue
var _brawl_attacks := 0
var _brawl_beat_left := 0.0
var _brawl_hit_pending := false
var _brawl_feint_left := 0.0
var _brawl_feint_side := 1.0
var _sidestep_left := 0.0
var _sidestep_direction := Vector2.ZERO
var _last_dodged_shot := 0

func physics_step(enemy: Enemy, target: Node2D, delta: float) -> void:
	if _counter_cue == null:
		_counter_cue = enemy.get_node("CounterCue") as CounterCue
	var player := target as Player
	if player == null or player.hp <= 0:
		_counter_cue.set_charge_progress(-1.0)
		enemy.velocity = Vector2.ZERO
		return
	if (state == State.ORBIT or state == State.BRAWL) and _sidestep(enemy, player, delta):
		return
	match state:
		State.ORBIT:
			_orbit(enemy, player, delta)
		State.CHARGE:
			_charge(enemy, player, delta)
		State.ROAR:
			enemy.velocity = Vector2.ZERO
		State.BRAWL:
			_brawl(enemy, player, delta)

func _orbit(enemy: Enemy, player: Player, delta: float) -> void:
	if _orbit_sign == 0.0:
		_orbit_sign = -1.0 if randf() < 0.5 else 1.0
		_begin_orbit(enemy)
	var center := player.global_position
	var radial := enemy.global_position - center
	var outward := radial.normalized() if not radial.is_zero_approx() else Vector2.RIGHT
	var on_ring := absf(radial.length() - orbit_radius) < 36.0
	if on_ring and _orbit_left <= 0.0:
		var to_player := player.global_position - enemy.global_position
		_charge_direction = to_player.normalized()
		_charge_target_distance = to_player.length()
		_charge_left = _charge_target_distance + CHARGE_RUNOUT
		_bitten = false
		state = State.CHARGE
		enemy.sprite.face_direction(_charge_direction)
		enemy.play_action(&"run", true)
		_charge(enemy, player, delta)
		return
	var waypoint := center + outward.rotated(_orbit_sign * 0.24) * orbit_radius
	enemy.velocity = enemy.global_position.direction_to(waypoint) * enemy.speed
	enemy.terrain_move_and_slide()
	if on_ring:
		_orbit_left -= maxf(0.0, radial.angle_to(enemy.global_position - center) * _orbit_sign)

func _begin_orbit(enemy: Enemy) -> void:
	state = State.ORBIT
	if _counter_cue != null:
		_counter_cue.set_charge_progress(-1.0)
	_orbit_left = randf_range(0.45, 1.25)
	enemy.clear_action()

func _charge(enemy: Enemy, player: Player, delta: float) -> void:
	var start := enemy.global_position
	enemy.velocity = _charge_direction * minf(charge_speed, _charge_left / delta)
	enemy.terrain_move_and_slide()
	var end := enemy.global_position
	var traveled := start.distance_to(end)
	_charge_left -= traveled
	var nearest := Geometry2D.get_closest_point_to_segment(player.global_position, start, end) if traveled > 0.001 else start
	if not _bitten and nearest.distance_to(player.global_position) <= enemy.contact_range:
		_bitten = true
		enemy.play_action(&"snap", true)
		enemy.deal_hit(player, enemy.contact_damage, OnHit.DELIVERY_CONTACT)
	if _charge_left <= 0.01 or traveled < 0.01:
		_begin_orbit(enemy)
		return

	# Use distance along the committed dash so sidestepping does not move the cue.
	var progress := _charge_progress()
	var remaining := _counter_window_left(progress)
	if remaining > 0.0:
		_counter_cue.show_window(remaining)
	else:
		var approach := progress / COUNTER_START if not _bitten and progress < COUNTER_START else -1.0
		_counter_cue.set_charge_progress(approach)

func _charge_progress() -> float:
	return (_charge_target_distance + CHARGE_RUNOUT - _charge_left) / _charge_target_distance

func _counter_window_left(progress: float) -> float:
	if _bitten or progress < COUNTER_START or progress >= COUNTER_END:
		return 0.0
	return (COUNTER_END - progress) / (COUNTER_END - COUNTER_START)

func try_spell_counter(enemy: Enemy, player: Player) -> void:
	if state != State.CHARGE or _counter_window_left(_charge_progress()) <= 0.0:
		return
	_bitten = true
	_counter_cue.confirm()
	player.grant_invulnerability(COUNTER_INVULNERABILITY)
	CombatEffects.hit_spark(enemy.get_parent(), player.global_position)
	if boss:
		_start_roar(enemy, player)

func _start_roar(enemy: Enemy, player: Player) -> void:
	var camera := enemy.get_viewport().get_camera_2d() as FollowCamera
	if camera != null:
		camera.shake(7.0, ROAR_DURATION)
	state = State.ROAR
	enemy.velocity = Vector2.ZERO
	enemy.sprite.face_direction(enemy.global_position.direction_to(player.global_position))
	enemy.play_action(&"roar", true)
	player.restrict_movement(enemy, ROAR_PLAYER_SPEED_SCALE)
	var roar_audio := enemy.get_node("RoarAudio") as AudioStreamPlayer2D
	roar_audio.play()
	var timer := enemy.get_node("RoarTimer") as Timer
	timer.timeout.connect(_finish_roar.bind(enemy, player), CONNECT_ONE_SHOT)
	timer.start(ROAR_DURATION)

func _finish_roar(enemy: Enemy, player: Player) -> void:
	if is_instance_valid(player):
		player.release_movement_restriction(enemy)
	state = State.BRAWL
	_brawl_attacks = 0
	_brawl_beat_left = 0.0
	_brawl_hit_pending = false
	_brawl_feint_left = 0.0
	enemy.clear_action()

func _brawl(enemy: Enemy, player: Player, delta: float) -> void:
	_brawl_beat_left -= delta
	if _brawl_attacks == BRAWL_ATTACKS and _brawl_beat_left <= 0.0:
		_begin_orbit(enemy)
		return
	var to_player := player.global_position - enemy.global_position
	var direction := to_player.normalized()
	var tail := _brawl_attacks % 2 == 1
	var reach := enemy.contact_range + (18.0 if tail else 0.0)
	if to_player.length() > reach * 0.78:
		var pursuit_speed := maxf(enemy.speed, player.move_speed() * BRAWL_PURSUIT_RATIO)
		enemy.velocity = direction * pursuit_speed
	else:
		_brawl_feint_left -= delta
		if _brawl_feint_left <= 0.0:
			_brawl_feint_left = randf_range(0.1, 0.2)
			_brawl_feint_side *= -1.0
		enemy.velocity = direction.orthogonal() * _brawl_feint_side * BRAWL_FEINT_SPEED
	enemy.terrain_move_and_slide()
	var in_reach := enemy.global_position.distance_to(player.global_position) <= reach
	if _brawl_hit_pending and _brawl_beat_left <= BRAWL_BEAT - BRAWL_IMPACT:
		_brawl_hit_pending = false
		if in_reach:
			enemy.deal_hit(player, enemy.contact_damage, OnHit.DELIVERY_CONTACT)
		_brawl_attacks += 1
	elif _brawl_beat_left <= 0.0 and in_reach:
		enemy.sprite.face_direction(to_player)
		enemy.play_action(&"tail" if tail else &"bite")
		_brawl_hit_pending = true
		_brawl_beat_left = BRAWL_BEAT

func _sidestep(enemy: Enemy, player: Player, delta: float) -> bool:
	if _sidestep_left <= 0.0:
		var nearest := perception_radius
		var threat: Projectile
		var side := Vector2.ZERO
		for shot: Projectile in enemy.get_tree().get_nodes_in_group(&"projectiles"):
			if shot.get_instance_id() == _last_dodged_shot or shot.is_queued_for_deletion() or shot.freeze.is_frozen():
				continue
			var source := shot.source
			if not is_instance_valid(source) or (source != player and not source is Summon):
				continue
			if shot.spell.projectile_speed < FAST_PROJECTILE_SPEED:
				continue
			var offset := enemy.global_position - shot.global_position
			var distance := offset.length()
			var ahead := offset.dot(shot.direction)
			var cross := shot.direction.cross(offset)
			if distance < nearest and ahead > 0.0 and absf(cross) < enemy.contact_range * 0.5 + shot.spell.radius:
				nearest = distance
				threat = shot
				side = Vector2(-shot.direction.y, shot.direction.x) * (-1.0 if cross < 0.0 else 1.0)
		if threat == null:
			return false
		_last_dodged_shot = threat.get_instance_id()
		_sidestep_left = SIDESTEP_DURATION
		_sidestep_direction = side
	_sidestep_left -= delta
	enemy.velocity = _sidestep_direction * sidestep_speed
	enemy.terrain_move_and_slide()
	return true
