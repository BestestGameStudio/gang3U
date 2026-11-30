extends Node3D

signal enemy_defeated

const ACTOR := preload("res://game/first_person/overworld_enemy.gd")
const SQUAD := preload("res://game/first_person/overworld_desert_squad.gd")
const ROCK_ART := preload("res://assets/sprites/thrown_rock.png")
const COVER := preload("res://game/enemies/behaviors/enemy_behavior_cover.gd")
const ScorpionSpawns := preload("res://game/world/scorpion_spawn_data.gd")
const DesertSquadPlacement := preload("res://game/world/desert_squad_placement.gd")
const MUSTACHE_HEIGHT_RATIO := 1.1
const FISHY_HEIGHT_RATIO := 2.0
const SCORPION_HEIGHT_RATIO := 2.5
const METERS := 1.0 / preload("res://game/first_person/overworld_terrain.gd").PIXELS_PER_METER
const ROCK_HEIGHT := 1.8


class Rock:
	var visual: Sprite3D
	var start: Vector3
	var finish: Vector3
	var duration: float
	var time := 0.0


var actors: Array[ACTOR] = []
var _squad: SQUAD
var _frame_offsets: Dictionary = {}
var _world: Node3D
var _ground: Callable
var _player_chest: float
var _rocks: Array[Rock] = []


func _init(source: Node2D, world: Node3D, ground: Callable, player_height: float, player_chest: float) -> void:
	name = "Enemies"
	_world = world
	_ground = ground
	_player_chest = player_chest
	var mustache_height := player_height * MUSTACHE_HEIGHT_RATIO
	_add_spawn_group(source.get_node(^"Roamers") as AreaSpawnData, mustache_height, ACTOR.Kind.ROAMER)
	_add_spawn_group(source.get_node(^"RedMustachesSouth") as AreaSpawnData, mustache_height, ACTOR.Kind.RED_MUSTACHE)
	_add_spawn_group(source.get_node(^"FishySouth") as AreaSpawnData, player_height * FISHY_HEIGHT_RATIO, ACTOR.Kind.FISHY)

	var scorpions := source.get_node(^"Scorpions") as ScorpionSpawns
	scorpions._ready()
	_add_spawn_group(scorpions, player_height * SCORPION_HEIGHT_RATIO, ACTOR.Kind.SCORPION)
	var desert_squad := source.get_node(^"DesertSquadPlacement") as DesertSquadPlacement
	desert_squad._place()
	if desert_squad.group == null:
		return
	var origin: Vector2 = source.to_local(desert_squad.group.global_position)
	_squad = SQUAD.new(desert_squad.group, origin, ground)
	add_child(_squad)
	add_child(_squad.effects)
	for member: Enemy in desert_squad.group.get_children():
		var at: Vector2 = source.to_local(member.global_position)
		var art := member.get_node(^"Sprite") as AnimatedSprite2D
		var actor := _add_actor(_squad, member.name, art, member.definition, ground.call(at), mustache_height, ACTOR.Kind.DESERT_MUSTACHE, PackedVector3Array(), _squad.members.size())
		_squad.register(actor)


func _add_spawn_group(data: AreaSpawnData, height: float, kind: ACTOR.Kind) -> void:
	var group := Node3D.new()
	group.name = data.name
	add_child(group)
	for i in data.entries.size():
		var entry := data.entries[i]
		var enemy := entry.enemy.instantiate() as Enemy
		var art := enemy.get_node(^"Sprite") as AnimatedSprite2D
		var definition := entry.definition if entry.definition != null else enemy.definition
		var route := PackedVector3Array()
		for point in entry.route:
			route.append(_ground.call(point))
		_add_actor(group, "%s%d" % [enemy.name, i + 1], art, definition, _ground.call(entry.position), height, kind, route, i)
		enemy.free()


func _add_actor(parent: Node3D, label: StringName, art: AnimatedSprite2D, definition: EnemyDefinition, at: Vector3, height: float, kind: ACTOR.Kind, route: PackedVector3Array, slot: int) -> ACTOR:
	var actor := ACTOR.new()
	actor.name = label
	actor.configure(kind, definition, art, at, height, route, slot, _frame_offsets, _world, _player_chest)
	actor.defeated.connect(enemy_defeated.emit)
	parent.add_child(actor)
	actors.append(actor)
	return actor


