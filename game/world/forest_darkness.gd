extends Node2D

const VIEW_MARGIN := 256.0

@export var player_path: NodePath

var _covered_view := Rect2()

@onready var _player := get_node_or_null(player_path) as Player
@onready var _darkness := material as ShaderMaterial

func _ready() -> void:
	visibility_changed.connect(_update_processing)
	_update_processing()

func _update_processing() -> void:
	var active := is_visible_in_tree() and is_instance_valid(_player)
	set_process(active)
	if active:
		_update_darkness()

func _process(_delta: float) -> void:
	_update_darkness()

func _update_darkness() -> void:
	_darkness.set_shader_parameter(&"vision_origin", to_local(_player.global_position))
	var view := get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()
	if not _covered_view.encloses(view):
		_covered_view = view.grow(VIEW_MARGIN)
		queue_redraw()

func _draw() -> void:
	if _covered_view.has_area():
		draw_rect(_covered_view, Color.WHITE)
