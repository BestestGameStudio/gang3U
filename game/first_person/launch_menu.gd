extends Control

const TRAVEL := preload("res://game/first_person/overworld_travel.gd")

@onready var _overworld: Button = %OverworldButton
@onready var _sunbound: Button = %SunboundButton
@onready var _raptor: Button = %RaptorButton

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_style_choice(_overworld, Color("#dce2a8"))
	_style_choice(_sunbound, Color("#eab981"))
	_style_choice(_raptor, Color("#9ac8b0"))
	_overworld.pressed.connect(_launch.bind(TRAVEL.WORLD))
	_sunbound.pressed.connect(TRAVEL.visit_sanctum.bind(get_tree()))
	_raptor.pressed.connect(_launch.bind(TRAVEL.RAPTOR))
	_overworld.grab_focus()

func _launch(scene: String) -> void:
	get_tree().change_scene_to_file(scene)

func _style_choice(button: Button, accent: Color) -> void:
	UiStyle.style_button(button, accent)
	button.add_theme_color_override("font_color", accent)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_focus_color", Color.WHITE)
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color.TRANSPARENT
	focus.border_color = accent
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)
