extends Node3D

const ScorpionSpawns := preload("res://game/world/scorpion_spawn_data.gd")
const DesertSquadPlacement := preload("res://game/world/desert_squad_placement.gd")
const MUSTACHE_HEIGHT_RATIO := 1.1
const FISHY_HEIGHT_RATIO := 2.0
const SCORPION_HEIGHT_RATIO := 2.5


func _init(source: Node2D, terrain_position: Callable, player_height: float) -> void:
	name = "Enemies"
	var mustache_height := player_height * MUSTACHE_HEIGHT_RATIO
	_add_spawn_group(source.get_node(^"Roamers") as AreaSpawnData, terrain_position, mustache_height)
	_add_spawn_group(source.get_node(^"RedMustachesSouth") as AreaSpawnData, terrain_position, mustache_height)
	_add_spawn_group(source.get_node(^"FishySouth") as AreaSpawnData, terrain_position, player_height * FISHY_HEIGHT_RATIO)

	# Both placement scripts only read the prepared source map. Running their
	# placement routines off-tree keeps the 2D enemy AI out of this scene.
	var scorpions := source.get_node(^"Scorpions") as ScorpionSpawns
	scorpions._ready()
	_add_spawn_group(scorpions, terrain_position, player_height * SCORPION_HEIGHT_RATIO)
	var desert_squad := source.get_node(^"DesertSquadPlacement") as DesertSquadPlacement
	desert_squad._place()
	if desert_squad.group != null:
		var formation := Node3D.new()
		formation.name = "DesertSquad"
		add_child(formation)
		for member: Node2D in desert_squad.group.get_children():
			var at: Vector2 = source.to_local(member.global_position)
			var art := member.get_node(^"Sprite") as AnimatedSprite2D
			_add_sprite(formation, member.name, art, terrain_position.call(at), mustache_height)


func _add_spawn_group(data: AreaSpawnData, terrain_position: Callable, height: float) -> void:
	var group := Node3D.new()
	group.name = data.name
	add_child(group)
	for i in data.entries.size():
		var entry := data.entries[i]
		var enemy := entry.enemy.instantiate()
		var art := enemy.get_node(^"Sprite") as AnimatedSprite2D
		_add_sprite(group, "%s%d" % [enemy.name, i + 1], art, terrain_position.call(entry.position), height)
		enemy.free()


func _add_sprite(parent: Node3D, label: StringName, art: AnimatedSprite2D, at: Vector3, height: float) -> void:
	var frames := art.sprite_frames
	var idle := art.animation
	var frame_count := frames.get_frame_count(idle)
	var visible_height := 0
	var foot_offsets := PackedFloat32Array()
	for frame in frame_count:
		var texture := frames.get_frame_texture(idle, frame)
		var bounds := texture.get_image().get_used_rect()
		visible_height = maxi(visible_height, bounds.size.y)
		foot_offsets.append(bounds.end.y - texture.get_height() * 0.5)
	var sprite := AnimatedSprite3D.new()
	sprite.name = label
	sprite.sprite_frames = frames
	sprite.pixel_size = height / float(visible_height)
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.shaded = true
	sprite.position = at
	parent.add_child(sprite)
	sprite.play(idle)
	# Atlas padding and the foot row vary slightly across idle frames.
	sprite.frame_changed.connect(func() -> void: sprite.offset.y = foot_offsets[sprite.frame])
	var phase := absi(hash(at)) % frame_count
	sprite.set_frame_and_progress(phase, 0.0)
	sprite.offset.y = foot_offsets[phase]
