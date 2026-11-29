extends Node2D
## Same painted grass shader as the overworld, under a scene-local night tint.
const GROUND_SHADER := preload("res://game/world/terrain/ground_paint.gdshader")
const NIGHT := Color(0.30, 0.33, 0.55) # Existing DayNightClock midnight key.
const PAINT_RECT := Rect2(-8192, -8192, 16384, 16384)

var _paint_rect := PAINT_RECT

func _ready() -> void:
 texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
 var night := get_parent().get_node("PermanentNight") as CanvasModulate
 night.color = NIGHT
 var mat := ShaderMaterial.new()
 mat.shader = GROUND_SHADER
 # The shared shader clamps type samples. A grass-only lattice keeps its
 # original palette/noise/art-pixel scale without importing other biomes.
 var grass := Image.create(1,1,false,Image.FORMAT_R8)
 grass.fill(Color8(DualGrid.T.GRASS,0,0))
 mat.set_shader_parameter("types",ImageTexture.create_from_image(grass))
 mat.set_shader_parameter("cliff_edges",preload("res://assets/sprites/terrain/terrace_ground_edges.png"))
 var flat := Image.create(1,1,false,Image.FORMAT_RGB8)
 flat.fill(Color.BLACK)
 mat.set_shader_parameter("relief",ImageTexture.create_from_image(flat))
 material = mat
 queue_redraw()

func _process(_delta: float) -> void:
 var view := get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()
 if _paint_rect.encloses(view):
  return
 # Move the drawn rectangle without moving the shader's coordinate origin.
 _paint_rect = Rect2(view.get_center() + PAINT_RECT.position, PAINT_RECT.size).merge(view)
 queue_redraw()

func _draw() -> void:
 draw_rect(_paint_rect, Color.WHITE)
