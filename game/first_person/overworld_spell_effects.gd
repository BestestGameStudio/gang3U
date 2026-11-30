extends Node3D

const ENEMY := preload("res://game/first_person/overworld_enemy.gd")
const SANCTUM := preload("res://game/first_person/sandstone_encounter.gd")
const TERRAIN := preload("res://game/first_person/overworld_terrain.gd")
const HOOK_ART := preload("res://assets/spells/hook_shot/hook.png")
const ANCHOR_ART := preload("res://assets/spells/hook_shot/anchor.png")
const LURE_ART := preload("res://assets/spells/hook_shot/lure.png")
const HAMMER_ART := preload("res://assets/sprites/stone_hammer.png")
const METERS := 1.0 / TERRAIN.PIXELS_PER_METER
const SUMMON_CAP := 10
const STONE_SIZE := 32.0 * METERS

class Field:
	var spell: Spell
	var source: Spell
	var point: Vector3
	var timer: float
	var interval: float
	var radius: float
	var visual: Node3D
	var revealed := {}

class Strike:
	var spell: Spell
	var start: Vector3
	var target: Vector3
	var time: float
	var duration: float
	var radius: float
	var hammer: bool
	var visual: Node3D

class Hook:
	var spell: Spell
	var source: Spell
	var origin: Vector3
	var destination: Vector3
	var direction: Vector3
	var reach: float
	var age: float
	var visual: Sprite3D
	var rope: MeshInstance3D
	var reel_speed: float
	var targets: Array[ENEMY] = []
	var latched := false
	var pairs: AnchorPair

class AnchorPair:
	var spell: Spell
	var origin: Vector3
	var target: Vector3
	var visuals: Array[Node3D] = []
	var timer: float
	var lures_left: int
	var busy: bool

class Ally:
	var definition: SummonDefinition
	var body: CharacterBody3D
	var health: int
	var timer: float

var hammer_crit := 0.0
var _camera: Camera3D
var _player: CharacterBody3D
var _actors: Array[ENEMY] = []
var _sanctum: SANCTUM
var _hook_result: Callable
var _detected: Callable
var _damage: Callable
var _fields: Array[Field] = []
var _strikes: Array[Strike] = []
var _hooks: Array[Hook] = []
var _anchors: Array[AnchorPair] = []
var _allies: Array[Ally] = []
var _blocks: Array[StaticBody3D] = []
var _ice: Dictionary[Vector2i, StaticBody3D] = {}
var _vortex: Field


func _init(camera: Camera3D, player: CharacterBody3D, hook_result: Callable, detected: Callable, damage: Callable) -> void:
	name = "Effects"
	_camera = camera
	_player = player
	_hook_result = hook_result
	_detected = detected
	_damage = damage


func set_targets(actors: Array[ENEMY], sanctum: SANCTUM) -> void:
	_actors = actors
	_sanctum = sanctum


func enemy_under_aim(origin: Vector3, direction: Vector3, reach: float) -> ENEMY:
	var nearest := reach
	var target: ENEMY
	for actor in _actors:
		if not is_instance_valid(actor):
			continue
		var distance := actor.spell_distance(origin, direction, 0.0)
		if distance < nearest:
			nearest = distance
			target = actor
	return target


