extends Node3D

const SOURCE := preload("res://game/world/overworld.tscn")
const ENEMIES := preload("res://game/first_person/overworld_enemies.gd")
const ENEMY := preload("res://game/first_person/overworld_enemy.gd")
const SPELLS := preload("res://game/first_person/overworld_spells.gd")
const HUD := preload("res://game/first_person/hud.gd")
const HURT := preload("res://assets/audio/sfx/player_hurt_oof_v1.ogg")
const DEATH := preload("res://assets/audio/sfx/player_death_v7.ogg")
const DRESSING := preload("res://game/first_person/overworld_dressing.gd")
const TERRAIN := preload("res://game/first_person/overworld_terrain.gd")
const ENTRANCES := preload("res://game/first_person/overworld_arena_entrances.gd")
const SANCTUM := preload("res://game/first_person/sandstone_encounter.gd")
const TRAVEL := preload("res://game/first_person/overworld_travel.gd")
const BESTIARY := preload("res://game/first_person/overworld_bestiary.gd")
const HUB_PANEL := preload("res://game/first_person/hub_panel.gd")
const BESTIARY_PANEL := preload("res://game/first_person/bestiary_panel.gd")
const DIRECTORY_PANEL := preload("res://game/first_person/spell_directory_panel.gd")
const SHOP := preload("res://game/first_person/overworld_shop.gd")
const DAY_NIGHT_CLOCK := preload("res://game/core/day_night_clock.gd")
const FIREFLIES := preload("res://game/first_person/overworld_fireflies.gd")
const PLAYER_HEIGHT := DRESSING.VILLAGE_DOOR_HEIGHT
const EYE_HEIGHT := PLAYER_HEIGHT - 0.12
const SPAWN_YAW := -0.69
const WALK_SPEED := 4.7
const INITIAL_OVERWORLD_TIME := 0.05
const DASH_SPEED := 11.25
const DASH_TIME := 0.13
const DASH_COOLDOWN := 0.60
const MOUSE_SENSITIVITY := 0.0023
const GRAVITY := 17.0
const JUMP_VELOCITY := 6.5
const MAX_HEALTH := 100
const DAMAGE_GRACE := 0.48
const KNOCKBACK_TIME := 0.34
const SANCTUM_TITLE := "Sunbound Sanctum"
const COUNTER_REACH := 1.6
const COUNTER_FRONT := Vector3(0.0, 0.0, 1.65)

@onready var _terrain: TERRAIN = $Terrain
@onready var _player: CharacterBody3D = $Player
@onready var _capsule: CollisionShape3D = $Player/Capsule
@onready var _camera: Camera3D = $Player/Camera

var _enemies: ENEMIES
var _spells: SPELLS
var _dressing: DRESSING
var _entrances: ENTRANCES
var _hud := HUD.new()
var _player_sound := AudioStreamPlayer.new()
var _music := MusicDirector.new()
var _player_health := MAX_HEALTH
var _damage_grace := 0.0
var _hurt_left := 0.0
var _has_started := false
var _spawn: Vector2
var _dash_left: float
var _dash_cooldown: float
var _dash_direction := Vector3.ZERO
var _sanctum_active := false
var _sanctum_victory := false
var _sanctum_checkpoint: Vector2
var _sanctum_yaw: float
var _knockback_velocity := Vector3.ZERO
var _knockback_left := 0.0
var _entry_title := "Overworld"
var _shop := SHOP.new()
var _sanctum_coins: int
var _hub_panels: Array[HUB_PANEL] = []
var _active_hub_panel: HUB_PANEL
var _spell_directory: DIRECTORY_PANEL
var _hub_prompt := Label.new()
var _day_night_clock: DayNightClock
var _world_environment: WorldEnvironment
var _sun: DirectionalLight3D
var _base_ambient := Color("#d0dadd")
var _base_fog := Color("#a1bfbf")
var _base_sky_top := Color("#3d85b0")
var _base_sky_horizon := Color("#c2d9c7")


