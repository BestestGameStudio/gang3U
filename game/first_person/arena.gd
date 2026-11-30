extends Node3D

const RAPTOR := preload("res://game/first_person/raptor.gd")
const FOREST := preload("res://game/first_person/forest.gd")
const HUD := preload("res://game/first_person/hud.gd")
const BESTIARY := preload("res://game/first_person/overworld_bestiary.gd")
const TRAVEL := preload("res://game/first_person/overworld_travel.gd")
const SHOP := preload("res://game/first_person/overworld_shop.gd")
const BOSS := preload("res://data/enemies/raptor_boss.tres")
const PACK := preload("res://data/enemies/raptor.tres")
const FIRE_CAST := preload("res://assets/audio/sfx/fireball_cast_soft.ogg")
const IMPACT := preload("res://assets/audio/sfx/fireball_impact.ogg")
const HURT := preload("res://assets/audio/sfx/player_hurt_oof_v1.ogg")
const DEATH := preload("res://assets/audio/sfx/player_death_v7.ogg")
const LOADOUT: Array[Spell] = [
	preload("res://data/spells/fire_ball.tres"),
	preload("res://data/spells/mana_shot.tres"),
	preload("res://data/spells/water_shot.tres"),
]
const ARENA_RADIUS := 16.0
const WALK_SPEED := 4.0
const START_DISTANCE := 4.0
const OVERWORLD_START_DISTANCE := 8.0
const FOREST_EXIT := Vector3(0.0, 0.0, 8.1)
const FOREST_EXIT_HALF_WIDTH := 1.15
const DASH_SPEED := 11.25
const DASH_TIME := 0.09
const DASH_COOLDOWN := 0.60
const PLAYER_MAX_HEALTH := 100
const PLAYER_HEIGHT := RAPTOR.BOSS_STANDING_HEIGHT * 0.25
const PLAYER_EYE_HEIGHT := PLAYER_HEIGHT * 0.92
const PLAYER_RADIUS := PLAYER_HEIGHT * 0.27
const MOUSE_SENSITIVITY := 0.0023
const JUMP_VELOCITY := 6.5
const GRAVITY := 17.0
const SPAWNS: Array[Vector3] = [
	Vector3(0.0, 0.0, -6.5),
	Vector3(-8.5, 0.0, -3.625),
	Vector3(8.5, 0.0, -3.625),
	Vector3(-6.125, 0.0, 5.75),
	Vector3(6.125, 0.0, 5.75),
]

enum Run { APPROACH, FIGHT, WON, LOST }

class Shot:
	var sprite: AnimatedSprite3D
	var spell: Spell
	var direction: Vector3
	var turn_from: Vector3
	var turn_to: Vector3
	var turn_left: float
	var redirected: bool
	var distance_left: float

var _run := Run.APPROACH
var _player_health := PLAYER_MAX_HEALTH
var _boss: RAPTOR
var _raptors: Array[RAPTOR] = []
var _shots: Array[Shot] = []
var _cooldowns := PackedFloat32Array([0.0, 0.0, 0.0])
var _selected_slot := 0
var _walked: float
var _dash_left: float
var _dash_cooldown_left: float
var _dash_direction := Vector3.ZERO
var _jump_velocity := 0.0
var _invulnerable: float
var _roar_left: float
var _hurt_left: float
var _counter_left: float
var _cast_flash_left: float
var _hit_confirm_left: float
var _pitch := 0.09
var _has_started: bool
var _from_overworld: bool
var _fire_held: bool
var _mana_held: bool
var _repeat_held: bool
var _impact_sound := AudioStreamPlayer.new()
var _caster_sound := AudioStreamPlayer.new()
var _player_sound := AudioStreamPlayer.new()

@onready var _forest: FOREST = $Forest
@onready var _player: Node3D = $Player
@onready var _camera: Camera3D = $Player/Camera
@onready var _enemy_root: Node3D = $Raptors
@onready var _spell_root: Node3D = $Spells
var _hud := HUD.new()