func cast(spell: Spell, source: Spell, target: Vector3) -> bool:
	if spell.terrain_block != &"":
		return _place_block(spell, target)
	if spell.summon != null:
		return _summon(spell.summon)
	if spell.freeze_radius > 0.0:
		var field := _new_field(spell, source, _player.global_position, spell.freeze_radius, spell.freeze_duration)
		field.visual = _bubble(field.point, field.radius, Color(0.52, 0.77, 1.0, 0.20))
		_fields.append(field)
	match spell.cast_mode():
		Spell.CastMode.HAMMER:
			var radius_scale := minf(1.0 + hammer_crit * spell.hammer_crit_scale, spell.hammer_max_scale)
			_strike(spell, _ground(target), true, radius_scale)
		Spell.CastMode.SPLASH:
			for index in spell.projectile_count:
				var scatter := _spread(spell.splash_scatter * METERS) if index > 0 else Vector3.ZERO
				_strike(spell, _ground(target + scatter), false)
		Spell.CastMode.RAIN:
			var field := _new_field(spell, source, _ground(target), spell.rain_radius, spell.rain_duration)
			field.visual = _ring(field.point, field.radius, Color(0.25, 0.65, 1.0, 0.25))
			_fields.append(field)
		Spell.CastMode.SEISMIC:
			var field := _new_field(spell, source, _player.global_position, spell.seismic_radius, spell.seismic_duration)
			field.visual = _ring(field.point, 0.04, Color(0.88, 0.64, 0.28, 0.65))
			_fields.append(field)
		Spell.CastMode.HOOK:
			if spell.hook_anchor_mode:
				var ground := _ground(target)
				if ground.y < TERRAIN.SEA_LEVEL:
					return false
				_place_anchors(spell, ground)
			else:
				_launch_hook(spell, source, _camera.global_position, target)
	return true


func clear() -> void:
	for child in get_children():
		child.queue_free()
	_fields.clear()
	_strikes.clear()
	_hooks.clear()
	_anchors.clear()
	_allies.clear()
	_blocks.clear()
	_ice.clear()
	_vortex = null


func step(delta: float) -> void:
	_step_fields(delta)
	_step_strikes(delta)
	_step_hooks(delta)
	_step_anchors(delta)
	_step_allies(delta)
	if _vortex != null:
		for actor in _nearby(_vortex.point, _vortex.radius):
			_pull(actor, _vortex.point, _vortex.spell.hammer_vortex_pull * METERS * delta)


func begin_vortex(spell: Spell, point: Vector3) -> void:
	cancel_vortex()
	_vortex = _new_field(spell, spell, _ground(point), spell.hammer_vortex_radius, 0.0)
	_vortex.visual = _ring(_vortex.point, _vortex.radius, Color(0.64, 0.42, 1.0, 0.76))


func cancel_vortex() -> void:
	if _vortex != null:
		_vortex.visual.queue_free()
		_vortex = null


func freezes_point(point: Vector3) -> bool:
	for field in _fields:
		if field.spell.freeze_radius > 0.0 and _horizontal_distance(field.point, point) <= field.radius:
			return true
	return false


func crit_bonus(actor: ENEMY) -> float:
	var bonus := 0.0
	for field in _fields:
		if field.revealed.has(actor.get_instance_id()):
			var extra := 0.0 if actor.is_engaged() else field.spell.seismic_unalerted_crit_bonus
			bonus = maxf(bonus, field.spell.seismic_crit_bonus + extra)
	return bonus


func _new_field(spell: Spell, source: Spell, point: Vector3, radius: float, duration: float) -> Field:
	var field := Field.new()
	field.spell = spell
	field.source = source
	field.point = point
	field.radius = radius * METERS
	field.timer = duration
	return field


func _step_fields(delta: float) -> void:
	for index in range(_fields.size() - 1, -1, -1):
		var field := _fields[index]
		var spell := field.spell
		field.timer -= delta
		if field.timer <= 0.0:
			field.visual.queue_free()
			_fields.remove_at(index)
			continue
		if spell.cast_mode() == Spell.CastMode.RAIN:
			field.interval -= delta
			if field.interval <= 0.0:
				field.interval += maxf(spell.rain_interval, delta)
				var point := _ground(field.point + _spread(field.radius))
				_strike(spell, point, false, 1.0, point + Vector3.UP * 5.0)
		elif spell.cast_mode() == Spell.CastMode.SEISMIC:
			var fraction := clampf((spell.seismic_duration - field.timer) / maxf(spell.seismic_expand_seconds, 0.001), 0.0, 1.0)
			var radius := field.radius * fraction
			field.visual.scale = Vector3(maxf(radius * 25.0, 0.01), 1.0, maxf(radius * 25.0, 0.01))
			for actor in _actors:
				if not is_instance_valid(actor) or actor.health <= 0 or _horizontal_distance(field.point, actor.global_position) > radius:
					continue
				var id := actor.get_instance_id()
				if field.revealed.has(id):
					continue
				field.revealed[id] = true
				actor.reveal_for(field.timer)
				_detected.call(field.source, actor)


