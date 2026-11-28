class_name SpellIcon
extends TextureRect
## Fixed-size icon area for a spell in the UI. Shows Spell.icon when the
## spell has one; a spell without art shows the placeholder sprite (#257); an
## empty slot (null spell) shows an empty UiStyle box of the same size, so
## rows never shift when an icon appears or disappears.
## #207: a spell can instead carry a shared SpriteFrames (Spell.icon_frames +
## icon_prefix).
## #238: two independent overlays, above the art and below each other in this
## order. Only surfaces that drive them show them:
##   set_cooldown_fraction - translucent wipe (#278: the art stays visible
##     beneath it), full at cooldown start, whose top
##     edge moves straight down until gone (HUD only).
##   set_upgrade_available - animated rising chevron, only on icons built with
##     upgrade_overlay = true (HUD and Tab panel). Those icons stay on the
##     "<prefix>_base" art; other surfaces keep the baked "<prefix>_upgraded"
##     frame for upgrade-result spells.
## #255: set_rank_tier draws a SpellRankBorder (above every overlay) around
## the icon in the owned spell's tier color/shape; NONE (default) hides it.
## Only the HUD grid and the Tab panel drive it; shop and directory list
## unowned spells and stay unranked.

## #257: a real spell with no art shows this sprite; a null spell (empty slot)
## keeps the empty UiStyle box.
const NO_ICON_TEXTURE: Texture2D = preload("res://assets/sprites/spell_icon_placeholder.png")
## The dark metal frame is its own asset: the game assembles frame + raw glyph
## for every icon, so glyphs never bake the frame in.
const FRAME_TEXTURE: Texture2D = preload("res://assets/sprites/spell_icon_frame.png")
const CHEVRON_FRAMES: SpriteFrames = preload("res://data/sprites/upgrade_chevron_frames.tres")
const CHEVRON_ANIM := &"pulse"
const CHEVRON_SIDE_FRAC := 0.75
const CHEVRON_RISE_SECONDS := 0.9

var _placeholder: Panel
var _art: TextureRect
var _wipe: ColorRect
var _chevron: TextureRect
class ActiveBadge extends Control:
	func _draw() -> void:
		var font := ThemeDB.fallback_font
		draw_style_box(UiStyle.icon_placeholder(), Rect2(Vector2.ZERO, Vector2(23, 16)))
		draw_string_outline(font, Vector2(2, 12), "ON", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color.BLACK)
		draw_string(font, Vector2(2, 12), "ON", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)

var _active_badge: ActiveBadge
var _rank: SpellRankBorder
var _upgrade_overlay: bool
var _chevron_time := 0.0

func _init(side: float = UiStyle.ICON_SIZE, upgrade_overlay: bool = false) -> void:
	name = "SpellIcon"
	_upgrade_overlay = upgrade_overlay
	custom_minimum_size = Vector2(side, side)
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Rows are HBoxes that would stretch the box to the row height.
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_placeholder = Panel.new()
	_placeholder.name = "Placeholder"
	_placeholder.set_anchors_preset(Control.PRESET_FULL_RECT)
	_placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_placeholder.add_theme_stylebox_override("panel", UiStyle.icon_placeholder())
	add_child(_placeholder)
	# Raw glyph layer, drawn above this control's own texture (the frame) and
	# below the cooldown wipe / chevron / rank overlays.
	_art = TextureRect.new()
	_art.name = "GlyphArt"
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.visible = false
	add_child(_art)
	_wipe = ColorRect.new()
	_wipe.name = "CooldownWipe"
	_wipe.color = UiStyle.COOLDOWN_WIPE
	_wipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wipe.visible = false
	add_child(_wipe)
	_chevron = TextureRect.new()
	_chevron.name = "UpgradeChevron"
	_chevron.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_chevron.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_chevron.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var chevron_side := roundf(side * CHEVRON_SIDE_FRAC)
	_chevron.size = Vector2(chevron_side, chevron_side)
	_chevron.position.x = (side - chevron_side) * 0.5
	_chevron.visible = false
	add_child(_chevron)
	_active_badge = ActiveBadge.new()
	_active_badge.position = Vector2(2, side - 17)
	_active_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_active_badge.hide()
	add_child(_active_badge)
	_rank = SpellRankBorder.new()
	add_child(_rank)

func show_spell(spell: Spell) -> void:
	var art := _base_texture(spell)
	_placeholder.visible = art == null
	if art != null and art != NO_ICON_TEXTURE:
		# assemble: this control draws the frame, the child draws the raw glyph
		texture = FRAME_TEXTURE
		_art.texture = art
		_art.visible = true
	else:
		texture = art
		_art.visible = false

## tier: 0..3 = Base/Specialization/Mastery/Signature; SpellRankBorder.NONE
## (-1) hides the border.
func set_rank_tier(tier: int) -> void:
	_rank.set_tier(tier)

func rank_tier() -> int:
	return _rank.tier

## frac = remaining cooldown / total cooldown in [0, 1]: the wipe covers the
## bottom frac of the icon, so 1 is full coverage and 0 is gone.
func set_cooldown_fraction(frac: float) -> void:
	var remaining := clampf(frac, 0.0, 1.0)
	_wipe.visible = remaining > 0.0
	_wipe.set_anchor_and_offset(SIDE_TOP, 1.0 - remaining, 0.0)

## No-op on icons built without upgrade_overlay.
func set_upgrade_available(available: bool) -> void:
	var show_chevron := available and _upgrade_overlay
	if show_chevron == _chevron.visible:
		return
	_chevron.visible = show_chevron
	if show_chevron:
		_chevron_time = 0.0
		_pose_chevron()

func _process(delta: float) -> void:
	if not _chevron.visible:
		return
	_chevron_time += delta
	_pose_chevron()

## Loops the art frames and rises from the icon's bottom edge to its top edge
## on a repeating cycle, staying inside the icon.
func _pose_chevron() -> void:
	var frame_index := int(_chevron_time * CHEVRON_FRAMES.get_animation_speed(CHEVRON_ANIM)) \
		% CHEVRON_FRAMES.get_frame_count(CHEVRON_ANIM)
	_chevron.texture = CHEVRON_FRAMES.get_frame_texture(CHEVRON_ANIM, frame_index)
	var rise := fmod(_chevron_time, CHEVRON_RISE_SECONDS) / CHEVRON_RISE_SECONDS
	_chevron.position.y = (custom_minimum_size.y - _chevron.size.y) * (1.0 - rise)

func _base_texture(spell: Spell) -> Texture2D:
	if spell == null:
		return null
	if spell.icon != null:
		return spell.icon
	if spell.icon_frames != null and spell.icon_prefix != &"":
		var baked := spell.icon_upgraded and not _upgrade_overlay
		var anim: StringName = spell.icon_prefix + ("_upgraded" if baked else "_base")
		if spell.icon_frames.has_animation(anim):
			return spell.icon_frames.get_frame_texture(anim, 0)
	return NO_ICON_TEXTURE

func set_passive_active(active: bool) -> void:
	_active_badge.visible = active
