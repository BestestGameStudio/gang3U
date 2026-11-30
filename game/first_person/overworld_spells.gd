extends Node3D

signal spell_cast(spell: Spell)
signal spell_unlocked(spell: Spell)
signal spell_replaced(old_spell: Spell, new_spell: Spell)
signal slot_cleared(slot: int)
signal slots_changed
signal hook_resolved(spell: Spell, count: int)
signal seismic_detected(spell: Spell, enemy: Node)

const TERRAIN := preload("res://game/first_person/overworld_terrain.gd")
const ENEMY := preload("res://game/first_person/overworld_enemy.gd")
const SANCTUM := preload("res://game/first_person/sandstone_encounter.gd")
const EFFECTS := preload("res://game/first_person/overworld_spell_effects.gd")
const FIRE_CAST := preload("res://assets/audio/sfx/fireball_cast_soft.ogg")
const IMPACT := preload("res://assets/audio/sfx/fireball_impact.ogg")
const SLOT_KEYS: Array[String] = ["LMB", "RMB", "Q", "F", "R"]
const SAVE_KEY := &"first_person_spell_progress"
const METERS := 1.0 / TERRAIN.PIXELS_PER_METER
const STARTING_SPELLS: Array[Spell] = [
	preload("res://data/spells/fire_ball.tres"),
	preload("res://data/spells/mana_shot.tres"),
	preload("res://data/spells/water_shot.tres"),
]

class Shot:
	var sprite: AnimatedSprite3D
	var spell: Spell
	var source: Spell
	var direction: Vector3
	var turn_offset: Vector3
	var turn_target: Vector3
	var turn_left: float
	var redirects := 0
	var distance_left: float
	var hits := 0
	var hit_times := {}
	var released := false
	var hovering := false
	var hover_target: Vector3
	var hover_left: float

class Burst:
	var spell: Spell
	var source: Spell
	var remaining: int
	var time_left: float

var cooldowns := PackedFloat32Array()
var selected_slot := 0
var cast_flash := 0.0
var hit_flash := 0.0
var progress := SpellProgress.new()
var _slots: Array[Spell] = []
var _unlocked: Array[Spell] = STARTING_SPELLS.duplicate()
var _recovery: Dictionary = {}
var _water_redirect_cooldown := 0.0
var _shots: Array[Shot] = []
var _bursts: Array[Burst] = []
var _held: Dictionary = {}
var _charges: Dictionary = {}
var _router := SpellTriggerRouter.new()
var _cast_queue: Array[Dictionary] = []
var _clock := 0.0
var _launch: Burst
var _launch_meters: Vector3
var _camera: Camera3D
var _player: CharacterBody3D
var _caster_sound := AudioStreamPlayer.new()
var _impact_sound := AudioStreamPlayer.new()
var _effects: EFFECTS


func _init(camera: Camera3D) -> void:
	name = "Spells"
	_camera = camera
	_player = camera.get_parent() as CharacterBody3D
	_slots.assign(STARTING_SPELLS)
	_slots.resize(SLOT_KEYS.size())
	cooldowns.resize(SLOT_KEYS.size())
	_caster_sound.stream = FIRE_CAST
	_caster_sound.volume_db = -9.0
	_impact_sound.stream = IMPACT
	_impact_sound.volume_db = -12.0
	add_child(_caster_sound)
	add_child(_impact_sound)
	_effects = EFFECTS.new(_camera, _player, hook_resolved.emit, seismic_detected.emit, _deal_damage)
	add_child(_effects)
	progress.name = "SpellProgress"
	progress.upgrades = UpgradeCatalog.all()
	add_child(progress)


func _ready() -> void:
	progress.bind_overworld_caster(self)
	var state: Dictionary = get_tree().root.get_meta(SAVE_KEY, {})
	if not state.is_empty():
		_unlocked.assign(state["unlocked"])
		_slots.assign(state["slots"])
		progress.restore_run_state(state["progress"])
		_effects.hammer_crit = state.get("hammer_crit", 0.0)
	spell_unlocked.connect(func(_spell): _save())
	slots_changed.connect(_save)
	progress.upgrades_changed.connect(func(_spell): _save())
	progress.cast_progress_changed.connect(func(_spell): _save())
	progress.tokens_changed.connect(func(_tokens): _save())