func _strike(spell: Spell, target: Vector3, hammer: bool, radius_scale := 1.0, start := Vector3.INF) -> void:
	var strike := Strike.new()
	strike.spell = spell
	strike.hammer = hammer
	strike.start = _camera.global_position if start == Vector3.INF else start
	strike.target = target
	strike.radius = (spell.hammer_radius if hammer else spell.splash_radius) * radius_scale * METERS
	strike.duration = maxf(spell.hammer_windup if hammer else strike.start.distance_to(target) / maxf(spell.projectile_speed * METERS, 0.01), 0.1)
	if hammer:
		strike.visual = _sprite(HAMMER_ART, target + Vector3.UP * 2.0, 0.022 * radius_scale)
	else:
		strike.visual = _bubble(strike.start, maxf(spell.radius * METERS, 0.09), spell.projectile_color)
	_strikes.append(strike)


func _step_strikes(delta: float) -> void:
	for index in range(_strikes.size() - 1, -1, -1):
		var strike := _strikes[index]
		strike.time += delta
		var fraction := minf(strike.time / strike.duration, 1.0)
		if strike.hammer:
			strike.visual.position = strike.target + Vector3.UP * lerpf(2.6, 0.16, fraction * fraction)
		else:
			strike.visual.position = strike.start.lerp(strike.target, fraction) + Vector3.UP * sin(PI * fraction) * 1.2
		if fraction < 1.0:
			continue
		_impact(strike)
		strike.visual.queue_free()
		_strikes.remove_at(index)


func _impact(strike: Strike) -> void:
	var spell := strike.spell
	var amount := roundi(spell.damage)
	if _sanctum != null:
		for actor in _sanctum.statues:
			if is_instance_valid(actor) and actor.visible and not actor.broken and actor.position.y < 3.0 and _horizontal_distance(actor.global_position, strike.target) <= strike.radius + 0.7:
				_sanctum.damage_actor.call_deferred(actor, amount)
	else:
		for actor in _nearby(strike.target, strike.radius):
			var center := actor.hit_center()
			var from := strike.target + Vector3.UP * (center.y - actor.global_position.y + 0.12)
			if _wall_point(from, center).is_equal_approx(center) and _damage.call(actor, amount, true, hammer_crit if strike.hammer else 0.0):
				if actor.health <= 0:
					hammer_crit += spell.hammer_kill_crit
	var visual := _ring(strike.target, strike.radius, Color(spell.projectile_color, 0.73))
	get_tree().create_timer(0.23).timeout.connect(visual.queue_free, CONNECT_ONE_SHOT)


func _launch_hook(spell: Spell, source: Spell, start: Vector3, target: Vector3, pair: AnchorPair = null) -> void:
	var hook := Hook.new()
	hook.spell = spell
	hook.source = source
	hook.origin = start
	hook.destination = target
	hook.direction = start.direction_to(target)
	hook.reach = minf(spell.range * METERS, start.distance_to(target))
	hook.visual = _sprite(HOOK_ART, start, 0.021)
	hook.rope = _rope()
	hook.pairs = pair
	_hooks.append(hook)


func _step_hooks(delta: float) -> void:
	for index in range(_hooks.size() - 1, -1, -1):
		var hook := _hooks[index]
		hook.age += delta
		if not _move_hook(hook, delta) or hook.age >= hook.spell.hook_timeout:
			if not hook.latched and hook.pairs == null:
				_hook_result.call(hook.source, 0)
			if hook.pairs != null:
				hook.pairs.busy = false
			hook.visual.queue_free()
			hook.rope.queue_free()
			_hooks.remove_at(index)


