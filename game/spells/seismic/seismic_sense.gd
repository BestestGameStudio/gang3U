class_name SeismicSense
extends Node2D
## One cast-origin pulse or one equipped player-following aura. Reveals never
## enter AI sight/aggro or map exploration. Enemy membership is live per frame.
var spell: Spell
var caster: SpellCaster
var aura := false
var _age := 0.0
var _contacted: Dictionary = {}
var _inside: Dictionary = {}
const RIPPLE: Texture2D = preload("res://assets/sprites/seismic/ripple.png")
static var _inner_wave: ImageTexture
const INNER_WAVE_SECONDS := 2.4
const INNER_WAVE_INTERVAL := 0.6
const INNER_WAVE_SOURCE_RADIUS := 55.0

static func inner_wave() -> ImageTexture:
	if _inner_wave == null:
		# Isolate the outermost teal wave of approved SpriteU frame 11.
		# Reuse its original pixels and softness, not new ring artwork.
		var image := RIPPLE.get_image().get_region(Rect2i(11 * 128, 0, 128, 128))
		for y in image.get_height():
			for x in image.get_width():
				var pixel := image.get_pixel(x, y)
				var distance := Vector2(x - 64, y - 64).length()
				if pixel.r > 0.9 or distance < 52.0:
					image.set_pixel(x, y, Color.TRANSPARENT)
		_inner_wave = ImageTexture.create_from_image(image)
	return _inner_wave

func inner_wave_radii() -> Array[float]:
	var radii: Array[float] = []
	# Base emits one finite train; passive keeps emitting until toggled off.
	var launched := ceili(_age / INNER_WAVE_INTERVAL)
	var last_index := launched - 1 if aura else mini(launched, ceili(INNER_WAVE_SECONDS / INNER_WAVE_INTERVAL)) - 1
	var first_index := maxi(0, floori((_age - INNER_WAVE_SECONDS) / INNER_WAVE_INTERVAL) + 1)
	for index in range(first_index, last_index + 1):
		var wave_age := _age - index * INNER_WAVE_INTERVAL
		if wave_age <= 0.0 or wave_age >= INNER_WAVE_SECONDS: continue
		radii.append(minf(spell.seismic_radius * wave_age / INNER_WAVE_SECONDS, current_radius()))
	return radii

func pulse_duration() -> float:
	return (ceili(INNER_WAVE_SECONDS / INNER_WAVE_INTERVAL) - 1) * INNER_WAVE_INTERVAL + INNER_WAVE_SECONDS

func current_radius() -> float:
	var progress := clampf(_age / maxf(spell.seismic_expand_seconds, 0.001), 0.0, 1.0)
	# Quadratic ease-out: fast initial sweep, gently settling at max radius.
	return spell.seismic_radius * (1.0 - (1.0 - progress) * (1.0 - progress))

static func spawn(owner_caster: SpellCaster, data: Spell) -> SeismicSense:
	var effect := SeismicSense.new()
	effect.spell = data; effect.caster = owner_caster; effect.aura = data.seismic_passive
	owner_caster.get_tree().current_scene.add_child(effect)
	effect.add_to_group("seismic_effects")
	effect.global_position = owner_caster.global_position
	effect.z_index = 1500
	var unlit := CanvasItemMaterial.new()
	unlit.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	effect.material = unlit
	effect.visibility_layer = owner_caster.visibility_layer
	return effect

func affects(enemy: Enemy) -> bool:
	return aura and not is_queued_for_deletion() and is_instance_valid(caster) and caster._owner_alive() and caster.get_slots().has(spell) and enemy.global_position.distance_squared_to(caster.global_position) <= current_radius() * current_radius()

func _process(delta: float) -> void:
	if not is_instance_valid(caster) or not caster._owner_alive() or (aura and not caster.get_slots().has(spell)):
		stop(); return
	var previous_age := _age
	_age += delta
	if aura: global_position = caster.global_position
	var radius := current_radius()
	var next_inside: Dictionary = {}
	if aura or previous_age < spell.seismic_expand_seconds:
		for node in get_tree().get_nodes_in_group("enemies"):
			var enemy := node as Enemy
			if enemy == null or enemy.hp <= 0 or not enemy.can_process(): continue
			if enemy.global_position.distance_squared_to(global_position) > radius * radius: continue
			if aura:
				next_inside[enemy.get_instance_id()] = weakref(enemy)
				enemy.seismic_aura(self, spell.seismic_crit_bonus)
			elif not _contacted.has(enemy.get_instance_id()):
				enemy.seismic_pulse(maxf(0.0, pulse_duration() - _age), spell.seismic_crit_bonus)
			if (aura and not _inside.has(enemy.get_instance_id())) or (not aura and not _contacted.has(enemy.get_instance_id())):
				if not aura: _contacted[enemy.get_instance_id()] = true
				caster.seismic_detected.emit(spell, enemy)
	for id in _inside:
		if not next_inside.has(id):
			var enemy = _inside[id].get_ref()
			if enemy != null: enemy.seismic_remove_aura(self)
	_inside = next_inside
	queue_redraw()
	if not aura and _age >= pulse_duration(): queue_free()

func stop() -> void:
	for ref in _inside.values():
		var enemy = ref.get_ref()
		if enemy != null: enemy.seismic_remove_aura(self)
	_inside.clear()
	queue_free()

func _exit_tree() -> void:
	for ref in _inside.values():
		var enemy = ref.get_ref()
		if enemy != null: enemy.seismic_remove_aura(self)

func _draw() -> void:
	if spell == null: return
	var radius := current_radius()
	if radius <= 0: return
	for wave_radius in inner_wave_radii():
		var extent := wave_radius * 64.0 / INNER_WAVE_SOURCE_RADIUS
		draw_texture_rect(inner_wave(), Rect2(Vector2.ONE * -extent, Vector2.ONE * extent * 2.0), false, Color(1, 1, 1, 0.15 if aura else 0.32))
	draw_arc(Vector2.ZERO, radius, 0, TAU, maxi(160, int(TAU * radius / 4.0)), Color(1, 1, 1, 0.45 if aura else 0.65), 1.5, true)
