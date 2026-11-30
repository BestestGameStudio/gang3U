extends Control

const TRAVEL := preload("res://game/first_person/overworld_travel.gd")
const FONT := preload("res://assets/fonts/m5x7/m5x7.ttf")
const PAPER := Color("#e2e9e7")
const MUTED := Color("#a8bec5")
const BORDER := Color("#4d6269")
const CYAN := Color("#69edff")
const DARK := Color(0.035, 0.07, 0.105, 0.91)
const KEYS: Array[String] = ["LMB", "RMB", "Q", "SHIFT"]
const SPELL_COLORS: Array[Color] = [Color("#f9aa68"), Color("#bda4fc"), Color("#83dcfb")]

var settings_path := SettingsPanel.SETTINGS_PATH

var _spells: Array[Spell] = []
var _icons: Array[Texture2D] = []
var _cooldowns := PackedFloat32Array([0.0, 0.0, 0.0])
var _hp: int
var _boss_hp: int
var _boss_max_health: int
var _selected: int
var _dash: float
var _hurt: float
var _cast: float
var _hit: float
var _boss_title: String
var _combat_hint: String
var _approach: bool
var _status: String
var _finished: bool
var _continue_after_victory: bool
var _approach_prompt: String
var _width: float
var _height: float
var _sound_controls: HBoxContainer
var _fight_menu_button: Button
var _return_scene := TRAVEL.CHOOSER
var _encounter_title: String
var _volume_slider: HSlider
var _volume_value: Label
var _mute_button: Button
var _volume: float
var _last_audible_volume: float

func _ready() -> void:
	_volume = SettingsPanel.load_master_volume(settings_path)
	_last_audible_volume = _volume if _volume > 0.0 else SettingsPanel.load_last_audible_master_volume(settings_path)
	SettingsPanel.apply_master_volume(_volume)
	_build_sound_controls()
	_build_fight_menu_button()
	resized.connect(_layout_sound_controls)
	_layout_sound_controls()

func configure(spells: Array[Spell], boss_max_health: int, encounter_title: String, from_overworld := false, approach_prompt := "") -> void:
	_encounter_title = encounter_title
	_boss_max_health = boss_max_health
	_spells = spells
	var destination := "the clearing" if encounter_title == "Forest Raptor" else "the sanctum"
	_approach_prompt = approach_prompt if not approach_prompt.is_empty() else "Walk into " + destination
	if from_overworld:
		_return_scene = TRAVEL.WORLD
		_fight_menu_button.text = "M   Overworld"
	for spell in spells:
		var icon := spell.icon
		if icon == null:
			icon = spell.icon_frames.get_frame_texture(StringName(String(spell.icon_prefix) + "_base"), 0)
		_icons.append(icon)

func present(health: int, boss_health: int, cooldowns: PackedFloat32Array, selected: int, dash: float, hurt: float, cast_flash: float, hit_flash: float, boss_title: String, combat_hint: String, approach: bool, status: String, finished: bool, continue_after_victory := false) -> void:
	_hp = health
	_boss_hp = boss_health
	_cooldowns = cooldowns
	_selected = selected
	_dash = dash
	_hurt = hurt
	_cast = cast_flash
	_hit = hit_flash
	_boss_title = boss_title
	_combat_hint = combat_hint
	_approach = approach
	_status = status
	_finished = finished
	_continue_after_victory = continue_after_victory
	_sound_controls.visible = not status.is_empty()
	_fight_menu_button.visible = _sound_controls.visible
	queue_redraw()

func _draw() -> void:
	var hud_scale := _hud_scale()
	_width = size.x / hud_scale
	_height = size.y / hud_scale
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * hud_scale)
	if _hurt > 0.0:
		draw_rect(Rect2(0.0, 0.0, _width, _height), Color(0.74, 0.06, 0.10, _hurt * 0.52))
	var center := Vector2(_width * 0.5, _height * 0.5)
	if _boss_hp > 0 and not _finished:
		_boss_bar(center.x)
	elif _approach and _status.is_empty():
		_text(_approach_prompt, Vector2(center.x, 42), 24, PAPER, true, 3)
	if _status.is_empty():
		_crosshair(center)
	_player_bar()
	_spell_slots(center.x)
	if _status.is_empty():
		_text("ESC  Pause", Vector2(_width - 100, _height - 21), 18, MUTED)
	else:
		_menu(center)