func _move_hook(hook: Hook, delta: float) -> bool:
	var spell := hook.spell
	var anchor := hook.origin if hook.pairs != null else _camera.global_position - Vector3.UP * 0.35
	if hook.latched:
		hook.reel_speed += spell.hook_reel_acceleration * METERS * delta
		var end := anchor
		for index in range(hook.targets.size() - 1, -1, -1):
			var actor := hook.targets[index]
			if not is_instance_valid(actor) or not actor.is_spell_targetable():
				hook.targets.remove_at(index)
				continue
			var weight := maxf(actor.definition.weight, 0.1)
			var desired := minf(spell.hook_reel_speed * spell.displacement_force / weight, spell.hook_max_reel_speed) * METERS
			var reach := actor.radius + (0.52 if hook.pairs == null else 0.16)
			if _horizontal_distance(anchor, actor.global_position) <= reach:
				actor.hold_for(spell.hook_arrival_stun)
				hook.targets.remove_at(index)
			else:
				_pull(actor, anchor, minf(desired, hook.reel_speed) * delta)
				end = actor.hit_center()
		hook.visual.position = end
		_set_rope(hook.rope, anchor, end)
		if hook.targets.is_empty() and hook.pairs != null:
			hook.pairs.lures_left -= 1
		return not hook.targets.is_empty()

	var start := hook.visual.position
	var step_length := minf(hook.reach, spell.projectile_speed * METERS * delta)
	var goal := start + hook.direction * step_length
	var finish := _wall_point(start, goal)
	var distance := start.distance_to(finish)
	var target: ENEMY
	if spell.hook_magnet_radius <= 0.0:
		for actor in _actors:
			if not is_instance_valid(actor):
				continue
			var crossing := actor.spell_distance(start, hook.direction, spell.radius * METERS)
			if crossing <= distance:
				target = actor
				distance = crossing
	finish = start + hook.direction * distance
	hook.visual.position = finish
	_set_rope(hook.rope, anchor, finish)
	if target != null:
		hook.targets.append(target)
	elif spell.hook_magnet_radius > 0.0 and hook.reach - distance <= 0.001:
		for actor in _nearby(finish, spell.hook_magnet_radius * METERS):
			if _wall_point(finish, actor.hit_center()).is_equal_approx(actor.hit_center()):
				hook.targets.append(actor)
	if not hook.targets.is_empty():
		hook.latched = true
		if hook.pairs == null:
			_hook_result.call(hook.source, hook.targets.size())
		return true
	hook.reach -= distance
	return hook.reach > 0.001 and finish.is_equal_approx(goal)


func _place_anchors(spell: Spell, target: Vector3) -> void:
	var pair := AnchorPair.new()
	pair.spell = spell
	pair.origin = _ground(_player.global_position) + Vector3.UP * 0.55
	pair.target = target + Vector3.UP * 0.58
	pair.lures_left = spell.hook_lure_recasts + 1
	pair.visuals = [_sprite(ANCHOR_ART, pair.origin, 0.022), _sprite(LURE_ART, pair.target, 0.022)]
	_anchors.append(pair)
	while _anchors.size() > spell.hook_pair_cap:
		_clear_pair(_anchors.pop_front())


func _clear_pair(pair: AnchorPair) -> void:
	for visual in pair.visuals:
		visual.queue_free()
	for hook in _hooks:
		if hook.pairs == pair:
			hook.age = hook.spell.hook_timeout


func _step_anchors(delta: float) -> void:
	for index in range(_anchors.size() - 1, -1, -1):
		var pair := _anchors[index]
		if pair.lures_left <= 0:
			_clear_pair(pair)
			_anchors.remove_at(index)
			continue
		if pair.busy:
			continue
		pair.timer -= delta
		if pair.timer > 0.0:
			continue
		for actor in _nearby(pair.target, pair.spell.hook_taunt_radius * METERS):
			actor.rally(pair.target, pair.spell.hook_taunt_interval)
		var nearby := _nearby(pair.target, pair.spell.hook_magnet_radius * METERS)
		if not nearby.is_empty():
			pair.busy = true
			_launch_hook(pair.spell, pair.spell, pair.origin, nearby[0].hit_center(), pair)
		pair.timer = pair.spell.hook_taunt_interval