func _ready() -> void:
	_day_night_clock = DAY_NIGHT_CLOCK.find_clock(get_tree())
	if _day_night_clock == null:
		_day_night_clock = DAY_NIGHT_CLOCK.ensure(get_tree())
		_day_night_clock.time_of_day = INITIAL_OVERWORLD_TIME
	_world_environment = $Environment
	_sun = $Sun
	_mount_day_night()
	(_capsule.shape as CapsuleShape3D).height = PLAYER_HEIGHT
	_capsule.position.y = PLAYER_HEIGHT * 0.5
	_camera.position.y = EYE_HEIGHT
	var source := SOURCE.instantiate() as Node2D
	_spawn = (source.get_node("PlayerSpawn") as Marker2D).position
	var sanctum_source := source.get_node("DesertStatueArena") as DesertStatueArena
	var sanctum_center := sanctum_source.position
	_sanctum_coins = sanctum_source.victory_coins
	_terrain.build(source)
	_mount_fireflies(source)
	_enemies = ENEMIES.new(source, self, source_to_world, PLAYER_HEIGHT, _capsule.position.y)
	add_child(_enemies)
	var enemy_positions: Array[Vector3] = []
	for actor in _enemies.actors:
		enemy_positions.append(actor.position)
	_dressing = DRESSING.new()
	_dressing.name = "Landmarks"
	add_child(_dressing)
	_dressing.build(source, source_to_world, enemy_positions)
	source.free()
	resume_at(_spawn, SPAWN_YAW)
	_mount_entrances(sanctum_center)
	_spells = SPELLS.new(_camera)
	add_child(_spells)
	_player_sound.volume_db = -5.0
	add_child(_player_sound)
	_music.name = "MusicDirector"
	add_child(_music)
	_mount_hub_services()
	_hud.settings.dev_wallet = _shop.wallet()
	_hud.settings.dev_progress = _spells.progress
	_hud.settings.extra_bindings = KeyBindings.FIRST_PERSON_ACTIONS
	_hud.settings_opened.connect(_set_mouse.bind(false))
	$Interface.add_child(_hud)
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_hud.configure(_spells.get_slots(), SANCTUM.MAX_HEALTH, _entry_title, false, "Step onto the seal to awaken the Sunbound Sovereign")
	_spells.slots_changed.connect(func(): _hud.set_spells(_spells.get_slots()))
	_music.start_overworld()
	_set_mouse(false)
	_update_day_night()


func _process(_delta: float) -> void:
	_update_day_night()


func _mount_day_night() -> void:
	var environment := _world_environment.environment.duplicate(true) as Environment
	_world_environment.environment = environment
	var sky := environment.sky.duplicate(true) as Sky
	environment.sky = sky
	sky.sky_material = sky.sky_material.duplicate(true) as ProceduralSkyMaterial
	_base_ambient = environment.ambient_light_color
	_base_fog = environment.fog_light_color
	var sky_material := sky.sky_material as ProceduralSkyMaterial
	_base_sky_top = sky_material.sky_top_color
	_base_sky_horizon = sky_material.sky_horizon_color


func _update_day_night() -> void:
	if _day_night_clock == null or _world_environment == null:
		return
	var tint := _day_night_clock.tint_color()
	var environment := _world_environment.environment
	environment.ambient_light_color = _base_ambient * tint
	environment.fog_light_color = _base_fog * tint
	var sky := environment.sky.sky_material as ProceduralSkyMaterial
	sky.sky_top_color = _base_sky_top * tint
	sky.sky_horizon_color = _base_sky_horizon * tint
	sky.ground_horizon_color = sky.sky_horizon_color
	_sun.light_color = Color(1.0, 0.91, 0.76)
	_sun.light_energy = 1.14 * maxf(tint.r, 0.08)


func _mount_fireflies(source: Node2D) -> void:
	var ground := source.get_node("Ground") as OverworldGround
	var fireflies := FIREFLIES.new()
	fireflies.name = "Fireflies"
	fireflies.terrain = _terrain
	fireflies.grass_patches = ground.grass_patches
	fireflies.decor = ground.decor
	add_child(fireflies)


func _mount_hub_services() -> void:
	_shop.setup_overworld(_spells.has_spell, _spells.unlock_spell)
	add_child(_shop)
	_enemies.enemy_defeated.connect(_shop.on_enemy_defeated)
	_spell_directory = DIRECTORY_PANEL.new()
	_spell_directory.setup(_spells)
	_hub_panels.assign([BESTIARY_PANEL.new(), _spell_directory, _shop.panel])
	for panel: HUB_PANEL in _hub_panels:
		$Interface.add_child(panel)
		panel.closed.connect(_close_hub_panel)
	_hub_prompt.name = "HubInteraction"
	_hub_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hub_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hub_prompt.add_theme_font_size_override("font_size", 28)
	_hub_prompt.add_theme_color_override("font_color", HUD.CYAN)
	_hub_prompt.add_theme_color_override("font_outline_color", HUD.DARK)
	_hub_prompt.add_theme_constant_override("outline_size", 8)
	$Interface.add_child(_hub_prompt)
	_hub_prompt.set_anchors_and_offsets_preset(Control.PRESET_HCENTER_WIDE)
	_hub_prompt.offset_top = 34.0
	_hub_prompt.offset_bottom = 70.0
	_hub_prompt.hide()


