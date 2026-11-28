extends CanvasLayer
class_name HUD
## Player health, spirit and five equipped spell slots. Encounters have no
## legacy objective system. The shipped defense wave bar remains.
##
## Self-contained: mounted by the scene that owns the player, by instancing
## game/ui/hud.tscn and setting player_path, OR via the Player.find fallback.
##
## Consumed contracts:
##   Player: hp, max_hp, health_changed(current, max_hp), died(),
##     shield, shield_changed(current) (#388).
##   SpiritMeter (Player child, #460): spirit, max_spirit, is_full(),
##     is_channelling(), channel_fraction(), spirit_changed, channel_progress,
##     channel_ended.
##   SpellCaster: get_slots(), cooldown_remaining(spell), polled every frame.
##   Spell: cooldown.
##   SpellProgress (discovered by name): can_upgrade(spell), get_tier(spell).

## Set by the mounting scene. If unset, falls back to Player.find.
@export var player_path: NodePath

const RESERVED_PAD := 8.0
const SLOT_SIDE := 48.0
## #244: the fill texture stores brightness only, so these tint it directly.
## Green is the sheet art's own hue (median r/g and b/g).
const HP_GREEN := Color(0.17, 1.0, 0.14, 1.0)
const HP_AMBER := Color(0.95, 0.75, 0.25, 1.0)
const HP_RED := Color(0.9, 0.3, 0.25, 1.0)
const HP_AMBER_FRAC := 0.5
const HP_RED_FRAC := 0.25
const HP_TRACK_TEXTURE := preload("res://assets/sprites/hp_bar_track.png")
const HP_FILL_TEXTURE := preload("res://assets/sprites/hp_bar_fill.png")
const HP_TRACK_CAP := 42.0
const HP_FILL_CAP := 44.0 # transparent padding + the fill's tapered tip
## #388: shield bar under the HP bar. White fill; the value is uncapped, so
## the bar is scaled against max HP (full once shield >= max HP) and the label
## always shows the exact number. Hidden while the shield is 0.
const SHIELD_WHITE := Color(1.0, 1.0, 1.0, 1.0)
const SHIELD_TRACK := Color(0.08, 0.08, 0.1, 0.75)
## #460: spirit bar under the shield bar. Teal while filling, bright mint
## once full (ready to heal), and it shows the H channel progress while the
## heal is being held.
const SPIRIT_FILL_TEXTURE := preload("res://assets/sprites/spirit_bar_fill.png")
const SPIRIT_READY_TEXTURE := preload("res://assets/sprites/spirit_bar_ready.png")
const SPIRIT_TRACK_TEXTURE := preload("res://assets/sprites/spirit_bar_track.png")
var _defense: DefenseEncounter
var _area_loader: AreaLoader
@onready var _defense_bar: DefenseWaveBar = $DefenseWaveBar
var _player: Player
var _caster: SpellCaster
var _spirit: SpiritMeter
var _slot_icons: Array[SpellIcon] = []


## Discovered and validity-checked exactly like the objective node. Polled
## every frame because cast XP changes can_upgrade without any signal.
var _progress: Node = null
var _progress_elapsed := 0.0

@onready var _root: VBoxContainer = $Root
@onready var _hp_label: Label = $Root/HPBar/HPLabel
@onready var _hp_bar: ProgressBar = $Root/HPBar
@onready var _shield_bar: ProgressBar = $Root/ShieldBar
@onready var _shield_label: Label = $Root/ShieldBar/ShieldLabel
@onready var _spirit_bar: ProgressBar = $Root/HPBar/SpiritBar
@onready var _spell_grid: GridContainer = $Root/HotbarInset/SpellGrid