func _boss_bar(center_x: float) -> void:
	var frame := Rect2(center_x - 176.0, 26.0, 352.0, 62.0)
	_panel(frame)
	_text(_boss_title, Vector2(center_x, frame.position.y + 25.0), 26, PAPER, true)
	_meter(Rect2(frame.position + Vector2(11, 36), Vector2(330, 9)), float(_boss_hp) / _boss_max_health, Color("#cf7956"))
	var hint_color := Color("#86ef9a") if _combat_hint == "COUNTER LANDED" else CYAN
	_text(_combat_hint, Vector2(center_x, frame.end.y + 22.0), 21, hint_color, true, 3)

func _player_bar() -> void:
	var frame := Rect2(22, _height - 83, 169, 61)
	_panel(frame)
	_text("HEALTH", frame.position + Vector2(12, 24), 20, PAPER)
	var readout := "%d / 100" % _hp
	_text(readout, frame.position + Vector2(125, 24), 18, MUTED, true)
	_meter(Rect2(frame.position + Vector2(12, 35), Vector2(145, 12)), _hp / 100.0, Color("#c85d56"))

func _spell_slots(center_x: float) -> void:
	for slot in KEYS.size():
		var frame := Rect2(center_x - 198.0 + slot * 100.0, _height - 94.0, 94.0, 72.0)
		var primary := slot == _selected
		var accent := SPELL_COLORS[slot] if slot < _spells.size() else Color("#a8c6cb")
		_panel(frame, accent if primary else BORDER)
		_text(KEYS[slot], frame.position + Vector2(9, 17), 17, accent)
		var spell_name := "Dash"
		var recovery := _dash
		if slot < _spells.size():
			spell_name = _spells[slot].spell_name
			recovery = _cooldowns[slot] / _spells[slot].cooldown
			var art_box := Rect2(frame.position + Vector2(46, 7), Vector2(34, 34))
			draw_texture_rect(_icons[slot], art_box, false, Color(1, 1, 1, 1.0 - recovery * 0.50))
		else:
			var arrow := frame.position + Vector2(66, 23)
			draw_line(arrow + Vector2(-8, 0), arrow + Vector2(8, 0), accent, 2.0)
			draw_line(arrow + Vector2(3, -5), arrow + Vector2(8, 0), accent, 2.0)
			draw_line(arrow + Vector2(3, 5), arrow + Vector2(8, 0), accent, 2.0)
		_text(spell_name, frame.position + Vector2(47, 51), 19, PAPER, true)
		_meter(Rect2(frame.position + Vector2(7, 60), Vector2(80, 4)), 1.0 - recovery, accent)

func _crosshair(center: Vector2) -> void:
	var accent := Color("#fff4d2") if _hit > 0.0 else PAPER
	var radius := 10.0 + _cast * 29.0
	draw_circle(center, 2.1, accent)
	for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		draw_line(center + direction * (radius - 4.0), center + direction * radius, Color(0.01, 0.03, 0.05, 0.8), 3.0)
		draw_line(center + direction * (radius - 4.0), center + direction * radius, accent, 1.0)
	if _hit > 0.0:
		for direction in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
			draw_line(center + direction * 9, center + direction * 15, accent, 2.0)

func _menu(center: Vector2) -> void:
	draw_rect(Rect2(0.0, 0.0, _width, _height), Color(0.02, 0.045, 0.07, 0.43))
	var frame := Rect2(center - Vector2(230.0, 119.0), Vector2(460.0, 309.0))
	_panel(frame, Color("#698891"))
	_text(_status, center + Vector2(0, -57), 44, PAPER, true)
	var action := "play" if _status == _encounter_title else "resume"
	if _finished:
		action = "retry"
	elif _continue_after_victory:
		action = "continue"
	_text("Click or press Enter to " + action, center + Vector2(0, -14), 25, CYAN, true)
	if not _finished and not _continue_after_victory:
		_text("WASD  Move    Mouse  Look    Shift  Dash", center + Vector2(0, 25), 21, MUTED, true)
		_text("LMB / RMB / Q  Cast    Space  Repeat spell", center + Vector2(0, 51), 21, MUTED, true)
	draw_line(center + Vector2(-194, 72), center + Vector2(194, 72), BORDER)

