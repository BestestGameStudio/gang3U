extends Node2D

const OUTLINE_SHADER := preload("res://game/enemies/raptor_counter_outline.gdshader")
const CONFIRM_TIME := 0.42
const APPROACH := Color("#ffb451")
const WINDOW := Color("#69edff")
const SUCCESS := Color("#41f342")

var _progress := -1.0
var _window_left := 0.0
var _confirm_left := 0.0
var _outline := ShaderMaterial.new()

@onready var _sprite := $"../Sprite" as AnimatedSprite2D

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_outline.shader = OUTLINE_SHADER
	material = _outline
	_sprite.frame_changed.connect(queue_redraw)
	_sprite.animation_changed.connect(queue_redraw)
	set_process(false)

func set_charge_progress(progress: float) -> void:
	if _progress != progress or _window_left > 0.0:
		_window_left = 0.0
		_progress = progress
		queue_redraw()

func show_window(remaining: float) -> void:
	_progress = -1.0
	_window_left = remaining
	queue_redraw()

func confirm() -> void:
	_progress = -1.0
	_window_left = 0.0
	_confirm_left = CONFIRM_TIME
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	_confirm_left = maxf(0.0, _confirm_left - delta)
	if _confirm_left == 0.0:
		set_process(false)
	queue_redraw()

func _draw() -> void:
	var color: Color
	if _confirm_left > 0.0:
		color = Color(SUCCESS, minf(1.0, _confirm_left * 7.0))
	elif _window_left > 0.0:
		color = Color(WINDOW, lerpf(0.72, 1.0, _window_left))
	elif _progress >= 0.0:
		color = Color(APPROACH, lerpf(0.5, 0.9, _progress))
	else:
		return

	var frame := _sprite.sprite_frames.get_frame_texture(_sprite.animation, _sprite.frame) as AtlasTexture
	var atlas_size := frame.atlas.get_size()
	# Limit samples to the current atlas cell, including on diagonal edges.
	var first := (frame.region.position + Vector2(0.5, 0.5)) / atlas_size
	var last := (frame.region.end - Vector2(0.5, 0.5)) / atlas_size
	_outline.set_shader_parameter(&"frame_uv_bounds", Vector4(first.x, first.y, last.x, last.y))
	_outline.set_shader_parameter(&"outline_color", color)
	draw_set_transform_matrix(_sprite.transform)
	draw_texture(frame, _sprite.offset - frame.get_size() / 2.0)
