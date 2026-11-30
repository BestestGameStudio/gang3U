extends "res://game/first_person/hub_panel.gd"

const BESTIARY := preload("res://game/first_person/overworld_bestiary.gd")

var _rows := VBoxContainer.new()
var _portraits: Dictionary[StringName, Texture2D] = {}


func _ready() -> void:
	name = "BestiaryPanel"
	build("Bestiary")
	_rows.add_theme_constant_override("separation", 6)
	scrolled_list(content, _rows)


func open() -> void:
	clear_children(_rows)
	var discovered := 0
	for entry: Dictionary in BESTIARY.ENTRIES:
		var id: StringName = entry["id"]
		var encounters := BESTIARY.encounters(id)
		if encounters > 0:
			discovered += 1
		_rows.add_child(_make_row(entry, encounters))
	subtitle.text = "%d / %d enemies encountered" % [discovered, BESTIARY.ENTRIES.size()]
	super.open()


func _make_row(entry: Dictionary, encounters: int) -> PanelContainer:
	var seen := encounters > 0
	var row := PanelContainer.new()
	row.name = "Enemy_%s" % entry["id"]
	row.add_theme_stylebox_override("panel", UiStyle.row(UiStyle.B_ASSIGNED if seen else UiStyle.B_DIM, 6.0))
	var layout := HBoxContainer.new()
	layout.add_theme_constant_override("separation", 12)
	row.add_child(layout)
	var portrait := TextureRect.new()
	portrait.custom_minimum_size = Vector2(52, 46)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait.texture = _portrait(entry)
	portrait.modulate = Color.WHITE if seen else Color("#404c58")
	layout.add_child(portrait)
	var description := VBoxContainer.new()
	description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	description.add_theme_constant_override("separation", 0)
	layout.add_child(description)
	description.add_child(label(entry["name"] if seen else "???", 24))
	description.add_child(label(entry["region"] if seen else "Undiscovered", 18, HUD.MUTED))
	if seen:
		layout.add_child(label("%d encounter%s" % [encounters, "" if encounters == 1 else "s"], 20, HUD.MUTED))
	return row


func _portrait(entry: Dictionary) -> Texture2D:
	var id: StringName = entry["id"]
	if not _portraits.has(id):
		var frames: SpriteFrames = entry["frames"]
		var source := frames.get_frame_texture(entry.get("animation", &"idle"), 0)
		var pixels := source.get_image()
		_portraits[id] = ImageTexture.create_from_image(pixels.get_region(pixels.get_used_rect()))
	return _portraits[id]