func step(player: CharacterBody3D, camera: Camera3D, delta: float) -> void:
	for i in range(actors.size() - 1, -1, -1):
		if not is_instance_valid(actors[i]):
			actors.remove_at(i)
	_step_rocks(player, delta)
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	for actor in actors:
		actor.step(player, camera, delta)
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
	if _squad != null:
		_squad.step(player, camera, delta)


func rally_nearby(source: ACTOR, at: Vector3, reach: float, duration: float) -> void:
	for enemy in actors:
		if is_instance_valid(enemy) and enemy != source and (enemy.global_position - source.global_position).slide(Vector3.UP).length() <= reach:
			enemy.rally(at, duration)


func alert_reds(source: ACTOR, at: Vector3, reach: float) -> void:
	for enemy in actors:
		if is_instance_valid(enemy) and enemy != source and enemy.kind == ACTOR.Kind.RED_MUSTACHE and enemy.health > 0 and (enemy.global_position - source.global_position).slide(Vector3.UP).length() <= reach:
			enemy.behavior.peer_alert(at)


func trace_smoke(start: Vector3, finish: Vector3, radius: float, heat: bool) -> void:
	if _squad != null:
		_squad.trace_smoke(start, finish, radius, heat)


func throw_rock(from: Vector3, target: Vector3) -> bool:
	var reach := (target - from).slide(Vector3.UP)
	if reach.length_squared() < 0.001:
		return false
	var landing := target + reach.normalized() * COVER.ROCK_OVERSHOOT * METERS
	landing = _ground.call(Vector2(landing.x, landing.z) / METERS) + Vector3.UP * 0.12
	var rock := Rock.new()
	rock.start = from
	rock.finish = landing
	rock.duration = (landing - from).slide(Vector3.UP).length() / (COVER.ROCK_SPELL.projectile_speed * METERS)
	var previous := from
	for step_index in range(1, 17):
		var point := _rock_position(rock, float(step_index) / 16.0)
		if not _wall_point(previous, point).is_equal_approx(point):
			return false
		previous = point
	rock.visual = Sprite3D.new()
	rock.visual.texture = ROCK_ART
	rock.visual.position = from
	rock.visual.pixel_size = 0.035
	rock.visual.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	rock.visual.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	rock.visual.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	add_child.call_deferred(rock.visual)
	_rocks.append(rock)
	return true


func _step_rocks(player: CharacterBody3D, delta: float) -> void:
	for index in range(_rocks.size() - 1, -1, -1):
		var rock := _rocks[index]
		var start := rock.visual.position
		if _world.enemy_spells_held(start):
			continue
		rock.time += delta
		var finish := _rock_position(rock, minf(1.0, rock.time / rock.duration))
		var wall := _wall_point(start, finish)
		var closest := Geometry3D.get_closest_point_to_segment(player.global_position + Vector3.UP * _player_chest, start, wall)
		var player_axis := Geometry3D.get_closest_point_to_segment(closest, player.global_position + Vector3.UP * 0.24, player.global_position + Vector3.UP * (_player_chest * 2.0 - 0.24))
		var hit := closest.distance_to(player_axis) <= 0.32 + COVER.ROCK_SPELL.radius * METERS and _wall_point(closest, player_axis).is_equal_approx(player_axis)
		if hit:
			_world.call("apply_damage", roundi(COVER.ROCK_SPELL.damage))
		if hit or not wall.is_equal_approx(finish) or rock.time >= rock.duration:
			rock.visual.queue_free()
			_rocks.remove_at(index)
		else:
			rock.visual.position = finish


func _rock_position(rock: Rock, progress: float) -> Vector3:
	return rock.start.lerp(rock.finish, progress) + Vector3.UP * ROCK_HEIGHT * sin(pow(progress, 0.67) * PI)


func _wall_point(from: Vector3, to: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(from, to, ACTOR.WORLD_MASK)
	query.hit_from_inside = true
	return get_world_3d().direct_space_state.intersect_ray(query).get("position", to)
