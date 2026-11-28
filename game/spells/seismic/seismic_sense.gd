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
	return aura and not is_queued_for_deletion() and is_instance_valid(caster) and caster._owner_alive() and caster.get_slots().has(spell) and enemy.global_position.distance_squared_to(caster.global_position) <= spell.seismic_radius * spell.seismic_radius

func _process(delta: float) -> void:
	if not is_instance_valid(caster) or not caster._owner_alive() or (aura and not caster.get_slots().has(spell)):
		stop(); return
	_age += delta
	if aura: global_position = caster.global_position
	var radius := spell.seismic_radius if aura else spell.seismic_radius * minf(_age / spell.seismic_expand_seconds, 1.0)
	var next_inside: Dictionary = {}
	if aura or _age <= spell.seismic_expand_seconds + delta:
		for node in get_tree().get_nodes_in_group("enemies"):
			var enemy := node as Enemy
			if enemy == null or enemy.hp <= 0 or not enemy.can_process(): continue
			if enemy.global_position.distance_squared_to(global_position) > radius * radius: continue
			if aura:
				next_inside[enemy.get_instance_id()] = weakref(enemy)
				enemy.seismic_aura(self, spell.seismic_crit_bonus)
			elif not _contacted.has(enemy.get_instance_id()):
				enemy.seismic_pulse(spell.seismic_reveal_seconds, spell.seismic_crit_bonus)
			if (aura and not _inside.has(enemy.get_instance_id())) or (not aura and not _contacted.has(enemy.get_instance_id())):
				if not aura: _contacted[enemy.get_instance_id()] = true
				caster.seismic_detected.emit(spell, enemy)
	for id in _inside:
		if not next_inside.has(id):
			var enemy = _inside[id].get_ref()
			if enemy != null: enemy.seismic_remove_aura(self)
	_inside = next_inside
	queue_redraw()
	if not aura and _age > spell.seismic_expand_seconds: queue_free()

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
	var radius := spell.seismic_radius if aura else spell.seismic_radius * minf(_age / spell.seismic_expand_seconds, 1.0)
	if radius <= 0: return
	# Approved SpriteU sheet, animated in a circle; thin geometric edge keeps
	# a constant world-space line width rather than stretching the art's edge.
	var frame := int(_age * 10.0) % 12
	draw_texture_rect_region(RIPPLE, Rect2(Vector2.ONE * -radius, Vector2.ONE * radius * 2.0), Rect2(frame * 128, 0, 128, 128), Color(1, 1, 1, 0.15 if aura else 0.32))
	draw_arc(Vector2.ZERO, radius, 0, TAU, 160, Color(1, 1, 1, 0.65 if aura else 0.95), 1.5, true)