func _save() -> void:
	get_tree().root.set_meta(SAVE_KEY, {
		"unlocked": _unlocked.duplicate(),
		"slots": _slots.duplicate(),
		"progress": progress.capture_run_state(),
		"hammer_crit": _effects.hammer_crit,
	})


func get_unlocked() -> Array[Spell]:
	return _unlocked.duplicate()


func get_slots() -> Array[Spell]:
	return _slots.duplicate()


func get_slot_spell(slot: int) -> Spell:
	return _slots[slot] if slot >= 0 and slot < _slots.size() else null


static func slot_key_label(slot: int) -> String:
	return SLOT_KEYS[slot] if slot >= 0 and slot < SLOT_KEYS.size() else ""


func has_spell(spell: Spell) -> bool:
	if spell in _unlocked:
		return true
	return progress.upgrade_chain(spell).any(func(row: SpellUpgrade): return row.result_spell in _unlocked)


func has_logical_spell(spell: Spell) -> bool:
	return has_spell(spell)


func unlock_spell(spell: Spell) -> bool:
	if spell == null or has_spell(spell):
		return false
	_unlocked.append(spell)
	spell_unlocked.emit(spell)
	return true


func assign_slot(slot: int, spell: Spell) -> bool:
	if slot < 0 or slot >= _slots.size() or spell == null or spell not in _unlocked:
		return false
	var previous := _slots.find(spell)
	if previous == slot:
		return true
	release_input()
	if previous >= 0:
		_slots[previous] = _slots[slot]
	_slots[slot] = spell
	slots_changed.emit()
	return true


func equip_spell(spell: Spell, slot: int) -> bool:
	return assign_slot(slot, spell)


func clear_slot(slot: int) -> bool:
	if get_slot_spell(slot) == null:
		return false
	release_input()
	_slots[slot] = null
	slot_cleared.emit(slot)
	slots_changed.emit()
	return true


func replace_spell(old_spell: Spell, new_spell: Spell) -> bool:
	var owned := _unlocked.find(old_spell)
	if owned < 0 or new_spell == null or new_spell in _unlocked:
		return false
	release_input()
	_unlocked[owned] = new_spell
	var slot := _slots.find(old_spell)
	if slot >= 0:
		_slots[slot] = new_spell
	spell_replaced.emit(old_spell, new_spell)
	slots_changed.emit()
	return true


func handle_input(event: InputEvent) -> void:
	var slot := -1
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			slot = 0
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			slot = 1
	elif event is InputEventKey and not event.echo:
		match event.physical_keycode:
			KEY_Q: slot = 2
			KEY_F: slot = 3
			KEY_R: slot = 4
		if event.is_action(&"cast"):
			_queue_input(&"repeat", selected_slot, event)
			return
	if slot >= 0:
		_queue_input(StringName("slot_%d" % slot), slot, event)


func _queue_input(action: StringName, slot: int, event: InputEventWithModifiers) -> void:
	if event.is_pressed():
		_held[action] = slot
	elif not _held.has(action):
		return
	else:
		slot = _held[action]
		_held.erase(action)
	for command in _router.sample(action, get_slot_spell(slot), event.is_pressed(), event.ctrl_pressed, 0.0):
		command["slot"] = slot
		_cast_queue.append(command)


func cast_slot(slot: int) -> void:
	if get_slot_spell(slot) != null:
		_cast_queue.append({"slot": slot, "command": SpellTriggerRouter.Command.CAST, "spell": _slots[slot], "mode": Spell.TriggerMode.DEFAULT, "alternate": false, "fresh": true})


func release_input() -> void:
	_held.clear()
	_cast_queue.clear()
	_router.cancel_all()
	_charges.clear()
	_effects.cancel_vortex()


func clear_shots() -> void:
	for shot in _shots:
		shot.sprite.queue_free()
	_shots.clear()
	_bursts.clear()
	_launch = null
	_effects.clear()