func _ready() -> void:
	var arrival := TRAVEL.arena_pose(get_tree(), TRAVEL.RAPTOR)
	_from_overworld = not arrival.is_empty()
	if _from_overworld:
		_player.rotation.y = arrival["arena_yaw"]
		_has_started = true
	_camera.position.y = PLAYER_EYE_HEIGHT
	_camera.rotation.x = _pitch
	_forest.build(ARENA_RADIUS, _camera)
	if _from_overworld:
		FOREST.add_gateway(_forest, FOREST_EXIT, PI, true)
	_impact_sound.stream = IMPACT
	_impact_sound.volume_db = -12.0
	_caster_sound.stream = FIRE_CAST
	_caster_sound.volume_db = -9.0
	_player_sound.volume_db = -5.0
	add_child(_impact_sound)
	add_child(_caster_sound)
	add_child(_player_sound)
	_hud.settings.extra_bindings = KeyBindings.FIRST_PERSON_ACTIONS
	_hud.settings_opened.connect(_release_mouse)
	$Interface.add_child(_hud)
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_hud.configure(LOADOUT, BOSS.max_hp, "Forest Raptor", _from_overworld)
	_update_hud()

func _input(event: InputEvent) -> void:
	if _hud.settings.is_open() or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER] and not event.is_action_pressed(&"world_map") and not get_viewport().gui_get_focus_owner() is Button:
			get_viewport().set_input_as_handled()
			_resume_or_retry()

func _unhandled_input(event: InputEvent) -> void:
	if _hud.settings.is_open():
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event.is_action_pressed(&"world_map"):
			get_viewport().set_input_as_handled()
			_hud.open_fight_menu()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_resume_or_retry()
		return
	if event is InputEventMouseMotion:
		_player.rotate_y(-event.screen_relative.x * MOUSE_SENSITIVITY)
		_pitch = clampf(_pitch - event.screen_relative.y * MOUSE_SENSITIVITY, -1.36, 1.36)
		_camera.rotation.x = _pitch
		return
	if event.is_echo():
		return
	if event.is_action(KeyBindings.slot_action(0)):
		_fire_held = event.is_pressed()
		if _fire_held:
			_cast(0)
	elif event.is_action(KeyBindings.slot_action(1)):
		_mana_held = event.is_pressed()
		if _mana_held:
			_cast(1)
	elif event.is_action_pressed(KeyBindings.slot_action(2)):
		_cast(2)
	elif event.is_action(StringName(KeyBindings.FIRST_PERSON_REPEAT)):
		_repeat_held = event.is_pressed()
		if _repeat_held:
			_cast(_selected_slot)
	elif event.is_action_pressed(&"dash"):
		_dash()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_release_mouse()

func _physics_process(delta: float) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_fire_held = false
		_mana_held = false
		_repeat_held = false
		_update_hud()
		return
	_dash_cooldown_left = maxf(0.0, _dash_cooldown_left - delta)
	_invulnerable = maxf(0.0, _invulnerable - delta)
	_roar_left = maxf(0.0, _roar_left - delta)
	_hurt_left = maxf(0.0, _hurt_left - delta)
	_counter_left = maxf(0.0, _counter_left - delta)
	_cast_flash_left = maxf(0.0, _cast_flash_left - delta)
	_hit_confirm_left = maxf(0.0, _hit_confirm_left - delta)
	for slot in _cooldowns.size():
		_cooldowns[slot] = maxf(0.0, _cooldowns[slot] - delta)
	if _fire_held:
		_cast(0)
	if _mana_held:
		_cast(1)
	if _repeat_held and _selected_slot != 2:
		_cast(_selected_slot)
	_move_player(delta)
	if _run == Run.APPROACH:
		if _from_overworld and _player.position.z > FOREST_EXIT.z and absf(_player.position.x) < FOREST_EXIT_HALF_WIDTH:
			_hud.open_fight_menu.call_deferred()
			return
		var start_distance := OVERWORLD_START_DISTANCE if _from_overworld else START_DISTANCE
		if _walked >= start_distance:
			_start_encounter.call_deferred()
	for raptor in _raptors:
		raptor.step(_player.position, delta, ARENA_RADIUS, WALK_SPEED)
	_update_shots(delta)
	for raptor in _raptors:
		raptor.animate()
	_camera.rotation.z = 0.014 * sin(_roar_left * 83.0) * _roar_left
	_forest.tick(delta, _run == Run.FIGHT)
	_update_hud()

func _resume_or_retry() -> void:
	if _run == Run.WON or _run == Run.LOST:
		get_tree().reload_current_scene()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_has_started = true

func _release_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_fire_held = false
	_mana_held = false
	_repeat_held = false

func _move_direction() -> Vector3:
	var input := Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
	return _player.basis * Vector3(input.x, 0.0, input.y)