func _ready() -> void:
	_area_loader = get_parent().get_node_or_null("AreaLoader") as AreaLoader
	_spirit_bar.visible = false
	_hp_bar.add_theme_stylebox_override("background", _hp_bar_style(HP_TRACK_TEXTURE, HP_TRACK_CAP))
	_hp_bar.add_theme_stylebox_override("fill", _hp_bar_style(HP_FILL_TEXTURE, HP_FILL_CAP))
	_shield_bar.add_theme_stylebox_override("background", _flat_style(SHIELD_TRACK))
	_shield_bar.add_theme_stylebox_override("fill", _flat_style(SHIELD_WHITE))
	if player_path != NodePath(""):
		_player = get_node_or_null(player_path) as Player
	if _player == null:
		_player = Player.find(get_tree())
	if _player == null:
		push_warning("HUD: no player found (player_path unset, no Player in the tree); HUD idle.")
		return
	_caster = _player.get_node_or_null("SpellCaster") as SpellCaster
	_player.health_changed.connect(_on_health_changed)
	_player.died.connect(_on_player_died)
	_player.shield_changed.connect(_on_shield_changed)
	_on_health_changed(_player.hp, _player.max_hp)
	_spirit_bar.add_theme_stylebox_override("background", _hp_bar_style(SPIRIT_TRACK_TEXTURE, 12.0))
	_spirit_bar.add_theme_stylebox_override("fill", _hp_bar_style(SPIRIT_FILL_TEXTURE, 12.0))
	_spirit = _player.get_node_or_null("SpiritMeter") as SpiritMeter
	_spirit_bar.visible = _spirit != null
	if _spirit != null:
		_spirit.spirit_changed.connect(_refresh_spirit.unbind(2))
		_spirit.channel_progress.connect(_refresh_spirit.unbind(1))
		_spirit.channel_ended.connect(_refresh_spirit.unbind(1))
		_refresh_spirit()
	if _caster != null:
		_build_slot_grid()

## Fixed end caps; the middle repeats so stars and stripes never stretch.
func _hp_bar_style(texture: Texture2D, cap: float) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = texture
	sb.texture_margin_left = cap
	sb.texture_margin_right = cap
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	return sb