func reset() -> void:
	release_input()
	clear_shots()
	_recovery.clear()
	cooldowns.fill(0.0)
	cast_flash = 0.0
	hit_flash = 0.0
	selected_slot = 0


func launch_velocity(delta: float) -> Vector3:
	if _launch == null:
		return Vector3.ZERO
	return _launch_meters * minf(1.0, _launch.time_left / delta)


func freezes_point(point: Vector3) -> bool:
	return _effects.freezes_point(point)


func absorb_attack(actor: ENEMY, amount: int) -> bool:
	return _effects.absorb_attack(actor, amount)


func summon_target(actor: ENEMY) -> CharacterBody3D:
	return _effects.target_ally(actor)


func step(player: CharacterBody3D, actors: Array[ENEMY], delta: float, trace_smoke: Callable, sanctum: SANCTUM = null) -> void:
	_clock += delta
	cast_flash = maxf(0.0, cast_flash - delta)
	hit_flash = maxf(0.0, hit_flash - delta)
	_water_redirect_cooldown = maxf(0.0, _water_redirect_cooldown - delta)
	for spell in _recovery.keys():
		_recovery[spell] -= delta
		if _recovery[spell] <= 0.0:
			_recovery.erase(spell)
	_effects.set_targets(actors, sanctum)
	if _launch != null:
		_launch.time_left -= delta
		if _launch.time_left <= 0.0:
			_fire(_launch.spell, _launch.source)
			_launch = null
	_step_bursts(delta)
	for action: StringName in _held:
		var slot: int = _held[action]
		for command in _router.sample(action, _slots[slot], true, false, delta):
			command["slot"] = slot
			_cast_queue.append(command)
	for command in _cast_queue:
		_consume(command)
	_cast_queue.clear()
	for slot in _slots.size():
		cooldowns[slot] = _recovery.get(_slots[slot], 0.0)
	_effects.step(delta)
	for index in range(_shots.size() - 1, -1, -1):
		var shot := _shots[index]
		if _step_shot(shot, player, actors, trace_smoke, sanctum, delta):
			shot.sprite.queue_free()
			_shots.remove_at(index)


func _consume(command: Dictionary) -> void:
	var spell: Spell = command.spell
	var slot: int = command.slot
	if _slots[slot] != spell:
		return
	var trigger: Spell.TriggerMode = command.mode
	var payload := spell.trigger_payload(trigger, command.alternate)
	var ready := not _recovery.has(spell)
	selected_slot = slot
	match command.command:
		SpellTriggerRouter.Command.BEGIN_CHARGE:
			if _charges.has(spell):
				return
			_charges[spell] = payload
			if ready and payload.hammer_vortex_radius > 0.0:
				_effects.begin_vortex(payload, _aim(payload.range))
		SpellTriggerRouter.Command.RELEASE_CHARGE:
			if not _charges.has(spell):
				return
			_charges.erase(spell)
			_effects.cancel_vortex()
			if ready:
				_cast(payload, spell)
		SpellTriggerRouter.Command.CANCEL_CHARGE:
			_charges.erase(spell)
			_effects.cancel_vortex()
		SpellTriggerRouter.Command.CAST:
			if spell.water_shot_alternate_redirect and command.alternate:
				if command.fresh:
					_redirect_shots(spell, true)
			elif spell.recast_redirect and _can_redirect_any(spell):
				if command.fresh:
					_redirect_shots(spell, false)
			elif ready and not _charges.has(spell):
				_cast(payload, spell)


func _cast(spell: Spell, source: Spell) -> void:
	var target := _aim(spell.range)
	if spell.launch_speed > 0.0:
		if _launch != null:
			return
		_launch = Burst.new()
		_launch.spell = spell
		_launch.source = source
		_launch.time_left = spell.launch_duration
		_launch_meters = (-_camera.global_basis.z).slide(Vector3.UP).normalized() * spell.launch_speed * METERS
	elif spell.cast_mode() == Spell.CastMode.PROJECTILE:
		_fire(spell, source)
	elif not _effects.cast(spell, source, target):
		return
	cast_flash = 0.18
	if SpellTags.BURN in spell.tags:
		_caster_sound.play()
	_recovery[source] = spell.cooldown
	spell_cast.emit(source)