func _nearest_hub_station() -> int:
	if _sanctum_active or _player_health == 0:
		return -1
	var nearest := -1
	var limit := COUNTER_REACH ** 2
	for index in _dressing.hub_positions.size():
		var at := _dressing.hub_positions[index] + COUNTER_FRONT
		var distance_squared := _player.global_position.distance_squared_to(at)
		if distance_squared < limit:
			limit = distance_squared
			nearest = index
	return nearest


func _open_hub_panel(panel: HUB_PANEL) -> void:
	_active_hub_panel = panel
	_set_mouse(false)
	_hud.hide()
	_active_hub_panel.open()


func _close_hub_panel() -> void:
	_active_hub_panel = null
	_hud.show()
	_set_mouse(true)


func _mount_entrances(sanctum_center: Vector2) -> void:
	_entrances = ENTRANCES.new()
	_entrances.name = "ArenaEntrances"
	add_child(_entrances)
	_entrances.build(source_to_world, sanctum_center)
	_mount_sanctum()
	var pose := TRAVEL.take_return_pose(get_tree())
	if not pose.is_empty():
		var position_on_ground: Vector3 = pose["position"]
		resume_at(world_to_source(position_on_ground), pose["yaw"])
	elif TRAVEL.take_sanctum_shortcut(get_tree()):
		_entry_title = SANCTUM_TITLE
		resume_at(sanctum_center + Vector2.DOWN * 7.0 * TERRAIN.PIXELS_PER_METER, 0.0)


func _mount_sanctum() -> void:
	_entrances.reset_sanctum()
	_entrances.sanctum.player_hit.connect(_on_sanctum_player_hit)
	_entrances.sanctum.started.connect(_music.start_statue_boss)
	_entrances.sanctum.defeated.connect(_music.on_statue_fight_won)
	_entrances.sanctum.defeated.connect(_on_sanctum_defeated)


func _start_sanctum() -> void:
	if _entrances.sanctum.phase != SANCTUM.Phase.DORMANT or _player_health <= 0:
		return
	_sanctum_checkpoint = world_to_source(_player.global_position)
	_sanctum_yaw = _player.rotation.y
	_sanctum_active = true
	_player.collision_mask &= ~ENEMY.ENEMY_LAYER
	_entrances.sanctum.start(_entrances.sanctum.to_local(_player.global_position))
	BESTIARY.record(BESTIARY.SOVEREIGN)
	_update_hud()


func _on_sanctum_player_hit(amount: int, knockback: Vector3) -> void:
	if apply_damage(amount) and not knockback.is_zero_approx():
		_knockback_left = KNOCKBACK_TIME
		_knockback_velocity = _entrances.sanctum.global_basis * knockback / KNOCKBACK_TIME


func _on_sanctum_defeated() -> void:
	_sanctum_active = false
	_sanctum_victory = true
	_knockback_left = 0.0
	_player.collision_mask |= ENEMY.ENEMY_LAYER
	_spells.clear_shots()
	var rewards: RewardTable = preload("res://data/rewards/boss_token_table.tres")
	var reward := rewards.roll([])
	if reward != null and reward.kind == RewardEntry.Kind.UPGRADE_TOKEN:
		_spells.progress.add_upgrade_token()
	_shop.on_sanctum_victory(_sanctum_coins)
	_set_mouse(false)


func _retry_sanctum() -> void:
	_music.stop_boss()
	_mount_sanctum()
	resume_at(_sanctum_checkpoint, _sanctum_yaw)
	_player_health = MAX_HEALTH
	_damage_grace = 0.0
	_hurt_left = 0.0
	_dash_cooldown = 0.0
	_knockback_left = 0.0
	_player_sound.stop()
	_spells.reset()
	_start_sanctum()


func source_to_world(point: Vector2) -> Vector3:
	return _terrain.ground_position(point)


func world_to_source(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z) * TERRAIN.PIXELS_PER_METER


