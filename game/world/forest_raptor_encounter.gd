extends Node2D

const RaptorBehavior = preload("res://game/enemies/behaviors/enemy_behavior_raptor.gd")

@export var boss_entry: SpawnEntry
@export var pack_entries: Array[SpawnEntry]
@export var wander_distance := 320.0

var _previous_position := Vector2.ZERO
var _distance_walked := 0.0

@onready var _player := get_node_or_null("../../Player") as Player
@onready var _terrain := $"../Terrain" as TerrainMap
@onready var _darkness := $Darkness as Node2D
@onready var _hud := $FightHUD as CanvasLayer
@onready var _bar := $FightHUD/Panel/Health as ProgressBar

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_player) or _player.hp <= 0:
		return
	var current := _player.global_position
	var distance := current.distance_to(_previous_position)
	_previous_position = current
	# Count movement at walking speed without counting the area swap as a step.
	if distance <= _player.move_speed() * delta + 1.0:
		_distance_walked += distance
	if _distance_walked >= wander_distance:
		set_physics_process(false)
		_start.call_deferred()

func _start() -> void:
	if not is_inside_tree() or not is_instance_valid(_player) or _player.hp <= 0:
		return
	var spawner := EnemySpawner.new()
	add_child(spawner)
	var area := get_parent()
	var player_path := NodePath("../" + String(area.get_path_to(_player)))
	var entries: Array[SpawnEntry] = [boss_entry]
	entries.append_array(pack_entries)
	var origin := (area as Node2D).to_local(_player.global_position)
	for i in entries.size():
		var entry := entries[i].duplicate() as SpawnEntry
		if origin.y < 0.0:
			entry.position.y *= -1.0
		entry.position += origin
		entries[i] = entry
	spawner.setup(entries, player_path, _terrain, area)
	spawner.spawned.connect(_on_spawned.bind(entries[0]))
	spawner.spawn_initial()
	OnHit.bus().hit_landed.connect(_on_spell_hit)

func _on_spawned(enemy: Enemy, entry: SpawnEntry, boss_spawn: SpawnEntry) -> void:
	if entry == boss_spawn:
		_update_health(enemy.hp, enemy.max_hp)
		enemy.health_changed.connect(_update_health)
		enemy.died.connect(_hide_fight, CONNECT_ONE_SHOT)
		_darkness.show()
		_hud.show()

func _hide_fight() -> void:
	_darkness.hide()
	_hud.hide()

func _on_spell_hit(hit: HitEvent) -> void:
	if hit.attacker != _player or _player.hp <= 0 or hit.spell == null or hit.hp_lost <= 0 or hit.killed:
		return
	var enemy := hit.target as Enemy
	if enemy == null or enemy.get_parent() != get_parent():
		return
	var behavior := enemy._behavior as RaptorBehavior
	if behavior != null:
		behavior.try_spell_counter(enemy, _player)

func _update_health(current: int, maximum: int) -> void:
	_bar.max_value = maximum
	_bar.value = current