func _fire(spell: Spell, source: Spell) -> void:
	_fanout(spell, source)
	if spell.burst_count > 1:
		var burst := Burst.new()
		burst.spell = spell
		burst.source = source
		burst.remaining = spell.burst_count - 1
		burst.time_left = spell.burst_interval
		_bursts.append(burst)


func _step_bursts(delta: float) -> void:
	for i in range(_bursts.size() - 1, -1, -1):
		var burst := _bursts[i]
		burst.time_left -= delta
		while burst.time_left <= 0.0 and burst.remaining > 0:
			_fanout(burst.spell, burst.source)
			burst.remaining -= 1
			burst.time_left += burst.spell.burst_interval
		if burst.remaining == 0:
			_bursts.remove_at(i)


func _fanout(spell: Spell, source: Spell) -> void:
	var direction := -_camera.global_basis.z
	var origin := _camera.global_position
	for fan in SpellFanout.directions(Vector2.RIGHT, spell.projectile_count, spell.spread_degrees):
		var shot := Shot.new()
		shot.spell = spell
		shot.source = source
		shot.direction = direction.rotated(Vector3.UP, fan.angle())
		shot.distance_left = spell.range * METERS
		shot.hover_target = _aim(spell.range) if spell.water_shot_hover_cap > 0 else Vector3.ZERO
		shot.sprite = _make_projectile(spell, origin)
		_shots.append(shot)


func _can_redirect_any(spell: Spell) -> bool:
	return _shots.any(func(shot: Shot): return shot.source == spell and (spell.redirect_limit == 0 or shot.redirects < spell.redirect_limit))


func _redirect_shots(spell: Spell, alternate: bool) -> void:
	if spell.water_shot_repeat_redirect and _water_redirect_cooldown > 0.0:
		return
	var target := _aim(spell.range, true)
	for shot in _shots:
		if shot.source != spell or shot.sprite.position.distance_squared_to(target) < 0.0001:
			continue
		var release_hover := alternate and (shot.hovering or spell.water_shot_repeat_redirect)
		if not release_hover and spell.redirect_limit > 0 and shot.redirects >= spell.redirect_limit:
			continue
		var heading := shot.sprite.position.direction_to(target)
		var bend := heading.angle_to(shot.direction)
		var edge := heading.slerp(shot.direction, minf(deg_to_rad(15.0) / maxf(bend, 0.001), 1.0))
		shot.turn_target = target
		shot.turn_offset = edge - heading
		var turn_distance := spell.redirect_curve_duration * spell.projectile_speed * METERS
		shot.turn_left = spell.redirect_curve_duration if shot.sprite.position.distance_to(target) > turn_distance else 0.0
		shot.direction = edge if shot.turn_left > 0.0 else heading
		shot.redirects += 1
		if release_hover:
			shot.distance_left = spell.range * METERS
		if alternate:
			shot.released = true
			shot.hovering = false
			shot.hover_target = target
		cast_flash = 0.18
		if spell.water_shot_repeat_redirect:
			_water_redirect_cooldown = spell.water_shot_redirect_cooldown