func _build_sound_controls() -> void:
	_sound_controls = HBoxContainer.new()
	_sound_controls.name = "SoundControls"
	_sound_controls.add_theme_constant_override("separation", 12)
	add_child(_sound_controls)

	var caption := Label.new()
	caption.text = "Master volume"
	caption.add_theme_font_size_override("font_size", 21)
	caption.add_theme_color_override("font_color", PAPER)
	_sound_controls.add_child(caption)

	_volume_slider = HSlider.new()
	_volume_slider.name = "MasterVolume"
	_volume_slider.accessibility_name = caption.text
	_volume_slider.tooltip_text = caption.text
	_volume_slider.max_value = 100.0
	_volume_slider.step = 1.0
	_volume_slider.focus_mode = Control.FOCUS_ALL
	_volume_slider.custom_minimum_size.y = 30.0
	_volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_volume_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_volume_slider.value_changed.connect(_on_volume_changed)
	_sound_controls.add_child(_volume_slider)

	_volume_value = Label.new()
	_volume_value.name = "MasterValue"
	_volume_value.custom_minimum_size.x = 42.0
	_volume_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_volume_value.add_theme_font_size_override("font_size", 19)
	_volume_value.add_theme_color_override("font_color", CYAN)
	_sound_controls.add_child(_volume_value)

	_mute_button = Button.new()
	_mute_button.name = "Mute"
	_mute_button.custom_minimum_size = Vector2(78, 34)
	_mute_button.add_theme_font_size_override("font_size", 21)
	UiStyle.style_button(_mute_button, BORDER)
	_mute_button.pressed.connect(_toggle_mute)
	_sound_controls.add_child(_mute_button)
	_sync_sound_controls()

func _build_fight_menu_button() -> void:
	_fight_menu_button = Button.new()
	_fight_menu_button.name = "FightMenuButton"
	_fight_menu_button.text = "M   Fight menu"
	_fight_menu_button.add_theme_font_size_override("font_size", 21)
	UiStyle.style_button(_fight_menu_button, BORDER)
	_fight_menu_button.pressed.connect(open_fight_menu)
	add_child(_fight_menu_button)

func open_fight_menu() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(_return_scene)

func _layout_sound_controls() -> void:
	var scale_factor := _hud_scale()
	_sound_controls.scale = Vector2.ONE * scale_factor
	_sound_controls.position = size * 0.5 + Vector2(-194, 86) * scale_factor
	_sound_controls.size = Vector2(388, 34)
	_fight_menu_button.scale = Vector2.ONE * scale_factor
	_fight_menu_button.position = size * 0.5 + Vector2(-82, 138) * scale_factor
	_fight_menu_button.size = Vector2(164, 34)

func _hud_scale() -> float:
	return maxf(0.5, minf(size.x / 960.0, size.y / 640.0))

func _on_volume_changed(percent: float) -> void:
	_volume = percent * 0.01
	if _volume > 0.0:
		_last_audible_volume = _volume
	SettingsPanel.apply_master_volume(_volume)
	SettingsPanel.save_master_volume(_volume, settings_path, _last_audible_volume)
	_sync_sound_controls()

func _toggle_mute() -> void:
	_on_volume_changed(0.0 if _volume > 0.0 else _last_audible_volume * 100.0)

func _sync_sound_controls() -> void:
	_volume_slider.set_value_no_signal(_volume * 100.0)
	_volume_value.text = "%d%%" % roundi(_volume * 100.0)
	_mute_button.text = "Mute" if _volume > 0.0 else "Unmute"

func _panel(frame: Rect2, edge: Color = BORDER) -> void:
	draw_rect(frame, DARK)
	draw_rect(frame, edge, false, 1.0)

func _meter(frame: Rect2, progress: float, accent: Color) -> void:
	draw_rect(frame, Color("#273640"))
	draw_rect(Rect2(frame.position, Vector2(frame.size.x * progress, frame.size.y)), accent)

func _text(value: String, at: Vector2, font_size: int, color: Color, centered: bool = false, outline := 0) -> void:
	var from := at
	if centered:
		from.x -= FONT.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * 0.5
	if outline > 0:
		draw_string_outline(FONT, from, value, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, outline, DARK)
	draw_string(FONT, from, value, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
