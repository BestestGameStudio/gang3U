class_name SeismicRevealSprite
extends Node2D
## A transient view of the EXISTING sprite frame. No copies of sprite assets.
var source: Node2D
var _texture: Texture2D
var _rect := Rect2()
var _body := Node2D.new()

func _init(view: Node2D = null) -> void:
	source = view
	top_level = true
	z_index = 2000
	var shader := ShaderMaterial.new()
	shader.shader = preload("res://game/spells/seismic/reveal_sprite.gdshader")
	_body.material = shader.duplicate()
	shader.set_shader_parameter("outline_only", true)
	material = shader
	# The fight gradient sits between the revealed sprite and its white edge.
	_body.z_as_relative = false
	_body.z_index = 1800
	_body.draw.connect(_draw_body)
	add_child(_body, false, Node.INTERNAL_MODE_BACK)

func refresh(reveal_age: float) -> void:
	visible = false
	if not is_instance_valid(source): return
	var texture: Texture2D
	var centered := true
	var offset := Vector2.ZERO
	var flip_h := false
	var flip_v := false
	if source is AnimatedSprite2D:
		var s := source as AnimatedSprite2D
		if s.sprite_frames == null or not s.sprite_frames.has_animation(s.animation): return
		texture = s.sprite_frames.get_frame_texture(s.animation, s.frame)
		centered = s.centered; offset = s.offset; flip_h = s.flip_h; flip_v = s.flip_v
	elif source is Sprite2D:
		var s := source as Sprite2D
		texture = s.texture
		centered = s.centered; offset = s.offset; flip_h = s.flip_h; flip_v = s.flip_v
	if texture == null or not source.visible: return
	var size := texture.get_size()
	var uv := Rect2(Vector2.ZERO, Vector2.ONE)
	if texture is AtlasTexture:
		var atlas := texture as AtlasTexture
		var atlas_size := atlas.atlas.get_size()
		uv = Rect2(atlas.region.position / atlas_size, atlas.region.size / atlas_size)
		texture = atlas.atlas
	elif source is Sprite2D:
		var s := source as Sprite2D
		var region := s.region_rect if s.region_enabled else Rect2(Vector2(s.frame_coords) * size / Vector2(s.hframes, s.vframes), size / Vector2(s.hframes, s.vframes))
		uv = Rect2(region.position / size, region.size / size)
		size = region.size
	_texture = texture
	_rect = Rect2(offset - size * 0.5 if centered else offset, size).grow(1.0)
	for shader: ShaderMaterial in [material, _body.material]:
		shader.set_shader_parameter("border", 1.0)
		shader.set_shader_parameter("sprite_texture", texture)
		shader.set_shader_parameter("frame_uv", Vector4(uv.position.x, uv.position.y, uv.size.x, uv.size.y))
		shader.set_shader_parameter("frame_size", size)
		shader.set_shader_parameter("facing", Vector2(-1 if flip_h else 1, -1 if flip_v else 1))
	_body.material.set_shader_parameter("reveal_age", reveal_age)
	global_transform = source.global_transform
	visible = true
	queue_redraw()
	_body.queue_redraw()

func _draw() -> void:
	if _texture != null: draw_texture_rect(_texture, _rect, false)

func _draw_body() -> void:
	if _texture != null: _body.draw_texture_rect(_texture, _rect, false)