func _step_shot(shot: Shot, player: CharacterBody3D, actors: Array[ENEMY], trace_smoke: Callable, sanctum: SANCTUM, delta: float) -> bool:
	if shot.sprite.is_queued_for_deletion():
		return true
	if not shot.sprite.is_inside_tree():
		return false
	var spell := shot.spell
	var start := shot.sprite.position
	shot.sprite.speed_scale = 0.0 if freezes_point(start) else 1.0
	if shot.sprite.speed_scale == 0.0:
		return false
	var hover_flight := spell.water_shot_hover_cap > 0 and (not shot.released or spell.water_shot_repeat_redirect)
	var travel := minf(shot.distance_left, spell.projectile_speed * delta * METERS)
	if shot.hovering:
		shot.hover_left -= delta
		if spell.water_shot_hover_duration > 0.0 and shot.hover_left <= 0.0:
			return true
		var spread := _hover_spread(shot)
		var finish := start.move_toward(shot.hover_target + spread, spell.water_shot_hover_spread_speed * METERS * delta)
		travel = start.distance_to(finish)
		if travel > 0.0:
			shot.direction = start.direction_to(finish)
	elif shot.turn_left > 0.0:
		shot.turn_left = maxf(0.0, shot.turn_left - delta)
		var turn := 1.0 - shot.turn_left / spell.redirect_curve_duration
		var heading := start.direction_to(shot.turn_target)
		shot.direction = (heading + shot.turn_offset * (1.0 - smoothstep(0.0, 1.0, turn))).normalized()
	elif hover_flight:
		travel = minf(travel, start.distance_to(shot.hover_target))
		if travel > 0.0:
			shot.direction = start.direction_to(shot.hover_target)
	elif spell.cursor_chase_time < 0.0 or (spell.range * METERS - shot.distance_left) < spell.cursor_chase_time * spell.projectile_speed * METERS:
		shot.direction = shot.direction.move_toward(start.direction_to(_aim(spell.range)), spell.cursor_turn_rate * delta).normalized()
	var end := start + shot.direction * travel
	var wall := _world_hit(start, end)
	var nearest := travel if wall.is_empty() else start.distance_to(wall["position"])
	var radius := spell.radius * METERS
	if sanctum != null:
		var hit := sanctum.trace_magic(sanctum.to_local(start), sanctum.global_basis.inverse() * shot.direction, nearest, radius)
		if hit != null:
			sanctum.resolve_magic.call_deferred(hit, roundi(spell.damage))
			_land()
			return true
	else:
		var piercing := SpellTags.PIERCING in spell.tags or spell.pierce_hits > 0
		var target: ENEMY
		for actor in actors:
			if not is_instance_valid(actor) or not _shot_can_hit(shot, actor):
				continue
			var hit := actor.spell_distance(start, shot.direction, radius)
			if hit > nearest or (hit >= nearest and not wall.is_empty()):
				continue
			if piercing:
				if _hit_with_shot(shot, actor, player) and spell.pierce_hits > 0 and shot.hits >= spell.pierce_hits:
					return true
			else:
				target = actor
				nearest = hit
		trace_smoke.call(start, start + shot.direction * nearest, radius, SpellTags.BURN in spell.tags)
		if target != null:
			_hit_with_shot(shot, target, player)
			return true
	shot.sprite.position += shot.direction * nearest
	_effects.freeze_water(start, shot.sprite.position, spell)
	if shot.sprite.has_meta(&"solid_art"):
		var up := Vector3.RIGHT if absf(shot.direction.dot(Vector3.UP)) > 0.99 else Vector3.UP
		shot.sprite.basis = Basis.looking_at(shot.direction, up)
	_size_projectile(shot.sprite)
	if not wall.is_empty():
		_effects.destroy_block(wall["collider"], spell.damage)
		if hover_flight and not shot.hovering:
			shot.hover_target = shot.sprite.position - shot.direction * 0.015
			_enter_hover(shot)
			return false
		return true
	if shot.hovering:
		return false
	shot.distance_left -= nearest
	if hover_flight and (shot.sprite.position.distance_squared_to(shot.hover_target) < 0.0001 or shot.distance_left <= 0.001):
		_enter_hover(shot)
		return false
	return shot.distance_left <= 0.001 and spell.pierce_hits == 0


func _shot_can_hit(shot: Shot, actor: ENEMY) -> bool:
	var interval := shot.spell.water_shot_contact_interval
	if shot.spell.pierce_hits > 0:
		interval = shot.spell.rehit_delay
	return not shot.hit_times.has(actor.get_instance_id()) or (interval > 0.0 and _clock - shot.hit_times[actor.get_instance_id()] >= interval)


func _hit_with_shot(shot: Shot, actor: ENEMY, _caster: CharacterBody3D) -> bool:
	if not _deal_damage(actor, roundi(shot.spell.damage), false, 0.0):
		return false
	shot.hits += 1
	shot.hit_times[actor.get_instance_id()] = _clock
	progress.record_projectile_hit(shot.source, actor.get_instance_id(), shot.sprite.get_instance_id(), shot.redirects > 0)
	return true