func _move_player(delta: float) -> void:
	var previous := _player.position
	if Input.is_action_just_pressed(&"jump") and is_zero_approx(_player.position.y):
		_jump_velocity = JUMP_VELOCITY
	_jump_velocity -= GRAVITY * delta
	var jump_height := maxf(_player.position.y + _jump_velocity * delta, 0.0)
	if jump_height == 0.0:
		_jump_velocity = 0.0
	var speed := WALK_SPEED * (RAPTOR.BEHAVIOR.ROAR_PLAYER_SPEED_SCALE if _roar_left > 0.0 else 1.0)
	var dash_step := minf(_dash_left, delta)
	_dash_left -= dash_step
	var move_step := _dash_direction * DASH_SPEED * dash_step + _move_direction() * speed * (delta - dash_step)
	var horizontal := (Vector3(_player.position.x, 0.0, _player.position.z) + move_step).limit_length(ARENA_RADIUS - PLAYER_RADIUS)
	_player.position = Vector3(horizontal.x, jump_height, horizontal.z)
	if _run == Run.APPROACH and dash_step == 0.0:
		_walked += _player.position.distance_to(previous)

func _dash() -> void:
	if _dash_cooldown_left > 0.0 or _roar_left > 0.0:
		return
	_dash_direction = _move_direction()
	if _dash_direction.is_zero_approx():
		_dash_direction = -_player.basis.z
	_dash_direction = _dash_direction.normalized()
	_dash_left = DASH_TIME
	_dash_cooldown_left = DASH_COOLDOWN

func _start_encounter() -> void:
	if _run != Run.APPROACH:
		return
	_run = Run.FIGHT
	BESTIARY.record(BESTIARY.FOREST_RAPTOR)
	BESTIARY.record(BESTIARY.PACK_RAPTOR, SPAWNS.size() - 1)
	var formation := Basis(Vector3.UP, _player.rotation.y)
	for index in SPAWNS.size():
		var raptor := RAPTOR.new()
		raptor.name = "ForestRaptor" if index == 0 else "PackRaptor" + str(index)
		raptor.configure(BOSS if index == 0 else PACK)
		raptor.position = (_player.position + formation * SPAWNS[index]).limit_length(ARENA_RADIUS - 0.75)
		raptor.bite_landed.connect(apply_damage)
		raptor.spell_countered.connect(_on_counter)
		raptor.defeated.connect(_on_defeated)
		_enemy_root.add_child(raptor)
		_raptors.append(raptor)
		if index == 0:
			_boss = raptor

func _cast(slot: int) -> void:
	if _run == Run.WON or _run == Run.LOST:
		return
	_selected_slot = slot
	var spell := LOADOUT[slot]
	var direction := -_camera.global_basis.z
	if spell.recast_redirect:
		for index in range(_shots.size() - 1, -1, -1):
			var live := _shots[index]
			if live.spell == spell and not live.redirected:
				var aim_point := _camera.global_position + direction * spell.range / RAPTOR.PIXELS_PER_METER
				live.turn_from = live.direction
				live.turn_to = live.sprite.position.direction_to(aim_point)
				live.turn_left = spell.redirect_curve_duration
				live.redirected = true
				_cast_flash_left = 0.18
				return
	if _cooldowns[slot] > 0.0:
		return
	_cooldowns[slot] = spell.cooldown
	_cast_flash_left = 0.18
	if slot == 0:
		_caster_sound.play()
	var shot := Shot.new()
	shot.spell = spell
	shot.direction = direction
	shot.distance_left = spell.range / RAPTOR.PIXELS_PER_METER
	shot.sprite = AnimatedSprite3D.new()
	shot.sprite.sprite_frames = spell.projectile_frames if spell.projectile_frames != null else Projectile.PROJECTILE_SPRITES
	shot.sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	shot.sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	shot.sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	shot.sprite.pixel_size = 1.0 / RAPTOR.PIXELS_PER_METER
	var animation := &"spin"
	if spell.projectile_frames == null:
		var size_factor := clampf(spell.radius / Projectile.SPRITE_RADIUS_DIVISOR, Projectile.SPRITE_SCALE_MIN, Projectile.SPRITE_SCALE_MAX)
		shot.sprite.pixel_size *= size_factor
		shot.sprite.offset = Projectile.SPRITE_HEAD_OFFSET
		animation = Projectile.sprite_anim_for(spell)
	shot.sprite.position = _camera.global_position + direction * 0.16
	_size_projectile(shot)
	var cast_animation := StringName(String(animation) + "_start")
	if shot.sprite.sprite_frames.has_animation(cast_animation):
		shot.sprite.animation_finished.connect(shot.sprite.play.bind(animation), CONNECT_ONE_SHOT)
		shot.sprite.play(cast_animation)
	else:
		shot.sprite.play(animation)
	_spell_root.add_child(shot.sprite)
	_shots.append(shot)