func _flat_style(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(3)
	return sb

func _build_slot_grid() -> void:
	for i in SpellCaster.SLOT_COUNT:
		var icon := SpellIcon.new(SLOT_SIDE, true)
		_spell_grid.add_child(icon)
		_slot_icons.append(icon)
	_update_slot_icons()

func _update_slot_icons() -> void:
	# The caster can die with the run while signal timing races the reload.
	if not is_instance_valid(_caster):
		return
	var slots: Array = _caster.get_slots()
	for i in _slot_icons.size():
		var icon := _slot_icons[i]
		var spell: Spell = slots[i] if i < slots.size() else null
		icon.show_spell(spell)
		icon.set_passive_active(_caster.seismic_active(spell))
		icon.tooltip_text = "%s: %s" % [SpellCaster.slot_key_label(i), spell.spell_name if spell != null else "Empty"]
		if spell != null and spell.cast_mode() == Spell.CastMode.SEISMIC and spell.seismic_passive:
			icon.tooltip_text += " (ON)" if _caster.seismic_active(spell) else " (OFF)"
		var remaining := 0.0
		# #268: divide by the started cooldown length (after cooldown reduction).
		var total := _caster.cooldown_duration(spell)
		if spell != null and total > 0.0:
			remaining = clampf(_caster.cooldown_remaining(spell) / total, 0.0, 1.0)
		icon.set_cooldown_fraction(remaining)
		icon.set_upgrade_available(_can_upgrade(spell))
		icon.set_rank_tier(_rank_tier(spell))

## #255: owned spells show their tier border (Base without a provider);
## empty slots show none.
func _rank_tier(spell: Spell) -> int:
	if spell == null:
		return SpellRankBorder.NONE
	if is_instance_valid(_progress) and _progress.has_method("get_tier"):
		var tier: int = _progress.call("get_tier", spell)
		return tier
	return 0

func _can_upgrade(spell: Spell) -> bool:
	if spell == null or not is_instance_valid(_progress) \
			or not _progress.has_method("can_upgrade"):
		return false
	var allowed: bool = _progress.call("can_upgrade", spell)
	return allowed

func _process(delta: float) -> void:
	_update_defense()
	_update_progress(delta)
	_update_slot_icons()

func _on_health_changed(current: int, max_hp: int) -> void:
	_hp_label.text = "%d/%d" % [current, max_hp]
	_hp_bar.max_value = max_hp
	_hp_bar.value = current
	# #93: HP state color - green -> amber -> red as the fraction drops.
	var fill := _hp_bar.get_theme_stylebox("fill") as StyleBoxTexture
	if fill != null:
		var frac := 0.0
		if max_hp > 0:
			frac = clampf(float(current) / float(max_hp), 0.0, 1.0)
		fill.modulate_color = HP_GREEN if frac > HP_AMBER_FRAC else (HP_AMBER if frac > HP_RED_FRAC else HP_RED)
	# Max HP changes rescale the shield bar.
	_on_shield_changed(_player.shield if is_instance_valid(_player) else 0)

## #388: white shield bar. Scale is max HP (bar full at shield >= max HP);
## the label carries the uncapped value.
func _on_shield_changed(current: int) -> void:
	_shield_bar.visible = current > 0
	var bar_scale := maxi(_player.max_hp if is_instance_valid(_player) else 1, 1)
	_shield_bar.max_value = bar_scale
	_shield_bar.value = mini(current, bar_scale)
	_shield_label.text = str(current)

## #460: spirit bar. Shows the spirit fill, or the channel progress while H
## is held; the mint texture shows when the heal is ready.
func _refresh_spirit() -> void:
	if not is_instance_valid(_spirit):
		return
	var fill := _spirit_bar.get_theme_stylebox("fill") as StyleBoxTexture
	_spirit_bar.max_value = 1.0
	_spirit_bar.step = 0.0
	if _spirit.is_channelling():
		_spirit_bar.value = _spirit.channel_fraction()
	else:
		_spirit_bar.value = _spirit.spirit / maxf(_spirit.max_spirit, 0.001)
	if fill != null:
		fill.texture = SPIRIT_READY_TEXTURE if (_spirit.is_full() or _spirit.is_channelling()) else SPIRIT_FILL_TEXTURE

func _on_player_died() -> void:
	# Run restart is #6's job; the HUD only reflects the death state.
	_hp_label.text = "DEAD"

## Upgrade indicator: cached discovery of the mounted SpellProgress provider.
## Mirrors _update_objective: is_instance_valid guard (freed providers compare
## non-null), throttled exact-name search, no per-frame tree scan.
func _update_progress(delta: float) -> void:
	if is_instance_valid(_progress):
		return
	_progress = null
	_progress_elapsed += delta
	if _progress_elapsed < 0.25:
		return
	_progress_elapsed = 0.0
	_progress = get_tree().root.find_child("SpellProgress", true, false)


## #50: screen-space rect other UI/world labels must keep clear of: the union
## of every visible Root descendant, extended for text that renders wider
## than its control box, plus padding. CanvasLayer space == screen space.
func reserved_rect() -> Rect2:
	if not is_node_ready():
		return Rect2()
	var rect := Rect2()
	var first := true
	for c: Control in _root.find_children("*", "Control", true, false):
		if not c.is_visible_in_tree():
			continue
		var r := c.get_global_rect()
		if c is Label:
			var font := c.get_theme_font("font")
			var fs := c.get_theme_font_size("font_size")
			var label := c as Label
			if font != null and label.text != "":
				var ts := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
				r.size.x = maxf(r.size.x, ts.x)
				r.size.y = maxf(r.size.y, ts.y)
		rect = r if first else rect.merge(r)
		first = false
	return rect.grow(RESERVED_PAD) if not first else rect

## Preserve the shipped #369 wave icons, fill and countdown, sourced from
## the physical encounter instead of the retired DungeonObjective class.
func _update_defense() -> void:
	if not is_instance_valid(_area_loader):
		_area_loader = get_parent().get_node_or_null("AreaLoader") as AreaLoader
	var found: DefenseEncounter
	if is_instance_valid(_area_loader) and _area_loader.current_area == _area_loader._run_overworld:
		for region in _area_loader.regions:
			var host := region.layout.get_node_or_null("RegionEncounterHost") as RegionEncounterHost
			if host != null and host.defense != null and host.defense.is_active():
				found = host.defense
				break
	if found == _defense:
		return
	if is_instance_valid(_defense):
		_defense.progress_changed.disconnect(_on_defense_progress)
		_defense.wave_started.disconnect(_on_defense_wave)
		_defense.encounter_finished.disconnect(_on_defense_finished)
	_defense = found
	_defense_bar.show_encounter(_defense)
	if _defense != null:
		_defense.progress_changed.connect(_on_defense_progress)
		_defense.wave_started.connect(_on_defense_wave)
		_defense.encounter_finished.connect(_on_defense_finished)

func _on_defense_progress(_current: int, _target: int) -> void:
	_defense_bar.queue_redraw()

func _on_defense_wave(_wave: int, _total: int) -> void:
	_defense_bar.queue_redraw()

func _on_defense_finished(_id: StringName, _cleared: bool) -> void:
	_defense_bar.show_encounter(null)