func _place_block(spell: Spell, desired: Vector3) -> bool:
	if not TerrainTypes.is_destroyable(spell.terrain_block):
		return false
	var point := _ground(desired)
	if _horizontal_distance(point, _player.global_position) < STONE_SIZE + 0.25:
		return false
	if point.y < TERRAIN.SEA_LEVEL or not _nearby(point, STONE_SIZE).is_empty():
		return false
	for block in _blocks:
		if _horizontal_distance(block.position, point) < STONE_SIZE:
			return false
	var center := point + Vector3.UP * STONE_SIZE * 0.5
	var size := Vector3.ONE * STONE_SIZE
	var body := StaticBody3D.new()
	body.collision_layer = ENEMY.WORLD_MASK
	body.position = center
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := BoxMesh.new()
	mesh.size = size
	body.add_child(_mesh(mesh, spell.projectile_color))
	add_child.call_deferred(body)
	_blocks.append(body)
	return true


func destroy_block(collider: Object, damage: float) -> void:
	if damage <= 0.0 or collider not in _blocks:
		return
	_blocks.erase(collider)
	collider.queue_free()


func freeze_water(from: Vector3, to: Vector3, spell: Spell) -> void:
	const RULE := preload("res://data/terrain_interactions/freeze_water.tres")
	if RULE.spell_tag not in spell.tags or from.y < TERRAIN.SEA_LEVEL or to.y > TERRAIN.SEA_LEVEL:
		return
	var point := from.lerp(to, (from.y - TERRAIN.SEA_LEVEL) / maxf(from.y - to.y, 0.001))
	var cell := Vector2i((Vector2(point.x, point.z) / STONE_SIZE).floor())
	if _ice.has(cell):
		return
	var center := (Vector2(cell) + Vector2.ONE * 0.5) * STONE_SIZE
	var body := StaticBody3D.new()
	body.collision_layer = ENEMY.WORLD_MASK
	body.position = Vector3(center.x, TERRAIN.SEA_LEVEL, center.y)
	var size := Vector3(STONE_SIZE, 0.12, STONE_SIZE)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := BoxMesh.new()
	mesh.size = size
	body.add_child(_mesh(mesh, Color(0.68, 0.92, 1.0)))
	add_child.call_deferred(body)
	_ice[cell] = body


func _summon(definition: SummonDefinition) -> bool:
	if _allies.size() >= SUMMON_CAP:
		return false
	var ally := Ally.new()
	ally.definition = definition
	ally.health = definition.max_hp
	ally.body = CharacterBody3D.new()
	ally.body.collision_layer = 0
	ally.body.collision_mask = ENEMY.WORLD_MASK
	ally.body.position = _player.global_position + _player.global_basis.x * 0.85 + Vector3.UP * 0.08
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.27
	capsule.height = 0.92
	shape.shape = capsule
	shape.position.y = 0.46
	ally.body.add_child(shape)
	var mesh := CapsuleMesh.new()
	mesh.radius = capsule.radius
	mesh.height = capsule.height
	var art := _mesh(mesh, definition.body_color)
	art.position = shape.position
	ally.body.add_child(art)
	add_child.call_deferred(ally.body)
	_allies.append(ally)
	return true


func _step_allies(delta: float) -> void:
	for ally in _allies:
		if not ally.body.is_inside_tree() or freezes_point(ally.body.global_position):
			continue
		var at := ally.body.global_position
		var destination := _player.global_position
		var target: ENEMY
		ally.timer = maxf(ally.timer - delta, 0.0)
		if _horizontal_distance(at, destination) < ally.definition.follow_far * METERS:
			var distance := ally.definition.aggro_range * METERS
			for actor in _nearby(at, distance):
				var gap := _horizontal_distance(at, actor.global_position)
				if gap <= distance:
					target = actor
					distance = gap
			if target != null:
				destination = target.global_position
				if distance <= (ally.definition.contact_range * METERS + target.radius) and ally.timer <= 0.0:
					_damage.call(target, ally.definition.contact_damage, false, 0.0)
					ally.timer = ally.definition.contact_cooldown
		var offset := (destination - at).slide(Vector3.UP)
		var stop := 0.75 if target == null else target.radius + 0.20
		var velocity := offset.limit_length(ally.definition.speed * METERS * delta) / delta if offset.length() > stop else Vector3.ZERO
		ally.body.velocity = velocity + Vector3.UP * (ally.body.velocity.y - ENEMY.GRAVITY * delta)
		ally.body.move_and_slide()