func _update_shots(delta: float) -> void:
	for index in range(_shots.size() - 1, -1, -1):
		var shot := _shots[index]
		if shot.turn_left > 0.0:
			shot.turn_left = maxf(0.0, shot.turn_left - delta)
			var turn := 1.0 - shot.turn_left / shot.spell.redirect_curve_duration
			shot.direction = shot.turn_from.slerp(shot.turn_to, smoothstep(0.0, 1.0, turn)).normalized()
		var start := shot.sprite.position
		var step := minf(shot.distance_left, shot.spell.projectile_speed * delta / RAPTOR.PIXELS_PER_METER)
		if shot.direction.y < -0.001:
			step = minf(step, maxf(0.0, -start.y / shot.direction.y))
		var first: RAPTOR
		var nearest := step
		for raptor in _raptors:
			if raptor.state == RAPTOR.State.DEFEATED:
				continue
			raptor.consider_projectile(shot.sprite.get_instance_id(), start, shot.direction, shot.spell)
			var hit := _intersection(start, shot.direction, raptor.hit_center, raptor.hit_radius + shot.spell.radius / RAPTOR.PIXELS_PER_METER)
			if hit >= 0.0 and hit <= nearest:
				nearest = hit
				first = raptor
		shot.sprite.position = start + shot.direction * nearest
		_size_projectile(shot)
		shot.distance_left -= nearest
		if first != null:
			first.apply_damage(roundi(shot.spell.damage))
			_impact_sound.play()
			_hit_confirm_left = 0.14
		if first != null or shot.distance_left <= 0.0 or shot.sprite.position.y <= 0.005 or shot.sprite.position.slide(Vector3.UP).length() >= ARENA_RADIUS + 0.8:
			shot.sprite.queue_free()
			_shots.remove_at(index)

func _size_projectile(shot: Shot) -> void:
	var view_distance := _camera.global_position.distance_to(shot.sprite.position)
	shot.sprite.scale = Vector3.ONE * clampf(view_distance / 1.25, 0.12, 1.0)

func _intersection(origin: Vector3, direction: Vector3, center: Vector3, radius: float) -> float:
	var offset := center - origin
	var front := offset.dot(direction)
	var gap := radius * radius - (offset - direction * front).length_squared()
	if gap < 0.0:
		return -1.0
	var crossing := sqrt(gap)
	if front + crossing < 0.0:
		return -1.0
	return maxf(0.0, front - crossing)

func apply_damage(amount: int) -> void:
	if _run != Run.FIGHT or _invulnerable > 0.0 or _dash_left > 0.0:
		return
	_player_health = maxi(0, _player_health - amount)
	_hurt_left = 0.32
	_player_sound.stream = DEATH if _player_health == 0 else HURT
	_player_sound.play()
	if _player_health == 0:
		_run = Run.LOST
		_release_mouse()

func _on_counter(boss: bool) -> void:
	_counter_left = 0.65
	_invulnerable = RAPTOR.BEHAVIOR.COUNTER_INVULNERABILITY
	if boss:
		_roar_left = RAPTOR.BEHAVIOR.ROAR_DURATION

func _on_defeated(raptor: Node3D) -> void:
	if raptor == _boss and _run == Run.FIGHT:
		_run = Run.WON
		if _from_overworld:
			SHOP.record_raptor_victory(get_tree())
		_release_mouse()

func _update_hud() -> void:
	var boss_health := _boss.health if is_instance_valid(_boss) else -1
	var status := ""
	match _run:
		Run.WON:
			status = "Forest Raptor defeated"
		Run.LOST:
			status = "You fell to the pack"
		_:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				status = "Paused" if _has_started else "Forest Raptor"
	_hud.present(
		_player_health, boss_health, _cooldowns, _selected_slot, _dash_cooldown_left / DASH_COOLDOWN,
		_hurt_left, _cast_flash_left, _hit_confirm_left, "Forest Raptor",
		"COUNTER LANDED" if _counter_left > 0.0 else "Land a spell hit on cyan", _run == Run.APPROACH,
		status, _run == Run.WON or _run == Run.LOST
	)