func _deal_damage(actor: ENEMY, damage: int, area: bool, bonus: float) -> bool:
	var before := actor.health
	var crit := randf() < bonus + _effects.crit_bonus(actor)
	if not actor.apply_damage(damage * (2 if crit else 1), _player, _camera, area) or actor.health >= before:
		return false
	_land()
	return true


func _enter_hover(shot: Shot) -> void:
	shot.hovering = true
	shot.hover_left = shot.spell.water_shot_hover_duration
	var peers: Array[Shot] = []
	for other in _shots:
		if other.source == shot.source and other.hovering and not other.sprite.is_queued_for_deletion():
			peers.append(other)
	while peers.size() > shot.spell.water_shot_hover_cap:
		peers.pop_front().sprite.queue_free()


func _hover_spread(shot: Shot) -> Vector3:
	var count := 0
	var index := 0
	for peer in _shots:
		if peer.hovering and peer.hover_target.distance_squared_to(shot.hover_target) < 0.01:
			if peer == shot:
				index = count
			count += 1
	if count < 2:
		return Vector3.ZERO
	return Vector3.RIGHT.rotated(Vector3.UP, TAU * index / count) * shot.spell.water_shot_hover_spread_radius * METERS


func _aim(reach: float, lock_enemy := false) -> Vector3:
	var start := _camera.global_position
	var direction := -_camera.global_basis.z
	var end := start + direction * reach * METERS
	var wall := _world_hit(start, end)
	var point: Vector3 = end if wall.is_empty() else wall["position"] + wall["normal"] * 0.025
	if lock_enemy:
		var actor := _effects.enemy_under_aim(start, direction, start.distance_to(point))
		if actor != null:
			return actor.hit_center()
	return point


func _world_hit(start: Vector3, end: Vector3) -> Dictionary:
	if start.is_equal_approx(end):
		return {}
	var query := PhysicsRayQueryParameters3D.create(start, end, ENEMY.WORLD_MASK)
	query.hit_from_inside = true
	return get_world_3d().direct_space_state.intersect_ray(query)


func _land() -> void:
	_impact_sound.play()
	hit_flash = 0.14


func _make_projectile(spell: Spell, origin: Vector3) -> AnimatedSprite3D:
	var sprite := AnimatedSprite3D.new()
	sprite.sprite_frames = spell.projectile_frames if spell.projectile_frames != null else Projectile.PROJECTILE_SPRITES
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.pixel_size = METERS
	var animation := &"spin"
	if spell.projectile_frames == null:
		sprite.pixel_size *= clampf(spell.radius / Projectile.SPRITE_RADIUS_DIVISOR, Projectile.SPRITE_SCALE_MIN, Projectile.SPRITE_SCALE_MAX)
		sprite.offset = Projectile.SPRITE_HEAD_OFFSET
		animation = Projectile.sprite_anim_for(spell)
	sprite.position = origin
	_size_projectile(sprite)
	if sprite.sprite_frames.has_animation(animation):
		var cast_animation := StringName(String(animation) + "_start")
		if sprite.sprite_frames.has_animation(cast_animation):
			sprite.animation_finished.connect(sprite.play.bind(animation), CONNECT_ONE_SHOT)
			sprite.play(cast_animation)
		else:
			sprite.play(animation)
	else:
		var art := MeshInstance3D.new()
		var shard := PrismMesh.new()
		var radius := spell.radius * METERS
		shard.size = Vector3(radius, radius, radius * 2.8)
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = spell.projectile_color
		art.mesh = shard
		art.material_override = material
		art.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sprite.add_child(art)
		sprite.set_meta(&"solid_art", true)
	add_child.call_deferred(sprite)
	return sprite


func _size_projectile(sprite: AnimatedSprite3D) -> void:
	var distance := _camera.global_position.distance_to(sprite.position)
	sprite.scale = Vector3.ONE * clampf(distance / 1.25, 0.12, 1.0)
