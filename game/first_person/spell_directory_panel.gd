extends "res://game/first_person/hub_panel.gd"

const SPELLS := preload("res://game/first_person/overworld_spells.gd")
const SHOP_CATALOG := preload("res://data/shop/demo_catalog.tres")
const TIERS: Array[String] = ["Base", "Specialization", "Mastery", "Signature"]

var _caster: SPELLS
var _catalog := ItemList.new()
var _roots: Array[Spell] = []
var _details := VBoxContainer.new()
var _details_scroll: ScrollContainer


func setup(caster: SPELLS) -> void:
	_caster = caster


func _ready() -> void:
	name = "SpellDirectoryPanel"
	build("Spell Directory")
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 14)
	content.add_child(columns)
	_catalog.name = "SpellCatalog"
	_catalog.custom_minimum_size.x = 184.0
	_catalog.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_catalog.size_flags_stretch_ratio = 0.53
	_catalog.fixed_icon_size = Vector2i(24, 24)
	_catalog.auto_height = false
	_catalog.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_catalog.add_theme_font_size_override("font_size", 22)
	_catalog.add_theme_stylebox_override("panel", UiStyle.row(HUD.BORDER, 4.0))
	_catalog.item_selected.connect(_on_spell_selected)
	columns.add_child(_catalog)
	_details.name = "SpellDetails"
	_details.add_theme_constant_override("separation", 7)
	_details_scroll = scrolled_list(columns, _details)


func open() -> void:
	var previous := _selected_root()
	_refresh_catalog(previous)
	super.open()
	_catalog.grab_focus()


func _refresh_catalog(previous: Spell) -> void:
	_roots.clear()
	for entry in SHOP_CATALOG.entries:
		_append_root(entry.good as Spell)
	for upgrade: SpellUpgrade in _caster.progress.upgrades:
		_append_root(upgrade.source_spell)
	var unlocked: Array[Spell] = _caster.get_unlocked()
	for spell: Spell in unlocked:
		_append_root(spell)
	_catalog.clear()
	var first_unlocked := -1
	var owned_families := 0
	for root: Spell in _roots:
		var owned := _owned_in_chain(root, _caster.progress.upgrade_chain(root))
		var entry := _catalog.add_item(root.spell_name, _icon_texture(root))
		if owned != null:
			owned_families += 1
			if first_unlocked == -1:
				first_unlocked = entry
		_catalog.set_item_custom_fg_color(entry, HUD.PAPER if owned != null else HUD.MUTED)
		_catalog.set_item_tooltip(entry, "%s · %s" % [root.spell_name, "Unlocked" if owned != null else "Locked"])
	var index := _roots.find(previous)
	if index == -1:
		index = maxi(0, first_unlocked)
	_catalog.select(index)
	_catalog.ensure_current_is_visible()
	subtitle.text = "%d / %d spell families unlocked    •    %d upgrade tokens" % [owned_families, _roots.size(), _caster.progress.upgrade_tokens()]
	_show_details(_roots[index])


func _append_root(spell: Spell) -> void:
	if spell == null:
		return
	var chain: Array[SpellUpgrade] = _caster.progress.upgrade_chain(spell)
	var root := spell if chain.is_empty() else chain[0].source_spell
	if not _roots.has(root):
		_roots.append(root)


func _selected_root() -> Spell:
	var selected := _catalog.get_selected_items()
	return null if selected.is_empty() else _roots[selected[0]]


func _on_spell_selected(index: int) -> void:
	_details_scroll.scroll_vertical = 0
	_show_details(_roots[index])


func _show_details(root: Spell) -> void:
	clear_children(_details)
	var chain: Array[SpellUpgrade] = _caster.progress.upgrade_chain(root)
	var owned := _owned_in_chain(root, chain)
	var current := owned if owned != null else root
	var title := HBoxContainer.new()
	title.add_theme_constant_override("separation", 10)
	_details.add_child(title)
	var icon := SpellIcon.new(44.0)
	icon.show_spell(current)
	title.add_child(icon)
	var spell_name := label(current.spell_name, 28)
	spell_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	spell_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_child(spell_name)
	var rank := _caster.progress.get_tier(current)
	var ownership := "Locked" if owned == null else TIERS[rank]
	title.add_child(label(ownership, 19, UiStyle.RANK_COLORS[rank]))
	_details.add_child(label("Cooldown %s s" % str(snappedf(current.cooldown, 0.01)), 19, HUD.MUTED))
	if owned != null:
		_build_slots(owned)
	_details.add_child(label("Upgrade path", 24))
	if chain.is_empty():
		_details.add_child(label("No upgrades", 20, HUD.MUTED))
		return
	for upgrade: SpellUpgrade in chain:
		_build_upgrade(root, owned, upgrade, rank)