func resume_at(point: Vector2, yaw: float) -> void:
	_player.position = source_to_world(point) + Vector3.UP * 0.04
	_player.rotation.y = yaw
	_player.velocity = Vector3.ZERO
	_dash_left = 0.0
	_camera.rotation.x = -0.05


func _input(event: InputEvent) -> void:
	if _active_hub_panel != null:
		if event.is_action_pressed(&"ui_cancel") or (_active_hub_panel == _spell_directory and event.is_action_pressed(&"equip_panel")):
			get_viewport().set_input_as_handled()
			_active_hub_panel.close()
		return
	if _hud.settings.is_open() or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER] and not event.is_action_pressed(&"world_map") and not get_viewport().gui_get_focus_owner() is Button:
			get_viewport().set_input_as_handled()
			_resume_or_retry()


func _unhandled_input(event: InputEvent) -> void:
	if _active_hub_panel != null or _hud.settings.is_open():
		return
	if event.is_action_pressed(&"world_map"):
		_set_mouse(false)
		get_viewport().set_input_as_handled()
		_hud.open_fight_menu()
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_resume_or_retry()
		return
	if event.is_action_pressed(&"equip_panel"):
		get_viewport().set_input_as_handled()
		_open_hub_panel(_spell_directory)
		return
	if event.is_action_pressed(KeyBindings.HUB_INTERACT):
		var station := _nearest_hub_station()
		if station != -1:
			get_viewport().set_input_as_handled()
			_open_hub_panel(_hub_panels[station])
		return
	if event is InputEventMouseMotion:
		_player.rotate_y(-event.screen_relative.x * MOUSE_SENSITIVITY)
		_camera.rotation.x = clampf(_camera.rotation.x - event.screen_relative.y * MOUSE_SENSITIVITY, -1.36, 1.36)
	else:
		_spells.handle_input(event)