func target_ally(actor: ENEMY) -> CharacterBody3D:
	var target: CharacterBody3D
	var nearest := INF
	for ally in _allies:
		if not ally.body.is_inside_tree() or not ally.definition.enemy_targetable:
			continue
		var distance := _horizontal_distance(actor.global_position, ally.body.global_position)
		if distance > ally.definition.taunt_range * METERS and ally.definition.taunt_range > 0.0:
			continue
		if distance < nearest:
			target = ally.body
			nearest = distance
	return target


func absorb_attack(actor: ENEMY, amount: int) -> bool:
	if actor.kind not in [ENEMY.Kind.ROAMER, ENEMY.Kind.RED_MUSTACHE]:
		return false
	var target := target_ally(actor)
	if target == null:
		return false
	for ally in _allies:
		if ally.body != target:
			continue
		ally.health -= amount
		if ally.health <= 0:
			ally.body.queue_free()
			_allies.erase(ally)
		return true
	return false


func _nearby(at: Vector3, radius: float) -> Array[ENEMY]:
	var result: Array[ENEMY] = []
	if radius <= 0.0 or _sanctum != null:
		return result
	for actor in _actors:
		if is_instance_valid(actor) and actor.is_spell_targetable() and _horizontal_distance(at, actor.global_position) <= radius + actor.radius:
			result.append(actor)
	return result


func _pull(actor: ENEMY, point: Vector3, reach: float) -> void:
	if freezes_point(actor.global_position):
		return
	var motion := (point - actor.global_position).slide(Vector3.UP).limit_length(reach)
	actor.hold_for(0.04)
	actor.move_and_collide(motion)


func _ground(point: Vector3) -> Vector3:
	var start := point + Vector3.UP * 1.2
	return _wall_point(start, point - Vector3.UP * 16.0)


func _wall_point(start: Vector3, end: Vector3) -> Vector3:
	if start.is_equal_approx(end):
		return end
	var query := PhysicsRayQueryParameters3D.create(start, end, ENEMY.WORLD_MASK)
	return get_world_3d().direct_space_state.intersect_ray(query).get("position", end)


func _horizontal_distance(left: Vector3, right: Vector3) -> float:
	return (left - right).slide(Vector3.UP).length()


func _spread(radius: float) -> Vector3:
	return Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU) * sqrt(randf()) * radius


func _sprite(texture: Texture2D, point: Vector3, pixel_size: float) -> Sprite3D:
	var node := Sprite3D.new()
	node.texture = texture
	node.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	node.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	node.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	node.position = point
	node.pixel_size = pixel_size
	add_child.call_deferred(node)
	return node


func _mesh(shape: Mesh, color: Color) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	visual.mesh = shape
	visual.material_override = material
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return visual


func _bubble(point: Vector3, radius: float, color: Color) -> MeshInstance3D:
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius * 2.0
	var visual := _mesh(shape, color)
	visual.position = point
	add_child.call_deferred(visual)
	return visual


func _ring(point: Vector3, radius: float, color: Color) -> MeshInstance3D:
	var shape := TorusMesh.new()
	shape.inner_radius = radius * 0.92
	shape.outer_radius = radius
	var visual := _mesh(shape, color)
	visual.position = point + Vector3.UP * 0.10
	add_child.call_deferred(visual)
	return visual


func _rope() -> MeshInstance3D:
	var shape := BoxMesh.new()
	shape.size = Vector3(0.032, 0.032, 1.0)
	var visual := _mesh(shape, Color(0.72, 0.63, 0.43))
	add_child.call_deferred(visual)
	return visual


func _set_rope(rope: MeshInstance3D, from: Vector3, to: Vector3) -> void:
	rope.position = (from + to) * 0.5
	var offset := to - from
	if offset.length_squared() > 0.0001:
		var direction := offset.normalized()
		var up := Vector3.RIGHT if absf(direction.dot(Vector3.UP)) > 0.99 else Vector3.UP
		rope.basis = Basis.looking_at(direction, up).scaled_local(Vector3(1.0, 1.0, offset.length()))