func _owned_in_chain(root: Spell, chain: Array[SpellUpgrade]) -> Spell:
	var unlocked: Array[Spell] = _caster.get_unlocked()
	for index in range(chain.size() - 1, -1, -1):
		var result: Spell = chain[index].result_spell
		if unlocked.has(result):
			return result
	return root if unlocked.has(root) else null


func _build_slots(spell: Spell) -> void:
	var slots: Array[Spell] = _caster.get_slots()
	var current_slot := slots.find(spell)
	var caption := "Equip to a slot" if current_slot == -1 else "Equipped to %s" % SpellCaster.slot_key_label(current_slot)
	_details.add_child(label(caption, 20, HUD.MUTED))
	var keys := HBoxContainer.new()
	keys.add_theme_constant_override("separation", 5)
	_details.add_child(keys)
	for index in slots.size():
		var button := Button.new()
		button.name = "EquipSlot%d" % index
		button.text = SpellCaster.slot_key_label(index)
		button.add_theme_font_size_override("font_size", 20)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.disabled = current_slot == index
		var occupant := slots[index]
		button.tooltip_text = "Empty slot" if occupant == null else occupant.spell_name
		button.pressed.connect(_equip.bind(spell, index))
		UiStyle.style_button(button, HUD.CYAN if current_slot == index else HUD.BORDER, 5.0)
		keys.add_child(button)


func _build_upgrade(root: Spell, owned: Spell, upgrade: SpellUpgrade, rank: int) -> void:
	var block := PanelContainer.new()
	block.name = "Upgrade_%s" % upgrade.id
	var accent := UiStyle.RANK_COLORS[upgrade.tier]
	block.add_theme_stylebox_override("panel", UiStyle.row(accent, 7.0))
	_details.add_child(block)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 3)
	block.add_child(lines)
	var heading := label("%s · %s" % [TIERS[upgrade.tier], upgrade.display_name], 22, accent)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lines.add_child(heading)
	if owned != null and rank >= upgrade.tier:
		lines.add_child(label("Applied", 19, HUD.MUTED))
		return
	var current := owned == upgrade.source_spell
	var goal := _caster.progress.qualification_goal(upgrade)
	var count := mini(_caster.progress.qualification_count(upgrade), goal)
	var requirement := "Casts" if upgrade.quest == null else upgrade.quest.objective
	if not current:
		var prerequisite := label("Requires %s\n%s  0 / %d" % [upgrade.source_spell.spell_name, requirement, goal], 19, HUD.MUTED)
		prerequisite.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lines.add_child(prerequisite)
		return
	var progress_text := label("%s  %d / %d" % [requirement, count, goal], 19, HUD.MUTED)
	progress_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lines.add_child(progress_text)
	var ready := _caster.progress.can_upgrade(owned)
	if ready or _caster.progress.can_token_upgrade(owned):
		var button := Button.new()
		button.name = "ApplyUpgrade"
		button.text = "Apply upgrade" if ready else "Spend 1 upgrade token"
		button.add_theme_font_size_override("font_size", 20)
		button.pressed.connect(_apply_upgrade.bind(root, upgrade, not ready))
		UiStyle.style_button(button, accent, 5.0)
		lines.add_child(button)


func _equip(spell: Spell, index: int) -> void:
	if _caster.equip_spell(spell, index):
		_show_details(_selected_root())
		_catalog.grab_focus()


func _apply_upgrade(root: Spell, upgrade: SpellUpgrade, with_token: bool) -> void:
	var spell := upgrade.source_spell
	if with_token and _caster.progress.can_token_upgrade(spell):
		_caster.progress.apply_upgrade_with_token(spell, upgrade.id)
	elif not with_token and _caster.progress.can_upgrade(spell):
		_caster.progress.apply_upgrade(spell, upgrade.id)
	_refresh_catalog(root)
	_catalog.grab_focus()


func _icon_texture(spell: Spell) -> Texture2D:
	if spell.icon != null:
		return spell.icon
	if spell.icon_frames != null:
		var animation := StringName(String(spell.icon_prefix) + "_base")
		if spell.icon_frames.has_animation(animation):
			return spell.icon_frames.get_frame_texture(animation, 0)
	return SpellIcon.NO_ICON_TEXTURE