func _resume_or_retry() -> void:
	if _player_health <= 0:
		if not _sanctum_active:
			_shop.reset_run()
			get_tree().reload_current_scene()
			return
		_retry_sanctum()
	_sanctum_victory = false
	_has_started = true
	_set_mouse(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		_set_mouse(false)


func _set_mouse(captured: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE
	if not captured:
		_spells.release_input()
	_update_hud()


func _physics_process(delta: float) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	_dash_left = maxf(0.0, _dash_left - delta)
	_dash_cooldown = maxf(0.0, _dash_cooldown - delta)
	_damage_grace = maxf(0.0, _damage_grace - delta)
	_hurt_left = maxf(0.0, _hurt_left - delta)
	_move_player(delta)
	var sanctum := _entrances.sanctum
	var local_player := sanctum.to_local(_player.global_position).slide(Vector3.UP)
	_spells.step(_player, _enemies.actors, delta, _enemies.trace_smoke, sanctum if _sanctum_active else null)
	if _sanctum_active:
		sanctum.step.call_deferred(local_player, delta)
	elif sanctum.phase == SANCTUM.Phase.DORMANT and local_player.length_squared() <= ENTRANCES.SUNBOUND_SEAL_RADIUS ** 2:
		_start_sanctum.call_deferred()
	else:
		_enemies.step(_player, _camera, delta)
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_entrances.check_forest(_player)
	_update_hud()


func _move_player(delta: float) -> void:
	var axes := Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
	var motion := _player.basis * Vector3(axes.x, 0.0, axes.y)
	if _dash_cooldown <= 0.0 and Input.is_action_just_pressed(&"dash"):
		_dash_direction = motion.normalized() if motion.length_squared() > 0.0 else -_player.basis.z
		_dash_left = DASH_TIME
		_dash_cooldown = DASH_COOLDOWN
	var speed := WALK_SPEED
	if _dash_left > 0.0:
		motion = _dash_direction
		speed = DASH_SPEED
	var velocity := motion * speed + _spells.launch_velocity(delta)
	if _sanctum_active:
		var knockback_step := minf(_knockback_left, delta)
		_knockback_left -= knockback_step
		var sanctum := _entrances.sanctum
		var previous := sanctum.to_local(_player.global_position).slide(Vector3.UP)
		var movement := sanctum.global_basis.inverse() * (velocity * delta + _knockback_velocity * knockback_step)
		var limit := ENTRANCES.SUNBOUND_RADIUS - (_capsule.shape as CapsuleShape3D).radius
		var destination := sanctum.constrain_player(previous, (previous + movement).limit_length(limit))
		velocity = sanctum.global_basis * (destination - previous) / delta
	_player.velocity.x = velocity.x
	_player.velocity.z = velocity.z
	if Input.is_action_just_pressed(&"jump") and _player.is_on_floor():
		_player.velocity.y = JUMP_VELOCITY
	_player.velocity.y -= GRAVITY * delta
	_player.move_and_slide()
	if _player.position.y < TERRAIN.SEA_LEVEL - 3.0:
		resume_at(_spawn, SPAWN_YAW)


func apply_damage(amount: int, repeated: bool = false) -> bool:
	if amount <= 0 or not player_can_act() or (_damage_grace > 0.0 and not repeated):
		return false
	_player_health = maxi(0, _player_health - amount)
	_hurt_left = 0.32
	if not repeated:
		_damage_grace = DAMAGE_GRACE
	_player_sound.stream = DEATH if _player_health == 0 else HURT
	_player_sound.play()
	if _player_health == 0:
		_spells.clear_shots()
		_set_mouse(false)
	return true


func player_can_act() -> bool:
	return _player_health > 0 and _dash_left <= 0.0


func enemy_spells_held(point: Vector3) -> bool:
	return _spells.freezes_point(point)


func intercept_summon_attack(actor: ENEMY, amount: int) -> bool:
	return _spells.absorb_attack(actor, amount)


func summon_target(actor: ENEMY) -> CharacterBody3D:
	return _spells.summon_target(actor)


func player_can_be_hooked() -> bool:
	return player_can_act() and _damage_grace <= 0.0


func reel_toward(point: Vector3, speed: float, delta: float) -> float:
	if not player_can_act():
		return -1.0
	var before := _player.global_position
	var pull := (point - before).slide(Vector3.UP).limit_length(speed * delta)
	_player.move_and_collide(pull)
	return (_player.global_position - before).length()


func has_ground(point: Vector3) -> bool:
	return _terrain.has_ground(world_to_source(point))


func in_grass(point: Vector3) -> bool:
	return _terrain.in_grass(world_to_source(point))


func grass_can_see(viewer: Vector3, target: Vector3) -> bool:
	return not in_grass(target) or (in_grass(viewer) and world_to_source(viewer).distance_to(world_to_source(target)) <= TallGrass.SIGHT_RADIUS)


func cover_spots(near: Vector3, reach: float) -> Array[Vector3]:
	var spots := _dressing.cover_spots(near, reach)
	var start := near + Vector3.UP * 0.55
	var space := get_world_3d().direct_space_state
	for i in 12:
		var direction := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 12.0)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(start, start + direction * reach, 1))
		if not hit.is_empty() and absf(hit["normal"].y) < 0.35:
			spots.append(hit["position"])
	return spots


func rally_enemies(source, at: Vector3, reach: float, duration: float) -> void:
	_enemies.rally_nearby(source, at, reach, duration)


func alert_reds(source, at: Vector3, reach: float) -> void:
	_enemies.alert_reds(source, at, reach)


func throw_enemy_rock(from: Vector3, target: Vector3) -> bool:
	return _enemies.throw_rock(from, target)

func _update_hud() -> void:
	var station := _nearest_hub_station() if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else -1
	_hub_prompt.visible = station != -1
	if station != -1:
		_hub_prompt.text = "%s  %s" % [KeyBindings.action_label(KeyBindings.HUB_INTERACT), DRESSING.HUB_TITLES[station]]
	var status := ""
	var defeated := _player_health == 0
	if defeated:
		status = "You fell in Sunbound Sanctum" if _sanctum_active else "You fell in the overworld"
	elif _sanctum_victory:
		status = "The Sand General is defeated"
	elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		status = "Paused" if _has_started else _entry_title
	var sanctum := _entrances.sanctum
	var approach := sanctum.phase == SANCTUM.Phase.DORMANT and sanctum.to_local(_player.global_position).slide(Vector3.UP).length_squared() <= ENTRANCES.SUNBOUND_RADIUS ** 2
	_hud.present(
		_player_health, sanctum.health if _sanctum_active else -1, _spells.cooldowns, _spells.selected_slot,
		_dash_cooldown / DASH_COOLDOWN, _hurt_left, _spells.cast_flash, _spells.hit_flash,
		sanctum.boss_title(), sanctum.combat_hint(), approach, status, defeated, _sanctum_victory
	)
